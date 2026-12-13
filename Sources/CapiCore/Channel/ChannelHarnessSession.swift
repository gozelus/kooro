import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// The two kinds of session a channel runs: one speaker, and one worker per 在办.
public enum ChannelSessionRole: String, Sendable {
    case speaker
    case worker
}

/// What a channel asks of a harness session when it starts one.
public struct ChannelSessionSpec: Equatable, Sendable {
    public let role: ChannelSessionRole
    public let systemPrompt: String
    public let workingDirectory: URL
    /// Continue this harness conversation instead of starting a new one.
    public let resumeSessionID: String?
    public let modelID: String?
    public let permissionMode: String

    public init(
        role: ChannelSessionRole,
        systemPrompt: String,
        workingDirectory: URL,
        resumeSessionID: String? = nil,
        modelID: String? = nil,
        permissionMode: String = "auto"
    ) {
        self.role = role
        self.systemPrompt = systemPrompt
        self.workingDirectory = workingDirectory
        self.resumeSessionID = resumeSessionID
        self.modelID = modelID
        self.permissionMode = permissionMode
    }
}

/// What a running harness session reports, in order.
public enum ChannelHarnessEvent: Equatable, Sendable {
    /// The harness's own conversation id, reported once it is known.
    case started(sessionID: String)
    /// The session called one of its tools; `summary` is the file, command or query it acted on.
    case toolUse(name: String, summary: String)
    /// A turn ended. `text` is the turn's final answer, or the error when `failed`. `inputPending`: a message sent to
    /// the session had not reached this turn, so it opens the next one and the work is not over yet.
    case turnEnded(text: String, failed: Bool, inputPending: Bool)
    /// The process ended; no more events follow.
    case exited(status: Int32)
}

/// A long-lived harness conversation: messages go in while it runs, events come out until it exits.
public protocol ChannelHarnessSession: AnyObject, Sendable {
    var events: AsyncStream<ChannelHarnessEvent> { get }
    /// Delivers a message. While a turn runs it joins that turn at its next tool boundary; otherwise it starts a turn.
    func send(_ text: String) throws
    /// Ends the session and its process.
    func close()
}

public typealias ChannelSessionFactory = @Sendable (ChannelSessionSpec) throws -> any ChannelHarnessSession

/// A Claude Code session kept running for the whole conversation, spoken to in stream-json on stdin and stdout.
public final class ClaudeStreamSession: ChannelHarnessSession, @unchecked Sendable {
    public let events: AsyncStream<ChannelHarnessEvent>
    private let continuation: AsyncStream<ChannelHarnessEvent>.Continuation
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let errors = Pipe()
    private let lock = NSLock()
    private var pending = Data()
    private var stderrTail: [String] = []
    private var mapper = ClaudeStreamMapper()

    /// Writing to a session whose process just ended must fail as an error, not end Kooro with SIGPIPE.
    private static let ignoreBrokenPipe: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    public init(executableURL: URL, spec: ChannelSessionSpec, environment: [String: String]) throws {
        _ = Self.ignoreBrokenPipe
        (events, continuation) = AsyncStream.makeStream(of: ChannelHarnessEvent.self)
        process.executableURL = executableURL
        process.arguments = Self.arguments(for: spec)
        process.environment = environment
        process.currentDirectoryURL = spec.workingDirectory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                self?.consume(data)
            }
        }
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                self?.keepStderr(data)
            }
        }
        process.terminationHandler = { [weak self] process in
            self?.finish(status: process.terminationStatus)
        }
        try process.run()
    }

    /// The command line for a spec. The speaker gets no built-in tools and its own system prompt; a worker keeps
    /// Claude Code's tools and prompt, with the worker rules appended.
    public static func arguments(for spec: ChannelSessionSpec) -> [String] {
        var args = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--permission-mode", spec.permissionMode
        ]
        if let model = spec.modelID, !model.isEmpty {
            args += ["--model", model]
        }
        switch spec.role {
        case .speaker:
            args += ["--tools", "", "--system-prompt", spec.systemPrompt]
        case .worker:
            args += ["--append-system-prompt", spec.systemPrompt]
        }
        if let resume = spec.resumeSessionID {
            args += ["--resume", resume]
        }
        return args
    }

    /// One stdin line: a user message that joins a running turn at its next tool boundary, or starts the next turn.
    public static func inputLine(for text: String, uuid: String) -> Data {
        let message: [String: Any] = [
            "type": "user",
            "message": ["role": "user", "content": text],
            "parent_tool_use_id": NSNull(),
            "priority": "next",
            "uuid": uuid
        ]
        var data = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
        data.append(0x0A)
        return data
    }

    public func send(_ text: String) throws {
        let uuid = UUID().uuidString.lowercased()
        lock.lock()
        mapper.sent(uuid)
        lock.unlock()
        try input.fileHandleForWriting.write(contentsOf: Self.inputLine(for: text, uuid: uuid))
    }

    public func close() {
        if process.isRunning {
            process.terminate()
        }
    }

    // MARK: Private

    private func consume(_ data: Data) {
        lock.lock()
        pending.append(data)
        var lines: [Data] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            lines.append(pending[pending.startIndex..<newline])
            pending.removeSubrange(pending.startIndex...newline)
        }
        var events: [ChannelHarnessEvent] = []
        for line in lines where !line.isEmpty {
            events += mapper.map(line: Data(line))
        }
        lock.unlock()
        for event in events {
            continuation.yield(event)
        }
    }

    private func keepStderr(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        let text = String(decoding: data, as: UTF8.self)
        stderrTail.append(contentsOf: text.split(separator: "\n").map(String.init))
        if stderrTail.count > 20 {
            stderrTail.removeFirst(stderrTail.count - 20)
        }
    }

    private func finish(status: Int32) {
        // Whatever the process wrote last is read before the end is reported.
        output.fileHandleForReading.readabilityHandler = nil
        let rest = output.fileHandleForReading.readDataToEndOfFile()
        if !rest.isEmpty {
            consume(rest)
        }
        lock.lock()
        let tail = pending
        pending = Data()
        let events = tail.isEmpty ? [] : mapper.map(line: tail)
        lock.unlock()
        for event in events {
            continuation.yield(event)
        }
        continuation.yield(.exited(status: status))
        continuation.finish()
    }
}

/// Turns Claude Code's stream-json output into channel events. It keeps the one piece of state that needs: which of the
/// messages sent to the session no turn has taken yet.
public struct ClaudeStreamMapper: Sendable {
    private var unread: [String] = []
    /// Whether this Claude Code reports which input each turn took. One that never does is taken to have read
    /// everything sent by the time a turn ends.
    private var echoes = false

    public init() {}

    public mutating func sent(_ uuid: String) {
        unread.append(uuid)
    }

    public mutating func map(line: Data) -> [ChannelHarnessEvent] {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = object["type"] as? String else {
            return []
        }
        markRead(object)
        switch type {
        case "system":
            if object["subtype"] as? String == "init", let id = object["session_id"] as? String {
                return [.started(sessionID: id)]
            }
            return []
        case "assistant":
            guard let message = object["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else {
                return []
            }
            return content.compactMap { block in
                guard block["type"] as? String == "tool_use", let name = block["name"] as? String else { return nil }
                return .toolUse(name: name, summary: Self.summarize(block["input"] as? [String: Any] ?? [:]))
            }
        case "result":
            let subtype = object["subtype"] as? String
            // A result that ran no model turn only records something (on --resume, a notice left queued); the
            // message we sent still opens the real turn.
            if subtype == "success", (object["num_turns"] as? Int) == 0, object["local_command"] == nil {
                return []
            }
            let failed = (object["is_error"] as? Bool) == true || subtype != "success"
            let text = (object["result"] as? String)
                ?? ((object["errors"] as? [String])?.joined(separator: "\n"))
                ?? ""
            if !echoes {
                unread.removeAll()
            }
            return [.turnEnded(text: text, failed: failed, inputPending: !unread.isEmpty)]
        default:
            return []
        }
    }

    /// Turn frames list the uuids of the messages the turn has taken; messages are taken in order.
    private mutating func markRead(_ object: [String: Any]) {
        let uuids = (object["user_message_uuids"] as? [String])
            ?? ((object["user_message_uuid"] as? String).map { [$0] } ?? [])
        guard !uuids.isEmpty else { return }
        echoes = true
        for uuid in uuids {
            if let index = unread.firstIndex(of: uuid) {
                unread.removeFirst(index + 1)
            }
        }
    }

    private static func summarize(_ input: [String: Any]) -> String {
        for key in ["file_path", "path", "command", "pattern", "query", "url", "description"] {
            if let value = input[key] as? String, !value.isEmpty {
                let line = value.split(separator: "\n").first.map(String.init) ?? value
                return line.count > 60 ? String(line.prefix(60)) + "…" : line
            }
        }
        return ""
    }
}
