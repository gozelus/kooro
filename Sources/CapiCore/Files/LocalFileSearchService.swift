import Foundation

/// A single local file or directory matched by `LocalFileSearchService`.
public struct FileSearchHit: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let displayName: String
    public let abbreviatedParentPath: String
    public let isDirectory: Bool
    public let fileSizeBytes: Int64?
    public let modifiedAt: Date?
    public let score: Double
    public let matchedOffsets: IndexSet

    public init(
        url: URL,
        displayName: String,
        abbreviatedParentPath: String,
        isDirectory: Bool,
        fileSizeBytes: Int64?,
        modifiedAt: Date?,
        score: Double,
        matchedOffsets: IndexSet
    ) {
        self.id = url.path
        self.url = url
        self.displayName = displayName
        self.abbreviatedParentPath = abbreviatedParentPath
        self.isDirectory = isDirectory
        self.fileSizeBytes = fileSizeBytes
        self.modifiedAt = modifiedAt
        self.score = score
        self.matchedOffsets = matchedOffsets
    }
}

/// Parses explicit launcher prefixes that route a user query into local file search.
public enum FileSearchTrigger: Sendable {
    /// Extracts the file search query from explicit prefixes:
    /// `'query`, `f query`, `file query`, `文件 query`, `文件：query`, `文件:query`.
    /// Returns `nil` when no explicit prefix matches or the remaining query is empty after trimming.
    public static func extractFileQuery(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Apostrophe prefix: `'query` (also allows optional space after `'`)
        if trimmed.hasPrefix("'") {
            return cleanedRemainder(trimmed.dropFirst())
        }

        // 2. Chinese colon prefixes: `文件：query` and `文件:query`
        for colonPrefix in ["文件：", "文件:"] {
            if trimmed.hasPrefix(colonPrefix) {
                return cleanedRemainder(trimmed.dropFirst(colonPrefix.count))
            }
        }

        // 3. Space-delimited Chinese prefix: `文件 query`
        if trimmed.hasPrefix("文件") {
            let afterPrefix = trimmed.dropFirst(2)
            if let firstChar = afterPrefix.first, firstChar.isWhitespace {
                return cleanedRemainder(afterPrefix)
            }
        }

        // 4. Case-insensitive space-delimited ASCII prefixes: `file query` and `f query`
        let lowered = trimmed.lowercased()
        for asciiPrefix in ["file", "f"] {
            if lowered.hasPrefix(asciiPrefix) {
                let afterPrefix = trimmed.dropFirst(asciiPrefix.count)
                if let firstChar = afterPrefix.first, firstChar.isWhitespace {
                    return cleanedRemainder(afterPrefix)
                }
            }
        }

        return nil
    }

    private static func cleanedRemainder(_ substring: Substring) -> String? {
        let query = substring.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : query
    }
}

/// Asynchronous local file search combining macOS Spotlight (`mdfind`) with deterministic filesystem scanning
/// and `SearchMatcher` ranking (including Chinese Pinyin initials & syllables).
public final class LocalFileSearchService: Sendable {
    public let homeDirectory: URL

    private static let spotlightTimeoutNanoseconds: UInt64 = 2_500_000_000
    private static let maxSpotlightOutputBytes = 512 * 1024
    private static let maxFallbackScanDepth = 3
    private static let maxFallbackVisitedEntries = 4_000

    private static let ignoredPathSegments: [String] = [
        "/Library/",
        "/.Trash/",
        "/node_modules/",
        "/.git/",
        "/.build/",
        "/DerivedData/"
    ]

    private static let ignoredDirectoryNames: Set<String> = [
        "Library",
        ".Trash",
        "node_modules",
        ".git",
        ".build",
        "DerivedData"
    ]

    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isPackageKey,
        .fileSizeKey,
        .contentModificationDateKey
    ]

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    /// Searches local files matching `query`.
    /// - Parameters:
    ///   - query: The file search query (already stripped of any trigger prefix).
    ///   - roots: Optional explicit root directories. When non-nil, deterministically enumerates those roots.
    ///            When `nil`, queries Spotlight under the user's home directory and merges/falls back to
    ///            `~/Desktop`, `~/Downloads`, and `~/Documents` as needed.
    ///   - limit: Maximum number of ranked hits to return.
    public func search(
        query: String,
        roots: [URL]? = nil,
        limit: Int = 20
    ) async -> [FileSearchHit] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty, limit > 0, !Task.isCancelled else {
            return []
        }

        if let roots {
            let candidates = await scanRoots(
                roots,
                maxDepth: nil,
                maxVisitedEntries: nil
            )
            guard !Task.isCancelled else { return [] }
            return rank(candidates: candidates, query: trimmedQuery, limit: limit)
        }

        // Default mode: Spotlight search + graceful Desktop/Downloads/Documents merge/fallback
        let spotlightCandidates = await runSpotlightQuery(for: trimmedQuery)
        guard !Task.isCancelled else { return [] }

        var seenPaths = Set<String>()
        seenPaths.reserveCapacity(spotlightCandidates.count)
        var mergedCandidates: [URL] = []
        mergedCandidates.reserveCapacity(spotlightCandidates.count)

        for url in spotlightCandidates {
            let normalized = url.standardizedFileURL.path
            guard !Self.shouldIgnorePath(normalized) else { continue }
            guard seenPaths.insert(normalized).inserted else { continue }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            mergedCandidates.append(url)
        }

        let initialRanked = rank(candidates: mergedCandidates, query: trimmedQuery, limit: limit)

        // Merge recent Desktop/Downloads/Documents scan when Spotlight returned too few hits,
        // failed/timed out, or when the query is ASCII (which may match Chinese filenames via Pinyin
        // that Spotlight's literal kMDItemFSName wildcard cannot discover).
        let needsFallbackOrPinyinMerge =
            initialRanked.count < limit || Self.couldMatchChinesePinyin(trimmedQuery)

        if needsFallbackOrPinyinMerge && !Task.isCancelled {
            let fallbackRoots = ["Desktop", "Downloads", "Documents"]
                .map { homeDirectory.appendingPathComponent($0, isDirectory: true) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }

            if !fallbackRoots.isEmpty {
                let fallbackCandidates = await scanRoots(
                    fallbackRoots,
                    maxDepth: Self.maxFallbackScanDepth,
                    maxVisitedEntries: Self.maxFallbackVisitedEntries
                )
                guard !Task.isCancelled else { return [] }

                for url in fallbackCandidates {
                    let normalized = url.standardizedFileURL.path
                    guard !Self.shouldIgnorePath(normalized) else { continue }
                    guard seenPaths.insert(normalized).inserted else { continue }
                    mergedCandidates.append(url)
                }

                return rank(candidates: mergedCandidates, query: trimmedQuery, limit: limit)
            }
        }

        return initialRanked
    }

    // MARK: - Path Filtering & Formatting

    internal static func shouldIgnorePath(_ path: String) -> Bool {
        let normalized = path.hasSuffix("/") ? path : path + "/"
        for segment in ignoredPathSegments where normalized.contains(segment) {
            return true
        }
        return false
    }

    internal static func escapeSpotlightQueryValue(_ value: String) -> String {
        var escaped = ""
        escaped.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "\r", "\n", "\0":
                continue
            case "\\", "\"", "'", "*", "?":
                escaped.append("\\")
                escaped.append(ch)
            default:
                escaped.append(ch)
            }
        }
        return escaped
    }

    internal func abbreviateParentPath(for url: URL) -> String {
        let parentURL = url.deletingLastPathComponent()
        let parentPath = Self.stripTrailingSlashes(parentURL.path)
        let resolvedParentPath = Self.stripTrailingSlashes(parentURL.resolvingSymlinksInPath().path)

        let rawHome = Self.stripTrailingSlashes(homeDirectory.path)
        let resolvedHome = Self.stripTrailingSlashes(homeDirectory.resolvingSymlinksInPath().path)
        let homeCandidates = rawHome == resolvedHome ? [rawHome] : [rawHome, resolvedHome]

        for homePath in homeCandidates {
            if parentPath == homePath {
                return "~"
            }
            if parentPath.hasPrefix(homePath + "/") {
                return "~" + parentPath.dropFirst(homePath.count)
            }
            if resolvedParentPath == homePath {
                return "~"
            }
            if resolvedParentPath.hasPrefix(homePath + "/") {
                return "~" + resolvedParentPath.dropFirst(homePath.count)
            }
        }
        return parentPath
    }

    private static func stripTrailingSlashes(_ path: String) -> String {
        var result = path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func couldMatchChinesePinyin(_ query: String) -> Bool {
        let compact = query.filter { !$0.isWhitespace }
        guard !compact.isEmpty else { return false }
        return compact.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    // MARK: - Ranking

    private func rank(candidates: [URL], query: String, limit: Int) -> [FileSearchHit] {
        var hits: [FileSearchHit] = []
        hits.reserveCapacity(min(candidates.count, limit * 2))

        for url in candidates {
            if Task.isCancelled { return [] }
            guard !Self.shouldIgnorePath(url.path) else { continue }

            let displayName = url.lastPathComponent
            guard !displayName.isEmpty else { continue }

            let matchScore: Double
            let matchedOffsets: IndexSet

            if let match = SearchMatcher.match(query: query, displayName: displayName) {
                matchScore = match.score
                matchedOffsets = match.matchedCharacterOffsets
            } else if let fallback = Self.fallbackSubstringMatch(query: query, displayName: displayName) {
                matchScore = fallback.score
                matchedOffsets = fallback.offsets
            } else {
                continue
            }

            let values = try? url.resourceValues(forKeys: Self.resourceKeys)
            let isDirectory = values?.isDirectory ?? false
            let fileSizeBytes: Int64? = isDirectory ? nil : values?.fileSize.map(Int64.init)
            let modifiedAt = values?.contentModificationDate

            hits.append(
                FileSearchHit(
                    url: url,
                    displayName: displayName,
                    abbreviatedParentPath: abbreviateParentPath(for: url),
                    isDirectory: isDirectory,
                    fileSizeBytes: fileSizeBytes,
                    modifiedAt: modifiedAt,
                    score: matchScore,
                    matchedOffsets: matchedOffsets
                )
            )
        }

        hits.sort { lhs, rhs in
            if lhs.score != rhs.score {
                return lhs.score > rhs.score
            }
            let lhsDate = lhs.modifiedAt ?? .distantPast
            let rhsDate = rhs.modifiedAt ?? .distantPast
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            let nameOrder = lhs.displayName.localizedStandardCompare(rhs.displayName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.url.path < rhs.url.path
        }

        if hits.count > limit {
            return Array(hits.prefix(limit))
        }
        return hits
    }

    private static func fallbackSubstringMatch(
        query: String,
        displayName: String
    ) -> (score: Double, offsets: IndexSet)? {
        guard let range = displayName.range(
            of: query,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) else {
            return nil
        }

        let startOffset = displayName.distance(from: displayName.startIndex, to: range.lowerBound)
        let endOffset = displayName.distance(from: displayName.startIndex, to: range.upperBound)
        let offsets = startOffset < endOffset ? IndexSet(integersIn: startOffset..<endOffset) : IndexSet()
        let score: Double = startOffset == 0 ? 680.0 : max(500.0, 620.0 - Double(startOffset) * 1.5)
        return (score: score, offsets: offsets)
    }

    // MARK: - Deterministic Directory Scanning

    private func scanRoots(
        _ roots: [URL],
        maxDepth: Int?,
        maxVisitedEntries: Int?
    ) async -> [URL] {
        let cancelFlag = CancelFlag()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let urls = Self.enumerateRootsSynchronously(
                        roots,
                        maxDepth: maxDepth,
                        maxVisitedEntries: maxVisitedEntries,
                        cancelFlag: cancelFlag
                    )
                    continuation.resume(returning: urls)
                }
            }
        } onCancel: {
            cancelFlag.cancel()
        }
    }

    private static func enumerateRootsSynchronously(
        _ roots: [URL],
        maxDepth: Int?,
        maxVisitedEntries: Int?,
        cancelFlag: CancelFlag
    ) -> [URL] {
        let fileManager = FileManager.default
        let keys = Array(resourceKeys)
        var results: [URL] = []
        var seenPaths = Set<String>()
        var visitedCount = 0

        for root in roots {
            if cancelFlag.isCancelled { break }
            if let maxVisitedEntries, visitedCount >= maxVisitedEntries { break }

            let standardizedRoot = root.standardizedFileURL
            guard let enumerator = fileManager.enumerator(
                at: standardizedRoot,
                includingPropertiesForKeys: keys,
                options: [.skipsPackageDescendants]
            ) else {
                continue
            }

            while let next = enumerator.nextObject() as? URL {
                if cancelFlag.isCancelled { break }
                if let maxVisitedEntries, visitedCount >= maxVisitedEntries { break }
                visitedCount += 1

                let values = try? next.resourceValues(forKeys: resourceKeys)
                let isDirectory = values?.isDirectory ?? false

                if isDirectory && ignoredDirectoryNames.contains(next.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }

                if let maxDepth, enumerator.level >= maxDepth, isDirectory {
                    enumerator.skipDescendants()
                }

                let normalizedPath = next.standardizedFileURL.path
                if shouldIgnorePath(normalizedPath) {
                    if isDirectory {
                        enumerator.skipDescendants()
                    }
                    continue
                }

                if seenPaths.insert(normalizedPath).inserted {
                    results.append(next)
                }
            }
        }

        return results
    }

    // MARK: - Spotlight (`mdfind`) Execution

    private func runSpotlightQuery(for query: String) async -> [URL] {
        let escaped = Self.escapeSpotlightQueryValue(query)
        guard !escaped.isEmpty else { return [] }

        let predicate = "kMDItemFSName == '*\(escaped)*'cd"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["-onlyin", homeDirectory.path, predicate]
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = FileHandle.nullDevice

        let controller = SpotlightProcessController(process: process)
        let timeoutNanoseconds = Self.spotlightTimeoutNanoseconds
        let maxBytes = Self.maxSpotlightOutputBytes

        let rawData: Data = await withTaskCancellationHandler {
            let timeoutTask = Task {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                guard !Task.isCancelled else { return }
                controller.cancelAndTerminate()
            }
            defer { timeoutTask.cancel() }

            return await withCheckedContinuation { continuation in
                controller.register(continuation: continuation)
                if Task.isCancelled {
                    controller.cancelAndTerminate()
                    return
                }

                DispatchQueue.global(qos: .userInitiated).async {
                    Self.executeSpotlightProcess(
                        process: process,
                        outputPipe: outputPipe,
                        controller: controller,
                        maxBytes: maxBytes
                    )
                }
            }
        } onCancel: {
            controller.cancelAndTerminate()
        }

        guard !rawData.isEmpty, let output = String(data: rawData, encoding: .utf8) else {
            return []
        }

        return output
            .split(whereSeparator: \.isNewline)
            .compactMap { line in
                let path = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !path.isEmpty else { return nil }
                return URL(fileURLWithPath: path)
            }
    }

    private static func executeSpotlightProcess(
        process: Process,
        outputPipe: Pipe,
        controller: SpotlightProcessController,
        maxBytes: Int
    ) {
        let readHandle = outputPipe.fileHandleForReading
        defer {
            try? readHandle.close()
        }

        guard !controller.isCancelled else {
            controller.finish(with: Data())
            return
        }

        do {
            try process.run()
        } catch {
            controller.finish(with: Data())
            return
        }

        guard controller.markLaunched() else {
            controller.finish(with: Data())
            return
        }

        var collected = Data()
        var truncatedAtCap = false

        while !controller.isCancelled {
            let chunk: Data?
            do {
                chunk = try readHandle.read(upToCount: 65_536)
            } catch {
                break
            }

            guard let chunk, !chunk.isEmpty else {
                break
            }

            let remaining = maxBytes - collected.count
            if chunk.count <= remaining {
                collected.append(chunk)
            } else {
                if remaining > 0 {
                    collected.append(chunk.prefix(remaining))
                }
                truncatedAtCap = true
                if process.isRunning {
                    process.terminate()
                }
                break
            }
        }

        if truncatedAtCap {
            // Trim any partial trailing line when capped
            if let lastNewline = collected.lastIndex(of: UInt8(ascii: "\n")) {
                collected = collected.prefix(upTo: lastNewline)
            }
        }

        if !controller.isCancelled && process.isRunning {
            process.waitUntilExit()
        }

        if controller.isCancelled {
            controller.finish(with: Data())
        } else {
            controller.finish(with: collected)
        }
    }
}

// MARK: - Concurrency Helpers

private final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

private final class SpotlightProcessController: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var continuation: CheckedContinuation<Data, Never>?
    private var didComplete = false
    private var didLaunch = false
    private var cancelled = false

    init(process: Process) {
        self.process = process
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func register(continuation: CheckedContinuation<Data, Never>) {
        lock.lock()
        if didComplete {
            lock.unlock()
            continuation.resume(returning: Data())
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func markLaunched() -> Bool {
        lock.lock()
        didLaunch = true
        let shouldTerminate = cancelled && process.isRunning
        let isStillActive = !cancelled
        lock.unlock()

        if shouldTerminate {
            process.terminate()
        }
        return isStillActive
    }

    func finish(with data: Data) {
        lock.lock()
        guard !didComplete else {
            lock.unlock()
            return
        }
        didComplete = true
        let cont = continuation
        continuation = nil
        lock.unlock()

        cont?.resume(returning: data)
    }

    func cancelAndTerminate() {
        lock.lock()
        cancelled = true
        let shouldTerminate = didLaunch && process.isRunning
        let cont: CheckedContinuation<Data, Never>?
        if !didComplete {
            didComplete = true
            cont = continuation
            continuation = nil
        } else {
            cont = nil
        }
        lock.unlock()

        if shouldTerminate {
            process.terminate()
        }
        cont?.resume(returning: Data())
    }
}
