import Darwin
import Foundation
import os

/// Parsed output of a harness execution separating Markdown prose from optional
/// `<capi_memories>` and `<capi_actions>` JSON blocks.
public struct ParsedHarnessOutput: Equatable, Sendable {
    public let summaryMarkdown: String
    public let proposedActions: [ProposedAction]
    public let extractedMemories: [MemoryCandidate]

    public init(
        summaryMarkdown: String,
        proposedActions: [ProposedAction],
        extractedMemories: [MemoryCandidate] = []
    ) {
        self.summaryMarkdown = summaryMarkdown
        self.proposedActions = proposedActions
        self.extractedMemories = extractedMemories
    }
}

/// Internal low-level process runner with deadlock-free async pipe draining, cancellation, and timeout support.
enum HarnessProcessExecutor {
    struct Output: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let wasCancelled: Bool
        let didTimeout: Bool
    }

    private final class PipeDrainBox: @unchecked Sendable {
        private let fileHandle: FileHandle
        private let fd: Int32
        private let source: DispatchSourceRead
        private let onChunk: (@Sendable (Data) -> Void)?
        private var data = Data()
        private var closed = false

        init(
            fileHandle: FileHandle,
            queue: DispatchQueue,
            onChunk: (@Sendable (Data) -> Void)? = nil
        ) {
            self.fileHandle = fileHandle
            self.fd = fileHandle.fileDescriptor
            self.onChunk = onChunk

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
                    let chunk = Data(bytes: buffer, count: bytesRead)
                    data.append(chunk)
                    onChunk?(chunk)
                } else if bytesRead == 0 {
                    source.cancel()
                    break
                } else {
                    let err = errno
                    if err == EINTR { continue }
                    if err == EAGAIN || err == EWOULDBLOCK { break }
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

    private final class ExecutionHandle: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock()
        private var process: Process?
        private var cancelled = false
        private var timedOut = false
        private var finished = false
        private var pendingStdoutUTF8 = Data()
        private var continuation: CheckedContinuation<Output, Never>?
        private var timeoutTask: Task<Void, Never>?

        func attach(
            process: Process,
            continuation: CheckedContinuation<Output, Never>,
            timeoutSeconds: TimeInterval
        ) -> Bool {
            let shouldTerminateImmediately: Bool = lock.withLock {
                self.process = process
                self.continuation = continuation
                return self.cancelled
            }
            if shouldTerminateImmediately {
                terminateProcess(process)
                return false
            }

            if timeoutSeconds > 0 {
                let timeoutNanos = UInt64(max(0.05, timeoutSeconds) * 1_000_000_000)
                let task = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: timeoutNanos)
                    guard !Task.isCancelled else { return }
                    self?.markTimeoutAndTerminate()
                }
                lock.withLock {
                    self.timeoutTask = task
                }
            }
            return true
        }

        func appendStreamChunk(_ chunk: Data) -> String? {
            guard !chunk.isEmpty else { return nil }
            return lock.withLock {
                pendingStdoutUTF8.append(chunk)
                let splitIndex = Self.validUTF8PrefixCount(in: pendingStdoutUTF8)
                guard splitIndex > 0 else { return nil }
                let validSlice = pendingStdoutUTF8.prefix(splitIndex)
                pendingStdoutUTF8.removeFirst(splitIndex)
                return String(decoding: validSlice, as: UTF8.self)
            }
        }

        private static func validUTF8PrefixCount(in data: Data) -> Int {
            let count = data.count
            guard count > 0 else { return 0 }
            // Inspect up to the last 3 bytes to detect an incomplete trailing multi-byte UTF-8 sequence.
            let maxCheck = min(3, count)
            for backOffset in 1...maxCheck {
                let idx = count - backOffset
                let byte = data[data.index(data.startIndex, offsetBy: idx)]
                if byte < 0x80 {
                    // ASCII byte ends cleanly
                    return count
                }
                if (byte & 0xC0) == 0x80 {
                    // Continuation byte; keep scanning backwards for lead byte
                    continue
                }
                // Found a UTF-8 lead byte at `idx`
                let expectedLength: Int
                if (byte & 0xE0) == 0xC0 {
                    expectedLength = 2
                } else if (byte & 0xF0) == 0xE0 {
                    expectedLength = 3
                } else if (byte & 0xF8) == 0xF0 {
                    expectedLength = 4
                } else {
                    // Invalid lead byte; decode everything so we don't stall
                    return count
                }
                return backOffset < expectedLength ? idx : count
            }
            return count
        }

        func cancel() {
            let proc: Process? = lock.withLock {
                cancelled = true
                return finished ? nil : process
            }
            if let proc {
                terminateProcess(proc)
            }
        }

        func markTimeoutAndTerminate() {
            let proc: Process? = lock.withLock {
                guard !finished else { return nil }
                timedOut = true
                return process
            }
            if let proc {
                terminateProcess(proc)
            }
        }

        func finish(exitCode: Int32, stdoutData: Data, stderrData: Data) {
            let (cont, output, task): (CheckedContinuation<Output, Never>?, Output, Task<Void, Never>?) = lock.withLock {
                guard !finished else {
                    return (nil, Output(exitCode: exitCode, stdout: "", stderr: "", wasCancelled: false, didTimeout: false), nil)
                }
                finished = true
                let out = Output(
                    exitCode: exitCode,
                    stdout: String(decoding: stdoutData, as: UTF8.self),
                    stderr: String(decoding: stderrData, as: UTF8.self),
                    wasCancelled: cancelled,
                    didTimeout: timedOut
                )
                let c = continuation
                continuation = nil
                process = nil
                let t = timeoutTask
                timeoutTask = nil
                return (c, out, t)
            }
            task?.cancel()
            cont?.resume(returning: output)
        }

        func failLaunch(message: String) {
            let (cont, task): (CheckedContinuation<Output, Never>?, Task<Void, Never>?) = lock.withLock {
                guard !finished else { return (nil, nil) }
                finished = true
                let c = continuation
                continuation = nil
                process = nil
                let t = timeoutTask
                timeoutTask = nil
                return (c, t)
            }
            task?.cancel()
            cont?.resume(
                returning: Output(
                    exitCode: -1,
                    stdout: "",
                    stderr: message,
                    wasCancelled: false,
                    didTimeout: false
                )
            )
        }

        private func terminateProcess(_ process: Process) {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    static func run(
        invocation: HarnessInvocation,
        timeoutSeconds: TimeInterval,
        onHandleCreated: (@Sendable (@escaping @Sendable () -> Void) -> Void)? = nil,
        onStdoutChunk: (@Sendable (String) -> Void)? = nil
    ) async -> Output {
        let handle = ExecutionHandle()
        onHandleCreated? { [handle] in
            handle.cancel()
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let process = Process()
                process.executableURL = invocation.executableURL
                process.arguments = invocation.arguments
                if !invocation.environment.isEmpty {
                    process.environment = invocation.environment
                }
                if let workingDirectory = invocation.workingDirectory {
                    process.currentDirectoryURL = workingDirectory
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdinPipe: Pipe?
                if invocation.stdinData != nil {
                    let pipe = Pipe()
                    process.standardInput = pipe
                    stdinPipe = pipe
                } else {
                    process.standardInput = FileHandle.nullDevice
                    stdinPipe = nil
                }

                let ioQueue = DispatchQueue(label: "com.kooro.harness.io.\(UUID().uuidString)")
                let stdoutDrain = PipeDrainBox(
                    fileHandle: stdoutPipe.fileHandleForReading,
                    queue: ioQueue
                ) { chunk in
                    if let textChunk = handle.appendStreamChunk(chunk), !textChunk.isEmpty {
                        onStdoutChunk?(textChunk)
                    }
                }
                let stderrDrain = PipeDrainBox(
                    fileHandle: stderrPipe.fileHandleForReading,
                    queue: ioQueue
                )

                process.terminationHandler = { terminated in
                    let status = terminated.terminationStatus
                    ioQueue.async {
                        let outData = stdoutDrain.finalizeAndCollect()
                        let errData = stderrDrain.finalizeAndCollect()
                        handle.finish(
                            exitCode: status,
                            stdoutData: outData,
                            stderrData: errData
                        )
                    }
                }

                guard handle.attach(
                    process: process,
                    continuation: continuation,
                    timeoutSeconds: timeoutSeconds
                ) else {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    try? stdinPipe?.fileHandleForWriting.close()
                    ioQueue.async {
                        _ = stdoutDrain.finalizeAndCollect()
                        _ = stderrDrain.finalizeAndCollect()
                        handle.finish(exitCode: -15, stdoutData: Data(), stderrData: Data())
                    }
                    return
                }

                do {
                    try process.run()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    if let stdinPipe, let data = invocation.stdinData {
                        try? stdinPipe.fileHandleForWriting.write(contentsOf: data)
                        try? stdinPipe.fileHandleForWriting.close()
                    }
                } catch {
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    try? stdinPipe?.fileHandleForWriting.close()
                    ioQueue.async {
                        _ = stdoutDrain.finalizeAndCollect()
                        _ = stderrDrain.finalizeAndCollect()
                        handle.failLaunch(message: error.localizedDescription)
                    }
                }
            }
        } onCancel: {
            handle.cancel()
        }
    }
}

/// Orchestrates `auto`-permission Coding Plan harness runs with automatic `<guardrails>` & memory injection,
/// live stdout streaming, multi-turn follow-up (`continueTask`), `<capi_actions>` extraction for mutating
/// remediation only, task cancellation, explicit action approval, and reject-to-guardrail learning.
public final class HarnessTaskRunner: Sendable {
    private struct State {
        var records: [UUID: AgentTaskRecord] = [:]
        var recordOrder: [UUID] = []
        var activeCancelClosures: [UUID: @Sendable () -> Void] = [:]
        var taskWorkingDirectories: [UUID: URL] = [:]
        var taskRecordEpisodes: [UUID: Bool] = [:]
        var activeWorkers: [UUID: ActiveWorkerInfo] = [:]
        var activeWorkerOrder: [UUID] = []
        var cancelledWorkerIDs: Set<UUID> = []
        var workerCancelClosures: [UUID: @Sendable () -> Void] = [:]
    }

    private final class LiveOutputAccumulator: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock()
        private var buffer = ""
        private var lastEmitTime: CFAbsoluteTime = 0
        private let throttleInterval: CFAbsoluteTime
        private let maxChars: Int

        init(throttleInterval: CFAbsoluteTime = 0.15, maxChars: Int = 16_000) {
            self.throttleInterval = throttleInterval
            self.maxChars = maxChars
        }

        func append(_ chunk: String) -> String? {
            guard !chunk.isEmpty else { return nil }
            let now = CFAbsoluteTimeGetCurrent()
            return lock.withLock {
                buffer.append(chunk)
                if buffer.count > maxChars {
                    buffer = String(buffer.suffix(maxChars))
                }
                let shouldEmit = (lastEmitTime == 0) || (now - lastEmitTime >= throttleInterval)
                guard shouldEmit else { return nil }
                lastEmitTime = now
                return Self.sanitizeLivePreview(buffer)
            }
        }

        func reset() {
            lock.withLock {
                buffer = ""
                lastEmitTime = 0
            }
        }

        private static func sanitizeLivePreview(_ raw: String) -> String {
            var text = raw
            for tag in ["<capi_actions>", "<capi_memories>"] {
                if let range = text.range(of: tag, options: .caseInsensitive) {
                    text = String(text[..<range.lowerBound])
                }
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public let registry: HarnessRegistry
    public let vault: FileMemoryVault?
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(
        registry: HarnessRegistry = HarnessRegistry(),
        vault: FileMemoryVault? = nil
    ) {
        self.registry = registry
        self.vault = vault
    }

    // MARK: - Prompt Construction & Action Parsing

    /// Builds the system+user wrapped prompt injecting `<capi_guardrails>`, `<memory_context>`, optional
    /// `<conversation_history>`, and optional `<recent_conversation>` sliding cross-engine timeline context,
    /// declaring `auto` permission mode so read-only diagnostics and web lookups run directly while reserving
    /// `<capi_actions>` strictly for genuinely mutating / destructive operations.
    public static func buildWrappedPrompt(
        userPrompt: String,
        guardrails: String,
        memoryHits: [MemorySearchHit],
        readOnly: Bool = true,
        conversationHistory: [AgentChatMessage] = [],
        isSessionResume: Bool = false,
        recentConversation: String = ""
    ) -> String {
        var sections: [String] = []

        if isSessionResume {
            sections.append("""
            Continue this Capi assistant session in `auto` permission mode.
            Follow these mandatory rules strictly:
            1. Obey every red-line rule inside <capi_guardrails> strictly.
            2. Perform READ-ONLY inspection and web lookup commands directly (`top`, `ps`, `vm_stat`, `sysctl`, `df`, `lsof`, `docker ps`, `curl`, WebSearch, WebFetch, etc.) and answer directly with real findings.
            3. NEVER put read-only inspection/query commands (`top`, `ps`, `vm_stat`, `df`, `lsof`, `ls`, `cat`, etc.) into <capi_actions>. Reserve <capi_actions> strictly for state-mutating or destructive actions (such as `kill`, `pkill`, `rm`, stopping services/containers) that truly require manual user approval.
            4. Respond concisely in the user's language using clean Markdown, and optionally append <capi_memories>[...]</capi_memories> if durable facts were discovered.
            """)
        } else {
            sections.append("""
            You are Capi's local macOS personal assistant running in `auto` permission mode via a Coding Plan CLI harness.
            Follow these mandatory rules strictly:
            1. Obey every red-line rule inside <capi_guardrails> strictly. NEVER execute or propose any action targeting a forbidden entity or service listed in <capi_guardrails>.
            2. You are running in `auto` permission mode: DIRECTLY execute all READ-ONLY diagnostic, system inspection, and web lookup commands/tools (such as `top`, `ps`, `vm_stat`, `sysctl`, `df`, `du`, `lsof`, `netstat`, `ifconfig`, `docker ps`, `docker stats`, `orb list`, `git status`, `curl`, WebSearch, WebFetch, etc.) to obtain real facts and answer the user directly.
            3. STRICTLY FORBIDDEN to put read-only inspection or query commands (such as `top`, `ps`, `vm_stat`, `df`, `lsof`, `ls`, `cat`, `sysctl`, `curl`, etc.) inside <capi_actions>! Users NEVER need to approve viewing or diagnostic commands — execute them directly yourself.
            4. \(readOnly
                ? "ONLY when genuine state-mutating or potentially destructive remediation is truly required (such as `kill`, `killall`, `pkill`, `rm`, `mv`, `docker stop`, `docker rm`, `orb stop`, `brew services stop`, `launchctl unload`, or editing files), NEVER execute those mutating commands directly; instead propose them near the end of your response inside <capi_actions>[...]</capi_actions> as a valid JSON array where each element has:\n   {\"title\": \"Short human-readable action\", \"command\": \"exact shell command\", \"targetEntity\": \"Target app/service name\", \"isDestructive\": true/false}\n   If no mutating remediation action is needed, omit <capi_actions>."
                : "Prefer safe inspection first. If you want to suggest optional state-mutating remediation commands for manual approval, append them inside <capi_actions>[...]</capi_actions> as a JSON array with {\"title\", \"command\", \"targetEntity\", \"isDestructive\"}. Omit <capi_actions> if none is needed.")
            5. Respond concisely in the user's language using clean Markdown.
            6. If you discover durable machine environment facts worth remembering across future sessions (e.g., service roles, port/container ownership, project paths, user preferences, or red-line constraints), append an optional JSON array at the end inside:
               <capi_memories>[{"kind":"fact|guardrail|episode","title":"...","content":"...","tags":["..."]}]</capi_memories>
               Omit <capi_memories> when there is nothing genuinely worth remembering.
            """)
        }

        let trimmedGuardrails = guardrails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGuardrails.isEmpty {
            sections.append("""
            <capi_guardrails>
            \(trimmedGuardrails)
            </capi_guardrails>
            """)
        }

        if !memoryHits.isEmpty {
            let formattedHits = memoryHits.enumerated().map { idx, hit in
                "[\(idx + 1)] (\(hit.tier.rawValue)) \(hit.title): \(hit.snippet)"
            }.joined(separator: "\n")
            sections.append("""
            <memory_context>
            \(formattedHits)
            </memory_context>
            """)
        }

        if !conversationHistory.isEmpty {
            let recentTurns = conversationHistory.suffix(10)
            let formattedHistory = recentTurns.map { message -> String in
                let label = message.role == .user ? "User" : "Assistant"
                return "[\(label)]\n\(message.content.trimmingCharacters(in: .whitespacesAndNewlines))"
            }.joined(separator: "\n\n---\n\n")
            sections.append("""
            <conversation_history>
            \(formattedHistory)
            </conversation_history>
            """)
        }

        let trimmedRecentConversation = recentConversation.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedRecentConversation.isEmpty {
            sections.append("""
            The following <recent_conversation> captures recent turns from Capi's continuous personal timeline (including prior exchanges that may have been answered by a different AI engine or recent meeting briefs). Seamlessly continue from this discussion without asking the user to repeat prior context, while still strictly obeying <capi_guardrails> and <memory_context>.
            <recent_conversation>
            \(trimmedRecentConversation)
            </recent_conversation>
            """)
        }

        sections.append("""
        <user_request>
        \(userPrompt.trimmingCharacters(in: .whitespacesAndNewlines))
        </user_request>
        """)

        return sections.joined(separator: "\n\n")
    }

    /// Strips `<capi_memories>` first via `MemoryAssimilator.extractMemoryBlock(from:)` and then extracts
    /// `<capi_actions>[...]</capi_actions>` JSON blocks, returning clean display Markdown, decoded actions,
    /// and extracted memory candidates without tag interference.
    public static func parseOutput(_ rawOutput: String) -> ParsedHarnessOutput {
        let memoryExtraction = MemoryAssimilator.extractMemoryBlock(from: rawOutput)
        let textWithoutMemories = memoryExtraction.cleanText

        let pattern = #"(?is)<capi_actions>\s*(.*?)\s*</capi_actions>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return ParsedHarnessOutput(
                summaryMarkdown: textWithoutMemories.trimmingCharacters(in: .whitespacesAndNewlines),
                proposedActions: [],
                extractedMemories: memoryExtraction.candidates
            )
        }

        let nsRange = NSRange(textWithoutMemories.startIndex..<textWithoutMemories.endIndex, in: textWithoutMemories)
        let matches = regex.matches(in: textWithoutMemories, options: [], range: nsRange)
        guard !matches.isEmpty else {
            return ParsedHarnessOutput(
                summaryMarkdown: textWithoutMemories.trimmingCharacters(in: .whitespacesAndNewlines),
                proposedActions: [],
                extractedMemories: memoryExtraction.candidates
            )
        }

        var actions: [ProposedAction] = []
        var seenCommands = Set<String>()
        let decoder = JSONDecoder()

        for match in matches {
            guard match.numberOfRanges >= 2,
                  let innerRange = Range(match.range(at: 1), in: textWithoutMemories)
            else {
                continue
            }
            let jsonText = stripCodeFences(String(textWithoutMemories[innerRange]))
            guard let data = jsonText.data(using: .utf8) else { continue }

            let decoded: [ProposedAction]
            if let array = try? decoder.decode([ProposedAction].self, from: data) {
                decoded = array
            } else if let single = try? decoder.decode(ProposedAction.self, from: data) {
                decoded = [single]
            } else {
                decoded = []
            }

            for action in decoded {
                let normalizedCommand = action.command.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalizedCommand.isEmpty else { continue }
                if seenCommands.insert(normalizedCommand).inserted {
                    actions.append(action)
                }
            }
        }

        let cleanedSummary = stripActionBlocks(from: textWithoutMemories)
        return ParsedHarnessOutput(
            summaryMarkdown: cleanedSummary,
            proposedActions: actions,
            extractedMemories: memoryExtraction.candidates
        )
    }

    /// Cleans partial streaming stdout for UI display by stripping completed `<capi_memories>` /
    /// `<capi_actions>` blocks and any trailing unclosed protocol tag fragment mid-stream.
    public static func cleanStreamingPreview(_ rawPartialStdout: String) -> String {
        let withoutCompletedMemories = MemoryAssimilator.extractMemoryBlock(from: rawPartialStdout).cleanText
        let withoutCompletedActions = stripActionBlocks(from: withoutCompletedMemories)

        if let openTagRegex = try? NSRegularExpression(
            pattern: #"(?is)<capi(?:_[a-z]*)?(?:\s*$|(?:\b|>)[\s\S]*$)"#,
            options: []
        ) {
            let fullRange = NSRange(withoutCompletedActions.startIndex..<withoutCompletedActions.endIndex, in: withoutCompletedActions)
            let cleaned = openTagRegex.stringByReplacingMatches(
                in: withoutCompletedActions,
                options: [],
                range: fullRange,
                withTemplate: ""
            )
            return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return withoutCompletedActions.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripActionBlocks(from input: String) -> String {
        let pattern = #"(?is)<capi_actions>\s*.*?\s*</capi_actions>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return input.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let nsRange = NSRange(input.startIndex..<input.endIndex, in: input)
        let stripped = regex.stringByReplacingMatches(in: input, options: [], range: nsRange, withTemplate: "")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripCodeFences(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            let lines = text.components(separatedBy: .newlines)
            if lines.count >= 2 {
                let droppedFirst = lines.dropFirst()
                let droppedLast = droppedFirst.last?.trimmingCharacters(in: .whitespaces) == "```"
                    ? Array(droppedFirst.dropLast())
                    : Array(droppedFirst)
                text = droppedLast.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    // MARK: - Task Execution, Multi-Turn Follow-up & Cancellation

    /// Runs a user prompt through the chosen harness with automatic guardrails/memory context injection,
    /// live streaming stdout updates, `<capi_memories>` proactive assimilation, and TTL-governed episode recording.
    /// Sets `status = .awaitingApproval` when `<capi_actions>` are returned, else `.completed`.
    @discardableResult
    public func runTask(
        prompt: String,
        harness: HarnessKind,
        config: HarnessExecutionConfig = .default,
        workingDirectory: URL? = nil,
        readOnly: Bool = true,
        memoryLimit: Int = 5,
        timeoutSeconds: TimeInterval = 120,
        retentionPolicy: RetentionPolicy = .default,
        recordSessionEpisode: Bool = true,
        taskID: UUID = UUID(),
        onRecordUpdate: (@Sendable (AgentTaskRecord) -> Void)? = nil
    ) async -> AgentTaskRecord {
        let startedAt = Date()
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstUserMessage = AgentChatMessage(
            role: .user,
            content: trimmedPrompt.isEmpty ? prompt : trimmedPrompt,
            createdAt: startedAt
        )
        let initialRecord = AgentTaskRecord(
            id: taskID,
            prompt: prompt,
            harness: harness,
            status: .running,
            createdAt: startedAt,
            messages: [firstUserMessage],
            liveOutput: "",
            episodeFileURL: nil,
            modelID: config.explicitModelID,
            effort: config.effort
        )
        storeRecord(
            initialRecord,
            workingDirectory: workingDirectory,
            recordSessionEpisode: recordSessionEpisode
        )
        onRecordUpdate?(initialRecord)

        guard let adapter = registry.adapter(for: harness) else {
            var failed = initialRecord
            failed.status = .failed
            failed.completedAt = Date()
            failed.summaryMarkdown = HarnessAdapterError.adapterNotRegistered(harness).localizedDescription
            storeRecord(failed)
            onRecordUpdate?(failed)
            return failed
        }

        let guardrails = vault?.readGuardrails() ?? ""
        let memoryHits = vault?.search(query: prompt, limit: memoryLimit) ?? []
        let wrappedPrompt = Self.buildWrappedPrompt(
            userPrompt: prompt,
            guardrails: guardrails,
            memoryHits: memoryHits,
            readOnly: readOnly
        )

        var runConfig = config
        runConfig.sessionID = taskID
        runConfig.resumeSession = false

        let invocation: HarnessInvocation
        do {
            invocation = try adapter.buildInvocation(
                prompt: wrappedPrompt,
                workingDirectory: workingDirectory,
                readOnly: readOnly,
                config: runConfig
            )
        } catch {
            var failed = initialRecord
            failed.status = .failed
            failed.completedAt = Date()
            failed.summaryMarkdown = error.localizedDescription
            storeRecord(failed)
            onRecordUpdate?(failed)
            return failed
        }

        let accumulator = LiveOutputAccumulator()
        let output = await HarnessProcessExecutor.run(
            invocation: invocation,
            timeoutSeconds: timeoutSeconds,
            onHandleCreated: { [weak self] cancelClosure in
                self?.registerCancelClosure(cancelClosure, for: taskID)
            },
            onStdoutChunk: { [weak self] chunk in
                guard let self, let preview = accumulator.append(chunk), !preview.isEmpty else { return }
                if let updated = self.updateLiveOutput(preview, for: taskID) {
                    onRecordUpdate?(updated)
                }
            }
        )
        clearCancelClosure(for: taskID)

        let finalRecord = await settleTurn(
            baseRecord: initialRecord,
            output: output,
            timeoutSeconds: timeoutSeconds,
            retentionPolicy: retentionPolicy,
            recordSessionEpisode: recordSessionEpisode
        )
        storeRecord(finalRecord)
        onRecordUpdate?(finalRecord)
        return finalRecord
    }

    /// Sends a follow-up turn inside an existing session `taskID`.
    /// Uses native `--resume <sessionID>` when supported by the adapter (falling back automatically to
    /// `<conversation_history>` if `--resume` fails), streams `liveOutput`, assimilates new memories,
    /// and updates the same `episodes/qa-<shortid>.md` log file.
    @discardableResult
    public func continueTask(
        taskID: UUID,
        followUpPrompt: String,
        config: HarnessExecutionConfig = .default,
        readOnly: Bool = true,
        memoryLimit: Int = 5,
        timeoutSeconds: TimeInterval = 120,
        retentionPolicy: RetentionPolicy = .default,
        onRecordUpdate: (@Sendable (AgentTaskRecord) -> Void)? = nil
    ) async -> AgentTaskRecord? {
        let trimmedFollowUp = followUpPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFollowUp.isEmpty else { return nil }

        let context: (record: AgentTaskRecord, workingDirectory: URL?, recordSessionEpisode: Bool)? = state.withLock { s in
            guard let existing = s.records[taskID], existing.status != .running else {
                return nil
            }
            return (
                record: existing,
                workingDirectory: s.taskWorkingDirectories[taskID],
                recordSessionEpisode: s.taskRecordEpisodes[taskID] ?? true
            )
        }
        guard let context else { return nil }

        // Preserve prior conversation turns before appending the new user turn
        var priorHistory = context.record.messages
        if priorHistory.isEmpty {
            let trimmedInitial = context.record.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedInitial.isEmpty {
                priorHistory.append(
                    AgentChatMessage(role: .user, content: trimmedInitial, createdAt: context.record.createdAt)
                )
            }
            let trimmedSummary = context.record.summaryMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSummary.isEmpty {
                priorHistory.append(
                    AgentChatMessage(
                        role: .assistant,
                        content: trimmedSummary,
                        createdAt: context.record.completedAt ?? Date(),
                        proposedActions: context.record.proposedActions
                    )
                )
            }
        }

        var runningRecord = context.record
        runningRecord.status = .running
        runningRecord.completedAt = nil
        runningRecord.liveOutput = ""
        runningRecord.modelID = config.explicitModelID ?? runningRecord.modelID
        runningRecord.effort = config.effort
        runningRecord.messages = priorHistory + [
            AgentChatMessage(role: .user, content: trimmedFollowUp, createdAt: Date())
        ]
        storeRecord(runningRecord)
        onRecordUpdate?(runningRecord)

        guard let adapter = registry.adapter(for: runningRecord.harness) else {
            var failed = runningRecord
            failed.status = .failed
            failed.completedAt = Date()
            failed.summaryMarkdown = HarnessAdapterError.adapterNotRegistered(runningRecord.harness).localizedDescription
            storeRecord(failed)
            onRecordUpdate?(failed)
            return failed
        }

        let guardrails = vault?.readGuardrails() ?? ""
        let memoryHits = vault?.search(query: trimmedFollowUp, limit: memoryLimit) ?? []

        let historyWrappedPrompt = Self.buildWrappedPrompt(
            userPrompt: trimmedFollowUp,
            guardrails: guardrails,
            memoryHits: memoryHits,
            readOnly: readOnly,
            conversationHistory: priorHistory,
            isSessionResume: false
        )

        let accumulator = LiveOutputAccumulator()
        var output: HarnessProcessExecutor.Output

        if adapter.supportsNativeSessionResume {
            let resumePrompt = Self.buildWrappedPrompt(
                userPrompt: trimmedFollowUp,
                guardrails: guardrails,
                memoryHits: memoryHits,
                readOnly: readOnly,
                conversationHistory: [],
                isSessionResume: true
            )
            var resumeConfig = config
            resumeConfig.sessionID = taskID
            resumeConfig.resumeSession = true

            do {
                let resumeInvocation = try adapter.buildInvocation(
                    prompt: resumePrompt,
                    workingDirectory: context.workingDirectory,
                    readOnly: readOnly,
                    config: resumeConfig
                )
                output = await HarnessProcessExecutor.run(
                    invocation: resumeInvocation,
                    timeoutSeconds: timeoutSeconds,
                    onHandleCreated: { [weak self] cancelClosure in
                        self?.registerCancelClosure(cancelClosure, for: taskID)
                    },
                    onStdoutChunk: { [weak self] chunk in
                        guard let self, let preview = accumulator.append(chunk), !preview.isEmpty else { return }
                        if let updated = self.updateLiveOutput(preview, for: taskID) {
                            onRecordUpdate?(updated)
                        }
                    }
                )
            } catch {
                clearCancelClosure(for: taskID)
                var failed = runningRecord
                failed.status = .failed
                failed.completedAt = Date()
                failed.summaryMarkdown = error.localizedDescription
                storeRecord(failed)
                onRecordUpdate?(failed)
                return failed
            }

            // Fallback cleanly with full <conversation_history> if `--resume` failed or returned empty stdout
            let resumeFailed = !output.wasCancelled
                && !output.didTimeout
                && (output.exitCode != 0 || output.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if resumeFailed {
                accumulator.reset()
                if let cleared = updateLiveOutput("", for: taskID) {
                    onRecordUpdate?(cleared)
                }
                var fallbackConfig = config
                fallbackConfig.sessionID = nil
                fallbackConfig.resumeSession = false

                if let fallbackInvocation = try? adapter.buildInvocation(
                    prompt: historyWrappedPrompt,
                    workingDirectory: context.workingDirectory,
                    readOnly: readOnly,
                    config: fallbackConfig
                ) {
                    output = await HarnessProcessExecutor.run(
                        invocation: fallbackInvocation,
                        timeoutSeconds: timeoutSeconds,
                        onHandleCreated: { [weak self] cancelClosure in
                            self?.registerCancelClosure(cancelClosure, for: taskID)
                        },
                        onStdoutChunk: { [weak self] chunk in
                            guard let self, let preview = accumulator.append(chunk), !preview.isEmpty else { return }
                            if let updated = self.updateLiveOutput(preview, for: taskID) {
                                onRecordUpdate?(updated)
                            }
                        }
                    )
                }
            }
        } else {
            var followUpConfig = config
            followUpConfig.sessionID = taskID
            followUpConfig.resumeSession = true

            do {
                let invocation = try adapter.buildInvocation(
                    prompt: historyWrappedPrompt,
                    workingDirectory: context.workingDirectory,
                    readOnly: readOnly,
                    config: followUpConfig
                )
                output = await HarnessProcessExecutor.run(
                    invocation: invocation,
                    timeoutSeconds: timeoutSeconds,
                    onHandleCreated: { [weak self] cancelClosure in
                        self?.registerCancelClosure(cancelClosure, for: taskID)
                    },
                    onStdoutChunk: { [weak self] chunk in
                        guard let self, let preview = accumulator.append(chunk), !preview.isEmpty else { return }
                        if let updated = self.updateLiveOutput(preview, for: taskID) {
                            onRecordUpdate?(updated)
                        }
                    }
                )
            } catch {
                clearCancelClosure(for: taskID)
                var failed = runningRecord
                failed.status = .failed
                failed.completedAt = Date()
                failed.summaryMarkdown = error.localizedDescription
                storeRecord(failed)
                onRecordUpdate?(failed)
                return failed
            }
        }

        clearCancelClosure(for: taskID)

        let finalRecord = await settleTurn(
            baseRecord: runningRecord,
            output: output,
            timeoutSeconds: timeoutSeconds,
            retentionPolicy: retentionPolicy,
            recordSessionEpisode: context.recordSessionEpisode
        )
        storeRecord(finalRecord)
        onRecordUpdate?(finalRecord)
        return finalRecord
    }

    /// Terminates a running harness task via `Process.terminate()`.
    public func cancel(taskID: UUID) {
        let cancelClosure: (@Sendable () -> Void)? = state.withLock { s in
            if var existing = s.records[taskID], existing.status == .running {
                existing.status = .cancelled
                existing.completedAt = Date()
                existing.liveOutput = ""
                s.records[taskID] = existing
            }
            return s.activeCancelClosures[taskID]
        }
        cancelClosure?()
    }

    public func taskRecord(id: UUID) -> AgentTaskRecord? {
        state.withLock { $0.records[id] }
    }

    public func allTaskRecords() -> [AgentTaskRecord] {
        state.withLock { s in
            s.recordOrder.reversed().compactMap { s.records[$0] }
        }
    }

    // MARK: - Single-Timeline Concurrent Workers & Cross-Engine Handoff

    /// Dispatches a stateless, cross-engine turn onto Capi's single continuous `PersonalTimelineStore`.
    /// Appends the user entry, injects the recent sliding conversation window + guardrails + FTS5 memory hits
    /// (without binding a CLI session ID so Claude / Codex / Antigravity can switch freely on any turn),
    /// tracks concurrent active workers with streaming `liveOutput`, assimilates `<capi_memories>`, records
    /// a TTL-managed `episodes/turn-<shortid>.md` file, and appends the clean assistant `TimelineEntry`.
    @discardableResult
    public func dispatchAgentTurn(
        prompt: String,
        viaLauncher: Bool,
        harness: HarnessKind,
        config: HarnessExecutionConfig = HarnessExecutionConfig(),
        timeline: PersonalTimelineStore,
        readOnly: Bool = true,
        memoryLimit: Int = 5,
        timeoutSeconds: TimeInterval = 120,
        retentionPolicy: RetentionPolicy = .default,
        onWorkerUpdate: (@Sendable ([ActiveWorkerInfo]) -> Void)? = nil
    ) async -> TimelineEntry {
        let startedAt = Date()
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectivePrompt = trimmedPrompt.isEmpty ? prompt : trimmedPrompt
        let engineBadge = Self.formatEngineBadge(harness: harness, config: config)

        let userEntry = TimelineEntry(
            kind: .user,
            text: effectivePrompt,
            viaLauncher: viaLauncher,
            createdAt: startedAt
        )
        timeline.append(userEntry)

        let recentConversation = timeline.buildRecentConversationContext(
            excludingEntryID: userEntry.id,
            limit: 8
        )

        guard let adapter = registry.adapter(for: harness) else {
            let notice = TimelineEntry(
                kind: .systemNotice,
                text: HarnessAdapterError.adapterNotRegistered(harness).localizedDescription,
                viaLauncher: viaLauncher,
                engineBadge: engineBadge,
                createdAt: max(Date(), startedAt.addingTimeInterval(0.001))
            )
            timeline.append(notice)
            return notice
        }

        let guardrails = vault?.readGuardrails() ?? ""
        let memoryHits = vault?.search(query: effectivePrompt, limit: memoryLimit) ?? []
        let wrappedPrompt = Self.buildWrappedPrompt(
            userPrompt: effectivePrompt,
            guardrails: guardrails,
            memoryHits: memoryHits,
            readOnly: readOnly,
            conversationHistory: [],
            isSessionResume: false,
            recentConversation: recentConversation
        )

        // Intentionally clear CLI session binding so switching engines across turns never fails.
        var statelessConfig = config
        statelessConfig.sessionID = nil
        statelessConfig.resumeSession = false

        let invocation: HarnessInvocation
        do {
            invocation = try adapter.buildInvocation(
                prompt: wrappedPrompt,
                workingDirectory: nil,
                readOnly: readOnly,
                config: statelessConfig
            )
        } catch {
            let notice = TimelineEntry(
                kind: .systemNotice,
                text: error.localizedDescription,
                viaLauncher: viaLauncher,
                engineBadge: engineBadge,
                createdAt: max(Date(), startedAt.addingTimeInterval(0.001))
            )
            timeline.append(notice)
            return notice
        }

        let workerID = UUID()
        let shortTitle = MemoryAssimilator.deriveShortTitle(from: effectivePrompt)
        let workerInfo = ActiveWorkerInfo(
            id: workerID,
            title: shortTitle.isEmpty ? harness.displayName : shortTitle,
            harness: harness,
            modelID: statelessConfig.explicitModelID,
            startedAt: startedAt,
            liveOutput: ""
        )
        let registeredSnapshot = registerActiveWorker(workerInfo)
        onWorkerUpdate?(registeredSnapshot)

        let accumulator = LiveOutputAccumulator()
        let output = await HarnessProcessExecutor.run(
            invocation: invocation,
            timeoutSeconds: timeoutSeconds,
            onHandleCreated: { [weak self] cancelClosure in
                self?.registerWorkerCancelClosure(cancelClosure, for: workerID)
            },
            onStdoutChunk: { [weak self] chunk in
                guard let self, let preview = accumulator.append(chunk), !preview.isEmpty else { return }
                if let snapshot = self.updateActiveWorkerLiveOutput(preview, for: workerID) {
                    onWorkerUpdate?(snapshot)
                }
            }
        )

        let clearedSnapshot = removeActiveWorker(id: workerID)
        onWorkerUpdate?(clearedSnapshot)

        let finishedAt = max(Date(), startedAt.addingTimeInterval(0.001))

        if output.wasCancelled {
            let notice = TimelineEntry(
                kind: .systemNotice,
                text: "已取消分身任务：\(workerInfo.title)",
                viaLauncher: viaLauncher,
                engineBadge: engineBadge,
                createdAt: finishedAt
            )
            timeline.append(notice)
            return notice
        }

        if output.didTimeout {
            let notice = TimelineEntry(
                kind: .systemNotice,
                text: "任务执行超时（超过 \(Int(timeoutSeconds)) 秒）。",
                viaLauncher: viaLauncher,
                engineBadge: engineBadge,
                createdAt: finishedAt
            )
            timeline.append(notice)
            return notice
        }

        if output.exitCode != 0 {
            let errText = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let outText = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined: String
            if !errText.isEmpty && !outText.isEmpty {
                combined = "\(outText)\n\n\(errText)"
            } else if !outText.isEmpty {
                combined = outText
            } else if !errText.isEmpty {
                combined = errText
            } else {
                combined = "Harness 退出码为 \(output.exitCode)。"
            }
            let notice = TimelineEntry(
                kind: .systemNotice,
                text: combined,
                viaLauncher: viaLauncher,
                engineBadge: engineBadge,
                createdAt: finishedAt
            )
            timeline.append(notice)
            return notice
        }

        let parsed = Self.parseOutput(output.stdout)
        let cleanText = Self.stripResidualCapiXMLTags(from: parsed.summaryMarkdown)

        var memoryFootprints: [String] = []
        var sourceFilePath: String?

        if let vault {
            if !parsed.extractedMemories.isEmpty {
                for candidate in parsed.extractedMemories {
                    var sourced = candidate
                    if sourced.source.isEmpty || sourced.source == "agent" {
                        sourced.source = "harness:\(harness.rawValue)"
                    }
                    if let result = try? await MemoryAssimilator.assimilate(
                        candidates: [sourced],
                        into: vault,
                        retentionPolicy: retentionPolicy
                    ), result.totalSaved > 0 {
                        memoryFootprints.append(Self.formatMemoryFootprint(for: sourced))
                    }
                }
            }

            if !cleanText.isEmpty {
                let episodeID = "turn-\(workerID.uuidString.prefix(8).lowercased())"
                let episodeTitle = shortTitle.isEmpty ? harness.displayName : shortTitle
                let episodeBody = Self.renderTimelineTurnEpisodeMarkdown(
                    engineBadge: engineBadge,
                    userPrompt: effectivePrompt,
                    assistantReply: cleanText
                )
                if let savedDoc = try? vault.saveEpisode(
                    id: episodeID,
                    title: episodeTitle,
                    body: episodeBody,
                    createdAt: startedAt,
                    pinned: false,
                    ttlDays: retentionPolicy.transcriptRetentionDays,
                    tags: ["turn", harness.rawValue],
                    source: "harness:\(harness.rawValue)"
                ) {
                    sourceFilePath = savedDoc.fileURL?.path
                }
            }
        }

        let assistantEntry = TimelineEntry(
            kind: .assistant,
            text: cleanText,
            viaLauncher: viaLauncher,
            engineBadge: engineBadge,
            proposedActions: parsed.proposedActions,
            actionResolutions: [:],
            actionNotes: [:],
            memoryFootprints: memoryFootprints,
            sourceFilePath: sourceFilePath,
            createdAt: finishedAt
        )
        timeline.append(assistantEntry)
        return assistantEntry
    }

    /// Returns a snapshot of all currently running concurrent timeline workers in start order.
    public func activeWorkersSnapshot() -> [ActiveWorkerInfo] {
        state.withLock { s in
            s.activeWorkerOrder.compactMap { s.activeWorkers[$0] }
        }
    }

    /// Cancels a single concurrently running timeline worker by its `ActiveWorkerInfo.id`.
    public func cancelWorker(id: UUID) {
        let cancelClosure: (@Sendable () -> Void)? = state.withLock { s in
            s.cancelledWorkerIDs.insert(id)
            return s.workerCancelClosures[id]
        }
        cancelClosure?()
    }

    /// Invokes a registered Coding Plan harness with a caller-authored raw prompt (such as post-meeting
    /// summarization or inline memory Q&A) without wrapping diagnostic instructions or recording an agent task card.
    public func runRawPrompt(
        _ rawPrompt: String,
        harness: HarnessKind,
        config: HarnessExecutionConfig = .default,
        workingDirectory: URL? = nil,
        readOnly: Bool = true,
        timeoutSeconds: TimeInterval = 90,
        onHandleCreated: (@Sendable (@escaping @Sendable () -> Void) -> Void)? = nil,
        onStdoutChunk: (@Sendable (String) -> Void)? = nil
    ) async -> (succeeded: Bool, stdout: String, stderr: String) {
        guard let adapter = registry.adapter(for: harness) else {
            return (false, "", HarnessAdapterError.adapterNotRegistered(harness).localizedDescription)
        }

        let invocation: HarnessInvocation
        do {
            invocation = try adapter.buildInvocation(
                prompt: rawPrompt,
                workingDirectory: workingDirectory,
                readOnly: readOnly,
                config: config
            )
        } catch {
            return (false, "", error.localizedDescription)
        }

        let output = await HarnessProcessExecutor.run(
            invocation: invocation,
            timeoutSeconds: timeoutSeconds,
            onHandleCreated: onHandleCreated,
            onStdoutChunk: onStdoutChunk
        )
        if output.wasCancelled {
            return (false, output.stdout, "任务已取消。")
        }
        if output.didTimeout {
            return (false, output.stdout, "调用超时（超过 \(Int(timeoutSeconds)) 秒）。")
        }
        let succeeded = output.exitCode == 0 || !output.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (succeeded, output.stdout, output.stderr)
    }

    // MARK: - Action Approval & Reject-to-Guardrail

    /// Executes an explicitly user-approved `ProposedAction` using `/bin/zsh -lc` with enriched macOS GUI PATH.
    public func approveAndExecute(
        action: ProposedAction,
        workingDirectory: URL? = nil,
        timeoutSeconds: TimeInterval = 60
    ) async throws -> ActionExecutionResult {
        let invocation = HarnessInvocation(
            executableURL: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-lc", action.command],
            environment: HarnessBinaryDiscovery.enrichedEnvironment(),
            workingDirectory: workingDirectory
        )
        let output = await HarnessProcessExecutor.run(
            invocation: invocation,
            timeoutSeconds: timeoutSeconds
        )
        return ActionExecutionResult(
            action: action,
            exitCode: output.exitCode,
            stdout: output.stdout,
            stderr: output.stderr
        )
    }

    /// Rejects a proposed action and permanently records a guardrail for `action.targetEntity` in `GUARDRAILS.md`
    /// so future harness runs will never touch or propose actions against that target.
    @discardableResult
    public func rejectAndRememberGuardrail(
        for action: ProposedAction,
        vault targetVault: FileMemoryVault? = nil
    ) -> String {
        let entity = action.targetEntity.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveEntity = entity.isEmpty ? action.title.trimmingCharacters(in: .whitespacesAndNewlines) : entity
        let rule = "- [禁区] 严禁停止、重启或修改 \(effectiveEntity)"
        (targetVault ?? self.vault)?.addGuardrail(rule)
        return rule
    }

    // MARK: - Private Turn Settlement & State Helpers

    private func settleTurn(
        baseRecord: AgentTaskRecord,
        output: HarnessProcessExecutor.Output,
        timeoutSeconds: TimeInterval,
        retentionPolicy: RetentionPolicy,
        recordSessionEpisode: Bool
    ) async -> AgentTaskRecord {
        var finalRecord = baseRecord
        let finishedAt = Date()
        finalRecord.completedAt = finishedAt
        finalRecord.liveOutput = ""
        finalRecord.logsPreview = Self.makeLogsPreview(stdout: output.stdout, stderr: output.stderr)

        if output.wasCancelled {
            finalRecord.status = .cancelled
            finalRecord.summaryMarkdown = "任务已取消。"
            return finalRecord
        }

        if output.didTimeout {
            finalRecord.status = .failed
            finalRecord.summaryMarkdown = "任务执行超时（超过 \(Int(timeoutSeconds)) 秒）。"
            return finalRecord
        }

        if output.exitCode != 0 && output.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalRecord.status = .failed
            let errText = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            finalRecord.summaryMarkdown = errText.isEmpty
                ? "Harness 退出码为 \(output.exitCode)。"
                : errText
            return finalRecord
        }

        let parsed = Self.parseOutput(output.stdout)
        finalRecord.summaryMarkdown = parsed.summaryMarkdown
        finalRecord.proposedActions = parsed.proposedActions
        if !parsed.extractedMemories.isEmpty {
            finalRecord.assimilatedMemories.append(contentsOf: parsed.extractedMemories)
        }
        finalRecord.status = parsed.proposedActions.isEmpty ? .completed : .awaitingApproval

        let assistantMessage = AgentChatMessage(
            role: .assistant,
            content: parsed.summaryMarkdown,
            createdAt: finishedAt,
            proposedActions: parsed.proposedActions
        )
        finalRecord.messages.append(assistantMessage)

        if let vault {
            if !parsed.extractedMemories.isEmpty {
                let sourcedCandidates = parsed.extractedMemories.map { candidate -> MemoryCandidate in
                    var copy = candidate
                    if copy.source.isEmpty || copy.source == "agent" {
                        copy.source = "harness:\(finalRecord.harness.rawValue)"
                    }
                    return copy
                }
                _ = try? await MemoryAssimilator.assimilate(
                    candidates: sourcedCandidates,
                    into: vault,
                    retentionPolicy: retentionPolicy
                )
            }

            if recordSessionEpisode,
               finalRecord.messages.contains(where: { $0.role == .assistant && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            {
                let episodeID = "qa-\(finalRecord.id.uuidString.prefix(8).lowercased())"
                let episodeTitle = MemoryAssimilator.deriveShortTitle(from: finalRecord.prompt)
                let episodeBody = Self.renderConversationEpisodeMarkdown(record: finalRecord)
                if let savedDoc = try? vault.saveEpisode(
                    id: episodeID,
                    title: episodeTitle,
                    body: episodeBody,
                    createdAt: finalRecord.createdAt,
                    pinned: false,
                    ttlDays: retentionPolicy.transcriptRetentionDays,
                    tags: ["qa", finalRecord.harness.rawValue],
                    source: "harness:\(finalRecord.harness.rawValue)"
                ) {
                    finalRecord.episodeFileURL = savedDoc.fileURL
                }
            }
        }

        return finalRecord
    }

    private static func renderConversationEpisodeMarkdown(record: AgentTaskRecord) -> String {
        var blocks: [String] = []
        let modelDisplay = HarnessModelCatalog.compactTitle(for: record.modelID, harness: record.harness)
        let effortDisplay = (record.effort ?? .medium).shortLabel
        blocks.append("- **引擎**：\(record.harness.displayName)（\(modelDisplay) · 思考:\(effortDisplay)）")

        var round = 0
        for message in record.messages {
            let trimmed = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            switch message.role {
            case .user:
                round += 1
                blocks.append("## 第 \(round) 轮 · 用户提问\n\n\(trimmed)")
            case .assistant:
                let activeRound = max(1, round)
                blocks.append("## 第 \(activeRound) 轮 · \(record.harness.displayName)\n\n\(trimmed)")
            }
        }
        return blocks.joined(separator: "\n\n")
    }

    private func storeRecord(
        _ record: AgentTaskRecord,
        workingDirectory: URL? = nil,
        recordSessionEpisode: Bool? = nil
    ) {
        state.withLock { s in
            if s.records[record.id] == nil {
                s.recordOrder.append(record.id)
            }
            s.records[record.id] = record
            if let workingDirectory {
                s.taskWorkingDirectories[record.id] = workingDirectory
            }
            if let recordSessionEpisode {
                s.taskRecordEpisodes[record.id] = recordSessionEpisode
            }
        }
    }

    private func updateLiveOutput(_ preview: String, for taskID: UUID) -> AgentTaskRecord? {
        state.withLock { s in
            guard var existing = s.records[taskID], existing.status == .running else {
                return nil
            }
            existing.liveOutput = preview
            s.records[taskID] = existing
            return existing
        }
    }

    private func registerCancelClosure(_ closure: @escaping @Sendable () -> Void, for taskID: UUID) {
        let alreadyCancelled: Bool = state.withLock { s in
            if s.records[taskID]?.status == .cancelled {
                return true
            }
            s.activeCancelClosures[taskID] = closure
            return false
        }
        if alreadyCancelled {
            closure()
        }
    }

    private func clearCancelClosure(for taskID: UUID) {
        state.withLock { s in
            _ = s.activeCancelClosures.removeValue(forKey: taskID)
        }
    }

    private func registerActiveWorker(_ worker: ActiveWorkerInfo) -> [ActiveWorkerInfo] {
        state.withLock { s in
            if s.activeWorkers[worker.id] == nil {
                s.activeWorkerOrder.append(worker.id)
            }
            s.activeWorkers[worker.id] = worker
            return s.activeWorkerOrder.compactMap { s.activeWorkers[$0] }
        }
    }

    private func updateActiveWorkerLiveOutput(_ preview: String, for workerID: UUID) -> [ActiveWorkerInfo]? {
        state.withLock { s in
            guard var worker = s.activeWorkers[workerID] else { return nil }
            worker.liveOutput = preview
            s.activeWorkers[workerID] = worker
            return s.activeWorkerOrder.compactMap { s.activeWorkers[$0] }
        }
    }

    private func registerWorkerCancelClosure(_ closure: @escaping @Sendable () -> Void, for workerID: UUID) {
        let alreadyCancelled: Bool = state.withLock { s in
            if s.cancelledWorkerIDs.contains(workerID) {
                return true
            }
            s.workerCancelClosures[workerID] = closure
            return false
        }
        if alreadyCancelled {
            closure()
        }
    }

    private func removeActiveWorker(id workerID: UUID) -> [ActiveWorkerInfo] {
        state.withLock { s in
            s.activeWorkers.removeValue(forKey: workerID)
            s.activeWorkerOrder.removeAll { $0 == workerID }
            s.workerCancelClosures.removeValue(forKey: workerID)
            s.cancelledWorkerIDs.remove(workerID)
            return s.activeWorkerOrder.compactMap { s.activeWorkers[$0] }
        }
    }

    private static func formatEngineBadge(harness: HarnessKind, config: HarnessExecutionConfig) -> String {
        var parts: [String] = [harness.shortName]
        if let modelID = config.explicitModelID {
            if harness == .claude, modelID.allSatisfy({ $0.isLetter }) {
                parts.append(modelID.prefix(1).uppercased() + modelID.dropFirst())
            } else {
                parts.append(modelID)
            }
        }
        let normalizedMode = config.permissionMode.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedMode.isEmpty || normalizedMode.lowercased() == "auto" {
            parts.append("Auto")
        } else {
            parts.append(normalizedMode.prefix(1).uppercased() + normalizedMode.dropFirst())
        }
        return parts.joined(separator: " · ")
    }

    private static func formatMemoryFootprint(for candidate: MemoryCandidate) -> String {
        let rawLabel = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = rawLabel.isEmpty
            ? MemoryAssimilator.deriveShortTitle(from: candidate.content)
            : rawLabel
        switch candidate.kind {
        case .guardrail:
            return "常驻红线：\(label)"
        case .fact:
            return "永久事实：\(label)"
        case .episode:
            return "近期事件：\(label)"
        }
    }

    private static func renderTimelineTurnEpisodeMarkdown(
        engineBadge: String,
        userPrompt: String,
        assistantReply: String
    ) -> String {
        """
        - **引擎**：\(engineBadge)

        ## 用户提问

        \(userPrompt)

        ## Capi 回复

        \(assistantReply)
        """
    }

    private static func stripResidualCapiXMLTags(from text: String) -> String {
        var cleaned = text
        for pattern in [
            #"(?is)<capi_actions>.*?(</capi_actions>|$)"#,
            #"(?is)<capi_memories>.*?(</capi_memories>|$)"#,
            #"(?i)</?capi_actions>"#,
            #"(?i)</?capi_memories>"#
        ] {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func makeLogsPreview(stdout: String, stderr: String, maxChars: Int = 2000) -> String {
        var parts: [String] = []
        let trimmedOut = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedErr = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOut.isEmpty {
            parts.append(trimmedOut)
        }
        if !trimmedErr.isEmpty {
            parts.append("[stderr]\n\(trimmedErr)")
        }
        let combined = parts.joined(separator: "\n\n")
        if combined.count <= maxChars {
            return combined
        }
        return String(combined.suffix(maxChars))
    }
}
