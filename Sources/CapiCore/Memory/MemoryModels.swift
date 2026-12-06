import Foundation

/// Lifecycle tier of a memory artifact stored in `FileMemoryVault`.
public enum MemoryTier: String, CaseIterable, Codable, Hashable, Sendable {
    case guardrails
    case fact
    case episode
    case meetingSummary
    case meetingTranscript
    case todo

    public var displayName: String {
        switch self {
        case .guardrails: return "禁区与铁律"
        case .fact: return "长期事实"
        case .episode: return "近期事件"
        case .meetingSummary: return "会议纪要"
        case .meetingTranscript: return "会议逐字稿"
        case .todo: return "待办事项"
        }
    }
}

/// A parsed memory document stored on disk as Markdown (with optional YAML frontmatter) and indexed for FTS5 search.
public struct MemoryDocument: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public var tier: MemoryTier
    public var title: String
    public var body: String
    public var createdAt: Date
    public var expiresAt: Date?
    public var pinned: Bool
    public var fileURL: URL?
    public var tags: [String]

    public init(
        id: String,
        tier: MemoryTier,
        title: String,
        body: String,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        pinned: Bool = false,
        fileURL: URL? = nil,
        tags: [String] = []
    ) {
        self.id = id
        self.tier = tier
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.pinned = pinned
        self.fileURL = fileURL
        self.tags = tags
    }
}

/// Ranked full-text search hit returned by a `MemoryBackend`.
public struct MemorySearchHit: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let tier: MemoryTier
    public let title: String
    public let snippet: String
    /// Positive relevance score (higher means more relevant; derived from negated SQLite FTS5 BM25).
    public let score: Double
    public let fileURL: URL?
    public let pinned: Bool
    public let createdAt: Date?

    public init(
        id: String,
        tier: MemoryTier,
        title: String,
        snippet: String,
        score: Double,
        fileURL: URL? = nil,
        pinned: Bool = false,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.tier = tier
        self.title = title
        self.snippet = snippet
        self.score = score
        self.fileURL = fileURL
        self.pinned = pinned
        self.createdAt = createdAt
    }
}

/// Retention policy governing automatic expiration of heavy meeting recordings and transient transcripts/episodes.
public struct RetentionPolicy: Codable, Equatable, Hashable, Sendable {
    public var audioRetentionDays: Int
    public var transcriptRetentionDays: Int

    public static let `default` = RetentionPolicy()

    public init(
        audioRetentionDays: Int = 7,
        transcriptRetentionDays: Int = 30
    ) {
        self.audioRetentionDays = max(0, audioRetentionDays)
        self.transcriptRetentionDays = max(0, transcriptRetentionDays)
    }

    /// Convenience wrapper invoking `vault.reapExpiredFiles(policy: self, now: now)`.
    @discardableResult
    public func purgeExpired(in vault: FileMemoryVault, now: Date = Date()) -> ReapReport {
        vault.reapExpiredFiles(policy: self, now: now)
    }
}

/// Result summary emitted by `FileMemoryVault.reapExpiredFiles(policy:now:)`.
public struct ReapReport: Codable, Equatable, Sendable {
    public var deletedFiles: [URL]
    public var deletedAudioCount: Int
    public var deletedTranscriptCount: Int
    public var deletedEpisodeCount: Int
    public var reclaimedBytes: Int64
    public var removedIndexDocumentIDs: [String]
    public var skippedPinnedCount: Int

    public var totalDeletedCount: Int {
        deletedFiles.count
    }

    public init(
        deletedFiles: [URL] = [],
        deletedAudioCount: Int = 0,
        deletedTranscriptCount: Int = 0,
        deletedEpisodeCount: Int = 0,
        reclaimedBytes: Int64 = 0,
        removedIndexDocumentIDs: [String] = [],
        skippedPinnedCount: Int = 0
    ) {
        self.deletedFiles = deletedFiles
        self.deletedAudioCount = deletedAudioCount
        self.deletedTranscriptCount = deletedTranscriptCount
        self.deletedEpisodeCount = deletedEpisodeCount
        self.reclaimedBytes = reclaimedBytes
        self.removedIndexDocumentIDs = removedIndexDocumentIDs
        self.skippedPinnedCount = skippedPinnedCount
    }
}

/// Disk usage snapshot for `FileMemoryVault`.
public struct StorageFootprint: Codable, Equatable, Sendable {
    public var totalBytes: Int64
    public var audioBytes: Int64
    public var markdownBytes: Int64
    public var reapableBytes: Int64
    public var reapableFileCount: Int
    public var fileCount: Int

    public init(
        totalBytes: Int64 = 0,
        audioBytes: Int64 = 0,
        markdownBytes: Int64 = 0,
        reapableBytes: Int64 = 0,
        reapableFileCount: Int = 0,
        fileCount: Int = 0
    ) {
        self.totalBytes = totalBytes
        self.audioBytes = audioBytes
        self.markdownBytes = markdownBytes
        self.reapableBytes = reapableBytes
        self.reapableFileCount = reapableFileCount
        self.fileCount = fileCount
    }
}

/// Simple, zero-dependency YAML frontmatter representation for Capi Markdown memory files.
public struct MemoryFrontmatter: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var tier: MemoryTier
    public var title: String
    public var createdAt: Date
    public var expiresAt: Date?
    public var pinned: Bool
    public var durable: Bool
    public var ttlDays: Int?
    public var tags: [String]
    public var source: String?

    public init(
        id: String,
        tier: MemoryTier,
        title: String,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        pinned: Bool = false,
        durable: Bool? = nil,
        ttlDays: Int? = nil,
        tags: [String] = [],
        source: String? = nil
    ) {
        self.id = id
        self.tier = tier
        self.title = title
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.pinned = pinned
        self.durable = durable ?? (tier != .episode && tier != .meetingTranscript)
        self.ttlDays = ttlDays
        self.tags = tags
        self.source = source
    }

    /// Serializes frontmatter and body into a standard YAML-fronted Markdown document.
    public func render(body: String) -> String {
        var lines: [String] = [
            "---",
            "id: \(Self.escapeYAMLValue(id))",
            "tier: \(tier.rawValue)",
            "title: \(Self.escapeYAMLValue(title))",
            "created_at: \(Self.formatISO8601(createdAt))"
        ]
        if let expiresAt {
            lines.append("expires_at: \(Self.formatISO8601(expiresAt))")
        }
        lines.append("pinned: \(pinned ? "true" : "false")")
        lines.append("durable: \(durable ? "true" : "false")")
        if let ttlDays {
            lines.append("ttl_days: \(ttlDays)")
        } else {
            lines.append("ttl_days: null")
        }
        if !tags.isEmpty {
            let formattedTags = tags.map { Self.escapeYAMLValue($0) }.joined(separator: ", ")
            lines.append("tags: [\(formattedTags)]")
        }
        if let source, !source.isEmpty {
            lines.append("source: \(Self.escapeYAMLValue(source))")
        }
        lines.append("---")

        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBody.isEmpty {
            return lines.joined(separator: "\n") + "\n"
        }
        return lines.joined(separator: "\n") + "\n\n" + trimmedBody + "\n"
    }

    /// Parses optional YAML frontmatter from the start of a Markdown document.
    public static func parse(
        markdown: String,
        defaultID: String,
        defaultTier: MemoryTier,
        defaultTitle: String,
        defaultCreatedAt: Date
    ) -> (frontmatter: MemoryFrontmatter?, body: String) {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") || normalized == "---" else {
            return (nil, normalized)
        }

        let lines = normalized.components(separatedBy: "\n")
        guard lines.count >= 3, lines[0].trimmingCharacters(in: .whitespaces) == "---" else {
            return (nil, normalized)
        }

        var closingIndex: Int?
        for idx in 1..<lines.count {
            if lines[idx].trimmingCharacters(in: .whitespaces) == "---" {
                closingIndex = idx
                break
            }
        }

        guard let endIdx = closingIndex else {
            return (nil, normalized)
        }

        var fields: [String: String] = [:]
        for line in lines[1..<endIdx] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            guard let colonIndex = trimmed.firstIndex(of: ":") else { continue }
            let key = trimmed[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let rawValue = trimmed[trimmed.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            fields[key] = unescapeYAMLValue(rawValue)
        }

        let id = fields["id"].flatMap { $0.isEmpty ? nil : $0 } ?? defaultID
        let tier = fields["tier"].flatMap { MemoryTier(rawValue: $0) } ?? defaultTier
        let title = fields["title"].flatMap { $0.isEmpty ? nil : $0 } ?? defaultTitle
        let createdAt = fields["created_at"].flatMap(parseISO8601) ?? defaultCreatedAt
        let expiresAt = fields["expires_at"].flatMap(parseISO8601)
        let pinnedRaw = fields["pinned"]?.lowercased()
        let pinned = pinnedRaw == "true" || pinnedRaw == "yes" || pinnedRaw == "1"

        let durable: Bool?
        if let durableRaw = fields["durable"]?.lowercased() {
            durable = durableRaw == "true" || durableRaw == "yes" || durableRaw == "1"
        } else {
            durable = nil
        }

        let ttlDays: Int?
        if let ttlRaw = fields["ttl_days"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ttlRaw.isEmpty,
           ttlRaw.lowercased() != "null",
           ttlRaw != "~",
           let parsedTTL = Int(ttlRaw) {
            ttlDays = max(0, parsedTTL)
        } else {
            ttlDays = nil
        }

        let tags = parseYAMLTags(fields["tags"])
        let source = fields["source"].flatMap { val -> String? in
            let t = val.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t.isEmpty || t.lowercased() == "null" || t == "~") ? nil : t
        }

        let remainingLines = Array(lines[(endIdx + 1)...])
        let body = remainingLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        let frontmatter = MemoryFrontmatter(
            id: id,
            tier: tier,
            title: title,
            createdAt: createdAt,
            expiresAt: expiresAt,
            pinned: pinned,
            durable: durable,
            ttlDays: ttlDays,
            tags: tags,
            source: source
        )
        return (frontmatter, body)
    }

    private static func parseYAMLTags(_ raw: String?) -> [String] {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return []
        }
        if text.hasPrefix("[") && text.hasSuffix("]") {
            text = String(text.dropFirst().dropLast())
        }
        return text
            .split(separator: ",")
            .map { unescapeYAMLValue(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.isEmpty }
    }

    private static func escapeYAMLValue(_ value: String) -> String {
        let singleLine = value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        let needsQuotes = singleLine.isEmpty
            || singleLine.contains(":")
            || singleLine.contains("#")
            || singleLine.contains("\"")
            || singleLine.contains("'")
            || singleLine.hasPrefix(" ")
            || singleLine.hasSuffix(" ")
        if !needsQuotes {
            return singleLine
        }
        let escaped = singleLine
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func unescapeYAMLValue(_ raw: String) -> String {
        guard raw.count >= 2 else { return raw }
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") {
            let inner = String(raw.dropFirst().dropLast())
            return inner
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        }
        if raw.hasPrefix("'") && raw.hasSuffix("'") {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    public static func formatISO8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    public static func parseISO8601(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "null", trimmed != "~" else {
            return nil
        }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: trimmed) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: trimmed)
    }
}
