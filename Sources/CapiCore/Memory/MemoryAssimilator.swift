import Foundation

/// Target storage tier when proactively assimilating knowledge into Capi's memory vault.
public enum MemoryAssimilationKind: String, CaseIterable, Codable, Hashable, Sendable {
    case guardrail
    case fact
    case episode
}

/// Candidate memory item extracted from harness output, quick-note commands, pinned clipboard entries,
/// or meeting summaries for structured assimilation into the vault.
public struct MemoryCandidate: Identifiable, Codable, Hashable, Sendable, Equatable {
    public let id: String
    public var kind: MemoryAssimilationKind
    public var title: String
    public var content: String
    public var tags: [String]
    public var source: String
    public var durable: Bool

    public init(
        id: String = UUID().uuidString,
        kind: MemoryAssimilationKind,
        title: String,
        content: String,
        tags: [String] = [],
        source: String = "agent",
        durable: Bool? = nil
    ) {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = trimmedID.isEmpty ? UUID().uuidString : trimmedID
        self.kind = kind
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        self.tags = tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        self.source = trimmedSource.isEmpty ? "agent" : trimmedSource
        self.durable = durable ?? (kind != .episode)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case tier
        case title
        case content
        case body
        case tags
        case source
        case durable
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let rawKind = (try container.decodeIfPresent(String.self, forKey: .kind)
            ?? container.decodeIfPresent(String.self, forKey: .tier)
            ?? "fact")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let resolvedKind: MemoryAssimilationKind
        switch rawKind {
        case "guardrail", "guardrails", "rule", "redline":
            resolvedKind = .guardrail
        case "episode", "episodes", "session", "transcript":
            resolvedKind = .episode
        default:
            resolvedKind = .fact
        }

        let decodedTitle = (try container.decodeIfPresent(String.self, forKey: .title) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedContent = (try container.decodeIfPresent(String.self, forKey: .content)
            ?? container.decodeIfPresent(String.self, forKey: .body)
            ?? decodedTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let effectiveTitle = decodedTitle.isEmpty
            ? MemoryAssimilator.deriveShortTitle(from: decodedContent)
            : decodedTitle
        let effectiveContent = decodedContent.isEmpty ? effectiveTitle : decodedContent

        let decodedID = (try container.decodeIfPresent(String.self, forKey: .id) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedTags = (try container.decodeIfPresent([String].self, forKey: .tags) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let decodedSource = (try container.decodeIfPresent(String.self, forKey: .source) ?? "agent")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedDurable = try container.decodeIfPresent(Bool.self, forKey: .durable)
            ?? (resolvedKind != .episode)

        self.id = decodedID.isEmpty ? UUID().uuidString : decodedID
        self.kind = resolvedKind
        self.title = effectiveTitle
        self.content = effectiveContent
        self.tags = decodedTags
        self.source = decodedSource.isEmpty ? "agent" : decodedSource
        self.durable = decodedDurable
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(content, forKey: .content)
        try container.encode(tags, forKey: .tags)
        try container.encode(source, forKey: .source)
        try container.encode(durable, forKey: .durable)
    }
}

/// Summary counters produced after assimilating a batch of `MemoryCandidate` items into a vault.
public struct AssimilateResult: Codable, Sendable, Equatable {
    public var savedGuardrails: Int
    public var savedFacts: Int
    public var savedEpisodes: Int
    public var deduplicated: Int

    public var totalSaved: Int {
        savedGuardrails + savedFacts + savedEpisodes
    }

    public init(
        savedGuardrails: Int = 0,
        savedFacts: Int = 0,
        savedEpisodes: Int = 0,
        deduplicated: Int = 0
    ) {
        self.savedGuardrails = savedGuardrails
        self.savedFacts = savedFacts
        self.savedEpisodes = savedEpisodes
        self.deduplicated = deduplicated
    }
}

/// Stateless, Swift 6 `Sendable` engine for proactive multi-channel memory assimilation:
/// - `<capi_memories>` JSON extraction from Coding Plan CLI harness outputs
/// - `⌘⌘` quick-note commands (`记住：...`, `remember: ...`, `rem: ...`)
/// - Pinned clipboard item synchronization (`facts/pinned-<id>.md`)
/// - Post-meeting artifact indexing (`episodes/` for TTL-managed transcripts + durable `facts/` & `GUARDRAILS.md`)
public struct MemoryAssimilator: Sendable {
    public init() {}

    // MARK: - 1. <capi_memories> Extraction & Stripping

    /// Extracts all `<capi_memories>...</capi_memories>` JSON blocks from raw LLM output and returns
    /// cleanly stripped display text alongside parsed `MemoryCandidate` items.
    /// Malformed JSON blocks are safely ignored without crashing while still stripping XML tags.
    public static func extractMemoryBlock(from rawOutput: String) -> (cleanText: String, candidates: [MemoryCandidate]) {
        let pattern = #"(?is)<capi_memories>\s*(.*?)\s*</capi_memories>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return (rawOutput.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }

        let nsRange = NSRange(rawOutput.startIndex..<rawOutput.endIndex, in: rawOutput)
        let matches = regex.matches(in: rawOutput, options: [], range: nsRange)
        guard !matches.isEmpty else {
            return (rawOutput.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }

        var candidates: [MemoryCandidate] = []
        let decoder = JSONDecoder()

        for match in matches {
            guard match.numberOfRanges >= 2,
                  let innerRange = Range(match.range(at: 1), in: rawOutput)
            else {
                continue
            }
            let jsonPayload = stripCodeFences(String(rawOutput[innerRange]))
            guard !jsonPayload.isEmpty, let data = jsonPayload.data(using: .utf8) else {
                continue
            }

            let decoded: [MemoryCandidate]
            if let array = try? decoder.decode([MemoryCandidate].self, from: data) {
                decoded = array
            } else if let single = try? decoder.decode(MemoryCandidate.self, from: data) {
                decoded = [single]
            } else {
                decoded = []
            }

            for item in decoded {
                let hasPayload = !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !item.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if hasPayload {
                    candidates.append(item)
                }
            }
        }

        let stripped = regex.stringByReplacingMatches(
            in: rawOutput,
            options: [],
            range: nsRange,
            withTemplate: ""
        )
        let cleanText = normalizeBlankLines(stripped)
        return (cleanText, candidates)
    }

    public func extractMemoryBlock(from rawOutput: String) -> (cleanText: String, candidates: [MemoryCandidate]) {
        Self.extractMemoryBlock(from: rawOutput)
    }

    // MARK: - 2. Structured Assimilation into MemoryBackend / FileMemoryVault

    /// Persists and indexes `candidates` into `vault` according to their `kind`:
    /// - `.guardrail` -> deduplicated into `GUARDRAILS.md`
    /// - `.fact` -> durable `facts/*.md` (`durable: true`, `ttl_days: null`) indexed in FTS5
    /// - `.episode` -> TTL-governed `episodes/*.md` (`ttl_days`) indexed in FTS5
    @discardableResult
    public static func assimilate(
        candidates: [MemoryCandidate],
        into vault: any MemoryBackend,
        retentionPolicy: RetentionPolicy = .default
    ) async throws -> AssimilateResult {
        var result = AssimilateResult()
        guard !candidates.isEmpty else { return result }

        if let fileVault = vault as? FileMemoryVault {
            var existingGuardrailSegments = fileVault.guardrailRules().flatMap(extractCoreSegments)
            var existingFacts = fileVault.listDocuments(tier: .fact)
            var existingEpisodes = fileVault.listDocuments(tier: .episode)

            for candidate in candidates {
                let content = candidate.content.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !content.isEmpty || !title.isEmpty else { continue }

                switch candidate.kind {
                case .guardrail:
                    let ruleText = formatGuardrailRule(title: title, content: content)
                    let candidateSegments = extractCoreSegments(ruleText) + extractCoreSegments(content)
                    if isDuplicateGuardrail(candidateSegments, against: existingGuardrailSegments) {
                        result.deduplicated += 1
                        continue
                    }
                    if fileVault.addGuardrail(ruleText) {
                        existingGuardrailSegments.append(contentsOf: candidateSegments)
                        result.savedGuardrails += 1
                    } else {
                        result.deduplicated += 1
                    }

                case .fact:
                    let effectiveTitle = title.isEmpty ? deriveShortTitle(from: content) : title
                    let effectiveBody = content.isEmpty ? effectiveTitle : content
                    if isDuplicateDocument(title: effectiveTitle, body: effectiveBody, in: existingFacts) {
                        result.deduplicated += 1
                        continue
                    }
                    let doc = try fileVault.saveFact(
                        id: candidate.id,
                        title: effectiveTitle,
                        body: effectiveBody,
                        createdAt: Date(),
                        pinned: true,
                        tags: candidate.tags,
                        source: candidate.source
                    )
                    existingFacts.append(doc)
                    result.savedFacts += 1

                case .episode:
                    let effectiveTitle = title.isEmpty ? deriveShortTitle(from: content) : title
                    let effectiveBody = content.isEmpty ? effectiveTitle : content
                    if isDuplicateDocument(title: effectiveTitle, body: effectiveBody, in: existingEpisodes) {
                        result.deduplicated += 1
                        continue
                    }
                    let ttlDays = retentionPolicy.transcriptRetentionDays
                    let doc = try fileVault.saveEpisode(
                        id: candidate.id,
                        title: effectiveTitle,
                        body: effectiveBody,
                        createdAt: Date(),
                        pinned: false,
                        ttlDays: ttlDays,
                        tags: candidate.tags,
                        source: candidate.source
                    )
                    existingEpisodes.append(doc)
                    result.savedEpisodes += 1
                }
            }
            return result
        }

        // Generic `MemoryBackend` fallback (e.g. direct `SQLiteFTSIndex` or custom adapter)
        var seenFingerprints = Set<String>()
        for candidate in candidates {
            let effectiveTitle = candidate.title.isEmpty ? deriveShortTitle(from: candidate.content) : candidate.title
            let effectiveBody = candidate.content.isEmpty ? effectiveTitle : candidate.content
            guard !effectiveBody.isEmpty else { continue }

            let fingerprint = "\(candidate.kind.rawValue)::\(normalizeCorePhrase(effectiveTitle))::\(normalizeCorePhrase(effectiveBody))"
            guard seenFingerprints.insert(fingerprint).inserted else {
                result.deduplicated += 1
                continue
            }

            let tier: MemoryTier
            let expiresAt: Date?
            switch candidate.kind {
            case .guardrail:
                tier = .guardrails
                expiresAt = nil
                result.savedGuardrails += 1
            case .fact:
                tier = .fact
                expiresAt = nil
                result.savedFacts += 1
            case .episode:
                tier = .episode
                expiresAt = Date().addingTimeInterval(TimeInterval(retentionPolicy.transcriptRetentionDays) * 86_400)
                result.savedEpisodes += 1
            }

            let doc = MemoryDocument(
                id: candidate.id,
                tier: tier,
                title: effectiveTitle,
                body: effectiveBody,
                createdAt: Date(),
                expiresAt: expiresAt,
                pinned: candidate.durable,
                tags: candidate.tags
            )
            try vault.indexDocument(doc)
        }

        return result
    }

    @discardableResult
    public func assimilate(
        candidates: [MemoryCandidate],
        into vault: any MemoryBackend,
        retentionPolicy: RetentionPolicy = .default
    ) async throws -> AssimilateResult {
        try await Self.assimilate(candidates: candidates, into: vault, retentionPolicy: retentionPolicy)
    }

    // MARK: - 3. Direct Touchpoint APIs

    /// Parses `⌘⌘` quick-note commands (`记住：`, `记住:`, `记住 `, `remember:`, `remember `, `rem:`),
    /// auto-classifies red-line rules as `.guardrail` (otherwise `.fact`), persists them into `vault`,
    /// and returns the assimilated `MemoryCandidate` (or `nil` if `rawQuery` is not a quick-note command).
    @discardableResult
    public static func assimilateQuickNote(
        _ rawQuery: String,
        into vault: any MemoryBackend
    ) async throws -> MemoryCandidate? {
        guard let payload = extractQuickNotePayload(from: rawQuery) else {
            return nil
        }

        let isGuardrail = looksLikeGuardrail(payload)
        let kind: MemoryAssimilationKind = isGuardrail ? .guardrail : .fact
        let tags = isGuardrail ? ["quick-note", "guardrail"] : ["quick-note", "fact"]
        let candidate = MemoryCandidate(
            id: "note-\(UUID().uuidString.prefix(8).lowercased())",
            kind: kind,
            title: deriveShortTitle(from: payload),
            content: payload,
            tags: tags,
            source: "quick-note",
            durable: true
        )

        _ = try await assimilate(candidates: [candidate], into: vault)
        return candidate
    }

    @discardableResult
    public func assimilateQuickNote(
        _ rawQuery: String,
        into vault: any MemoryBackend
    ) async throws -> MemoryCandidate? {
        try await Self.assimilateQuickNote(rawQuery, into: vault)
    }

    /// Synchronizes a user-pinned clipboard item (`⌘P`) into a permanent `facts/pinned-<sanitized-id>.md`
    /// (`durable: true`, `ttl_days: null`). Idempotent when content and tags are unchanged.
    public static func syncPinnedClipboardItem(
        id: String,
        text: String,
        tags: [String] = ["clipboard", "pinned"],
        into vault: any MemoryBackend
    ) async throws {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        let safeID = sanitizeIdentifier(id)
        let docID = "pinned-\(safeID)"
        let title = deriveShortTitle(from: trimmedText)
        let cleanedTags = tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let fileVault = vault as? FileMemoryVault {
            let fileURL = fileVault.factsDirectoryURL.appendingPathComponent("\(docID).md", isDirectory: false)
            if FileManager.default.fileExists(atPath: fileURL.path),
               let existingRaw = try? String(contentsOf: fileURL, encoding: .utf8) {
                let parsed = MemoryFrontmatter.parse(
                    markdown: existingRaw,
                    defaultID: docID,
                    defaultTier: .fact,
                    defaultTitle: title,
                    defaultCreatedAt: Date()
                )
                let sameBody = parsed.body.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedText
                let sameTags = Set(parsed.frontmatter?.tags ?? []) == Set(cleanedTags)
                if sameBody && sameTags {
                    return
                }
            }

            _ = try fileVault.saveFact(
                id: docID,
                title: title,
                body: trimmedText,
                createdAt: Date(),
                pinned: true,
                tags: cleanedTags,
                source: "clipboard-pin"
            )
            return
        }

        let doc = MemoryDocument(
            id: docID,
            tier: .fact,
            title: title,
            body: trimmedText,
            createdAt: Date(),
            expiresAt: nil,
            pinned: true,
            tags: cleanedTags
        )
        try vault.indexDocument(doc)
    }

    public func syncPinnedClipboardItem(
        id: String,
        text: String,
        tags: [String] = ["clipboard", "pinned"],
        into vault: any MemoryBackend
    ) async throws {
        try await Self.syncPinnedClipboardItem(id: id, text: text, tags: tags, into: vault)
    }

    /// Removes a previously synced pinned clipboard item (`facts/pinned-<sanitized-id>.md`) and its index entry.
    /// Safely ignores missing files.
    public static func removePinnedClipboardItem(
        id: String,
        from vault: any MemoryBackend
    ) async throws {
        let safeID = sanitizeIdentifier(id)
        let docID = "pinned-\(safeID)"

        if let fileVault = vault as? FileMemoryVault {
            try fileVault.deleteFact(id: docID)
            return
        }
        try vault.removeDocument(id: docID)
    }

    public func removePinnedClipboardItem(
        id: String,
        from vault: any MemoryBackend
    ) async throws {
        try await Self.removePinnedClipboardItem(id: id, from: vault)
    }

    /// Indexes a meeting's summary + full transcript into `episodes/` (with `ttl_days` for automatic TTL cleanup)
    /// and assimilates extracted high-value `candidates` (durable conclusions, glossary terms, red-line guardrails)
    /// into permanent `facts/` and `GUARDRAILS.md`.
    @discardableResult
    public static func indexMeetingArtifacts(
        meetingId: String,
        title: String,
        summaryMarkdown: String,
        transcriptText: String,
        candidates: [MemoryCandidate],
        into vault: any MemoryBackend,
        retentionPolicy: RetentionPolicy = .default
    ) async throws -> AssimilateResult {
        var totalResult = AssimilateResult()

        let safeMeetingID = sanitizeIdentifier(meetingId)
        let episodeID = "meeting-\(safeMeetingID)"
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = trimmedTitle.isEmpty ? "会议记录 \(safeMeetingID)" : trimmedTitle

        var sections: [String] = []
        let trimmedSummary = summaryMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTranscript = transcriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSummary.isEmpty {
            sections.append("## 会议摘要\n\n\(trimmedSummary)")
        }
        if !trimmedTranscript.isEmpty {
            sections.append("## 全文转写\n\n\(trimmedTranscript)")
        }
        let episodeBody = sections.joined(separator: "\n\n")

        if !episodeBody.isEmpty {
            if let fileVault = vault as? FileMemoryVault {
                let existing = fileVault.listDocuments(tier: .episode).first(where: { $0.id == episodeID })
                if existing?.body.trimmingCharacters(in: .whitespacesAndNewlines) == episodeBody {
                    totalResult.deduplicated += 1
                } else {
                    _ = try fileVault.saveEpisode(
                        id: episodeID,
                        title: effectiveTitle,
                        body: episodeBody,
                        createdAt: Date(),
                        pinned: false,
                        ttlDays: retentionPolicy.transcriptRetentionDays,
                        tags: ["meeting", "transcript"],
                        source: "meeting:\(meetingId)"
                    )
                    totalResult.savedEpisodes += 1
                }
            } else {
                let doc = MemoryDocument(
                    id: episodeID,
                    tier: .episode,
                    title: effectiveTitle,
                    body: episodeBody,
                    createdAt: Date(),
                    expiresAt: Date().addingTimeInterval(TimeInterval(retentionPolicy.transcriptRetentionDays) * 86_400),
                    pinned: false,
                    tags: ["meeting", "transcript"]
                )
                try vault.indexDocument(doc)
                totalResult.savedEpisodes += 1
            }
        }

        let enrichedCandidates = candidates.map { item -> MemoryCandidate in
            var copy = item
            if copy.source.isEmpty || copy.source == "agent" {
                copy.source = "meeting:\(meetingId)"
            }
            return copy
        }

        let candidateResult = try await assimilate(
            candidates: enrichedCandidates,
            into: vault,
            retentionPolicy: retentionPolicy
        )
        totalResult.savedGuardrails += candidateResult.savedGuardrails
        totalResult.savedFacts += candidateResult.savedFacts
        totalResult.savedEpisodes += candidateResult.savedEpisodes
        totalResult.deduplicated += candidateResult.deduplicated

        return totalResult
    }

    @discardableResult
    public func indexMeetingArtifacts(
        meetingId: String,
        title: String,
        summaryMarkdown: String,
        transcriptText: String,
        candidates: [MemoryCandidate],
        into vault: any MemoryBackend,
        retentionPolicy: RetentionPolicy = .default
    ) async throws -> AssimilateResult {
        try await Self.indexMeetingArtifacts(
            meetingId: meetingId,
            title: title,
            summaryMarkdown: summaryMarkdown,
            transcriptText: transcriptText,
            candidates: candidates,
            into: vault,
            retentionPolicy: retentionPolicy
        )
    }

    // MARK: - Helpers

    /// Extracts the payload of a `⌘⌘` quick-note command (`记住：...`, `记住:...`, `记住 ...`,
    /// `remember:...`, `remember ...`, `rem:...`), returning `nil` if `rawQuery` is not a quick-note command.
    public static func extractQuickNotePayload(from rawQuery: String) -> String? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let prefixes = [
            "记住：",
            "记住:",
            "记住 ",
            "remember：",
            "remember:",
            "remember ",
            "rem：",
            "rem:",
            "rem "
        ]

        let lower = trimmed.lowercased()
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let dropCount = prefix.count
                let remainder = String(trimmed.dropFirst(dropCount))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return remainder.isEmpty ? nil : remainder
            }
        }
        return nil
    }

    /// Returns `true` when `text` expresses a red-line constraint / prohibition that belongs in `GUARDRAILS.md`.
    public static func looksLikeGuardrail(_ text: String) -> Bool {
        let lower = text.lowercased()
        let zhTriggers = ["千万别", "别", "不要", "禁止", "不能", "严禁", "切勿", "不可", "禁区", "红线"]
        if zhTriggers.contains(where: { text.contains($0) }) {
            return true
        }
        let enTriggers = ["never", "don't", "dont", "do not", "must not", "forbid", "forbidden", "prohibit"]
        return enTriggers.contains(where: { lower.contains($0) })
    }

    static func deriveShortTitle(from text: String, maxLength: Int = 44) -> String {
        let firstLine = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
        guard firstLine.count > maxLength else { return firstLine }
        let idx = firstLine.index(firstLine.startIndex, offsetBy: maxLength)
        return String(firstLine[..<idx]) + "…"
    }

    private static func formatGuardrailRule(title: String, content: String) -> String {
        let body: String
        if content.isEmpty {
            body = title
        } else if title.isEmpty || content.localizedCaseInsensitiveContains(title) {
            body = content
        } else {
            body = "\(title)：\(content)"
        }

        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("[") {
            return trimmed
        }
        return "[禁区] \(trimmed)"
    }

    private static func normalizeCorePhrase(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for bullet in ["- ", "* ", "• "] {
            if text.hasPrefix(bullet) {
                text = String(text.dropFirst(bullet.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        if text.hasPrefix("["), let closing = text.firstIndex(of: "]") {
            text = String(text[text.index(after: closing)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let collapsed = text
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
    }

    private static func extractCoreSegments(_ raw: String) -> [String] {
        let full = normalizeCorePhrase(raw)
        guard !full.isEmpty else { return [] }
        var segments = [full]
        for separator in ["：", ":"] {
            if let range = full.range(of: separator) {
                let tail = String(full[range.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))
                if tail.count >= 6 && !segments.contains(tail) {
                    segments.append(tail)
                }
            }
        }
        return segments
    }

    private static func isDuplicateGuardrail(_ candidateSegments: [String], against existingSegments: [String]) -> Bool {
        let nonEmptyCandidates = candidateSegments.filter { !$0.isEmpty }
        guard !nonEmptyCandidates.isEmpty else { return true }
        for candidateCore in nonEmptyCandidates {
            for existing in existingSegments where !existing.isEmpty {
                if existing == candidateCore {
                    return true
                }
                let shorterCount = min(existing.count, candidateCore.count)
                if shorterCount >= 6 && (existing.contains(candidateCore) || candidateCore.contains(existing)) {
                    return true
                }
            }
        }
        return false
    }

    private static func isDuplicateDocument(title: String, body: String, in existing: [MemoryDocument]) -> Bool {
        let normTitle = normalizeCorePhrase(title)
        let normBody = normalizeCorePhrase(body)
        for doc in existing {
            let docTitle = normalizeCorePhrase(doc.title)
            let docBody = normalizeCorePhrase(doc.body)
            if docBody == normBody && !normBody.isEmpty {
                return true
            }
            if !normTitle.isEmpty && docTitle == normTitle && docBody == normBody {
                return true
            }
        }
        return false
    }

    private static func sanitizeIdentifier(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? UUID().uuidString.lowercased() : result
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

    private static func normalizeBlankLines(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let multiNewlineRegex = try? NSRegularExpression(pattern: #"\n{3,}"#, options: []) else {
            return trimmed
        }
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        return multiNewlineRegex.stringByReplacingMatches(
            in: trimmed,
            options: [],
            range: range,
            withTemplate: "\n\n"
        )
    }
}
