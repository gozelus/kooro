import Foundation

/// The channel's single source of truth. Every write goes through this actor and is saved before it is announced;
/// the speaker, the workers and the UI only read what it announces.
public actor ChannelStore {
    /// Messages kept; older ones are dropped as new ones arrive.
    public static let messagesKept = 500
    /// Ended 在办 kept; older ended ones are dropped. Doing and waiting ones are always kept.
    public static let endedTasksKept = 50

    private struct Saved: Codable {
        var messages: [ChannelMessage]
        var tasks: [ChannelTask]
        var answeredSeq: Int
        var nextSeq: Int
        var nextTaskNumber: Int
    }

    private var saved: Saved
    private var speaking = false
    private let fileURL: URL?
    private var subscribers: [UUID: AsyncStream<ChannelSnapshot>.Continuation] = [:]

    /// `fileURL` nil keeps the channel in memory only. A saved channel is loaded as it was, except that any 在办 that
    /// was `doing` becomes `stopped`: its worker ended with the process that ran it, and the person can ask to go on.
    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL
        var loaded = Saved(messages: [], tasks: [], answeredSeq: 0, nextSeq: 1, nextTaskNumber: 1)
        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? Self.decoder.decode(Saved.self, from: data) {
            loaded = decoded
            for index in loaded.tasks.indices where loaded.tasks[index].state == .doing {
                loaded.tasks[index].state = .stopped
            }
        }
        self.saved = loaded
    }

    public func snapshot() -> ChannelSnapshot {
        ChannelSnapshot(messages: saved.messages, tasks: saved.tasks, answeredSeq: saved.answeredSeq, speaking: speaking)
    }

    /// Snapshots from now on, starting with the current one.
    public func updates() -> AsyncStream<ChannelSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: ChannelSnapshot.self, bufferingPolicy: .bufferingNewest(64))
        let id = UUID()
        subscribers[id] = continuation
        continuation.yield(snapshot())
        continuation.onTermination = { [weak self] _ in
            Task { await self?.unsubscribe(id) }
        }
        return stream
    }

    // MARK: Reads

    public func task(_ id: String) -> ChannelTask? {
        saved.tasks.first { $0.id == id }
    }

    /// User messages the speaker has not handled yet, oldest first.
    public func unansweredUserMessages() -> [ChannelMessage] {
        saved.messages.filter { $0.author == .user && $0.seq > saved.answeredSeq }
    }

    public func lastUserSeq() -> Int {
        saved.messages.last { $0.author == .user }?.seq ?? 0
    }

    // MARK: Writes

    @discardableResult
    public func append(_ author: ChannelAuthor, _ text: String, taskID: String? = nil) -> ChannelMessage {
        let message = ChannelMessage(seq: saved.nextSeq, author: author, text: text, taskID: taskID)
        saved.nextSeq += 1
        saved.messages.append(message)
        if saved.messages.count > Self.messagesKept {
            saved.messages.removeFirst(saved.messages.count - Self.messagesKept)
        }
        commit()
        return message
    }

    public func markAnswered(through seq: Int) {
        guard seq > saved.answeredSeq else { return }
        saved.answeredSeq = seq
        commit()
    }

    public func setSpeaking(_ value: Bool) {
        guard speaking != value else { return }
        speaking = value
        announce()
    }

    public func createTask(kind: ChannelTaskKind, title: String, brief: String, sourceSeq: Int) -> ChannelTask {
        let task = ChannelTask(id: "t\(saved.nextTaskNumber)", kind: kind, title: title, brief: brief, sourceSeq: sourceSeq)
        saved.nextTaskNumber += 1
        saved.tasks.append(task)
        commit()
        return task
    }

    /// Changes one task. Returns the task as changed, or nil when there is no such task.
    @discardableResult
    public func updateTask(_ id: String, _ change: (inout ChannelTask) -> Void) -> ChannelTask? {
        guard let index = saved.tasks.firstIndex(where: { $0.id == id }) else { return nil }
        var task = saved.tasks[index]
        change(&task)
        task.updatedAt = Date()
        saved.tasks[index] = task
        commit()
        return task
    }

    // MARK: Private

    private func commit() {
        trimEndedTasks()
        if let fileURL, let data = try? Self.encoder.encode(saved) {
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
        }
        announce()
    }

    private func trimEndedTasks() {
        let ended = saved.tasks.filter { $0.state.isEnded }.sorted { $0.updatedAt > $1.updatedAt }
        guard ended.count > Self.endedTasksKept else { return }
        let dropped = Set(ended.dropFirst(Self.endedTasksKept).map(\.id))
        saved.tasks.removeAll { dropped.contains($0.id) }
    }

    private func announce() {
        let current = snapshot()
        for continuation in subscribers.values {
            continuation.yield(current)
        }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
