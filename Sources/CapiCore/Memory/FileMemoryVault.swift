import Foundation
import os

/// Returned URLs when creating or updating a meeting folder in `FileMemoryVault`.
public struct MeetingArtifactURLs: Equatable, Sendable {
    public let directoryURL: URL
    public let summaryURL: URL
    public let transcriptURL: URL?
    public let recordingURL: URL?

    public init(
        directoryURL: URL,
        summaryURL: URL,
        transcriptURL: URL? = nil,
        recordingURL: URL? = nil
    ) {
        self.directoryURL = directoryURL
        self.summaryURL = summaryURL
        self.transcriptURL = transcriptURL
        self.recordingURL = recordingURL
    }
}

/// Open, file-first Markdown memory vault rooted at `~/.kooro/memory/` with automatic FTS5 indexing,
/// permanent `GUARDRAILS.md` management, and deterministic TTL reaping of audio and transient transcripts.
public final class FileMemoryVault: MemoryBackend, @unchecked Sendable {
    public static var defaultRootURL: URL {
        KooroStoragePaths.homeDotDirectory
            .appendingPathComponent("memory", isDirectory: true)
    }

    public static let guardrailsDocumentID = "guardrails"

    public let rootURL: URL
    public let guardrailsURL: URL
    public let factsDirectoryURL: URL
    public let episodesDirectoryURL: URL
    public let meetingsDirectoryURL: URL
    public let indexDatabaseURL: URL
    public let backend: any MemoryBackend

    private let lock = OSAllocatedUnfairLock()
    private let sqliteIndex: SQLiteFTSIndex?

    /// Creates a vault rooted at `rootURL` (defaults to `~/.kooro/memory/`).
    /// Pass a custom `backend` (such as `QMDCliMemoryAdapter`) or leave `nil` to use the built-in `SQLiteFTSIndex`.
    public init(
        rootURL: URL = FileMemoryVault.defaultRootURL,
        backend: (any MemoryBackend)? = nil
    ) {
        self.rootURL = rootURL
        self.guardrailsURL = rootURL.appendingPathComponent("GUARDRAILS.md", isDirectory: false)
        self.factsDirectoryURL = rootURL.appendingPathComponent("facts", isDirectory: true)
        self.episodesDirectoryURL = rootURL.appendingPathComponent("episodes", isDirectory: true)
        self.meetingsDirectoryURL = rootURL.appendingPathComponent("meetings", isDirectory: true)
        self.indexDatabaseURL = rootURL.appendingPathComponent("index.sqlite", isDirectory: false)

        let fm = FileManager.default
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: factsDirectoryURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: episodesDirectoryURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: meetingsDirectoryURL, withIntermediateDirectories: true)

        if let backend {
            self.backend = backend
            self.sqliteIndex = backend as? SQLiteFTSIndex
        } else if let diskIndex = try? SQLiteFTSIndex(databaseURL: indexDatabaseURL) {
            self.backend = diskIndex
            self.sqliteIndex = diskIndex
        } else if let memoryIndex = try? SQLiteFTSIndex(databaseURL: nil) {
            self.backend = memoryIndex
            self.sqliteIndex = memoryIndex
        } else {
            let fallback = QMDCliMemoryAdapter(binaryURL: nil, vaultRootURL: rootURL)
            self.backend = fallback
            self.sqliteIndex = nil
        }

        syncIndex()
    }

    // MARK: - GUARDRAILS.md

    /// Reads the raw Markdown content of `GUARDRAILS.md`, returning `""` if it does not exist yet.
    public func readGuardrails() -> String {
        lock.withLock {
            readGuardrailsLocked()
        }
    }

    /// Appends a permanent guardrail rule into `GUARDRAILS.md`, deduplicating identical rules
    /// (ignoring leading bullet markers and surrounding whitespace).
    @discardableResult
    public func addGuardrail(_ rule: String) -> Bool {
        let normalizedInput = Self.normalizeRuleBody(rule)
        guard !normalizedInput.isEmpty else { return false }

        return lock.withLock {
            let existing = readGuardrailsLocked()
            let existingLines = existing.components(separatedBy: .newlines)

            for line in existingLines {
                let candidate = Self.normalizeRuleBody(line)
                if !candidate.isEmpty && candidate.caseInsensitiveCompare(normalizedInput) == .orderedSame {
                    return false
                }
            }

            let formattedRule = "- \(normalizedInput)"
            let updated: String
            let trimmedExisting = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedExisting.isEmpty {
                updated = "# Kooro Guardrails\n\n\(formattedRule)\n"
            } else {
                updated = trimmedExisting + "\n\(formattedRule)\n"
            }

            writeGuardrailsLocked(updated)
            return true
        }
    }

    /// Replaces the entire contents of `GUARDRAILS.md` and refreshes the search index.
    public func writeGuardrails(_ rawMarkdown: String) {
        lock.withLock {
            writeGuardrailsLocked(rawMarkdown)
        }
    }

    /// Extracts individual rule lines from `GUARDRAILS.md`.
    public func guardrailRules() -> [String] {
        let raw = readGuardrails()
        return raw
            .components(separatedBy: .newlines)
            .compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
                let body = Self.normalizeRuleBody(trimmed)
                return body.isEmpty ? nil : body
            }
    }

    // MARK: - Facts, Episodes, and Meetings

    /// Writes a permanent fact Markdown file into `facts/<id>.md` (`durable: true`, `ttl_days: null`) and indexes it.
    @discardableResult
    public func saveFact(
        id: String = UUID().uuidString,
        title: String,
        body: String,
        createdAt: Date = Date(),
        pinned: Bool = true,
        tags: [String] = [],
        source: String? = nil
    ) throws -> MemoryDocument {
        try lock.withLock {
            let safeID = Self.sanitizeFilenameComponent(id)
            let fileURL = factsDirectoryURL.appendingPathComponent("\(safeID).md", isDirectory: false)
            let frontmatter = MemoryFrontmatter(
                id: safeID,
                tier: .fact,
                title: title,
                createdAt: createdAt,
                expiresAt: nil,
                pinned: pinned,
                durable: true,
                ttlDays: nil,
                tags: tags,
                source: source
            )
            try writeMarkdownFileLocked(frontmatter.render(body: body), to: fileURL, timestamp: createdAt)

            let doc = MemoryDocument(
                id: safeID,
                tier: .fact,
                title: title,
                body: body,
                createdAt: createdAt,
                expiresAt: nil,
                pinned: pinned,
                fileURL: fileURL,
                tags: tags
            )
            try backend.indexDocument(doc)
            return doc
        }
    }

    /// Removes a fact file from `facts/<id>.md` and deletes it from the search index. Safely ignores missing files.
    public func deleteFact(id: String) throws {
        try lock.withLock {
            let safeID = Self.sanitizeFilenameComponent(id)
            let fileURL = factsDirectoryURL.appendingPathComponent("\(safeID).md", isDirectory: false)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            try backend.removeDocument(id: safeID)
        }
    }

    /// Writes an expirable episode Markdown file into `episodes/<id>.md` (with `ttl_days`) and indexes it.
    @discardableResult
    public func saveEpisode(
        id: String = UUID().uuidString,
        title: String,
        body: String,
        createdAt: Date = Date(),
        expiresAt: Date? = nil,
        pinned: Bool = false,
        ttlDays: Int? = RetentionPolicy.default.transcriptRetentionDays,
        tags: [String] = [],
        source: String? = nil
    ) throws -> MemoryDocument {
        try lock.withLock {
            let safeID = Self.sanitizeFilenameComponent(id)
            let fileURL = episodesDirectoryURL.appendingPathComponent("\(safeID).md", isDirectory: false)
            let resolvedTTL = ttlDays.map { max(0, $0) }
            let resolvedExpiresAt = expiresAt ?? resolvedTTL.map { createdAt.addingTimeInterval(TimeInterval($0) * 86_400) }
            let frontmatter = MemoryFrontmatter(
                id: safeID,
                tier: .episode,
                title: title,
                createdAt: createdAt,
                expiresAt: resolvedExpiresAt,
                pinned: pinned,
                durable: false,
                ttlDays: resolvedTTL,
                tags: tags,
                source: source
            )
            try writeMarkdownFileLocked(frontmatter.render(body: body), to: fileURL, timestamp: createdAt)

            let doc = MemoryDocument(
                id: safeID,
                tier: .episode,
                title: title,
                body: body,
                createdAt: createdAt,
                expiresAt: resolvedExpiresAt,
                pinned: pinned,
                fileURL: fileURL,
                tags: tags
            )
            try backend.indexDocument(doc)
            return doc
        }
    }

    /// Writes a meeting directory `meetings/<id>/` with `summary.md`, optional `transcript.md`, and optional `recording.m4a`.
    @discardableResult
    public func saveMeeting(
        id: String = UUID().uuidString,
        title: String,
        summary: String,
        transcript: String? = nil,
        audioData: Data? = nil,
        createdAt: Date = Date(),
        pinned: Bool = false
    ) throws -> MeetingArtifactURLs {
        try lock.withLock {
            let safeID = Self.sanitizeFilenameComponent(id)
            let meetingDir = meetingsDirectoryURL.appendingPathComponent(safeID, isDirectory: true)
            try FileManager.default.createDirectory(at: meetingDir, withIntermediateDirectories: true)

            let summaryURL = meetingDir.appendingPathComponent("summary.md", isDirectory: false)
            let summaryDocID = "meeting:\(safeID):summary"
            let summaryFM = MemoryFrontmatter(
                id: summaryDocID,
                tier: .meetingSummary,
                title: title,
                createdAt: createdAt,
                expiresAt: nil,
                pinned: pinned
            )
            try writeMarkdownFileLocked(summaryFM.render(body: summary), to: summaryURL, timestamp: createdAt)
            try backend.indexDocument(
                MemoryDocument(
                    id: summaryDocID,
                    tier: .meetingSummary,
                    title: title,
                    body: summary,
                    createdAt: createdAt,
                    expiresAt: nil,
                    pinned: pinned,
                    fileURL: summaryURL
                )
            )

            var transcriptURL: URL?
            if let transcript {
                let url = meetingDir.appendingPathComponent("transcript.md", isDirectory: false)
                let transcriptDocID = "meeting:\(safeID):transcript"
                let transcriptFM = MemoryFrontmatter(
                    id: transcriptDocID,
                    tier: .meetingTranscript,
                    title: "\(title) - 逐字稿",
                    createdAt: createdAt,
                    expiresAt: nil,
                    pinned: pinned
                )
                try writeMarkdownFileLocked(transcriptFM.render(body: transcript), to: url, timestamp: createdAt)
                try backend.indexDocument(
                    MemoryDocument(
                        id: transcriptDocID,
                        tier: .meetingTranscript,
                        title: "\(title) - 逐字稿",
                        body: transcript,
                        createdAt: createdAt,
                        expiresAt: nil,
                        pinned: pinned,
                        fileURL: url
                    )
                )
                transcriptURL = url
            }

            var recordingURL: URL?
            if let audioData {
                let url = meetingDir.appendingPathComponent("recording.m4a", isDirectory: false)
                try audioData.write(to: url, options: .atomic)
                try? FileManager.default.setAttributes([.modificationDate: createdAt], ofItemAtPath: url.path)
                recordingURL = url
            }

            return MeetingArtifactURLs(
                directoryURL: meetingDir,
                summaryURL: summaryURL,
                transcriptURL: transcriptURL,
                recordingURL: recordingURL
            )
        }
    }

    // MARK: - MemoryBackend Conformance & Search

    public func indexDocument(_ document: MemoryDocument) throws {
        try lock.withLock {
            try backend.indexDocument(document)
        }
    }

    public func removeDocument(id: String) throws {
        try lock.withLock {
            try backend.removeDocument(id: id)
        }
    }

    /// Queries the underlying `MemoryBackend` (default: `SQLiteFTSIndex`).
    public func search(query: String, limit: Int = 10) -> [MemorySearchHit] {
        lock.withLock {
            (try? backend.search(query: query, limit: limit)) ?? []
        }
    }

    /// Loads all Markdown memory documents currently present on disk (optionally filtered by tier).
    public func listDocuments(tier: MemoryTier? = nil) -> [MemoryDocument] {
        lock.withLock {
            let docs = collectDiskDocumentsLocked()
            if let tier {
                return docs.filter { $0.tier == tier }
            }
            return docs
        }
    }

    /// Synchronizes the FTS5 index with all Markdown files currently on disk, removing stale entries.
    public func syncIndex() {
        lock.withLock {
            syncIndexLocked()
        }
    }

    // MARK: - Retention Policy TTL Reaper & Storage Footprint

    /// Reaps expired `.m4a` meeting recordings (> `audioRetentionDays`) and unpinned `transcript.md` / `episodes/*.md`
    /// (> `transcriptRetentionDays`). Never deletes `GUARDRAILS.md`, `facts/*.md`, `todos.*`, or `summary.md`.
    /// Synchronizes the SQLite FTS5 index after cleanup.
    @discardableResult
    public func reapExpiredFiles(
        policy: RetentionPolicy = .default,
        now: Date = Date()
    ) -> ReapReport {
        lock.withLock {
            let inspection = inspectReapCandidatesLocked(policy: policy, now: now)
            var report = ReapReport(skippedPinnedCount: inspection.skippedPinnedCount)
            let fm = FileManager.default

            for candidate in inspection.candidates {
                do {
                    try fm.removeItem(at: candidate.url)
                    report.deletedFiles.append(candidate.url)
                    report.reclaimedBytes += candidate.byteSize

                    switch candidate.kind {
                    case .audio:
                        report.deletedAudioCount += 1
                    case .transcript:
                        report.deletedTranscriptCount += 1
                    case .episode:
                        report.deletedEpisodeCount += 1
                    }

                    if let docID = candidate.indexDocumentID {
                        try? backend.removeDocument(id: docID)
                        report.removedIndexDocumentIDs.append(docID)
                    }
                } catch {
                    continue
                }
            }

            syncIndexLocked()
            return report
        }
    }

    /// Computes total, audio, markdown, and currently-reapable storage bytes across the vault at `now`.
    public func storageFootprint(
        policy: RetentionPolicy = .default,
        now: Date = Date()
    ) -> StorageFootprint {
        lock.withLock {
            let fm = FileManager.default
            var totalBytes: Int64 = 0
            var audioBytes: Int64 = 0
            var markdownBytes: Int64 = 0
            var fileCount = 0

            if let enumerator = fm.enumerator(
                at: rootURL,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) {
                for case let fileURL as URL in enumerator {
                    guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                          values.isRegularFile == true
                    else {
                        continue
                    }
                    let size = Int64(values.fileSize ?? 0)
                    totalBytes += size
                    fileCount += 1

                    let ext = fileURL.pathExtension.lowercased()
                    if ext == "m4a" || ext == "wav" || ext == "mp3" || ext == "caf" {
                        audioBytes += size
                    } else if ext == "md" || ext == "markdown" {
                        markdownBytes += size
                    }
                }
            }

            let inspection = inspectReapCandidatesLocked(policy: policy, now: now)
            let reapableBytes = inspection.candidates.reduce(Int64(0)) { $0 + $1.byteSize }

            return StorageFootprint(
                totalBytes: totalBytes,
                audioBytes: audioBytes,
                markdownBytes: markdownBytes,
                reapableBytes: reapableBytes,
                reapableFileCount: inspection.candidates.count,
                fileCount: fileCount
            )
        }
    }

    // MARK: - Private Implementation

    private enum ReapCandidateKind {
        case audio
        case transcript
        case episode
    }

    private struct ReapCandidate {
        let url: URL
        let kind: ReapCandidateKind
        let byteSize: Int64
        let indexDocumentID: String?
    }

    private struct ReapInspection {
        let candidates: [ReapCandidate]
        let skippedPinnedCount: Int
    }

    private func inspectReapCandidatesLocked(policy: RetentionPolicy, now: Date) -> ReapInspection {
        let fm = FileManager.default
        let audioMaxAge = TimeInterval(policy.audioRetentionDays) * 86_400
        let transcriptMaxAge = TimeInterval(policy.transcriptRetentionDays) * 86_400

        var candidates: [ReapCandidate] = []
        var skippedPinnedCount = 0

        // 1. Episodes (`episodes/*.md`)
        if let episodeFiles = try? fm.contentsOfDirectory(
            at: episodesDirectoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            for fileURL in episodeFiles where fileURL.pathExtension.lowercased() == "md" {
                let fallbackID = fileURL.deletingPathExtension().lastPathComponent
                let fileTimestamp = fileDate(for: fileURL)
                let rawText = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let parsed = MemoryFrontmatter.parse(
                    markdown: rawText,
                    defaultID: fallbackID,
                    defaultTier: .episode,
                    defaultTitle: fallbackID,
                    defaultCreatedAt: fileTimestamp
                )

                let isPinned = parsed.frontmatter?.pinned ?? false
                let isDurable = parsed.frontmatter?.durable ?? false
                if isPinned || isDurable {
                    skippedPinnedCount += 1
                    continue
                }

                let referenceDate = effectiveTimestamp(frontmatterDate: parsed.frontmatter?.createdAt, fileDate: fileTimestamp)
                let effectiveMaxAge: TimeInterval
                if let ttlDays = parsed.frontmatter?.ttlDays {
                    effectiveMaxAge = TimeInterval(min(ttlDays, policy.transcriptRetentionDays)) * 86_400
                } else {
                    effectiveMaxAge = transcriptMaxAge
                }
                let expiredByExplicitDate = parsed.frontmatter?.expiresAt.map { $0 <= now } ?? false
                let expiredByPolicy = now.timeIntervalSince(referenceDate) > effectiveMaxAge

                if expiredByExplicitDate || expiredByPolicy {
                    let docID = parsed.frontmatter?.id ?? fallbackID
                    candidates.append(
                        ReapCandidate(
                            url: fileURL,
                            kind: .episode,
                            byteSize: fileByteSize(for: fileURL),
                            indexDocumentID: docID
                        )
                    )
                }
            }
        }

        // 2. Meetings (`meetings/<id>/{summary.md, transcript.md, recording.m4a}`)
        if let meetingDirs = try? fm.contentsOfDirectory(
            at: meetingsDirectoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for meetingDir in meetingDirs {
                guard (try? meetingDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                    continue
                }
                let meetingID = meetingDir.lastPathComponent
                let summaryURL = meetingDir.appendingPathComponent("summary.md", isDirectory: false)
                let transcriptURL = meetingDir.appendingPathComponent("transcript.md", isDirectory: false)

                let summaryFM = parseFrontmatterIfExists(
                    at: summaryURL,
                    defaultID: "meeting:\(meetingID):summary",
                    defaultTier: .meetingSummary,
                    defaultTitle: meetingID
                )
                let transcriptFM = parseFrontmatterIfExists(
                    at: transcriptURL,
                    defaultID: "meeting:\(meetingID):transcript",
                    defaultTier: .meetingTranscript,
                    defaultTitle: "\(meetingID) - 逐字稿"
                )

                let meetingPinned = (summaryFM?.pinned ?? false) || (transcriptFM?.pinned ?? false)
                let meetingCreatedAt = summaryFM?.createdAt ?? transcriptFM?.createdAt

                // 2a. Check `.m4a` recording files inside meeting folder
                if let items = try? fm.contentsOfDirectory(
                    at: meetingDir,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for itemURL in items where itemURL.pathExtension.lowercased() == "m4a" {
                        if meetingPinned {
                            skippedPinnedCount += 1
                            continue
                        }
                        let audioDate = effectiveTimestamp(
                            frontmatterDate: meetingCreatedAt,
                            fileDate: fileDate(for: itemURL)
                        )
                        if now.timeIntervalSince(audioDate) > audioMaxAge {
                            candidates.append(
                                ReapCandidate(
                                    url: itemURL,
                                    kind: .audio,
                                    byteSize: fileByteSize(for: itemURL),
                                    indexDocumentID: nil
                                )
                            )
                        }
                    }
                }

                // 2b. Check `transcript.md` (NEVER touch `summary.md`)
                if fm.fileExists(atPath: transcriptURL.path) {
                    if meetingPinned {
                        skippedPinnedCount += 1
                    } else {
                        let transcriptRefDate = effectiveTimestamp(
                            frontmatterDate: transcriptFM?.createdAt ?? summaryFM?.createdAt,
                            fileDate: fileDate(for: transcriptURL)
                        )
                        let expiredByExplicitDate = transcriptFM?.expiresAt.map { $0 <= now } ?? false
                        let expiredByPolicy = now.timeIntervalSince(transcriptRefDate) > transcriptMaxAge

                        if expiredByExplicitDate || expiredByPolicy {
                            let docID = transcriptFM?.id ?? "meeting:\(meetingID):transcript"
                            candidates.append(
                                ReapCandidate(
                                    url: transcriptURL,
                                    kind: .transcript,
                                    byteSize: fileByteSize(for: transcriptURL),
                                    indexDocumentID: docID
                                )
                            )
                        }
                    }
                }
            }
        }

        // Protected files (NEVER candidates): GUARDRAILS.md, facts/*.md, todos.*, meetings/*/summary.md
        return ReapInspection(candidates: candidates, skippedPinnedCount: skippedPinnedCount)
    }

    private func collectDiskDocumentsLocked() -> [MemoryDocument] {
        let fm = FileManager.default
        var docs: [MemoryDocument] = []

        // 1. GUARDRAILS.md
        if fm.fileExists(atPath: guardrailsURL.path),
           let content = try? String(contentsOf: guardrailsURL, encoding: .utf8),
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            docs.append(
                MemoryDocument(
                    id: Self.guardrailsDocumentID,
                    tier: .guardrails,
                    title: "GUARDRAILS",
                    body: content,
                    createdAt: fileDate(for: guardrailsURL),
                    expiresAt: nil,
                    pinned: true,
                    fileURL: guardrailsURL
                )
            )
        }

        // 2. facts/*.md
        docs.append(contentsOf: loadMarkdownDirectoryLocked(factsDirectoryURL, defaultTier: .fact))

        // 3. episodes/*.md
        docs.append(contentsOf: loadMarkdownDirectoryLocked(episodesDirectoryURL, defaultTier: .episode))

        // 4. meetings/<id>/{summary.md, transcript.md}
        if let meetingDirs = try? fm.contentsOfDirectory(
            at: meetingsDirectoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for meetingDir in meetingDirs {
                guard (try? meetingDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                    continue
                }
                let meetingID = meetingDir.lastPathComponent
                let summaryURL = meetingDir.appendingPathComponent("summary.md", isDirectory: false)
                if let doc = loadMarkdownFileLocked(
                    at: summaryURL,
                    defaultID: "meeting:\(meetingID):summary",
                    defaultTier: .meetingSummary,
                    defaultTitle: meetingID
                ) {
                    docs.append(doc)
                }

                let transcriptURL = meetingDir.appendingPathComponent("transcript.md", isDirectory: false)
                if let doc = loadMarkdownFileLocked(
                    at: transcriptURL,
                    defaultID: "meeting:\(meetingID):transcript",
                    defaultTier: .meetingTranscript,
                    defaultTitle: "\(meetingID) - 逐字稿"
                ) {
                    docs.append(doc)
                }
            }
        }

        // 5. Optional todos*.md at vault root
        if let rootItems = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for itemURL in rootItems {
                let lowerName = itemURL.lastPathComponent.lowercased()
                if lowerName.hasPrefix("todos."),
                   itemURL.pathExtension.lowercased() == "md",
                   let doc = loadMarkdownFileLocked(
                       at: itemURL,
                       defaultID: "todos:\(itemURL.deletingPathExtension().lastPathComponent)",
                       defaultTier: .todo,
                       defaultTitle: itemURL.deletingPathExtension().lastPathComponent
                   ) {
                    docs.append(doc)
                }
            }
        }

        return docs.sorted { $0.createdAt > $1.createdAt }
    }

    private func syncIndexLocked() {
        let diskDocs = collectDiskDocumentsLocked()
        let diskIDs = Set(diskDocs.map(\.id))

        if let sqliteIndex, let existingIDs = try? sqliteIndex.indexedDocumentIDs() {
            let staleIDs = existingIDs.subtracting(diskIDs)
            for staleID in staleIDs {
                try? sqliteIndex.removeDocument(id: staleID)
            }
        }

        for doc in diskDocs {
            try? backend.indexDocument(doc)
        }
    }

    private func loadMarkdownDirectoryLocked(_ directoryURL: URL, defaultTier: MemoryTier) -> [MemoryDocument] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var result: [MemoryDocument] = []
        for fileURL in files where fileURL.pathExtension.lowercased() == "md" {
            let stem = fileURL.deletingPathExtension().lastPathComponent
            if let doc = loadMarkdownFileLocked(
                at: fileURL,
                defaultID: stem,
                defaultTier: defaultTier,
                defaultTitle: stem
            ) {
                result.append(doc)
            }
        }
        return result
    }

    private func loadMarkdownFileLocked(
        at url: URL,
        defaultID: String,
        defaultTier: MemoryTier,
        defaultTitle: String
    ) -> MemoryDocument? {
        guard FileManager.default.fileExists(atPath: url.path),
              let content = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }

        let fallbackDate = fileDate(for: url)
        let parsed = MemoryFrontmatter.parse(
            markdown: content,
            defaultID: defaultID,
            defaultTier: defaultTier,
            defaultTitle: defaultTitle,
            defaultCreatedAt: fallbackDate
        )

        if let fm = parsed.frontmatter {
            return MemoryDocument(
                id: fm.id,
                tier: fm.tier,
                title: fm.title,
                body: parsed.body,
                createdAt: fm.createdAt,
                expiresAt: fm.expiresAt,
                pinned: fm.pinned,
                fileURL: url,
                tags: fm.tags
            )
        }

        return MemoryDocument(
            id: defaultID,
            tier: defaultTier,
            title: defaultTitle,
            body: parsed.body,
            createdAt: fallbackDate,
            expiresAt: nil,
            pinned: false,
            fileURL: url
        )
    }

    private func parseFrontmatterIfExists(
        at url: URL,
        defaultID: String,
        defaultTier: MemoryTier,
        defaultTitle: String
    ) -> MemoryFrontmatter? {
        guard FileManager.default.fileExists(atPath: url.path),
              let content = try? String(contentsOf: url, encoding: .utf8)
        else {
            return nil
        }
        return MemoryFrontmatter.parse(
            markdown: content,
            defaultID: defaultID,
            defaultTier: defaultTier,
            defaultTitle: defaultTitle,
            defaultCreatedAt: fileDate(for: url)
        ).frontmatter
    }

    private func readGuardrailsLocked() -> String {
        guard FileManager.default.fileExists(atPath: guardrailsURL.path),
              let content = try? String(contentsOf: guardrailsURL, encoding: .utf8)
        else {
            return ""
        }
        return content
    }

    private func writeGuardrailsLocked(_ rawMarkdown: String) {
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? rawMarkdown.write(to: guardrailsURL, atomically: true, encoding: .utf8)

        let trimmed = rawMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try? backend.removeDocument(id: Self.guardrailsDocumentID)
        } else {
            let doc = MemoryDocument(
                id: Self.guardrailsDocumentID,
                tier: .guardrails,
                title: "GUARDRAILS",
                body: rawMarkdown,
                createdAt: Date(),
                expiresAt: nil,
                pinned: true,
                fileURL: guardrailsURL
            )
            try? backend.indexDocument(doc)
        }
    }

    private func writeMarkdownFileLocked(_ content: String, to url: URL, timestamp: Date) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path)
    }

    private func fileDate(for url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        return values?.contentModificationDate ?? values?.creationDate ?? Date()
    }

    private func fileByteSize(for url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    private func effectiveTimestamp(frontmatterDate: Date?, fileDate: Date) -> Date {
        if let frontmatterDate {
            return min(frontmatterDate, fileDate)
        }
        return fileDate
    }

    private static func normalizeRuleBody(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["- ", "* ", "• "] {
            if text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        return text
    }

    private static func sanitizeFilenameComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let result = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return result.isEmpty ? UUID().uuidString : result
    }
}
