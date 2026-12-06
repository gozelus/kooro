import AppKit
import CapiCore
import SwiftUI

// MARK: - Safe Markdown Rendering Helpers (Shared by Single-Stream Cockpit)
// Note: Legacy `AgentSessionDetailView` and `CockpitMarkdownBlocksView` were retired per HIG audit A-25 / A-01.

enum CockpitMarkdown {
    @MainActor private static var inlineCache: [String: AttributedString] = [:]
    @MainActor private static var blockCache: [String: [Block]] = [:]

    private static let maxInlineCacheEntries = 512
    private static let maxBlockCacheEntries = 256

    /// Renders inline Markdown (`**bold**`, `*italic*`, `` `code` ``, `[link](url)`) safely without raw `**`.
    /// Cached on the main actor to avoid O(N) re-parsing per streaming token; falls back cleanly to plain text.
    @MainActor
    static func inlineText(_ source: String) -> Text {
        if let cached = inlineCache[source] {
            return Text(cached)
        }
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: source, options: options) {
            if inlineCache.count >= maxInlineCacheEntries {
                inlineCache.removeAll(keepingCapacity: true)
            }
            inlineCache[source] = attributed
            return Text(attributed)
        }
        return Text(source)
    }

    enum Block: Identifiable, Equatable, Sendable {
        case heading(id: Int, level: Int, text: String)
        case paragraph(id: Int, text: String)
        case bulletItem(id: Int, marker: String, text: String)
        case quote(id: Int, text: String)
        case codeBlock(id: Int, language: String?, code: String)
        case divider(id: Int)

        var id: Int {
            switch self {
            case .heading(let id, _, _),
                 .paragraph(let id, _),
                 .bulletItem(let id, _, _),
                 .quote(let id, _),
                 .codeBlock(let id, _, _),
                 .divider(let id):
                return id
            }
        }
    }

    /// Returns cached parsed Markdown blocks for `source` to prevent redundant O(N) parsing during live streaming (A-22).
    @MainActor
    static func cachedBlocks(for source: String) -> [Block] {
        if let cached = blockCache[source] {
            return cached
        }
        let parsed = parseBlocks(source)
        if blockCache.count >= maxBlockCacheEntries {
            blockCache.removeAll(keepingCapacity: true)
        }
        blockCache[source] = parsed
        return parsed
    }

    /// Parses multi-line Markdown into structured headings, paragraphs, lists, quotes, and fenced code blocks.
    static func parseBlocks(_ source: String) -> [Block] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [Block] = []
        var nextID = 0
        var paragraphBuffer: [String] = []
        var inCodeFence = false
        var codeLanguage: String?
        var codeLines: [String] = []

        func flushParagraph() {
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID, text: joined))
                nextID += 1
            }
            paragraphBuffer.removeAll(keepingCapacity: true)
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if inCodeFence {
                    let codeText = codeLines.joined(separator: "\n")
                    blocks.append(.codeBlock(id: nextID, language: codeLanguage, code: codeText))
                    nextID += 1
                    inCodeFence = false
                    codeLanguage = nil
                    codeLines.removeAll(keepingCapacity: true)
                } else {
                    flushParagraph()
                    inCodeFence = true
                    let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    codeLanguage = lang.isEmpty ? nil : lang
                }
                continue
            }

            if inCodeFence {
                codeLines.append(rawLine)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.divider(id: nextID))
                nextID += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(id: nextID, level: heading.level, text: heading.text))
                nextID += 1
                continue
            }

            if let bullet = parseListItem(trimmed) {
                flushParagraph()
                blocks.append(.bulletItem(id: nextID, marker: bullet.marker, text: bullet.text))
                nextID += 1
                continue
            }

            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushParagraph()
                let body = trimmed.count > 2
                    ? String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    : ""
                if !body.isEmpty {
                    blocks.append(.quote(id: nextID, text: body))
                    nextID += 1
                }
                continue
            }

            paragraphBuffer.append(rawLine)
        }

        if inCodeFence && !codeLines.isEmpty {
            blocks.append(.codeBlock(id: nextID, language: codeLanguage, code: codeLines.joined(separator: "\n")))
            nextID += 1
        } else {
            flushParagraph()
        }

        return blocks
    }

    private static func parseHeading(_ trimmedLine: String) -> (level: Int, text: String)? {
        var hashes = 0
        for ch in trimmedLine {
            if ch == "#" {
                hashes += 1
            } else {
                break
            }
        }
        guard (1...4).contains(hashes) else { return nil }
        let rest = String(trimmedLine.dropFirst(hashes))
        guard rest.hasPrefix(" ") else { return nil }
        let title = rest.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        return (hashes, title)
    }

    private static func parseListItem(_ trimmedLine: String) -> (marker: String, text: String)? {
        for prefix in ["- ", "* ", "• "] {
            if trimmedLine.hasPrefix(prefix) {
                let body = String(trimmedLine.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !body.isEmpty {
                    return ("•", body)
                }
            }
        }
        // Numbered list: "1. foo"
        if let dotIndex = trimmedLine.firstIndex(of: ".") {
            let numberPart = trimmedLine[..<dotIndex]
            let afterDot = trimmedLine.index(after: dotIndex)
            if !numberPart.isEmpty,
               numberPart.allSatisfy(\.isNumber),
               afterDot < trimmedLine.endIndex,
               trimmedLine[afterDot] == " "
            {
                let body = String(trimmedLine[trimmedLine.index(after: afterDot)...])
                    .trimmingCharacters(in: .whitespaces)
                if !body.isEmpty {
                    return ("\(numberPart).", body)
                }
            }
        }
        return nil
    }
}

/// Shared multi-block Markdown renderer with cached block parsing (`A-22`), concentric `SF Mono` code cards (`A-15`),
/// animated copy symbol feedback (`A-12`), and Reduce Transparency / Increase Contrast adaptation (`A-17`).
struct AssistantMarkdownView: View, Equatable {
    let markdown: String
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil
    var isSnapshotMode: Bool = false
    var compact: Bool = false
    var onCopyCode: (@MainActor @Sendable (String) -> Void)? = nil

    @State private var copiedBlockID: Int?
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    nonisolated static func == (lhs: AssistantMarkdownView, rhs: AssistantMarkdownView) -> Bool {
        lhs.markdown == rhs.markdown
            && lhs.palette.isDark == rhs.palette.isDark
            && lhs.surface?.isDark == rhs.surface?.isDark
            && lhs.isSnapshotMode == rhs.isSnapshotMode
            && lhs.compact == rhs.compact
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var resolvedSurface: LauncherSurfacePalette? {
        surface?.resolved(contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
    }

    private var resolvedPalette: FlexokiPalette {
        palette.resolved(increaseContrast: isHighContrast)
    }

    private var bodyFontSize: CGFloat { (compact ? 12 : 12.5).z(z) }
    private var headingLargeSize: CGFloat { (compact ? 12.5 : 13).z(z) }
    private var headingSmallSize: CGFloat { (compact ? 12 : 12.5).z(z) }
    private var blockSpacing: CGFloat { (compact ? 5.5 : 7).z(z) }

    private var primaryColor: Color { resolvedSurface?.ink ?? resolvedPalette.textPrimary }
    private var secondaryColor: Color { resolvedSurface?.ink2 ?? resolvedPalette.textSecondary }
    private var bulletColor: Color { secondaryColor }
    private var quoteBarColor: Color { resolvedSurface?.cardBorder ?? resolvedPalette.borderStrong }
    private var dividerColor: Color { resolvedSurface?.hairline ?? resolvedPalette.border }
    private var codeBgColor: Color {
        if reduceTransparency || isSnapshotMode {
            if let resolvedSurface {
                return resolvedSurface.contentOpaque
            }
            return resolvedPalette.ground
        }
        return resolvedSurface?.wellBg ?? resolvedPalette.ground
    }
    private var codeBorderColor: Color { resolvedSurface?.cardBorder ?? resolvedPalette.borderStrong }

    var body: some View {
        let blocks = CockpitMarkdown.cachedBlocks(for: markdown)
        VStack(alignment: .leading, spacing: blockSpacing) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let text):
                    CockpitMarkdown.inlineText(text)
                        .font(.system(size: level <= 2 ? headingLargeSize : headingSmallSize, weight: .semibold))
                        .foregroundStyle(primaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2.z(z))

                case .paragraph(_, let text):
                    CockpitMarkdown.inlineText(text)
                        .font(.system(size: bodyFontSize, weight: .regular))
                        .foregroundStyle(primaryColor)
                        .lineSpacing((compact ? 2.5 : 3.5).z(z))
                        .fixedSize(horizontal: false, vertical: true)

                case .bulletItem(_, let marker, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6.z(z)) {
                        Text(marker)
                            .font(.system(size: (marker == "•" ? 12 : 11).z(z), weight: .semibold, design: marker == "•" ? .default : .monospaced))
                            .foregroundStyle(bulletColor)
                            .frame(minWidth: (marker == "•" ? 8 : 16).z(z), alignment: .leading)

                        CockpitMarkdown.inlineText(text)
                            .font(.system(size: bodyFontSize, weight: .regular))
                            .foregroundStyle(primaryColor)
                            .lineSpacing((compact ? 2.5 : 3).z(z))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                case .quote(_, let text):
                    HStack(alignment: .top, spacing: 8.z(z)) {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(quoteBarColor)
                            .frame(width: 2.z(z))
                        CockpitMarkdown.inlineText(text)
                            .font(.system(size: (compact ? 11.5 : 12).z(z), weight: .regular))
                            .foregroundStyle(secondaryColor)
                            .lineSpacing(2.5.z(z))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2.z(z))

                case .codeBlock(let blockID, let language, let code):
                    codeBlockCard(blockID: blockID, language: language, code: code)

                case .divider:
                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 1)
                        .padding(.vertical, 2.z(z))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func codeBlockCard(blockID: Int, language: String?, code: String) -> some View {
        let isCopied = copiedBlockID == blockID
        let showHeader = (language?.isEmpty == false) || !isSnapshotMode
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 12).z(z)

        return VStack(alignment: .leading, spacing: 0) {
            if showHeader {
                HStack(spacing: 6.z(z)) {
                    Text((language?.isEmpty == false) ? (language ?? "") : "code")
                        .font(.system(size: 9.5.z(z), weight: .semibold, design: .monospaced))
                        .foregroundStyle(secondaryColor)

                    Spacer(minLength: 4.z(z))

                    if !isSnapshotMode {
                        Button {
                            copyCode(blockID: blockID, code: code)
                        } label: {
                            HStack(spacing: 3.z(z)) {
                                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 9.5.z(z), weight: .medium))
                                    .contentTransition(
                                        isSnapshotMode || reduceMotion
                                            ? .identity
                                            : .symbolEffect(.replace.downUp)
                                    )

                                Text(isCopied ? "已复制" : "复制")
                                    .font(.system(size: 9.5.z(z), weight: .medium))
                                    .id(isCopied)
                                    .transition(.opacity)
                            }
                            .foregroundStyle(isCopied ? (surface?.accentGreen ?? palette.running) : secondaryColor)
                            .padding(.horizontal, 5.z(z))
                            .frame(height: 20.z(z))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(
                            CockpitGhostButtonStyle(
                                surface: resolvedSurface ?? (palette.isDark ? .smokedDark : .frostedLight),
                                isSnapshotMode: isSnapshotMode
                            )
                        )
                        .animation(
                            CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                            value: isCopied
                        )
                        .accessibilityLabel("复制代码块")
                    }
                }
                .padding(.horizontal, 8.z(z))
                .padding(.vertical, 4.5.z(z))

                Rectangle()
                    .fill(dividerColor)
                    .frame(height: 1)
            }

            Group {
                if isSnapshotMode {
                    Text(code)
                        .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                        .foregroundStyle(primaryColor)
                        .lineSpacing(2.5.z(z))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8.z(z))
                        .padding(.vertical, 7.z(z))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(code)
                            .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                            .foregroundStyle(primaryColor)
                            .lineSpacing(2.5.z(z))
                            .fixedSize(horizontal: true, vertical: true)
                            .padding(.horizontal, 8.z(z))
                            .padding(.vertical, 7.z(z))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitConcentricNestedSurface(
            fill: codeBgColor,
            border: codeBorderColor,
            fallbackRadius: fallbackRadius,
            zoom: z
        )
    }

    private func copyCode(blockID: Int, code: String) {
        if let onCopyCode {
            onCopyCode(code)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
        }
        copiedBlockID = blockID
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if copiedBlockID == blockID {
                copiedBlockID = nil
            }
        }
    }
}
