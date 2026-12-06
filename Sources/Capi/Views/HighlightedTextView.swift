import Foundation
import SwiftUI

/// Renders an item's title with weight + primary-over-secondary emphasis on matched character offsets
/// (avoiding decorative accent tint noise across launcher rows).
struct HighlightedTextView: View {
    let text: String
    let matchedOffsets: IndexSet
    let palette: FlexokiPalette
    var fontSize: CGFloat = 13.5
    var baseColorOverride: Color? = nil
    var matchColorOverride: Color? = nil
    @Environment(\.capiZoom) private var z
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        Group {
            if matchedOffsets.isEmpty {
                Text(text)
                    .font(.system(size: fontSize.z(z), weight: .medium))
                    .foregroundStyle(baseColorOverride ?? palette.textPrimary)
            } else {
                Text(attributedTitle)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private var attributedTitle: AttributedString {
        var result = AttributedString()
        let chars = Array(text)
        let scaledSize = fontSize.z(z)
        let hasMatches = !matchedOffsets.isEmpty
        let increaseContrast = colorSchemeContrast == .increased

        let primaryColor = baseColorOverride ?? palette.textPrimary
        let baseFont = Font.system(size: scaledSize, weight: hasMatches ? .regular : .medium)
        let matchFont = Font.system(size: scaledSize, weight: .semibold)
        let unmatchedColor: Color = {
            guard hasMatches else { return primaryColor }
            return primaryColor.opacity(increaseContrast ? 0.86 : 0.72)
        }()
        let matchColor = matchColorOverride ?? primaryColor

        var idx = 0
        while idx < chars.count {
            let isMatched = matchedOffsets.contains(idx)
            var end = idx + 1
            while end < chars.count && matchedOffsets.contains(end) == isMatched {
                end += 1
            }
            var run = AttributedString(String(chars[idx..<end]))
            run.font = isMatched ? matchFont : baseFont
            run.foregroundColor = isMatched ? matchColor : unmatchedColor
            result.append(run)
            idx = end
        }
        return result
    }
}
