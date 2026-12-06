import Foundation

/// Errors thrown when importing Quicklinks or Snippets from JSON payloads.
public enum ProductivityImportError: Error, Equatable, Sendable, LocalizedError {
    case invalidJSON
    case unsupportedFormat

    public var errorDescription: String? {
        switch self {
        case .invalidJSON:
            return "The provided data is not valid JSON."
        case .unsupportedFormat:
            return "Unsupported JSON structure for Quicklinks/Snippets import."
        }
    }
}

/// Summary of items added and duplicates skipped during a JSON import operation.
public struct ProductivityImportSummary: Equatable, Sendable {
    public let importedQuicklinks: Int
    public let importedSnippets: Int
    public let skippedDuplicates: Int

    public init(
        importedQuicklinks: Int,
        importedSnippets: Int,
        skippedDuplicates: Int
    ) {
        self.importedQuicklinks = importedQuicklinks
        self.importedSnippets = importedSnippets
        self.skippedDuplicates = skippedDuplicates
    }
}

/// Imports Raycast Snippets JSON arrays, Raycast Quicklinks JSON arrays, and combined
/// `{"quicklinks":[...], "snippets":[...]}` bundles into `QuicklinkStore` and `SnippetStore`
/// with normalized keyword/template/title deduplication.
public enum ProductivityImporter {
    private struct RawQuicklinkEntry: Decodable {
        let name: String?
        let title: String?
        let link: String?
        let urlTemplate: String?
        let url: String?
        let keyword: String?
        let keywords: [String]?
        let iconSymbol: String?
    }

    private struct RawSnippetEntry: Decodable {
        let name: String?
        let title: String?
        let text: String?
        let content: String?
        let keyword: String?
        let tags: [String]?
    }

    private struct RawCombinedPayload: Decodable {
        let quicklinks: [RawQuicklinkEntry]?
        let snippets: [RawSnippetEntry]?
    }

    private struct RawPolymorphicEntry: Decodable {
        let name: String?
        let title: String?
        let link: String?
        let urlTemplate: String?
        let url: String?
        let text: String?
        let content: String?
        let keyword: String?
        let keywords: [String]?
        let iconSymbol: String?
        let tags: [String]?
    }

    /// Parses `data` and imports non-duplicate quicklinks and snippets into the supplied stores.
    public static func importJSON(
        data: Data,
        intoQuicklinks quicklinks: QuicklinkStore,
        intoSnippets snippets: SnippetStore
    ) throws -> ProductivityImportSummary {
        let jsonObject: Any
        do {
            jsonObject = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw ProductivityImportError.invalidJSON
        }

        let decoder = JSONDecoder()
        var candidateQuicklinks: [QuicklinkItem] = []
        var candidateSnippets: [SnippetItem] = []

        if jsonObject is [Any] {
            let entries: [RawPolymorphicEntry]
            do {
                entries = try decoder.decode([RawPolymorphicEntry].self, from: data)
            } catch {
                throw ProductivityImportError.unsupportedFormat
            }

            for entry in entries {
                let hasLink = entry.urlTemplate != nil || entry.link != nil || entry.url != nil
                let hasText = entry.text != nil || entry.content != nil

                if hasLink {
                    if let item = makeQuicklink(
                        name: entry.name,
                        title: entry.title,
                        link: entry.link,
                        urlTemplate: entry.urlTemplate,
                        url: entry.url,
                        keyword: entry.keyword,
                        keywords: entry.keywords,
                        iconSymbol: entry.iconSymbol
                    ) {
                        candidateQuicklinks.append(item)
                    }
                } else if hasText {
                    if let item = makeSnippet(
                        name: entry.name,
                        title: entry.title,
                        text: entry.text,
                        content: entry.content,
                        keyword: entry.keyword,
                        tags: entry.tags
                    ) {
                        candidateSnippets.append(item)
                    }
                } else {
                    throw ProductivityImportError.unsupportedFormat
                }
            }
        } else if let dictionary = jsonObject as? [String: Any] {
            guard dictionary["quicklinks"] != nil || dictionary["snippets"] != nil else {
                throw ProductivityImportError.unsupportedFormat
            }

            let combined: RawCombinedPayload
            do {
                combined = try decoder.decode(RawCombinedPayload.self, from: data)
            } catch {
                throw ProductivityImportError.unsupportedFormat
            }

            for entry in combined.quicklinks ?? [] {
                if let item = makeQuicklink(
                    name: entry.name,
                    title: entry.title,
                    link: entry.link,
                    urlTemplate: entry.urlTemplate,
                    url: entry.url,
                    keyword: entry.keyword,
                    keywords: entry.keywords,
                    iconSymbol: entry.iconSymbol
                ) {
                    candidateQuicklinks.append(item)
                }
            }

            for entry in combined.snippets ?? [] {
                if let item = makeSnippet(
                    name: entry.name,
                    title: entry.title,
                    text: entry.text,
                    content: entry.content,
                    keyword: entry.keyword,
                    tags: entry.tags
                ) {
                    candidateSnippets.append(item)
                }
            }
        } else {
            throw ProductivityImportError.unsupportedFormat
        }

        return applyImport(
            candidateQuicklinks: candidateQuicklinks,
            candidateSnippets: candidateSnippets,
            intoQuicklinks: quicklinks,
            intoSnippets: snippets
        )
    }

    // MARK: - Private Construction & Deduplication

    private static func applyImport(
        candidateQuicklinks: [QuicklinkItem],
        candidateSnippets: [SnippetItem],
        intoQuicklinks quicklinkStore: QuicklinkStore,
        intoSnippets snippetStore: SnippetStore
    ) -> ProductivityImportSummary {
        var existingTemplates: Set<String> = []
        var existingQuicklinkTitles: Set<String> = []
        var existingQuicklinkKeywords: Set<String> = []

        for existing in quicklinkStore.items {
            existingTemplates.insert(QuicklinkItem.canonicalizedTemplateForDeduplication(existing.urlTemplate))
            let titleKey = normalize(existing.title)
            if !titleKey.isEmpty {
                existingQuicklinkTitles.insert(titleKey)
            }
            for kw in existing.keywords {
                let normalized = normalize(kw)
                if !normalized.isEmpty {
                    existingQuicklinkKeywords.insert(normalized)
                }
            }
        }

        var existingSnippetKeywords: Set<String> = []
        var existingSnippetTitles: Set<String> = []
        var existingSnippetContents: Set<String> = []

        for existing in snippetStore.items {
            let keywordKey = normalize(existing.keyword)
            if !keywordKey.isEmpty {
                existingSnippetKeywords.insert(keywordKey)
            }
            let titleKey = normalize(existing.title)
            if !titleKey.isEmpty {
                existingSnippetTitles.insert(titleKey)
            }
            existingSnippetContents.insert(normalize(existing.content))
        }

        var importedQuicklinks = 0
        var importedSnippets = 0
        var skippedDuplicates = 0

        for candidate in candidateQuicklinks {
            let templateKey = QuicklinkItem.canonicalizedTemplateForDeduplication(candidate.urlTemplate)
            let titleKey = normalize(candidate.title)
            let keywordKeys = candidate.keywords.map(normalize).filter { !$0.isEmpty }

            let isDuplicate = existingTemplates.contains(templateKey)
                || (!titleKey.isEmpty && existingQuicklinkTitles.contains(titleKey))
                || keywordKeys.contains(where: { existingQuicklinkKeywords.contains($0) })

            if isDuplicate {
                skippedDuplicates += 1
                continue
            }

            quicklinkStore.add(candidate)
            existingTemplates.insert(templateKey)
            if !titleKey.isEmpty {
                existingQuicklinkTitles.insert(titleKey)
            }
            for kw in keywordKeys {
                existingQuicklinkKeywords.insert(kw)
            }
            importedQuicklinks += 1
        }

        for candidate in candidateSnippets {
            let keywordKey = normalize(candidate.keyword)
            let titleKey = normalize(candidate.title)
            let contentKey = normalize(candidate.content)

            let isDuplicate = (!keywordKey.isEmpty && existingSnippetKeywords.contains(keywordKey))
                || (!titleKey.isEmpty && existingSnippetTitles.contains(titleKey))
                || (keywordKey.isEmpty && titleKey.isEmpty && existingSnippetContents.contains(contentKey))

            if isDuplicate {
                skippedDuplicates += 1
                continue
            }

            snippetStore.add(candidate)
            if !keywordKey.isEmpty {
                existingSnippetKeywords.insert(keywordKey)
            }
            if !titleKey.isEmpty {
                existingSnippetTitles.insert(titleKey)
            }
            existingSnippetContents.insert(contentKey)
            importedSnippets += 1
        }

        return ProductivityImportSummary(
            importedQuicklinks: importedQuicklinks,
            importedSnippets: importedSnippets,
            skippedDuplicates: skippedDuplicates
        )
    }

    private static func makeQuicklink(
        name: String?,
        title: String?,
        link: String?,
        urlTemplate: String?,
        url: String?,
        keyword: String?,
        keywords: [String]?,
        iconSymbol: String?
    ) -> QuicklinkItem? {
        let template = (urlTemplate ?? link ?? url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !template.isEmpty else { return nil }

        let explicitTitle = (title ?? name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle: String
        if !explicitTitle.isEmpty {
            resolvedTitle = explicitTitle
        } else if let host = URLComponents(string: template)?.host, !host.isEmpty {
            resolvedTitle = host
        } else {
            resolvedTitle = template
        }

        var mergedKeywords: [String] = []
        var seen: Set<String> = []
        let allRawKeywords = (keywords ?? []) + (keyword.map { [$0] } ?? [])
        for raw in allRawKeywords {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.lowercased()
            if !trimmed.isEmpty && seen.insert(key).inserted {
                mergedKeywords.append(trimmed)
            }
        }

        let trimmedSymbol = (iconSymbol ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let symbol = trimmedSymbol.isEmpty ? "link" : trimmedSymbol

        return QuicklinkItem(
            title: resolvedTitle,
            urlTemplate: template,
            iconSymbol: symbol,
            keywords: mergedKeywords
        )
    }

    private static func makeSnippet(
        name: String?,
        title: String?,
        text: String?,
        content: String?,
        keyword: String?,
        tags: [String]?
    ) -> SnippetItem? {
        let body = text ?? content ?? ""
        guard !body.isEmpty else { return nil }

        let resolvedKeyword = (keyword ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitTitle = (title ?? name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle: String
        if !explicitTitle.isEmpty {
            resolvedTitle = explicitTitle
        } else if !resolvedKeyword.isEmpty {
            resolvedTitle = resolvedKeyword
        } else {
            resolvedTitle = body
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? "Snippet"
        }

        var cleanedTags: [String] = []
        var seenTags: Set<String> = []
        for rawTag in tags ?? [] {
            let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.lowercased()
            if !trimmed.isEmpty && seenTags.insert(key).inserted {
                cleanedTags.append(trimmed)
            }
        }

        return SnippetItem(
            title: resolvedTitle,
            keyword: resolvedKeyword,
            content: body,
            tags: cleanedTags
        )
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
