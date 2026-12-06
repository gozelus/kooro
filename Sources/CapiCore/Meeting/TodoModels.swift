import Foundation
import os

/// Owner of an actionable todo item extracted from a meeting or created manually.
public enum TodoOwner: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case me = "我"
    case counterpart = "对方"

    /// Parses common English and Chinese owner labels returned by LLMs or user input.
    public init(parsing rawValue: String) {
        let normalized = rawValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "counterpart", "other", "them", "对方", "[对方]", "他人":
            self = .counterpart
        default:
            self = .me
        }
    }
}

/// A single actionable todo item tracked by Capi, optionally linked to a meeting and Apple Reminders.
public struct TodoItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var owner: TodoOwner
    public var assigneeName: String?
    public var dueAt: Date?
    public var isCompleted: Bool
    public var sourceMeetingID: String?
    public var sourceQuote: String?
    public var createdAt: Date
    public var remindedAt: Date?
    public var appleReminderIdentifier: String?

    public init(
        id: UUID = UUID(),
        title: String,
        owner: TodoOwner = .me,
        assigneeName: String? = nil,
        dueAt: Date? = nil,
        isCompleted: Bool = false,
        sourceMeetingID: String? = nil,
        sourceQuote: String? = nil,
        createdAt: Date = Date(),
        remindedAt: Date? = nil,
        appleReminderIdentifier: String? = nil
    ) {
        self.id = id
        self.title = title
        self.owner = owner
        self.assigneeName = Self.normalizeAssigneeName(assigneeName)
        self.dueAt = dueAt
        self.isCompleted = isCompleted
        self.sourceMeetingID = sourceMeetingID
        self.sourceQuote = sourceQuote
        self.createdAt = createdAt
        self.remindedAt = remindedAt
        self.appleReminderIdentifier = appleReminderIdentifier
    }

    /// Display label for the todo assignee (`"我"` for `.me`, otherwise resolved `assigneeName` or `"对方"`).
    public var displayAssignee: String {
        if owner == .me {
            return "我"
        }
        if let normalized = Self.normalizeAssigneeName(assigneeName) {
            return normalized
        }
        return "对方"
    }

    private static func normalizeAssigneeName(_ raw: String?) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Thread-safe todo store persisting both structured JSON (`~/.capi/memory/todos.json`)
/// and a clean human-readable Markdown mirror (`~/.capi/memory/todos.md`) on every mutation.
public final class TodoStore: Sendable {
    private struct PersistedTodos: Codable {
        var items: [TodoItem]
    }

    public let directoryURL: URL
    public let jsonFileURL: URL
    public let markdownFileURL: URL

    private let state: OSAllocatedUnfairLock<[TodoItem]>

    /// Default storage directory: `~/.kooro/memory/`.
    public static var defaultDirectory: URL {
        KooroStoragePaths.homeDotDirectory
            .appendingPathComponent("memory", isDirectory: true)
    }

    public init(directoryURL: URL = TodoStore.defaultDirectory) {
        self.directoryURL = directoryURL
        self.jsonFileURL = directoryURL.appendingPathComponent("todos.json", isDirectory: false)
        self.markdownFileURL = directoryURL.appendingPathComponent("todos.md", isDirectory: false)

        let loaded = Self.loadItems(from: jsonFileURL)
        self.state = OSAllocatedUnfairLock(initialState: loaded)
    }

    /// Snapshot of all tracked todo items.
    public var items: [TodoItem] {
        state.withLock { $0 }
    }

    /// Returns a specific todo item by `id`, if present.
    public func item(id: UUID) -> TodoItem? {
        state.withLock { items in
            items.first(where: { $0.id == id })
        }
    }

    // MARK: - Mutations

    /// Adds a `TodoItem` to the store and persists both JSON and Markdown files atomically.
    @discardableResult
    public func add(_ item: TodoItem) -> TodoItem {
        let snapshot: [TodoItem] = state.withLock { items in
            items.append(item)
            return items
        }
        persist(snapshot)
        return item
    }

    /// Convenience builder that creates and adds a `TodoItem`.
    @discardableResult
    public func add(
        title: String,
        owner: TodoOwner = .me,
        assigneeName: String? = nil,
        dueAt: Date? = nil,
        sourceMeetingID: String? = nil,
        sourceQuote: String? = nil,
        createdAt: Date = Date()
    ) -> TodoItem {
        let item = TodoItem(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            owner: owner,
            assigneeName: assigneeName,
            dueAt: dueAt,
            isCompleted: false,
            sourceMeetingID: sourceMeetingID,
            sourceQuote: sourceQuote,
            createdAt: createdAt
        )
        return add(item)
    }

    /// Appends multiple todo items in a single lock acquisition and disk flush.
    @discardableResult
    public func addAll(_ newItems: [TodoItem]) -> [TodoItem] {
        guard !newItems.isEmpty else { return [] }
        let snapshot: [TodoItem] = state.withLock { items in
            items.append(contentsOf: newItems)
            return items
        }
        persist(snapshot)
        return newItems
    }

    /// Toggles `isCompleted` on the todo matching `id`.
    @discardableResult
    public func toggleComplete(id: UUID) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[index].isCompleted.toggle()
            return (items[index], items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Explicitly sets `isCompleted` on the todo matching `id`.
    @discardableResult
    public func setCompleted(id: UUID, isCompleted: Bool) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[index].isCompleted = isCompleted
            return (items[index], items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Snoozes a todo's `dueAt` forward by `interval` seconds and clears `remindedAt`
    /// so the scheduler will notify again when the new time approaches.
    ///
    /// - Parameters:
    ///   - id: Todo item identifier.
    ///   - interval: Positive shift in seconds (e.g. `1800` for 30 minutes).
    ///   - referenceDate: Optional anchor time. When provided, snoozes from `max(existingDueAt, referenceDate)`
    ///     so overdue items shift forward relative to `referenceDate`. When `nil`, shifts `existingDueAt`
    ///     directly (or `Date()` if `dueAt` was `nil`).
    @discardableResult
    public func snooze(id: UUID, by interval: TimeInterval, from referenceDate: Date? = nil) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            let newDueAt: Date
            if let referenceDate {
                let base = max(items[index].dueAt ?? referenceDate, referenceDate)
                newDueAt = base.addingTimeInterval(interval)
            } else if let existingDueAt = items[index].dueAt {
                newDueAt = existingDueAt.addingTimeInterval(interval)
            } else {
                newDueAt = Date().addingTimeInterval(interval)
            }
            items[index].dueAt = newDueAt
            items[index].remindedAt = nil
            return (items[index], items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Records the timestamp at which a reminder was delivered for `id`.
    @discardableResult
    public func markReminded(id: UUID, at date: Date = Date()) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[index].remindedAt = date
            return (items[index], items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Associates a synced Apple Reminders `calendarItemIdentifier` with `id`.
    @discardableResult
    public func setAppleReminderIdentifier(id: UUID, identifier: String?) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            items[index].appleReminderIdentifier = identifier
            return (items[index], items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Removes the todo item matching `id`.
    @discardableResult
    public func delete(id: UUID) -> TodoItem? {
        let result: (TodoItem, [TodoItem])? = state.withLock { items in
            guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
            let removed = items.remove(at: index)
            return (removed, items)
        }
        guard let result else { return nil }
        persist(result.1)
        return result.0
    }

    /// Removes all completed todo items and returns the number of items removed.
    @discardableResult
    public func clearCompleted() -> Int {
        let result: (Int, [TodoItem]) = state.withLock { items in
            let originalCount = items.count
            items.removeAll(where: { $0.isCompleted })
            return (originalCount - items.count, items)
        }
        if result.0 > 0 {
            persist(result.1)
        }
        return result.0
    }

    // MARK: - Queries

    /// Returns incomplete items that have a `dueAt` falling at or before `now + window`
    /// (covering both overdue items and items due within `window`).
    /// By default excludes items that have already been reminded (`remindedAt != nil`).
    public func dueItems(
        within window: TimeInterval,
        now: Date = Date(),
        includeAlreadyReminded: Bool = false
    ) -> [TodoItem] {
        let cutoff = now.addingTimeInterval(max(0, window))
        let snapshot = state.withLock { $0 }

        return snapshot
            .filter { item in
                guard !item.isCompleted, let dueAt = item.dueAt else { return false }
                if !includeAlreadyReminded && item.remindedAt != nil {
                    return false
                }
                return dueAt <= cutoff
            }
            .sorted { lhs, rhs in
                let lhsDue = lhs.dueAt ?? .distantFuture
                let rhsDue = rhs.dueAt ?? .distantFuture
                if lhsDue != rhsDue {
                    return lhsDue < rhsDue
                }
                return lhs.createdAt < rhs.createdAt
            }
    }

    // MARK: - Markdown Rendering

    /// Renders a clean, human-readable Markdown document mirroring the current todo list.
    public static func renderMarkdown(
        items: [TodoItem],
        timeZone: TimeZone = .current
    ) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.timeZone = timeZone
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        let pending = items
            .filter { !$0.isCompleted }
            .sorted { lhs, rhs in
                switch (lhs.dueAt, rhs.dueAt) {
                case let (l?, r?) where l != r:
                    return l < r
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.createdAt < rhs.createdAt
                }
            }

        let completed = items
            .filter { $0.isCompleted }
            .sorted { $0.createdAt > $1.createdAt }

        var lines: [String] = []
        lines.append("# 待办事项 (Todos)")
        lines.append("")
        lines.append("## 进行中 (\(pending.count))")
        lines.append("")
        if pending.isEmpty {
            lines.append("_暂无待办事项_")
        } else {
            for item in pending {
                lines.append(formatTodoLine(item, dateFormatter: dateFormatter))
                if let quote = item.sourceQuote?.trimmingCharacters(in: .whitespacesAndNewlines), !quote.isEmpty {
                    lines.append("  > \"\(quote)\"")
                }
            }
        }

        lines.append("")
        lines.append("## 已完成 (\(completed.count))")
        lines.append("")
        if completed.isEmpty {
            lines.append("_暂无已完成事项_")
        } else {
            for item in completed {
                lines.append(formatTodoLine(item, dateFormatter: dateFormatter))
            }
        }
        lines.append("")

        return lines.joined(separator: "\n")
    }

    private static func formatTodoLine(_ item: TodoItem, dateFormatter: DateFormatter) -> String {
        let checkbox = item.isCompleted ? "[x]" : "[ ]"
        var parts: [String] = ["- \(checkbox) [\(item.displayAssignee)] \(item.title)"]
        if let dueAt = item.dueAt {
            parts.append("（截止: \(dateFormatter.string(from: dueAt))）")
        }
        if let meetingID = item.sourceMeetingID?.trimmingCharacters(in: .whitespacesAndNewlines), !meetingID.isEmpty {
            parts.append("`#\(meetingID)`")
        }
        return parts.joined(separator: " ")
    }

    // MARK: - Persistence

    private func persist(_ items: [TodoItem]) {
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonData = try encoder.encode(PersistedTodos(items: items))
            try jsonData.write(to: jsonFileURL, options: .atomic)

            let markdown = Self.renderMarkdown(items: items)
            if let mdData = markdown.data(using: .utf8) {
                try mdData.write(to: markdownFileURL, options: .atomic)
            }
        } catch {
            // Avoid crashing the host process on transient disk I/O errors.
        }
    }

    private static func loadItems(from url: URL) -> [TodoItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PersistedTodos.self, from: data) {
            return decoded.items
        }
        return []
    }
}
