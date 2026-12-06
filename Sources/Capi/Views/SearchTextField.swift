import AppKit
import SwiftUI

/// Common focus and geometry audit contract shared by single-line search fields and multiline composers.
@MainActor
protocol CapiFocusableInputView: AnyObject {
    var inputFieldIdentifier: String? { get }
    var isEmptyInput: Bool { get }
    var activeFontPointSize: CGFloat { get }
    var backingViewForLayerAudit: NSView { get }
    func claimPrimaryFocus(in window: NSWindow)
    func ownsFirstResponder(_ responder: NSResponder?) -> Bool
}

/// Borderless native `NSTextField` wrapper providing custom insertion caret, instant focus on summon,
/// `0ms` debounce text updates, and clean interception of Launcher/Clipboard navigation keys without beeping.
struct SearchTextField: View {
    @Binding var text: String
    let placeholder: String
    let palette: FlexokiPalette
    var surfacePalette: LauncherSurfacePalette? = nil
    var fontSize: CGFloat = 16
    var fieldIdentifier: String = "primary"
    let focusTrigger: Int
    let isSnapshotMode: Bool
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
        if let effectiveSurface {
            return effectiveSurface.accentSky
        }
        return palette.accent
    }

    private var resolvedPlaceholderColor: Color {
        effectiveSurface?.ink3 ?? palette.textSecondary
    }

    private var resolvedTextColor: Color {
        effectiveSurface?.ink ?? palette.textPrimary
    }

    var body: some View {
        let effectiveFontSize = ((fontSize * z) * 2.0).rounded() / 2.0
        let fieldHeight = (24.0 * z).rounded()
        let resolvedSurface = effectiveSurface

        if isSnapshotMode {
            // Pure SwiftUI representation used exclusively during headless ImageRenderer snapshots
            HStack(spacing: 1) {
                if text.isEmpty {
                    Rectangle()
                        .fill(resolvedCaretColor)
                        .frame(width: 1.5, height: effectiveFontSize + 3.z(z))
                    Text(placeholder)
                        .font(.system(size: effectiveFontSize, weight: .regular))
                        .tracking(-0.16 * z)
                        .foregroundStyle(resolvedPlaceholderColor)
                        .contentTransition(.opacity)
                } else {
                    Text(text)
                        .font(.system(size: effectiveFontSize, weight: .regular))
                        .tracking(-0.16 * z)
                        .foregroundStyle(resolvedTextColor)
                    Rectangle()
                        .fill(resolvedCaretColor)
                        .frame(width: 1.5, height: effectiveFontSize + 3.z(z))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            AppKitSearchFieldRepresentable(
                text: $text,
                placeholder: placeholder,
                textNSColor: resolvedSurface?.textNSColor ?? palette.primaryTextNSColor,
                placeholderNSColor: resolvedSurface?.placeholderNSColor ?? palette.placeholderNSColor,
                caretNSColor: .textInsertionPointColor,
                fontSize: effectiveFontSize,
                kern: -0.16 * z,
                fieldIdentifier: fieldIdentifier,
                focusTrigger: focusTrigger,
                onMoveUp: onMoveUp,
                onMoveDown: onMoveDown,
                onReturn: onReturn,
                onTab: onTab,
                onEscape: onEscape
            )
            .frame(height: fieldHeight)
        }
    }
}

private struct AppKitSearchFieldRepresentable: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let textNSColor: NSColor
    let placeholderNSColor: NSColor
    let caretNSColor: NSColor
    let fontSize: CGFloat
    let kern: CGFloat
    let fieldIdentifier: String
    let focusTrigger: Int
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onReturn: (_ commandPressed: Bool) -> Void
    let onTab: (_ shiftPressed: Bool) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> CapiNativeTextField {
        let field = CapiNativeTextField()
        field.identifier = NSUserInterfaceItemIdentifier(fieldIdentifier)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize, weight: .regular)
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        field.onSyncCommittedText = { [weak coordinator = context.coordinator] committed in
            coordinator?.syncCommittedString(committed)
        }
        field.onMoveToWindow = { [weak coordinator = context.coordinator, weak field] window in
            guard let field, let coordinator else { return }
            let trigger = coordinator.parent.focusTrigger
            let caret = coordinator.parent.caretNSColor
            DispatchQueue.main.async {
                coordinator.focusIfNeeded(field, in: window, trigger: trigger, caretNSColor: caret)
            }
        }
        applyPalette(to: field, coordinator: context.coordinator, force: true)
        context.coordinator.lastFontSize = fontSize
        field.stringValue = text
        return field
    }

    func updateNSView(_ nsView: CapiNativeTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.identifier?.rawValue != fieldIdentifier {
            nsView.identifier = NSUserInterfaceItemIdentifier(fieldIdentifier)
        }
        nsView.onSyncCommittedText = { [weak coordinator = context.coordinator] committed in
            coordinator?.syncCommittedString(committed)
        }
        nsView.onMoveToWindow = { [weak coordinator = context.coordinator, weak nsView] window in
            guard let nsView, let coordinator else { return }
            let trigger = coordinator.parent.focusTrigger
            let caret = coordinator.parent.caretNSColor
            DispatchQueue.main.async {
                coordinator.focusIfNeeded(nsView, in: window, trigger: trigger, caretNSColor: caret)
            }
        }

        if abs(context.coordinator.lastFontSize - fontSize) > 0.01 {
            let newFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
            nsView.font = newFont
            if let activeEditor = nsView.currentEditor() as? NSTextView {
                activeEditor.font = newFont
            }
        }
        applyPalette(to: nsView, coordinator: context.coordinator, force: false)
        context.coordinator.lastFontSize = fontSize

        let editor = nsView.currentEditor() as? NSTextView
        let isComposing = editor?.hasMarkedText() == true
        if let capiEditor = editor as? CapiFieldEditor {
            capiEditor.onMarkedTextCommitted = { [weak nsView, weak coordinator = context.coordinator] in
                guard let nsView else { return }
                coordinator?.syncCommittedString(nsView.stringValue)
            }
        }

        if !isComposing && nsView.stringValue != text {
            nsView.stringValue = text
        }

        if context.coordinator.lastFocusTrigger != focusTrigger {
            if let window = nsView.window {
                let trigger = focusTrigger
                let caret = caretNSColor
                DispatchQueue.main.async { [weak coordinator = context.coordinator, weak nsView, weak window] in
                    guard let nsView, let window, let coordinator else { return }
                    coordinator.focusIfNeeded(nsView, in: window, trigger: trigger, caretNSColor: caret)
                }
            }
        } else if !isComposing,
                  let editor,
                  editor.insertionPointColor != caretNSColor
        {
            editor.insertionPointColor = caretNSColor
        }
    }

    private func applyPalette(
        to field: CapiNativeTextField,
        coordinator: Coordinator,
        force: Bool
    ) {
        if force || coordinator.lastTextColor != textNSColor {
            field.textColor = textNSColor
            coordinator.lastTextColor = textNSColor
        }
        if force || coordinator.lastCaretColor != caretNSColor {
            field.caretColor = caretNSColor
            coordinator.lastCaretColor = caretNSColor
        }
        let needsPlaceholderUpdate = force
            || coordinator.lastPlaceholder != placeholder
            || coordinator.lastPlaceholderColor != placeholderNSColor
            || abs(coordinator.lastFontSize - fontSize) > 0.01
        if needsPlaceholderUpdate {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            field.placeholderAttributedString = NSAttributedString(
                string: placeholder,
                attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize, weight: .regular),
                    .foregroundColor: placeholderNSColor,
                    .kern: kern,
                    .paragraphStyle: paragraph
                ]
            )
            coordinator.lastPlaceholder = placeholder
            coordinator.lastPlaceholderColor = placeholderNSColor
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AppKitSearchFieldRepresentable
        var lastFocusTrigger: Int = -1
        var lastFontSize: CGFloat = -1
        var lastPlaceholder: String = ""
        var lastTextColor: NSColor?
        var lastPlaceholderColor: NSColor?
        var lastCaretColor: NSColor?

        init(_ parent: AppKitSearchFieldRepresentable) {
            self.parent = parent
        }

        func focusIfNeeded(
            _ field: CapiNativeTextField,
            in window: NSWindow,
            trigger: Int,
            caretNSColor: NSColor
        ) {
            guard lastFocusTrigger != trigger, window.isVisible else { return }
            lastFocusTrigger = trigger
            let existingEditor = field.currentEditor() as? NSTextView
            if existingEditor == nil || window.firstResponder !== existingEditor {
                window.makeFirstResponder(field)
            }
            if let editor = field.currentEditor() as? NSTextView {
                editor.insertionPointColor = caretNSColor
                if !editor.hasMarkedText() {
                    editor.selectedRange = NSRange(location: field.stringValue.utf16.count, length: 0)
                }
                editor.inputContext?.activate()
            }
        }

        func syncCommittedString(_ value: String) {
            if parent.text != value {
                parent.text = value
            }
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() {
                // Preserve marked composition text inside AppKit/IME until committed
                return
            }
            syncCommittedString(field.stringValue)
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            // Respect active IME composition (e.g., Chinese Pinyin input candidate window)
            if textView.hasMarkedText() {
                return false
            }

            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveUp()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveDown()
                return true
            case #selector(NSResponder.insertNewline(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                parent.onReturn(flags.contains(.command))
                return true
            case #selector(NSResponder.insertTab(_:)):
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

/// Custom window field editor that notifies `CapiNativeTextField` immediately whenever IME
/// commits or unmarks composition text (including Shift raw-ASCII commit or Return commit).
@MainActor
class CapiFieldEditor: NSTextView {
    var onMarkedTextCommitted: (() -> Void)?

    override func unmarkText() {
        super.unmarkText()
        if !hasMarkedText() {
            onMarkedTextCommitted?()
        }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        super.insertText(string, replacementRange: replacementRange)
        if !hasMarkedText() {
            onMarkedTextCommitted?()
        }
    }
}

/// Vertically centers single-line field text & editor rect inside tall borderless `NSTextField` frames.
final class CapiCenteredTextFieldCell: NSTextFieldCell {
    private func verticallyCenteredRect(for rect: NSRect) -> NSRect {
        let cellHeight = cellSize(forBounds: rect).height
        let deltaY = max(0, ((rect.height - cellHeight) * 0.5).rounded())
        return NSRect(
            x: rect.origin.x,
            y: rect.origin.y + deltaY,
            width: rect.width,
            height: max(cellHeight, rect.height - deltaY)
        )
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        super.drawingRect(forBounds: verticallyCenteredRect(for: rect))
    }

    override func titleRect(forBounds rect: NSRect) -> NSRect {
        verticallyCenteredRect(for: rect)
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(
            withFrame: verticallyCenteredRect(for: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            event: event
        )
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        super.select(
            withFrame: verticallyCenteredRect(for: rect),
            in: controlView,
            editor: textObj,
            delegate: delegate,
            start: selStart,
            length: selLength
        )
    }
}

/// Subclass ensuring custom caret color is applied on focus and standard editing shortcuts
/// (`⌘A`, `⌘C`, `⌘V`, `⌘X`, `⌘Z`, `⇧⌘Z`) work reliably without disturbing active IME composition.
final class CapiNativeTextField: NSTextField, CapiFocusableInputView {
    override class var cellClass: AnyClass? {
        get { CapiCenteredTextFieldCell.self }
        set {}
    }

    var caretColor: NSColor = .textInsertionPointColor
    var onSyncCommittedText: ((String) -> Void)?
    var onMoveToWindow: ((NSWindow) -> Void)?

    var inputFieldIdentifier: String? { identifier?.rawValue }

    var isEmptyInput: Bool {
        stringValue.isEmpty && (currentEditor() as? NSTextView)?.hasMarkedText() != true
    }

    var activeFontPointSize: CGFloat { font?.pointSize ?? 0 }

    var backingViewForLayerAudit: NSView { self }

    func claimPrimaryFocus(in window: NSWindow) {
        let existingEditor = currentEditor() as? NSTextView
        if existingEditor == nil || window.firstResponder !== existingEditor {
            window.makeFirstResponder(self)
        }
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = caretColor
            if !editor.hasMarkedText() {
                editor.selectedRange = NSRange(location: stringValue.utf16.count, length: 0)
            }
            editor.inputContext?.activate()
        }
    }

    func ownsFirstResponder(_ responder: NSResponder?) -> Bool {
        guard let editor = responder as? NSTextView else { return false }
        return currentEditor() === editor
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onMoveToWindow?(window)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = caretColor
            if let capiEditor = editor as? CapiFieldEditor {
                capiEditor.onMarkedTextCommitted = { [weak self] in
                    guard let self else { return }
                    self.onSyncCommittedText?(self.stringValue)
                }
            }
        }
        return result
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              let editor = currentEditor(),
              window?.firstResponder === editor
        else {
            return super.performKeyEquivalent(with: event)
        }

        if let textView = editor as? NSTextView, textView.hasMarkedText() {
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
                editor.selectAll(nil)
                return true
            case "c":
                editor.copy(nil)
                return true
            case "v":
                editor.paste(nil)
                return true
            case "x":
                editor.cut(nil)
                return true
            case "z":
                editor.undoManager?.undo()
                return true
            default:
                break
            }
        } else if mods == [.command, .shift], key == "z" {
            editor.undoManager?.redo()
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}
