import Foundation
import os

/// Kind of item appearing in Capi's single continuous personal timeline.
public enum TimelineEntryKind: String, Codable, Hashable, Sendable {
    case user
    case assistant
    case meetingBrief
    case systemNotice
}

/// Resolution status for an inline `ProposedAction` card attached to a `TimelineEntry`.
public enum ActionResolutionState: String, Codable, Hashable, Sendable {
    case pending
    case approved
    case ignored
    case guardrailed
}

/// Single entry in the continuous personal timeline (`~/.capi/memory/timeline.json`).
public struct TimelineEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var kind: TimelineEntryKind
    /// Clean display prose / Markdown without `<capi_actions>` or `<capi_memories>` XML tags.
    public var text: String
    public var viaLauncher: Bool
    /// Compact badge identifying the source engine or pipeline (e.g. `"Claude · Sonnet · Auto"` / `"双轨纪要"`).
    public var engineBadge: String?
    public var proposedActions: [ProposedAction]
    public var actionResolutions: [UUID: ActionResolutionState]
    public var actionNotes: [UUID: String]
    /// Short footprints describing memories automatically assimilated during this turn.
    public var memoryFootprints: [String]
    /// Optional path to the backing episode Markdown or meeting `summary.md`.
    public var sourceFilePath: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: TimelineEntryKind,
        text: String,
        viaLauncher: Bool = false,
        engineBadge: String? = nil,
        proposedActions: [ProposedAction] = [],
        actionResolutions: [UUID: ActionResolutionState] = [:],
        actionNotes: [UUID: String] = [:],
        memoryFootprints: [String] = [],
        sourceFilePath: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.viaLauncher = viaLauncher
        self.engineBadge = engineBadge
        self.proposedActions = proposedActions
        self.actionResolutions = actionResolutions
        self.actionNotes = actionNotes
        self.memoryFootprints = memoryFootprints
        self.sourceFilePath = sourceFilePath
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case text
        case viaLauncher
        case engineBadge
        case proposedActions
        case actionResolutions
        case actionNotes
        case memoryFootprints
        case sourceFilePath
        case createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.kind = try container.decode(TimelineEntryKind.self, forKey: .kind)
        self.text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.viaLauncher = try container.decodeIfPresent(Bool.self, forKey: .viaLauncher) ?? false
        self.engineBadge = try container.decodeIfPresent(String.self, forKey: .engineBadge)
        self.proposedActions = try container.decodeIfPresent([ProposedAction].self, forKey: .proposedActions) ?? []

        if let rawResolutions = try container.decodeIfPresent([String: ActionResolutionState].self, forKey: .actionResolutions) {
            var mapped: [UUID: ActionResolutionState] = [:]
            for (rawKey, value) in rawResolutions {
                if let uuid = UUID(uuidString: rawKey) {
                    mapped[uuid] = value
                }
            }
            self.actionResolutions = mapped
        } else {
            self.actionResolutions = [:]
        }

        if let rawNotes = try container.decodeIfPresent([String: String].self, forKey: .actionNotes) {
            var mapped: [UUID: String] = [:]
            for (rawKey, value) in rawNotes {
                if let uuid = UUID(uuidString: rawKey) {
                    mapped[uuid] = value
                }
            }
            self.actionNotes = mapped
        } else {
            self.actionNotes = [:]
        }

        self.memoryFootprints = try container.decodeIfPresent([String].self, forKey: .memoryFootprints) ?? []
        self.sourceFilePath = try container.decodeIfPresent(String.self, forKey: .sourceFilePath)
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(text, forKey: .text)
        try container.encode(viaLauncher, forKey: .viaLauncher)
        try container.encodeIfPresent(engineBadge, forKey: .engineBadge)
        try container.encode(proposedActions, forKey: .proposedActions)

        let encodedResolutions = Dictionary(
            uniqueKeysWithValues: actionResolutions.map { ($0.key.uuidString, $0.value) }
        )
        try container.encode(encodedResolutions, forKey: .actionResolutions)

        let encodedNotes = Dictionary(
            uniqueKeysWithValues: actionNotes.map { ($0.key.uuidString, $0.value) }
        )
        try container.encode(encodedNotes, forKey: .actionNotes)

        try container.encode(memoryFootprints, forKey: .memoryFootprints)
        try container.encodeIfPresent(sourceFilePath, forKey: .sourceFilePath)
        try container.encode(createdAt, forKey: .createdAt)
    }
}

/// Thread-safe, JSON-persisted store backing Capi's single continuous Personal Agent timeline
/// and cross-engine sliding conversation context.
public final class PersonalTimelineStore: Sendable {
    private struct State: Sendable {
        var entries: [TimelineEntry] = []
    }

    public static var defaultFileURL: URL {
        FileMemoryVault.defaultRootURL.appendingPathComponent("timeline.json", isDirectory: false)
    }

    public let fileURL: URL
    private let state: OSAllocatedUnfairLock<State>

    public init(fileURL: URL = PersonalTimelineStore.defaultFileURL) {
        self.fileURL = fileURL
        let loaded = Self.loadFromDisk(fileURL: fileURL)
        self.state = OSAllocatedUnfairLock(initialState: State(entries: loaded))
    }

    /// All timeline entries ordered ascending by `createdAt`.
    public var entries: [TimelineEntry] {
        state.withLock { $0.entries }
    }

    /// Appends a single entry while keeping entries ordered ascending by `createdAt` and persists to disk.
    public func append(_ entry: TimelineEntry) {
        state.withLock { s in
            Self.insertSorted(entry, into: &s.entries)
            Self.persistToDisk(s.entries, fileURL: fileURL)
        }
    }

    /// Appends multiple entries in order, maintains ascending `createdAt` ordering, and persists once.
    public func appendAll(_ items: [TimelineEntry]) {
        guard !items.isEmpty else { return }
        state.withLock { s in
            for item in items {
                Self.insertSorted(item, into: &s.entries)
            }
            Self.persistToDisk(s.entries, fileURL: fileURL)
        }
    }

    /// Mutates an existing entry in place (re-sorting if `createdAt` changed) and persists to disk.
    public func updateEntry(id: UUID, _ mutate: (inout TimelineEntry) -> Void) {
        state.withLockUnchecked { s in
            guard let index = s.entries.firstIndex(where: { $0.id == id }) else { return }
            let previousDate = s.entries[index].createdAt
            mutate(&s.entries[index])
            if s.entries[index].createdAt != previousDate {
                let moved = s.entries.remove(at: index)
                Self.insertSorted(moved, into: &s.entries)
            }
            Self.persistToDisk(s.entries, fileURL: fileURL)
        }
    }

    /// Records the user's resolution (and optional status/execution note) for a proposed action card.
    public func resolveAction(
        entryID: UUID,
        actionID: UUID,
        resolution: ActionResolutionState,
        note: String? = nil
    ) {
        updateEntry(id: entryID) { entry in
            entry.actionResolutions[actionID] = resolution
            if let note {
                entry.actionNotes[actionID] = note
            }
        }
    }

    /// Deletes entries older than `retentionDays` days before `now` and caps the store to the most recent
    /// `maxEntries` entries, persisting the pruned timeline to disk.
    @discardableResult
    public func pruneExpired(
        retentionDays: Int = 30,
        maxEntries: Int = 200,
        now: Date = Date()
    ) -> Int {
        state.withLock { s in
            let originalCount = s.entries.count
            let clampedDays = max(0, retentionDays)
            let cutoff = now.addingTimeInterval(-TimeInterval(clampedDays) * 86_400)

            var kept = s.entries.filter { $0.createdAt >= cutoff }
            let clampedMax = max(0, maxEntries)
            if kept.count > clampedMax {
                kept = Array(kept.suffix(clampedMax))
            }

            let removedCount = originalCount - kept.count
            if removedCount > 0 {
                s.entries = kept
                Self.persistToDisk(s.entries, fileURL: fileURL)
            }
            return removedCount
        }
    }

    /// Builds a compact, engine-agnostic sliding context block from the most recent user turns,
    /// Capi assistant conclusions, and meeting briefs so any Coding Plan harness can seamlessly continue.
    public func buildRecentConversationContext(
        excludingEntryID: UUID? = nil,
        limit: Int = 8,
        maxChars: Int = 4000
    ) -> String {
        guard limit > 0, maxChars > 0 else { return "" }

        let snapshot = state.withLock { $0.entries }
        let eligible = snapshot.filter { entry in
            if let excludingEntryID, entry.id == excludingEntryID {
                return false
            }
            guard entry.kind != .systemNotice else {
                return false
            }
            return !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        let recentWindow = Array(eligible.suffix(limit))
        guard !recentWindow.isEmpty else { return "" }

        let perEntryBodyLimit: Int
        if recentWindow.count == 1 {
            perEntryBodyLimit = maxChars
        } else {
            perEntryBodyLimit = min(1200, max(120, (maxChars * 2) / 3))
        }

        let separator = "\n\n"
        var selectedReversed: [String] = []
        var totalChars = 0

        for entry in recentWindow.reversed() {
            let header = Self.contextHeader(for: entry)
            let cleanedBody = Self.compactBody(entry.text, maxChars: perEntryBodyLimit)
            let block = "\(header)\n\(cleanedBody)"
            let addedLength = selectedReversed.isEmpty ? block.count : (separator.count + block.count)

            if totalChars + addedLength <= maxChars {
                selectedReversed.append(block)
                totalChars += addedLength
            } else if selectedReversed.isEmpty {
                // Ensure the newest turn always fits within maxChars even when maxChars is tight.
                let availableBody = maxChars - header.count - 1
                if availableBody >= 12 {
                    let tightBody = Self.compactBody(entry.text, maxChars: availableBody)
                    selectedReversed.append("\(header)\n\(tightBody)")
                } else {
                    selectedReversed.append(Self.truncate(block, maxChars: maxChars))
                }
                break
            } else {
                break
            }
        }

        return selectedReversed.reversed().joined(separator: separator)
    }

    // MARK: - Private Helpers

    private static func insertSorted(_ entry: TimelineEntry, into entries: inout [TimelineEntry]) {
        if let last = entries.last, entry.createdAt >= last.createdAt {
            entries.append(entry)
            return
        }
        // Stable insertion after all entries with `createdAt <= entry.createdAt`
        var insertIndex = entries.count
        while insertIndex > 0 && entries[insertIndex - 1].createdAt > entry.createdAt {
            insertIndex -= 1
        }
        entries.insert(entry, at: insertIndex)
    }

    private static func contextHeader(for entry: TimelineEntry) -> String {
        let badge = entry.engineBadge?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch entry.kind {
        case .user:
            return entry.viaLauncher ? "[User · Launcher]" : "[User]"
        case .assistant:
            return badge.isEmpty ? "[Capi]" : "[Capi · \(badge)]"
        case .meetingBrief:
            return badge.isEmpty ? "[Meeting Brief]" : "[Meeting Brief · \(badge)]"
        case .systemNotice:
            return "[Notice]"
        }
    }

    private static func compactBody(_ raw: String, maxChars: Int) -> String {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return truncate(normalized, maxChars: maxChars)
    }

    private static func truncate(_ text: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard text.count > maxChars else { return text }
        if maxChars == 1 {
            return "…"
        }
        let endIndex = text.index(text.startIndex, offsetBy: maxChars - 1)
        return String(text[..<endIndex]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let str = try? container.decode(String.self) {
                let fractional = ISO8601DateFormatter()
                fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = fractional.date(from: str) {
                    return date
                }
                let standard = ISO8601DateFormatter()
                standard.formatOptions = [.withInternetDateTime]
                if let date = standard.date(from: str) {
                    return date
                }
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO8601 date string: \(str)"
                )
            }
            if let timestamp = try? container.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: timestamp)
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported date format in timeline.json"
            )
        }
        return decoder
    }

    private static func loadFromDisk(fileURL: URL) -> [TimelineEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              !data.isEmpty,
              let decoded = try? makeDecoder().decode([TimelineEntry].self, from: data)
        else {
            return []
        }
        var sorted: [TimelineEntry] = []
        sorted.reserveCapacity(decoded.count)
        for entry in decoded {
            insertSorted(entry, into: &sorted)
        }
        return sorted
    }

    private static func persistToDisk(_ entries: [TimelineEntry], fileURL: URL) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? makeEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
