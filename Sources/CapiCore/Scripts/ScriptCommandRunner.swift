import Darwin
import Foundation
import os

/// Result of executing a `ScriptCommandItem`.
public struct ScriptExecutionResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let lastLineSummary: String
    public let durationMs: Int
    public let timedOut: Bool
    public let cancelled: Bool

    public init(
        exitCode: Int32,
        stdout: String,
        stderr: String,
        lastLineSummary: String,
        durationMs: Int,
        timedOut: Bool,
        cancelled: Bool
    ) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.lastLineSummary = lastLineSummary
        self.durationMs = durationMs
        self.timedOut = timedOut
        self.cancelled = cancelled
    }
}

/// Executes `ScriptCommandItem`s asynchronously with deadlock-free pipe draining, cancellation, and timeout handling.
public enum ScriptCommandRunner {
    private final class PipeDrainBox: @unchecked Sendable {
        private let fileHandle: FileHandle
        private let fd: Int32
        private let source: DispatchSourceRead
        private var data = Data()
        private var closed = false

        init(fileHandle: FileHandle, queue: DispatchQueue) {
            self.fileHandle = fileHandle
            self.fd = fileHandle.fileDescriptor

            let flags = fcntl(fd, F_GETFL)
            if flags >= 0 {
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            }

            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            self.source = source

            source.setEventHandler { [weak self] in
                self?.drainAvailableBytes()
            }
            source.setCancelHandler { [weak self] in
                self?.closeHandleIfNeeded()
            }
            source.resume()
        }

        /// Must only be invoked on the owning serial `queue`.
        func drainAvailableBytes() {
            guard !closed else { return }
            var buffer = [UInt8](repeating: 0, count: 8192)
            while true {
                let bytesRead = Darwin.read(fd, &buffer, buffer.count)
                if bytesRead > 0 {
                    data.append(buffer, count: bytesRead)
                } else if bytesRead == 0 {
                    // EOF reached.
                    source.cancel()
                    break
                } else {
                    let err = errno
                    if err == EINTR {
                        continue
                    }
                    if err == EAGAIN || err == EWOULDBLOCK {
                        break
                    }
                    source.cancel()
                    break
                }
            }
        }

        /// Drains any remaining buffered bytes, stops the dispatch source, and returns all collected bytes.
        /// Must only be invoked on the owning serial `queue`.
        func finalizeAndCollect() -> Data {
            drainAvailableBytes()
            if !source.isCancelled {
                source.cancel()
            }
            return data
        }

        private func closeHandleIfNeeded() {
            guard !closed else { return }
            closed = true
            try? fileHandle.close()
        }
    }

    private final class ExecutionController: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock()
        private let startUptimeNanos: UInt64
        private var process: Process?
        private var continuation: CheckedContinuation<ScriptExecutionResult, Never>?
        private var timeoutTask: Task<Void, Never>?
        private var cancelled = false
        private var timedOut = false
        private var finished = false

        init(startUptimeNanos: UInt64) {
            self.startUptimeNanos = startUptimeNanos
        }

        func attach(
            process: Process,
            continuation: CheckedContinuation<ScriptExecutionResult, Never>,
            timeoutSeconds: TimeInterval
        ) -> Bool {
            let alreadyCancelled: Bool = lock.withLock {
                self.process = process
                self.continuation = continuation
                return self.cancelled
            }

            if alreadyCancelled {
                finish(exitCode: -1, stdoutData: Data(), stderrData: Data())
                return false
            }

            if timeoutSeconds > 0 {
                let clampedTimeout = max(0.05, timeoutSeconds)
                let task = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(clampedTimeout))
                    guard !Task.isCancelled else { return }
                    self?.markTimedOutAndTerminate()
                }
                lock.withLock {
                    self.timeoutTask = task
                }
            }

            return true
        }

        func cancel() {
            let pidToStop: (Process, pid_t)? = lock.withLock {
                cancelled = true
                guard !finished, let proc = process else { return nil }
                return (proc, proc.processIdentifier)
            }
            if let (proc, pid) = pidToStop {
                terminateProcessTree(proc, rootPID: pid)
            }
        }

        func markTimedOutAndTerminate() {
            let pidToStop: (Process, pid_t)? = lock.withLock {
                guard !finished, let proc = process else { return nil }
                timedOut = true
                return (proc, proc.processIdentifier)
            }
            if let (proc, pid) = pidToStop {
                terminateProcessTree(proc, rootPID: pid)
            }
        }

        func finish(exitCode: Int32, stdoutData: Data, stderrData: Data) {
            let elapsedNanos = DispatchTime.now().uptimeNanoseconds &- startUptimeNanos
            let durationMs = max(0, Int(elapsedNanos / 1_000_000))

            let (cont, task, result): (
                CheckedContinuation<ScriptExecutionResult, Never>?,
                Task<Void, Never>?,
                ScriptExecutionResult
            ) = lock.withLock {
                guard !finished else {
                    return (
                        nil,
                        nil,
                        ScriptExecutionResult(
                            exitCode: exitCode,
                            stdout: "",
                            stderr: "",
                            lastLineSummary: "",
                            durationMs: durationMs,
                            timedOut: false,
                            cancelled: false
                        )
                    )
                }
                finished = true

                let stdout = String(decoding: stdoutData, as: UTF8.self)
                let stderr = String(decoding: stderrData, as: UTF8.self)
                let summary = ScriptCommandRunner.extractLastLineSummary(from: stdout)
                let executionResult = ScriptExecutionResult(
                    exitCode: exitCode,
                    stdout: stdout,
                    stderr: stderr,
                    lastLineSummary: summary,
                    durationMs: durationMs,
                    timedOut: timedOut,
                    cancelled: cancelled
                )

                let c = continuation
                continuation = nil
                process = nil
                let t = timeoutTask
                timeoutTask = nil
                return (c, t, executionResult)
            }

            task?.cancel()
            cont?.resume(returning: result)
        }

        private func terminateProcessTree(_ process: Process, rootPID: pid_t) {
            guard process.isRunning else { return }
            guard rootPID > 0 else {
                process.terminate()
                return
            }

            let descendants = Self.collectDescendantPIDs(of: rootPID)
            for pid in descendants.reversed() {
                _ = Darwin.kill(pid, SIGTERM)
            }
            process.terminate()

            // Escalate to SIGKILL if the process or its descendants ignore SIGTERM.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self else { return }
                let stillActive: Bool = self.lock.withLock { !self.finished }
                guard stillActive else { return }
                let remaining = Self.collectDescendantPIDs(of: rootPID)
                for pid in remaining.reversed() {
                    _ = Darwin.kill(pid, SIGKILL)
                }
                _ = Darwin.kill(rootPID, SIGKILL)
            }
        }

        private static func collectDescendantPIDs(of rootPID: pid_t, maxDepth: Int = 8) -> [pid_t] {
            var visited: Set<pid_t> = [rootPID]
            var result: [pid_t] = []
            var frontier: [(pid: pid_t, depth: Int)] = [(rootPID, 0)]

            while let (currentPID, depth) = frontier.first {
                frontier.removeFirst()
                guard depth < maxDepth else { continue }
                let children = directChildPIDs(of: currentPID)
                for child in children where child > 0 && !visited.contains(child) {
                    visited.insert(child)
                    result.append(child)
                    frontier.append((child, depth + 1))
                }
            }
            return result
        }

        private static func directChildPIDs(of pid: pid_t) -> [pid_t] {
            let countHint = proc_listchildpids(pid, nil, 0)
            guard countHint > 0 else { return [] }
            var pids = [pid_t](repeating: 0, count: Int(countHint) + 16)
            let byteCount = Int32(pids.count * MemoryLayout<pid_t>.stride)
            let actualCount = pids.withUnsafeMutableBufferPointer { buffer -> Int32 in
                guard let baseAddress = buffer.baseAddress else { return 0 }
                return proc_listchildpids(pid, baseAddress, byteCount)
            }
            guard actualCount > 0 else { return [] }
            return Array(pids.prefix(Int(actualCount)))
        }
    }

    /// Executes `command` with optional positional `arguments` and a wall-clock timeout.
    public static func run(
        _ command: ScriptCommandItem,
        arguments: [String] = [],
        timeoutSeconds: TimeInterval = 30
    ) async -> ScriptExecutionResult {
        let startUptimeNanos = DispatchTime.now().uptimeNanoseconds

        if Task.isCancelled {
            return ScriptExecutionResult(
                exitCode: -1,
                stdout: "",
                stderr: "",
                lastLineSummary: "",
                durationMs: 0,
                timedOut: false,
                cancelled: true
            )
        }

        guard let executablePath = command.interpreterCommand.first, !executablePath.isEmpty else {
            return ScriptExecutionResult(
                exitCode: -1,
                stdout: "",
                stderr: "Missing interpreter command.",
                lastLineSummary: "",
                durationMs: 0,
                timedOut: false,
                cancelled: false
            )
        }

        let controller = ExecutionController(startUptimeNanos: startUptimeNanos)
        let ioQueue = DispatchQueue(label: "com.capi.scripts.runner.io.\(UUID().uuidString)")

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executablePath)
                process.arguments = Array(command.interpreterCommand.dropFirst())
                    + [command.fileURL.path]
                    + arguments
                process.environment = buildEnvironment()
                process.currentDirectoryURL = resolveWorkingDirectory(for: command)

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardInput = FileHandle.nullDevice
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdoutDrain = PipeDrainBox(fileHandle: stdoutPipe.fileHandleForReading, queue: ioQueue)
                let stderrDrain = PipeDrainBox(fileHandle: stderrPipe.fileHandleForReading, queue: ioQueue)

                process.terminationHandler = { terminated in
                    let status = terminated.terminationStatus
                    ioQueue.async {
                        let outData = stdoutDrain.finalizeAndCollect()
                        let errData = stderrDrain.finalizeAndCollect()
                        controller.finish(
                            exitCode: status,
                            stdoutData: outData,
                            stderrData: errData
                        )
                    }
                }

                guard controller.attach(
                    process: process,
                    continuation: continuation,
                    timeoutSeconds: timeoutSeconds
                ) else {
                    ioQueue.async {
                        _ = stdoutDrain.finalizeAndCollect()
                        _ = stderrDrain.finalizeAndCollect()
                    }
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    return
                }

                do {
                    try process.run()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    ioQueue.async {
                        _ = stdoutDrain.finalizeAndCollect()
                        _ = stderrDrain.finalizeAndCollect()
                        controller.finish(
                            exitCode: -1,
                            stdoutData: Data(),
                            stderrData: Data(error.localizedDescription.utf8)
                        )
                    }
                }
            }
        } onCancel: {
            controller.cancel()
        }
    }

    static func extractLastLineSummary(from stdout: String) -> String {
        let normalized = stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false).reversed() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return ""
    }

    private static func buildEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let defaultPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let existingEntries = (env["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { !$0.isEmpty }
        var combined = existingEntries
        for path in defaultPaths where !combined.contains(path) {
            combined.append(path)
        }
        env["PATH"] = combined.joined(separator: ":")
        return env
    }

    private static func resolveWorkingDirectory(for command: ScriptCommandItem) -> URL? {
        let fm = FileManager.default
        let scriptDirectory = command.fileURL.deletingLastPathComponent()

        if let rawPath = command.currentDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawPath.isEmpty
        {
            let expanded = NSString(string: rawPath).expandingTildeInPath
            let candidateURL: URL
            if expanded.hasPrefix("/") {
                candidateURL = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
            } else {
                candidateURL = scriptDirectory.appendingPathComponent(expanded, isDirectory: true).standardizedFileURL
            }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidateURL.path, isDirectory: &isDir), isDir.boolValue {
                return candidateURL
            }
        }

        var isDir: ObjCBool = false
        if fm.fileExists(atPath: scriptDirectory.path, isDirectory: &isDir), isDir.boolValue {
            return scriptDirectory
        }
        return nil
    }
}
