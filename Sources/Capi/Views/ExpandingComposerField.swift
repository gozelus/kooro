import AppKit
import CapiCore
import SwiftUI

/// Horizontally-compact smart pasted chip strip displayed above multiline composers
/// whenever a long URL or multi-line snippet is condensed cleanly.
struct SmartPastedChipStripView: View {
    let chips: [ComposerPastedChip]
    let surface: LauncherSurfacePalette
    var isSnapshotMode: Bool = false
    let onExpand: (ComposerPastedChip) -> Void
    let onRemove: (UUID) -> Void
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        Group {
            if isSnapshotMode {
                chipRow(surface: resolvedSurface, increaseContrast: increaseContrast)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    chipRow(surface: resolvedSurface, increaseContrast: increaseContrast)
                }
            }
        }
        .frame(height: 24.z(z))
    }

    private func chipRow(surface: LauncherSurfacePalette, increaseContrast: Bool) -> some View {
        HStack(spacing: 6.z(z)) {
            ForEach(chips) { chip in
                SmartPastedChipView(
                    chip: chip,
                    surface: surface,
                    increaseContrast: increaseContrast,
                    reduceMotion: reduceMotion,
                    isSnapshotMode: isSnapshotMode,
                    onExpand: { onExpand(chip) },
                    onRemove: { onRemove(chip.id) }
                )
                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
            }
        }
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: chips.map(\.id)
        )
    }
}

private struct SmartPastedChipView: View {
    let chip: ComposerPastedChip
    let surface: LauncherSurfacePalette
    let increaseContrast: Bool
    let reduceMotion: Bool
    let isSnapshotMode: Bool
    let onExpand: () -> Void
    let onRemove: () -> Void
    @Environment(\.capiZoom) private var z

    var body: some View {
        HStack(spacing: 4.z(z)) {
            Button(action: onExpand) {
                HStack(spacing: 5.z(z)) {
                    switch chip.kind {
                    case .url(let host, let compactPath):
                        Image(systemName: "link")
                            .font(.system(size: 10.z(z), weight: .semibold))
                            .foregroundStyle(surface.accentSky)
                            .accessibilityHidden(true)
                        Text(host)
                            .font(.system(size: 11.z(z), weight: .semibold))
                            .foregroundStyle(surface.ink)
                            .lineLimit(1)
                        if !compactPath.isEmpty {
                            Text(compactPath)
                                .font(.system(size: 10.5.z(z), weight: .regular, design: .monospaced))
                                .foregroundStyle(surface.ink2)
                                .lineLimit(1)
                        }

                    case .textSnippet(let previewTitle, let countBadge):
                        Image(systemName: "doc.text")
                            .font(.system(size: 10.z(z), weight: .semibold))
                            .foregroundStyle(surface.ink2)
                            .accessibilityHidden(true)
                        Text(previewTitle)
                            .font(.system(size: 11.z(z), weight: .medium))
                            .foregroundStyle(surface.ink)
                            .lineLimit(1)
                        Text(countBadge)
                            .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                            .foregroundStyle(surface.ink2)
                            .padding(.horizontal, 5.z(z))
                            .frame(height: 15.z(z))
                            .background {
                                Capsule()
                                    .fill(surface.wellBg)
                            }
                    }
                }
                .contentShape(Capsule())
            }
            .buttonStyle(ChipActionButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: isSnapshotMode))
            .accessibilityLabel("展开已粘贴内容")
            .capiKeyboardBinding("⌘E")

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5.z(z), weight: .bold))
                    .foregroundStyle(surface.ink2)
                    .frame(width: 20.z(z), height: 20.z(z))
                    .contentShape(Rectangle().inset(by: -4.z(z)))
            }
            .buttonStyle(ChipActionButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: isSnapshotMode))
            .accessibilityLabel("移除已粘贴内容")
            .capiKeyboardBinding("⌫")
        }
        .padding(.leading, 8.z(z))
        .padding(.trailing, 3.z(z))
        .frame(height: 23.z(z))
        .background {
            Capsule()
                .fill(surface.pillBg)
        }
        .overlay {
            if increaseContrast {
                Capsule()
                    .strokeBorder(surface.pillBorderHC, lineWidth: 1)
            }
        }
    }
}

private struct ChipActionButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    let isSnapshotMode: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion && !isSnapshotMode ? 0.96 : 1.0)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: configuration.isPressed
            )
    }
}

/// Auto-growing multiline (`1 -> maxLines`) AppKit composer supporting smooth internal scrolling
/// beyond `maxLines`, `⇧↩` newlines, full Chinese IME stability, and smart paste interception.
struct ExpandingComposerField: View {
    @Binding var text: String
    @Binding var unscaledContentHeight: CGFloat
    let placeholder: String
    let palette: FlexokiPalette
    var surfacePalette: LauncherSurfacePalette? = nil
    var fontSize: CGFloat = 15.5
    var maxLines: Int = 5
    var minRowHeight: CGFloat = 30
    var fieldIdentifier: String = "primary"
    let focusTrigger: Int
    var allowsVerticalListNavigation: Bool = true
    let isSnapshotMode: Bool
    var onInterceptPaste: ((String) -> ComposerPastedChip.PasteExtractionResult?)? = nil
    var onApplyPasteExtraction: ((ComposerPastedChip.PasteExtractionResult) -> Void)? = nil
    var onDeleteBackwardWhenEmpty: (() -> Bool)? = nil
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onReturn: (_ commandPressed: Bool) -> Void
    let onTab: (_ shiftPressed: Bool) -> Void
    let onEscape: () -> Void
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var effectiveSurface: LauncherSurfacePalette? {
        surfacePalette?.resolved(
            increaseContrast: colorSchemeContrast == .increased,
            reduceTransparency: reduceTransparency
        )
    }

    private var resolvedCaretColor: Color {
        effectiveSurface?.accentSky ?? palette.accent
    }

    private var resolvedPlaceholderColor: Color {
        effectiveSurface?.ink3 ?? palette.textSecondary
    }

    private var resolvedTextColor: Color {
        effectiveSurface?.ink ?? palette.textPrimary
    }

    private var baseSingleLineHeight: CGFloat {
        (fontSize * 1.42).rounded()
    }

    var body: some View {
        let effectiveFontSize = ((fontSize * z) * 2.0).rounded() / 2.0
        let scaledSingleLine = (effectiveFontSize * 1.42).rounded()
        let scaledContentHeight = max(scaledSingleLine, (unscaledContentHeight * z).rounded())
        let resolvedSurface = effectiveSurface

        if isSnapshotMode {
            HStack(alignment: .center, spacing: 1) {
                if text.isEmpty {
                    Rectangle()
                        .fill(resolvedCaretColor)
                        .frame(width: 1.5, height: effectiveFontSize + 3.z(z))
                    Text(placeholder)
                        .font(.system(size: effectiveFontSize, weight: .regular))
                        .tracking(-0.16 * z)
                        .foregroundStyle(resolvedPlaceholderColor)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                } else {
                    Text(text)
                        .font(.system(size: effectiveFontSize, weight: .regular))
                        .tracking(-0.16 * z)
                        .foregroundStyle(resolvedTextColor)
                        .lineSpacing((effectiveFontSize * 0.42).rounded())
                        .lineLimit(maxLines)
                        .fixedSize(horizontal: false, vertical: true)
                    Rectangle()
                        .fill(resolvedCaretColor)
                        .frame(width: 1.5, height: effectiveFontSize + 3.z(z))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: minRowHeight.z(z), alignment: .leading)
        } else {
            let verticalCenterPad = unscaledContentHeight <= baseSingleLineHeight + 0.5
                ? max(0, (minRowHeight.z(z) - scaledContentHeight) / 2.0)
                : 2.z(z)

            AppKitExpandingComposerRepresentable(
                text: $text,
                unscaledContentHeight: $unscaledContentHeight,
                placeholder: placeholder,
                textNSColor: resolvedSurface?.textNSColor ?? palette.primaryTextNSColor,
                placeholderNSColor: resolvedSurface?.placeholderNSColor ?? palette.placeholderNSColor,
                caretNSColor: .textInsertionPointColor,
                fontSize: effectiveFontSize,
                baseSingleLineHeight: baseSingleLineHeight,
                kern: -0.16 * z,
                zoomScale: z,
                maxLines: maxLines,
                fieldIdentifier: fieldIdentifier,
                focusTrigger: focusTrigger,
                allowsVerticalListNavigation: allowsVerticalListNavigation,
                onInterceptPaste: onInterceptPaste,
                onApplyPasteExtraction: onApplyPasteExtraction,
                onDeleteBackwardWhenEmpty: onDeleteBackwardWhenEmpty,
                onMoveUp: onMoveUp,
                onMoveDown: onMoveDown,
                onReturn: onReturn,
                onTab: onTab,
                onEscape: onEscape
            )
            .frame(height: scaledContentHeight)
            .padding(.vertical, verticalCenterPad)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: unscaledContentHeight
            )
        }
    }
}

private struct AppKitExpandingComposerRepresentable: NSViewRepresentable {
    @Binding var text: String
    @Binding var unscaledContentHeight: CGFloat
    let placeholder: String
    let textNSColor: NSColor
    let placeholderNSColor: NSColor
    let caretNSColor: NSColor
    let fontSize: CGFloat
    let baseSingleLineHeight: CGFloat
    let kern: CGFloat
    let zoomScale: CGFloat
    let maxLines: Int
    let fieldIdentifier: String
    let focusTrigger: Int
    let allowsVerticalListNavigation: Bool
    let onInterceptPaste: ((String) -> ComposerPastedChip.PasteExtractionResult?)?
    let onApplyPasteExtraction: ((ComposerPastedChip.PasteExtractionResult) -> Void)?
    let onDeleteBackwardWhenEmpty: (() -> Bool)?
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onReturn: (_ commandPressed: Bool) -> Void
    let onTab: (_ shiftPressed: Bool) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> CapiMultilineScrollView {
        let scrollView = CapiMultilineScrollView(
            fieldIdentifier: fieldIdentifier,
            fontSize: fontSize,
            baseSingleLineHeight: baseSingleLineHeight,
            kern: kern,
            zoomScale: zoomScale,
            maxLines: maxLines,
            textColor: textNSColor,
            placeholderColor: placeholderNSColor,
            caretColor: caretNSColor,
            placeholder: placeholder
        )
        let tv = scrollView.composerTextView
        tv.delegate = context.coordinator
        tv.onMarkedTextCommitted = { [weak coordinator = context.coordinator, weak tv] in
            guard let tv else { return }
            coordinator?.syncCommittedString(tv.string)
        }
        tv.onInterceptPaste = { [weak coordinator = context.coordinator] textView, pasted in
            coordinator?.handleInterceptedPaste(in: textView, rawPaste: pasted) ?? false
        }
        scrollView.onMoveToWindow = { [weak coordinator = context.coordinator, weak scrollView] window in
            guard let scrollView, let coordinator else { return }
            let trigger = coordinator.parent.focusTrigger
            DispatchQueue.main.async {
                coordinator.focusIfNeeded(scrollView, in: window, trigger: trigger)
            }
        }
        scrollView.onHeightChanged = { [weak coordinator = context.coordinator] nextHeight in
            coordinator?.reportLogicalHeight(nextHeight)
        }
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFontSize = fontSize
        context.coordinator.lastZoomScale = zoomScale
        tv.string = text
        tv.applyUniformTypingAttributes()
        scrollView.updateWrappedHeightIfNeeded(allowImmediateCallback: false)
        return scrollView
    }

    func updateNSView(_ nsView: CapiMultilineScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.scrollView = nsView
        nsView.inputFieldIdentifier = fieldIdentifier
        nsView.baseSingleLineHeight = baseSingleLineHeight
        nsView.zoomScale = zoomScale
        nsView.maxLines = maxLines
        nsView.onHeightChanged = { [weak coordinator = context.coordinator] nextHeight in
            coordinator?.reportLogicalHeight(nextHeight)
        }
        nsView.onMoveToWindow = { [weak coordinator = context.coordinator, weak nsView] window in
            guard let nsView, let coordinator else { return }
            let trigger = coordinator.parent.focusTrigger
            DispatchQueue.main.async {
                coordinator.focusIfNeeded(nsView, in: window, trigger: trigger)
            }
        }

        let tv = nsView.composerTextView
        tv.onMarkedTextCommitted = { [weak coordinator = context.coordinator, weak tv] in
            guard let tv else { return }
            coordinator?.syncCommittedString(tv.string)
        }
        tv.onInterceptPaste = { [weak coordinator = context.coordinator] textView, pasted in
            coordinator?.handleInterceptedPaste(in: textView, rawPaste: pasted) ?? false
        }

        let fontChanged = abs(context.coordinator.lastFontSize - fontSize) > 0.01
            || abs(context.coordinator.lastZoomScale - zoomScale) > 0.001
        let styleChanged = fontChanged
            || tv.textColor != textNSColor
            || tv.caretColor != caretNSColor
            || tv.placeholder != placeholder
            || tv.placeholderColor != placeholderNSColor
            || abs(tv.kern - kern) > 0.01

        if styleChanged {
            tv.updateStyling(
                fontSize: fontSize,
                kern: kern,
                textColor: textNSColor,
                placeholderColor: placeholderNSColor,
                caretColor: caretNSColor,
                placeholder: placeholder
            )
            context.coordinator.lastFontSize = fontSize
            context.coordinator.lastZoomScale = zoomScale
        }

        let isComposing = tv.hasMarkedText()
        if !isComposing && tv.string != text {
            tv.string = text
            tv.applyUniformTypingAttributes()
            if nsView.window?.firstResponder === tv {
                tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
            }
            nsView.updateWrappedHeightIfNeeded(allowImmediateCallback: false)
        } else if fontChanged {
            nsView.updateWrappedHeightIfNeeded(allowImmediateCallback: false)
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            if let window = nsView.window {
                let trigger = focusTrigger
                DispatchQueue.main.async { [weak coordinator = context.coordinator, weak nsView, weak window] in
                    guard let nsView, let window, let coordinator else { return }
                    coordinator.focusIfNeeded(nsView, in: window, trigger: trigger)
                }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AppKitExpandingComposerRepresentable
        weak var scrollView: CapiMultilineScrollView?
        var lastFocusTrigger: Int = -1
        var lastFontSize: CGFloat = -1
        var lastZoomScale: CGFloat = -1

        init(_ parent: AppKitExpandingComposerRepresentable) {
            self.parent = parent
        }

        func focusIfNeeded(_ scrollView: CapiMultilineScrollView, in window: NSWindow, trigger: Int) {
            guard lastFocusTrigger != trigger, window.isVisible else { return }
            lastFocusTrigger = trigger
            scrollView.claimPrimaryFocus(in: window)
        }

        func reportLogicalHeight(_ nextHeight: CGFloat) {
            guard abs(parent.unscaledContentHeight - nextHeight) > 0.5 else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if abs(self.parent.unscaledContentHeight - nextHeight) > 0.5 {
                    self.parent.unscaledContentHeight = nextHeight
                }
            }
        }

        func syncCommittedString(_ value: String) {
            if parent.text != value {
                parent.text = value
            }
            scrollView?.updateWrappedHeightIfNeeded(allowImmediateCallback: true)
        }

        func handleInterceptedPaste(in textView: CapiComposerTextView, rawPaste: String) -> Bool {
            guard let extraction = parent.onInterceptPaste?(rawPaste) else {
                return false
            }
            parent.onApplyPasteExtraction?(extraction)
            let range = textView.selectedRange()
            if !extraction.inlineRemainder.isEmpty {
                textView.insertText(extraction.inlineRemainder, replacementRange: range)
            } else if range.length > 0 {
                textView.insertText("", replacementRange: range)
            } else {
                scrollView?.updateWrappedHeightIfNeeded(allowImmediateCallback: true)
            }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? CapiComposerTextView else { return }
            tv.needsDisplay = true
            if tv.hasMarkedText() {
                scrollView?.updateWrappedHeightIfNeeded(allowImmediateCallback: true)
                return
            }
            syncCommittedString(tv.string)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }

            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                if flags.contains(.shift) || flags.contains(.option) {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    scrollView?.updateWrappedHeightIfNeeded(allowImmediateCallback: true)
                    return true
                }
                parent.onReturn(flags.contains(.command))
                return true

            case #selector(NSResponder.moveUp(_:)):
                if parent.allowsVerticalListNavigation,
                   !textView.string.contains("\n"),
                   (scrollView?.visibleLineCount ?? 1) <= 1
                {
                    parent.onMoveUp()
                    return true
                }
                return false

            case #selector(NSResponder.moveDown(_:)):
                if parent.allowsVerticalListNavigation,
                   !textView.string.contains("\n"),
                   (scrollView?.visibleLineCount ?? 1) <= 1
                {
                    parent.onMoveDown()
                    return true
                }
                return false

            case #selector(NSResponder.deleteBackward(_:)):
                let sel = textView.selectedRange()
                if textView.string.isEmpty && sel.location == 0 && sel.length == 0 {
                    if parent.onDeleteBackwardWhenEmpty?() == true {
                        return true
                    }
                }
                return false

            case #selector(NSResponder.insertTab(_:)),
                 #selector(NSResponder.insertTabIgnoringFieldEditor(_:)):
                parent.onTab(false)
                return true

            case #selector(NSResponder.insertBacktab(_:)):
                parent.onTab(true)
                return true

            case #selector(NSResponder.cancelOperation(_:)):
                parent.onEscape()
                return true

            default:
                return false
            }
        }
    }
}

/// Multiline `CapiFieldEditor` subclass supporting uniform line-height wrapping, custom placeholder drawing,
/// smart paste chip interception, and native `⌘A`/`⌘C`/`⌘V`/`⌘X`/`⌘Z`/`⇧⌘Z` shortcuts.
@MainActor
final class CapiComposerTextView: CapiFieldEditor {
    var fontSize: CGFloat = 15.5
    var kern: CGFloat = 0
    var placeholder: String = ""
    var placeholderColor: NSColor = NSColor.secondaryLabelColor
    var caretColor: NSColor = .textInsertionPointColor
    var onInterceptPaste: ((CapiComposerTextView, String) -> Bool)?

    var singleLinePixelHeight: CGFloat {
        (fontSize * 1.42).rounded()
    }

    /// Half-leading optical vertical centering offset so placeholder & typed text sit centered in `singleLinePixelHeight`.
    var opticalBaselineOffset: CGFloat {
        let resolvedFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let naturalHeight = resolvedFont.ascender - resolvedFont.descender
        return max(0, (singleLinePixelHeight - naturalHeight) * 0.5)
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureDefaults()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureDefaults()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureDefaults() {
        isFieldEditor = false
        isRichText = false
        importsGraphics = false
        drawsBackground = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        usesFindBar = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    func updateStyling(
        fontSize: CGFloat,
        kern: CGFloat,
        textColor: NSColor,
        placeholderColor: NSColor,
        caretColor: NSColor,
        placeholder: String
    ) {
        self.fontSize = fontSize
        self.kern = kern
        self.textColor = textColor
        self.placeholderColor = placeholderColor
        self.caretColor = caretColor
        self.insertionPointColor = caretColor
        self.placeholder = placeholder
        applyUniformTypingAttributes()
        needsDisplay = true
    }

    func applyUniformTypingAttributes() {
        let paragraph = NSMutableParagraphStyle()
        let lineHeight = singleLinePixelHeight
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.lineBreakMode = .byWordWrapping

        let resolvedFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let resolvedColor = textColor ?? NSColor.labelColor
        self.font = resolvedFont
        self.defaultParagraphStyle = paragraph
        self.insertionPointColor = caretColor

        let attrs: [NSAttributedString.Key: Any] = [
            .font: resolvedFont,
            .foregroundColor: resolvedColor,
            .kern: kern,
            .baselineOffset: opticalBaselineOffset,
            .paragraphStyle: paragraph
        ]
        self.typingAttributes = attrs

        if let storage = textStorage, storage.length > 0, !hasMarkedText() {
            let fullRange = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttributes(attrs, range: fullRange)
            storage.endEditing()
        }
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        needsDisplay = true
    }

    override func unmarkText() {
        super.unmarkText()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty && !hasMarkedText() && !placeholder.isEmpty else { return }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.minimumLineHeight = singleLinePixelHeight
        paragraph.maximumLineHeight = singleLinePixelHeight

        let origin = textContainerOrigin
        let availableWidth = max(0, bounds.width - origin.x * 2)
        let drawRect = NSRect(x: origin.x, y: origin.y, width: availableWidth, height: singleLinePixelHeight + 2)
        let attrPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
                .foregroundColor: placeholderColor,
                .kern: kern,
                .baselineOffset: opticalBaselineOffset,
                .paragraphStyle: paragraph
            ]
        )
        attrPlaceholder.draw(in: drawRect)
    }

    override func paste(_ sender: Any?) {
        if !hasMarkedText(),
           let pasted = NSPasteboard.general.string(forType: .string),
           onInterceptPaste?(self, pasted) == true
        {
            return
        }
        super.pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        if hasMarkedText() {
            return super.performKeyEquivalent(with: event)
        }

        let mods = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        // Never capture UI zoom shortcuts (`⌘+`, `⌘=`, `⌘-`, `⌘0`) inside text editing
        if (mods == .command && (key == "+" || key == "=" || key == "-" || key == "0"))
            || (mods == [.command, .shift] && (key == "+" || key == "="))
        {
            return false
        }

        if mods == .command {
            switch key {
            case "a":
                selectAll(nil)
                return true
            case "c":
                copy(nil)
                return true
            case "v":
                paste(nil)
                return true
            case "x":
                cut(nil)
                return true
            case "z":
                undoManager?.undo()
                return true
            default:
                break
            }
        } else if mods == [.command, .shift], key == "z" {
            undoManager?.redo()
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}

/// Borderless translucent `NSScrollView` hosting `CapiComposerTextView`, capped at `maxLines` with overlay scroll
/// and conforming to `CapiFocusableInputView` for zero-latency focus handoff and zoom auditing.
@MainActor
final class CapiMultilineScrollView: NSScrollView, CapiFocusableInputView {
    let composerTextView: CapiComposerTextView
    var inputFieldIdentifier: String?
    var baseSingleLineHeight: CGFloat
    var zoomScale: CGFloat
    var maxLines: Int
    var onMoveToWindow: ((NSWindow) -> Void)?
    var onHeightChanged: ((CGFloat) -> Void)?

    private var lastMeasuredWidth: CGFloat = -1
    private var lastReportedLogicalHeight: CGFloat = -1

    var isEmptyInput: Bool {
        composerTextView.string.isEmpty && !composerTextView.hasMarkedText()
    }

    var activeFontPointSize: CGFloat {
        composerTextView.font?.pointSize ?? 0
    }

    var backingViewForLayerAudit: NSView { self }

    var visibleLineCount: Int {
        guard let layoutManager = composerTextView.layoutManager,
              let textContainer = composerTextView.textContainer
        else {
            return 1
        }
        layoutManager.ensureLayout(for: textContainer)
        let usedH = layoutManager.usedRect(for: textContainer).height
        let lineH = max(1, composerTextView.singleLinePixelHeight)
        return max(1, Int((usedH / lineH).rounded()))
    }

    init(
        fieldIdentifier: String,
        fontSize: CGFloat,
        baseSingleLineHeight: CGFloat,
        kern: CGFloat,
        zoomScale: CGFloat,
        maxLines: Int,
        textColor: NSColor,
        placeholderColor: NSColor,
        caretColor: NSColor,
        placeholder: String
    ) {
        self.inputFieldIdentifier = fieldIdentifier
        self.baseSingleLineHeight = baseSingleLineHeight
        self.zoomScale = zoomScale
        self.maxLines = maxLines
        self.composerTextView = CapiComposerTextView(frame: NSRect(x: 0, y: 0, width: 320, height: fontSize * 1.42))

        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: fontSize * 1.42))

        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = false
        hasHorizontalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        documentView = composerTextView

        composerTextView.updateStyling(
            fontSize: fontSize,
            kern: kern,
            textColor: textColor,
            placeholderColor: placeholderColor,
            caretColor: caretColor,
            placeholder: placeholder
        )
        composerTextView.minSize = NSSize(width: 0, height: composerTextView.singleLinePixelHeight)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onMoveToWindow?(window)
        }
    }

    override func layout() {
        super.layout()
        let contentW = contentSize.width
        if contentW > 1, abs(composerTextView.frame.width - contentW) > 0.5 {
            composerTextView.setFrameSize(NSSize(width: contentW, height: composerTextView.frame.height))
            composerTextView.textContainer?.containerSize = NSSize(width: contentW, height: .greatestFiniteMagnitude)
        }
        if abs(bounds.width - lastMeasuredWidth) > 0.5 {
            lastMeasuredWidth = bounds.width
            updateWrappedHeightIfNeeded(allowImmediateCallback: false)
        }
    }

    func claimPrimaryFocus(in window: NSWindow) {
        if window.firstResponder !== composerTextView {
            window.makeFirstResponder(composerTextView)
        }
        composerTextView.insertionPointColor = composerTextView.caretColor
        if !composerTextView.hasMarkedText(), composerTextView.selectedRange().length == 0 {
            let len = (composerTextView.string as NSString).length
            composerTextView.setSelectedRange(NSRange(location: len, length: 0))
        }
        composerTextView.inputContext?.activate()
    }

    func ownsFirstResponder(_ responder: NSResponder?) -> Bool {
        responder === composerTextView
    }

    func updateWrappedHeightIfNeeded(allowImmediateCallback: Bool) {
        guard let layoutManager = composerTextView.layoutManager,
              let textContainer = composerTextView.textContainer
        else {
            return
        }
        let targetWidth = max(40, contentSize.width)
        textContainer.containerSize = NSSize(width: targetWidth, height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)

        let lineH = composerTextView.singleLinePixelHeight
        let rawUsedH = ceil(layoutManager.usedRect(for: textContainer).height)
        let minScaledH = lineH
        let maxScaledH = lineH * CGFloat(max(1, maxLines))
        let clampedScaledH = max(minScaledH, min(maxScaledH, rawUsedH))

        let shouldScroll = rawUsedH > maxScaledH + 1.0
        if hasVerticalScroller != shouldScroll {
            hasVerticalScroller = shouldScroll
        }

        let targetDocH = max(clampedScaledH, rawUsedH)
        if abs(composerTextView.frame.height - targetDocH) > 0.5
            || abs(composerTextView.frame.width - targetWidth) > 0.5
        {
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let nextSize = NSSize(width: targetWidth, height: targetDocH)
            if abs(composerTextView.frame.height - targetDocH) > 0.5 && allowImmediateCallback {
                CapiMotion.runAppKitResize(reduceMotion: reduceMotion) { [weak composerTextView] in
                    composerTextView?.animator().setFrameSize(nextSize)
                }
            } else {
                composerTextView.setFrameSize(nextSize)
            }
        }
        if shouldScroll {
            composerTextView.scrollRangeToVisible(composerTextView.selectedRange())
        }

        let nextLogicalH: CGFloat
        if rawUsedH <= minScaledH + 1.0 {
            nextLogicalH = baseSingleLineHeight
        } else {
            nextLogicalH = min(
                baseSingleLineHeight * CGFloat(max(1, maxLines)),
                (clampedScaledH / max(0.5, zoomScale)).rounded(.up)
            )
        }

        guard abs(lastReportedLogicalHeight - nextLogicalH) > 0.5 else { return }
        lastReportedLogicalHeight = nextLogicalH
        if allowImmediateCallback {
            onHeightChanged?(nextLogicalH)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, abs(self.lastReportedLogicalHeight - nextLogicalH) < 0.01 else { return }
                self.onHeightChanged?(nextLogicalH)
            }
        }
    }
}
