import Foundation
import os

/// A reusable text snippet supporting dynamic placeholder expansion (`{date}`, `{time}`, `{datetime}`, `{clipboard}`, `{uuid}`).
public struct SnippetItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var keyword: String
    public var content: String
    public var tags: [String]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        keyword: String = "",
        content: String,
        tags: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.keyword = keyword
        self.content = content
        self.tags = tags
        self.updatedAt = updatedAt
    }

    /// Expands dynamic placeholders in `content` in a single pass so substituted clipboard text is never re-expanded.
    ///
    /// Supported placeholders:
    /// - `{date}` -> `yyyy-MM-dd`
    /// - `{time}` -> `HH:mm`
    /// - `{datetime}` -> `yyyy-MM-dd HH:mm`
    /// - `{clipboard}` -> `clipboardText`
    /// - `{uuid}` -> a fresh uppercase UUID string per occurrence
    public func resolvedContent(
        now: Date = Date(),
        clipboardText: String = "",
        timeZone: TimeZone = .current
    ) -> String {
        guard content.contains("{") else { return content }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0

        let dateString = String(format: "%04d-%02d-%02d", year, month, day)
        let timeString = String(format: "%02d:%02d", hour, minute)
        let dateTimeString = "\(dateString) \(timeString)"

        var output = ""
        output.reserveCapacity(content.count + clipboardText.count)

        var index = content.startIndex
        while index < content.endIndex {
            if content[index] == "{",
               let close = content[index...].firstIndex(of: "}")
            {
                let token = content[index...close]
                switch token {
                case "{date}":
                    output.append(dateString)
                    index = content.index(after: close)
                    continue
                case "{time}":
                    output.append(timeString)
                    index = content.index(after: close)
                    continue
                case "{datetime}":
                    output.append(dateTimeString)
                    index = content.index(after: close)
                    continue
                case "{clipboard}":
                    output.append(clipboardText)
                    index = content.index(after: close)
                    continue
                case "{uuid}":
                    output.append(UUID().uuidString)
                    index = content.index(after: close)
                    continue
                default:
                    break
                }
            }
            output.append(content[index])
            index = content.index(after: index)
        }

        return output
    }
}

/// Thread-safe, JSON-persisted Snippet store with keyword, title/Pinyin, tag, and body substring matching.
public final class SnippetStore: Sendable {
    private struct PersistedSnippets: Codable {
        var items: [SnippetItem]
    }

    public let fileURL: URL

    private let state: OSAllocatedUnfairLock<[SnippetItem]>

    /// Default persistence location: `~/Library/Application Support/Kooro/snippets.json`.
    public static var defaultFileURL: URL {
        KooroStoragePaths.appSupportDirectory
            .appendingPathComponent("snippets.json", isDirectory: false)
    }

    /// Initializes the store from `fileURL`, loading any previously persisted snippets.
    public init(fileURL: URL = SnippetStore.defaultFileURL) {
        self.fileURL = fileURL
        let loaded = Self.loadItems(from: fileURL)
        self.state = OSAllocatedUnfairLock(initialState: loaded)
    }

    /// Thread-safe snapshot of all stored snippets.
    public var items: [SnippetItem] {
        state.withLock { $0 }
    }

    /// Looks up a snippet by `id`.
    public func item(id: UUID) -> SnippetItem? {
        state.withLock { list in
            list.first { $0.id == id }
        }
    }

    /// Looks up the first snippet whose normalized `keyword` exactly matches `keyword`.
    public func snippet(forKeyword keyword: String) -> SnippetItem? {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        return state.withLock { list in
            list.first {
                $0.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalized
            }
        }
    }

    /// Adds a new snippet (or replaces an existing snippet with the same `id`) and persists atomically.
    public func add(_ item: SnippetItem) {
        let snapshot: [SnippetItem] = state.withLock { list in
            if let existingIndex = list.firstIndex(where: { $0.id == item.id }) {
                list[existingIndex] = item
            } else {
                list.append(item)
            }
            return list
        }
        persist(snapshot)
    }

    /// Updates an existing snippet matching `item.id` and persists atomically.
    @discardableResult
    public func update(_ item: SnippetItem) -> Bool {
        let snapshot: [SnippetItem]? = state.withLock { list in
            guard let index = list.firstIndex(where: { $0.id == item.id }) else {
                return nil
            }
            list[index] = item
            return list
        }
        guard let snapshot else { return false }
        persist(snapshot)
        return true
    }

    /// Deletes the snippet with `id` and persists atomically.
    @discardableResult
    public func delete(id: UUID) -> Bool {
        let snapshot: [SnippetItem]? = state.withLock { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else {
                return nil
            }
            list.remove(at: index)
            return list
        }
        guard let snapshot else { return false }
        persist(snapshot)
        return true
    }

    /// Searches snippets by `keyword`, `title`, `tags` (via `SearchMatcher.match`), or `content` substring.
    public func matching(query: String) -> [SnippetItem] {
        let snapshot = state.withLock { $0 }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            return snapshot
        }

        let lowered = trimmed.lowercased()
        var scored: [(index: Int, score: Double, item: SnippetItem)] = []
        scored.reserveCapacity(snapshot.count)

        for (idx, item) in snapshot.enumerated() {
            var bestScore: Double?

            func consider(_ score: Double) {
                if let current = bestScore {
                    if score > current { bestScore = score }
                } else {
                    bestScore = score
                }
            }

            // 1. Direct keyword exact / prefix / substring match
            let normalizedKeyword = item.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !normalizedKeyword.isEmpty {
                if normalizedKeyword == lowered {
                    consider(1500.0)
                } else if normalizedKeyword.hasPrefix(lowered) {
                    consider(1300.0)
                } else if normalizedKeyword.contains(lowered) {
                    consider(950.0)
                }
            }

            // 2. Title + tags + keyword via SearchMatcher (supports prefix, substring, acronym, Pinyin, fuzzy)
            var alternates: [String] = []
            if !normalizedKeyword.isEmpty {
                alternates.append(item.keyword)
            }
            alternates.append(contentsOf: item.tags)

            if let match = SearchMatcher.match(
                query: trimmed,
                displayName: item.title,
                alternateNames: alternates
            ) {
                consider(match.score)
            }

            // 3. Direct tag substring fallback
            for tag in item.tags {
                let loweredTag = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !loweredTag.isEmpty && loweredTag.contains(lowered) {
                    consider(loweredTag == lowered ? 980.0 : 820.0)
                }
            }

            // 4. Content substring fallback
            if item.content.lowercased().contains(lowered) {
                consider(350.0)
            }

            if let bestScore {
                scored.append((idx, bestScore, item))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            if lhs.item.updatedAt != rhs.item.updatedAt {
                return lhs.item.updatedAt > rhs.item.updatedAt
            }
            return lhs.index < rhs.index
        }

        return scored.map(\.item)
    }

    // MARK: - Private Storage Helpers

    private func persist(_ items: [SnippetItem]) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(PersistedSnippets(items: items))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Persistence errors should not crash interactive search or edits.
        }
    }

    private static func loadItems(from url: URL) -> [SnippetItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PersistedSnippets.self, from: data) {
            return decoded.items
        }
        if let decodedArray = try? decoder.decode([SnippetItem].self, from: data) {
            return decodedArray
        }
        return []
    }
}
