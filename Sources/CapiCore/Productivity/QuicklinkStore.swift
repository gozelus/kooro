import Foundation
import os

/// A user-configurable or seeded URL quicklink supporting dynamic `{query}`, `{argument}`, and `{clipboard}` placeholders.
public struct QuicklinkItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var urlTemplate: String
    public var iconSymbol: String
    public var keywords: [String]

    public init(
        id: UUID = UUID(),
        title: String,
        urlTemplate: String,
        iconSymbol: String = "link",
        keywords: [String] = []
    ) {
        self.id = id
        self.title = title
        self.urlTemplate = urlTemplate
        self.iconSymbol = iconSymbol
        self.keywords = keywords
    }

    /// Returns `true` when `urlTemplate` expects a user-supplied `{query}` or `{argument}` value.
    public var requiresQueryArgument: Bool {
        Self.containsQueryPlaceholder(in: urlTemplate)
    }

    /// Strict RFC 3986 unreserved character set for percent-encoding query parameter values
    /// (explicitly excluding `&`, `=`, `+`, `?`, `/`, `#`, `:`, `;`, `@`, etc. from `.urlQueryAllowed`).
    private static let strictQueryValueAllowed: CharacterSet = {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?/#;:@!$'*(),[]%")
        return allowed
    }()

    /// Resolves `urlTemplate` by substituting `{query}` / `{argument}` (and Raycast `{argument ...}` variants)
    /// and `{clipboard}`, encoding values safely for URL query contexts and validating the resulting URL.
    public func resolveURL(argument: String, clipboardText: String = "") -> URL? {
        let trimmedTemplate = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTemplate.isEmpty else { return nil }

        let resolvedString: String
        if trimmedTemplate == "{clipboard}" {
            resolvedString = clipboardText.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let encodedArgument = Self.encodeQueryValue(argument)
            let encodedClipboard = Self.encodeQueryValue(clipboardText)
            resolvedString = Self.substitutePlaceholders(
                in: trimmedTemplate,
                argument: argument,
                encodedArgument: encodedArgument,
                encodedClipboard: encodedClipboard
            )
        }

        return Self.validatedURL(from: resolvedString)
    }

    // MARK: - Placeholder & URL Helpers

    static func containsQueryPlaceholder(in template: String) -> Bool {
        if template.contains("{query}") || template.contains("{argument}") {
            return true
        }
        return scanHasArgumentPlaceholder(in: template)
    }

    static func canonicalizedTemplateForDeduplication(_ template: String) -> String {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        var output = ""
        output.reserveCapacity(trimmed.count)

        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            if trimmed[index] == "{",
               let close = trimmed[index...].firstIndex(of: "}")
            {
                let token = String(trimmed[index...close])
                if token == "{query}" || token == "{argument}" || token.hasPrefix("{argument ") {
                    output.append("{query}")
                    index = trimmed.index(after: close)
                    continue
                }
            }
            output.append(trimmed[index])
            index = trimmed.index(after: index)
        }
        return output.lowercased()
    }

    private static func scanHasArgumentPlaceholder(in template: String) -> Bool {
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "{",
               let close = template[index...].firstIndex(of: "}")
            {
                let token = template[index...close]
                if token.hasPrefix("{argument ") {
                    return true
                }
                index = template.index(after: close)
            } else {
                index = template.index(after: index)
            }
        }
        return false
    }

    private static func encodeQueryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: strictQueryValueAllowed) ?? value
    }

    private static func substitutePlaceholders(
        in template: String,
        argument: String,
        encodedArgument: String,
        encodedClipboard: String
    ) -> String {
        var result = ""
        result.reserveCapacity(template.count + encodedArgument.count)

        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "{",
               let close = template[index...].firstIndex(of: "}")
            {
                let token = String(template[index...close])
                if token == "{query}" || token == "{argument}" {
                    result.append(encodedArgument)
                    index = template.index(after: close)
                    continue
                } else if token == "{clipboard}" {
                    result.append(encodedClipboard)
                    index = template.index(after: close)
                    continue
                } else if token.hasPrefix("{argument ") {
                    if !argument.isEmpty {
                        result.append(encodedArgument)
                    } else if let defaultValue = extractAttribute("default", from: token) {
                        result.append(encodeQueryValue(defaultValue))
                    }
                    index = template.index(after: close)
                    continue
                }
            }
            result.append(template[index])
            index = template.index(after: index)
        }
        return result
    }

    private static func extractAttribute(_ name: String, from token: String) -> String? {
        let prefix = "\(name)=\""
        guard let startRange = token.range(of: prefix) else { return nil }
        let valueStart = startRange.upperBound
        guard let endQuote = token[valueStart...].firstIndex(of: "\"") else { return nil }
        return String(token[valueStart..<endQuote])
    }

    private static func validatedURL(from candidate: String) -> URL? {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !trimmed.contains(where: \.isWhitespace) else { return nil }

        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme,
              isValidScheme(scheme)
        else {
            return nil
        }

        let loweredScheme = scheme.lowercased()
        if loweredScheme == "http" || loweredScheme == "https" {
            guard let host = components.host,
                  !host.isEmpty,
                  !host.hasPrefix("."),
                  !host.hasSuffix(".")
            else {
                return nil
            }
        }

        return components.url
    }

    private static func isValidScheme(_ scheme: String) -> Bool {
        guard let first = scheme.first, first.isASCII && first.isLetter else {
            return false
        }
        return scheme.allSatisfy { ch in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "+" || ch == "-" || ch == ".")
        }
    }
}

/// A ranked Quicklink search match including any inline argument extracted after a keyword prefix.
public struct QuicklinkMatch: Equatable, Sendable {
    public let item: QuicklinkItem
    public let extractedArgument: String
    public let matchedKeyword: String?
    public let score: Double
    public let searchMatch: SearchMatchResult?

    public init(
        item: QuicklinkItem,
        extractedArgument: String = "",
        matchedKeyword: String? = nil,
        score: Double = 0,
        searchMatch: SearchMatchResult? = nil
    ) {
        self.item = item
        self.extractedArgument = extractedArgument
        self.matchedKeyword = matchedKeyword
        self.score = score
        self.searchMatch = searchMatch
    }
}

/// Thread-safe, JSON-persisted Quicklink store supporting default seeding, CRUD, keyword-prefix argument extraction,
/// and title/Pinyin search via `SearchMatcher`.
public final class QuicklinkStore: Sendable {
    private struct PersistedQuicklinks: Codable {
        var items: [QuicklinkItem]
    }

    public let fileURL: URL

    private let state: OSAllocatedUnfairLock<[QuicklinkItem]>

    /// Default persistence location: `~/Library/Application Support/Kooro/quicklinks.json`.
    public static var defaultFileURL: URL {
        KooroStoragePaths.appSupportDirectory
            .appendingPathComponent("quicklinks.json", isDirectory: false)
    }

    /// Built-in quicklinks seeded only when the backing JSON file does not exist on disk yet.
    public static func makeDefaultQuicklinks() -> [QuicklinkItem] {
        [
            QuicklinkItem(
                title: "Google 搜索",
                urlTemplate: "https://www.google.com/search?q={query}",
                iconSymbol: "magnifyingglass",
                keywords: ["g"]
            ),
            QuicklinkItem(
                title: "GitHub 搜索",
                urlTemplate: "https://github.com/search?q={query}",
                iconSymbol: "chevron.left.forwardslash.chevron.right",
                keywords: ["gh"]
            ),
            QuicklinkItem(
                title: "Google 翻译",
                urlTemplate: "https://translate.google.com/?sl=auto&tl=zh-CN&text={query}&op=translate",
                iconSymbol: "character.book.closed",
                keywords: ["tr"]
            )
        ]
    }

    /// Initializes the store from `fileURL`. Seeds built-in defaults only if `fileURL` does not exist on disk yet.
    public init(fileURL: URL = QuicklinkStore.defaultFileURL) {
        self.fileURL = fileURL
        let fileExists = FileManager.default.fileExists(atPath: fileURL.path)
        let initialItems: [QuicklinkItem]
        if fileExists {
            initialItems = Self.loadItems(from: fileURL)
        } else {
            initialItems = Self.makeDefaultQuicklinks()
        }
        self.state = OSAllocatedUnfairLock(initialState: initialItems)
        if !fileExists {
            persist(initialItems)
        }
    }

    /// Thread-safe snapshot of all stored quicklinks.
    public var items: [QuicklinkItem] {
        state.withLock { $0 }
    }

    /// Looks up a quicklink by `id`.
    public func item(id: UUID) -> QuicklinkItem? {
        state.withLock { list in
            list.first { $0.id == id }
        }
    }

    /// Adds a new quicklink (or replaces an existing quicklink with the same `id`) and persists atomically.
    public func add(_ item: QuicklinkItem) {
        let snapshot: [QuicklinkItem] = state.withLock { list in
            if let existingIndex = list.firstIndex(where: { $0.id == item.id }) {
                list[existingIndex] = item
            } else {
                list.append(item)
            }
            return list
        }
        persist(snapshot)
    }

    /// Updates an existing quicklink matching `item.id` and persists atomically.
    @discardableResult
    public func update(_ item: QuicklinkItem) -> Bool {
        let snapshot: [QuicklinkItem]? = state.withLock { list in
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

    /// Deletes the quicklink with `id` and persists atomically.
    @discardableResult
    public func delete(id: UUID) -> Bool {
        let snapshot: [QuicklinkItem]? = state.withLock { list in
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

    /// Matches quicklinks against `query`.
    ///
    /// Supports:
    /// - Keyword prefix with inline argument (e.g. `"gh swift 6"` -> `GitHub 搜索` + `extractedArgument: "swift 6"`).
    /// - Exact keyword match (e.g. `"tr"` -> `Google 翻译`).
    /// - Title, Pinyin, acronym, and keyword search via `SearchMatcher.match`.
    public func matching(query: String, allowFuzzy: Bool = true) -> [QuicklinkMatch] {
        let snapshot = state.withLock { $0 }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            return snapshot.map { QuicklinkMatch(item: $0) }
        }

        let (firstToken, remainder) = Self.splitLeadingToken(trimmed)
        let loweredFirst = firstToken.lowercased()
        let loweredFull = trimmed.lowercased()

        var scoredMatches: [(index: Int, match: QuicklinkMatch)] = []
        scoredMatches.reserveCapacity(snapshot.count)

        for (idx, item) in snapshot.enumerated() {
            var best: QuicklinkMatch?

            // 1. Exact keyword prefix match (with or without inline argument)
            for rawKeyword in item.keywords {
                let normalizedKeyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !normalizedKeyword.isEmpty else { continue }
                let loweredKeyword = normalizedKeyword.lowercased()

                if loweredKeyword == loweredFirst && !remainder.isEmpty {
                    let score = 1500.0 + (item.requiresQueryArgument ? 50.0 : 0.0)
                    let candidate = QuicklinkMatch(
                        item: item,
                        extractedArgument: remainder,
                        matchedKeyword: normalizedKeyword,
                        score: score,
                        searchMatch: nil
                    )
                    if best == nil || candidate.score > best!.score {
                        best = candidate
                    }
                } else if loweredKeyword == loweredFull {
                    let score = 1400.0 + (item.requiresQueryArgument ? 20.0 : 0.0)
                    let candidate = QuicklinkMatch(
                        item: item,
                        extractedArgument: "",
                        matchedKeyword: normalizedKeyword,
                        score: score,
                        searchMatch: nil
                    )
                    if best == nil || candidate.score > best!.score {
                        best = candidate
                    }
                }
            }

            // 2. Title, Pinyin, and keyword matching via SearchMatcher
            if let searchResult = SearchMatcher.match(
                query: trimmed,
                displayName: item.title,
                alternateNames: item.keywords,
                allowFuzzy: allowFuzzy
            ) {
                let matchedKw: String?
                if searchResult.kind == .alternateName,
                   let proof = searchResult.pinyinProof,
                   item.keywords.contains(where: { $0.caseInsensitiveCompare(proof) == .orderedSame })
                {
                    matchedKw = proof
                } else {
                    matchedKw = nil
                }
                let candidate = QuicklinkMatch(
                    item: item,
                    extractedArgument: "",
                    matchedKeyword: matchedKw,
                    score: searchResult.score,
                    searchMatch: searchResult
                )
                if best == nil || candidate.score > best!.score {
                    best = candidate
                }
            }

            if let best {
                scoredMatches.append((idx, best))
            }
        }

        scoredMatches.sort { lhs, rhs in
            if lhs.match.score != rhs.match.score {
                return lhs.match.score > rhs.match.score
            }
            return lhs.index < rhs.index
        }

        return scoredMatches.map(\.match)
    }

    // MARK: - Private Helpers

    private static func splitLeadingToken(_ text: String) -> (token: String, remainder: String) {
        guard let whitespaceIndex = text.firstIndex(where: \.isWhitespace) else {
            return (text, "")
        }
        let token = String(text[..<whitespaceIndex])
        let remainder = String(text[whitespaceIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (token, remainder)
    }

    private func persist(_ items: [QuicklinkItem]) {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(PersistedQuicklinks(items: items))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Persistence errors should not crash interactive search or edits.
        }
    }

    private static func loadItems(from url: URL) -> [QuicklinkItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PersistedQuicklinks.self, from: data) {
            return decoded.items
        }
        if let decodedArray = try? decoder.decode([QuicklinkItem].self, from: data) {
            return decodedArray
        }
        return []
    }
}
