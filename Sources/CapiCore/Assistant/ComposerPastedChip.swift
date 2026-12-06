import Foundation

/// Compact visual representation of a pasted long URL or large multi-line text snippet
/// kept as raw full text for submission while keeping the composer input clean.
public struct ComposerPastedChip: Identifiable, Equatable, Hashable, Sendable {
    public enum Kind: Equatable, Hashable, Sendable {
        case url(host: String, compactPath: String)
        case textSnippet(previewTitle: String, countBadge: String)
    }

    public let id: UUID
    public let kind: Kind
    public let rawText: String

    public init(id: UUID = UUID(), kind: Kind, rawText: String) {
        self.id = id
        self.kind = kind
        self.rawText = rawText
    }

    public struct PasteExtractionResult: Equatable, Sendable {
        public let chips: [ComposerPastedChip]
        public let inlineRemainder: String

        public init(chips: [ComposerPastedChip], inlineRemainder: String) {
            self.chips = chips
            self.inlineRemainder = inlineRemainder
        }
    }

    /// Evaluates pasted text and collapses long URLs (`> 56` chars) or bulky text/code snippets
    /// (`>= 180` chars or `>= 4` lines) into smart chips; short inline text returns `nil`.
    public static func evaluatePaste(_ rawPaste: String) -> PasteExtractionResult? {
        guard !rawPaste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let urlMatches = extractLongURLs(in: rawPaste)
        if !urlMatches.isEmpty {
            let mutable = NSMutableString(string: rawPaste)
            for match in urlMatches.reversed() {
                mutable.replaceCharacters(in: match.range, with: " ")
            }
            let remainderRaw = (mutable as String)
                .components(separatedBy: .newlines)
                .map { line in
                    line.split(omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
                        .joined(separator: " ")
                }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let remainderLines = remainderRaw.components(separatedBy: .newlines)
            if remainderRaw.count < 180 && remainderLines.count < 4 {
                return PasteExtractionResult(
                    chips: urlMatches.map(\.chip),
                    inlineRemainder: remainderRaw
                )
            }
        }

        let lines = rawPaste.components(separatedBy: .newlines)
        if rawPaste.count >= 180 || lines.count >= 4 {
            let firstLine = lines
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { !$0.isEmpty }) ?? "粘贴文本"
            let previewTitle = firstLine.count > 26
                ? String(firstLine.prefix(26)) + "…"
                : firstLine
            let countBadge = lines.count >= 2 ? "\(lines.count) 行" : "\(rawPaste.count) 字"
            let chip = ComposerPastedChip(
                kind: .textSnippet(previewTitle: previewTitle, countBadge: countBadge),
                rawText: rawPaste
            )
            return PasteExtractionResult(chips: [chip], inlineRemainder: "")
        }

        return nil
    }

    /// Combines attached chips' full raw contents with typed inline instructions into a single prompt.
    public static func composePrompt(chips: [ComposerPastedChip], text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chips.isEmpty else { return trimmed }
        let chipBlock = chips.map(\.rawText).joined(separator: "\n\n")
        if trimmed.isEmpty {
            return chipBlock
        }
        return "\(trimmed)\n\n\(chipBlock)"
    }

    // MARK: - URL Extraction

    private static let linkDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    private static func extractLongURLs(in text: String) -> [(range: NSRange, chip: ComposerPastedChip)] {
        guard let detector = linkDetector else { return [] }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var results: [(range: NSRange, chip: ComposerPastedChip)] = []

        detector.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
            guard let match, match.range.length > 0 else { return }
            let token = nsText.substring(with: match.range)
            guard token.count > 56,
                  let components = URLComponents(string: token),
                  let scheme = components.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let rawHost = components.host,
                  !rawHost.isEmpty
            else {
                return
            }

            let host = rawHost.lowercased().hasPrefix("www.")
                ? String(rawHost.dropFirst(4))
                : rawHost
            let compactPath = makeCompactPath(from: components)
            let chip = ComposerPastedChip(
                kind: .url(host: host, compactPath: compactPath),
                rawText: token
            )
            results.append((range: match.range, chip: chip))
        }

        return results
    }

    private static func makeCompactPath(from components: URLComponents) -> String {
        let rawPath = components.path
        let candidate: String
        if rawPath.count < 10, let query = components.query, !query.isEmpty {
            candidate = "\(rawPath)?\(query)"
        } else {
            candidate = rawPath
        }
        if candidate.count > 28 {
            return String(candidate.prefix(27)) + "…"
        }
        return candidate
    }
}
