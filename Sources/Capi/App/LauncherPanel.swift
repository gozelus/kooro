import AppKit
import CapiCore
import QuartzCore
import SwiftUI

/// Observable effective zoom scale owned by a floating `LauncherPanel` or `NonActivatingBannerPanel`
/// and propagated down to SwiftUI via `@Environment(\.capiZoom)` for 1:1 native vector scaling.
@Observable
@MainActor
final class PanelZoomState {
    var effectiveScale: CGFloat

    init(effectiveScale: CGFloat = 1.0) {
        self.effectiveScale = effectiveScale
    }
}

/// Top-left flipped NSView host maintaining 1:1 AppKit bounds (`bounds.size == frame.size`) so
/// SwiftUI layout, `.onHover`, text rendering, Canvas drawing, and pointer hit-testing stay razor-sharp.
@MainActor
final class FlippedZoomHostView: NSView {
    let hostingView: NSView
    let zoomState: PanelZoomState
    private(set) var logicalSize: NSSize
    private(set) var zoomScale: CGFloat = 1.0
    private var isApplyingLayout = false

    override var isFlipped: Bool { true }

    init(
        hostingView: NSView,
        zoomState: PanelZoomState = PanelZoomState(),
        logicalSize: NSSize,
        scale: CGFloat = 1.0
    ) {
        self.hostingView = hostingView
        self.zoomState = zoomState
        self.logicalSize = logicalSize
        self.zoomScale = scale
        zoomState.effectiveScale = scale
        let scaledSize = NSSize(
            width: (logicalSize.width * scale).rounded(),
            height: (logicalSize.height * scale).rounded()
        )
        super.init(frame: NSRect(origin: .zero, size: scaledSize))
        self.wantsLayer = true
        self.layer?.backgroundColor = NSColor.clear.cgColor
        self.layerContentsPlacement = .topLeft
        self.autoresizesSubviews = false

        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        addSubview(hostingView)
        applyLayout(logicalSize: logicalSize, effectiveScale: scale)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyLayout(logicalSize: NSSize, effectiveScale: CGFloat, layoutImmediately: Bool = true) {
        self.logicalSize = logicalSize
        self.zoomScale = effectiveScale
        if abs(zoomState.effectiveScale - effectiveScale) > 0.0005 {
            zoomState.effectiveScale = effectiveScale
        }
        guard !isApplyingLayout else { return }
        isApplyingLayout = true
        defer { isApplyingLayout = false }

        syncGeometryIfNeeded()
        if layoutImmediately {
            hostingView.layoutSubtreeIfNeeded()
        } else {
            needsLayout = true
            hostingView.needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        guard !isApplyingLayout else { return }
        isApplyingLayout = true
        defer { isApplyingLayout = false }

        syncGeometryIfNeeded()
    }

    private func syncGeometryIfNeeded() {
        let targetScaledSize = NSSize(
            width: (logicalSize.width * zoomScale).rounded(),
            height: (logicalSize.height * zoomScale).rounded()
        )
        let targetHostingFrame = NSRect(origin: .zero, size: targetScaledSize)
        if abs(hostingView.frame.origin.x) > 0.01
            || abs(hostingView.frame.origin.y) > 0.01
            || abs(hostingView.frame.width - targetHostingFrame.width) > 0.5
            || abs(hostingView.frame.height - targetHostingFrame.height) > 0.5
        {
            hostingView.frame = targetHostingFrame
        }
    }
}

/// Borderless active-TSM floating `NSPanel` with a custom IME-aware `CapiFieldEditor`,
/// explicit transparent `shadowGutter`, native mouse-drag repositioning, and 1:1 DPI-crisp layout.
@MainActor
final class LauncherPanel: NSPanel {
    static let launcherWidth: CGFloat = 560
    static let clipboardWidth: CGFloat = 660
    static let panelWidth: CGFloat = launcherWidth
    static let shadowGutter: CGFloat = 48

    var onResignKeyDismiss: (() -> Void)?
    var onUserDraggedCardAnchor: ((_ normalizedMidX: Double, _ normalizedTopY: Double) -> Void)?
    var allowsBodyBackgroundDrag: (() -> Bool)?

    let zoomHostView: FlippedZoomHostView
    var zoomState: PanelZoomState { zoomHostView.zoomState }
    private(set) var currentEffectiveScale: CGFloat = 1.0
    private(set) var lastContentWidth: CGFloat = LauncherPanel.launcherWidth
    private(set) var isDismissing: Bool = false
    private weak var lastPresentedScreen: NSScreen?
    private var preferredFocusIdentifier: String?
    private var visibilityGeneration: UInt64 = 0
    private var resizeGeneration: UInt64 = 0
    private var lastPresentedReduceMotion: Bool = false

    /// True when the panel is on screen and not mid-dismiss fade (`P-09`, M-R6).
    var isEffectivelyVisible: Bool {
        isVisible && !isDismissing
    }

    func syncReduceMotionPreference(_ reduceMotion: Bool) {
        lastPresentedReduceMotion = reduceMotion
    }

    private var dragCandidateActive = false
    private var isDraggingPanel = false
    private var interceptedEmptyFieldMouseDown = false
    private var dragDownScreenPoint: NSPoint = .zero
    private var dragStartWindowOrigin: NSPoint = .zero

    private lazy var capiFieldEditor: CapiFieldEditor = {
        let editor = CapiFieldEditor()
        editor.isFieldEditor = true
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.usesFindBar = false
        return editor
    }()

    init(contentView: NSView, zoomState: PanelZoomState = PanelZoomState()) {
        let gutter = Self.shadowGutter
        let initialLogicalSize = NSSize(
            width: Self.launcherWidth + gutter * 2.0,
            height: 400 + gutter * 2.0
        )
        let host = FlippedZoomHostView(
            hostingView: contentView,
            zoomState: zoomState,
            logicalSize: initialLogicalSize,
            scale: zoomState.effectiveScale
        )
        self.zoomHostView = host

        super.init(
            contentRect: NSRect(origin: .zero, size: initialLogicalSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isMovable = true
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        // T1 (.glassEffect) and T2/T3 (fallbackExteriorShadow) own exterior shadow inside `shadowGutter`.
        // Disabling WindowServer `hasShadow` prevents macOS 26 from drawing a `1pt` solid black rim
        // around the outer periphery of SwiftUI glass shadows in Dark Mode.
        self.hasShadow = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.animationBehavior = .none
        self.contentView = host
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if object is CapiNativeTextField {
            return capiFieldEditor
        }
        return super.fieldEditor(createFlag, for: object)
    }

    // MARK: - Smooth Mouse Window Dragging

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            isDraggingPanel = false
            let decision = evaluateWindowDragCandidate(with: event)
            dragCandidateActive = decision.canDrag
            interceptedEmptyFieldMouseDown = decision.interceptsMouseDown
            if dragCandidateActive {
                dragDownScreenPoint = Self.screenPoint(for: event, in: self)
                dragStartWindowOrigin = frame.origin
            }
            if interceptedEmptyFieldMouseDown {
                if !isKeyWindow {
                    makeKey()
                }
                focusPrimaryTextField(preferredIdentifier: preferredFocusIdentifier)
                return
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            if dragCandidateActive {
                let currentScreenPt = Self.screenPoint(for: event, in: self)
                let dx = currentScreenPt.x - dragDownScreenPoint.x
                let dy = currentScreenPt.y - dragDownScreenPoint.y
                if isDraggingPanel || hypot(dx, dy) >= 3.5 {
                    isDraggingPanel = true
                    let rawOrigin = NSPoint(
                        x: (dragStartWindowOrigin.x + dx).rounded(),
                        y: (dragStartWindowOrigin.y + dy).rounded()
                    )
                    let clampedOrigin = clampWindowOrigin(rawOrigin, nearScreenPoint: currentScreenPt)
                    setFrameOrigin(clampedOrigin)
                    return
                }
            }
            if interceptedEmptyFieldMouseDown {
                return
            }
            super.sendEvent(event)

        case .leftMouseUp:
            let wasDragging = isDraggingPanel
            let wasInterceptedEmptyField = interceptedEmptyFieldMouseDown
            dragCandidateActive = false
            isDraggingPanel = false
            interceptedEmptyFieldMouseDown = false
            if wasDragging {
                // Cancel any pressed row/pill state cleanly without activating taps
                if !wasInterceptedEmptyField,
                   let cancelEvent = NSEvent.mouseEvent(
                       with: .leftMouseUp,
                       location: NSPoint(x: 1, y: 1),
                       modifierFlags: event.modifierFlags,
                       timestamp: event.timestamp,
                       windowNumber: windowNumber,
                       context: nil,
                       eventNumber: event.eventNumber,
                       clickCount: 0,
                       pressure: 0
                   )
                {
                    super.sendEvent(cancelEvent)
                }
                if !wasInterceptedEmptyField,
                   !isPrimaryFieldFocused(targetIdentifier: preferredFocusIdentifier)
                {
                    focusPrimaryTextField(preferredIdentifier: preferredFocusIdentifier)
                } else if wasInterceptedEmptyField {
                    focusPrimaryTextField(preferredIdentifier: preferredFocusIdentifier)
                }
                if let anchor = normalizedCardAnchorOnCurrentScreen() {
                    onUserDraggedCardAnchor?(anchor.midX, anchor.topY)
                }
                return
            }
            if wasInterceptedEmptyField {
                focusPrimaryTextField(preferredIdentifier: preferredFocusIdentifier)
                return
            }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    private static func screenPoint(for event: NSEvent, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: event.locationInWindow)
    }

    private func evaluateWindowDragCandidate(with event: NSEvent) -> (canDrag: Bool, interceptsMouseDown: Bool) {
        let hostPoint = zoomHostView.convert(event.locationInWindow, from: nil)
        let scaledGutter = (Self.shadowGutter * currentEffectiveScale).rounded()
        let visibleCardRect = zoomHostView.bounds.insetBy(dx: scaledGutter, dy: scaledGutter)
        guard visibleCardRect.contains(hostPoint) else { return (false, false) }

        if let hitView = contentView?.hitTest(event.locationInWindow) {
            if hitView is NSScroller || hitView is NSPopUpButton {
                return (false, false)
            }
            if let multiline = Self.enclosing(CapiMultilineScrollView.self, for: hitView) {
                return multiline.isEmptyInput ? (true, true) : (false, false)
            }
            if let textView = Self.enclosing(NSTextView.self, for: hitView) {
                // Preserve native drag-selection whenever text or IME marked text is present
                if !textView.string.isEmpty || textView.hasMarkedText() {
                    return (false, false)
                }
                return (true, true)
            }
            if let field = Self.enclosing(CapiNativeTextField.self, for: hitView) {
                return field.isEmptyInput ? (true, true) : (false, false)
            }
        }

        let cardLocalY = hostPoint.y - scaledGutter
        let cardLocalX = hostPoint.x - scaledGutter
        let cardW = visibleCardRect.width
        let cardH = visibleCardRect.height

        if cardLocalY <= 60.0 * currentEffectiveScale
            || cardLocalY >= cardH - 36.0 * currentEffectiveScale
            || cardLocalX <= 14.0 * currentEffectiveScale
            || cardLocalX >= cardW - 14.0 * currentEffectiveScale
        {
            return (true, false)
        }
        return (allowsBodyBackgroundDrag?() ?? true, false)
    }

    private static func enclosing<T: NSView>(_ type: T.Type, for view: NSView) -> T? {
        var current: NSView? = view
        while let v = current {
            if let match = v as? T {
                return match
            }
            current = v.superview
        }
        return nil
    }

    private func clampWindowOrigin(_ rawOrigin: NSPoint, nearScreenPoint screenPt: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first {
            NSMakeRect($0.frame.origin.x, $0.frame.origin.y, $0.frame.width, $0.frame.height).contains(screenPt)
        }
            ?? self.screen
            ?? lastPresentedScreen
            ?? NSScreen.main
            ?? NSScreen.screens.first
        self.lastPresentedScreen = screen

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let scaledGutter = (Self.shadowGutter * currentEffectiveScale).rounded()
        let cardW = frame.width - scaledGutter * 2.0
        let minCardX = visible.minX - cardW + 80.0
        let maxCardX = visible.maxX - 80.0
        let clampedCardX = min(maxCardX, max(minCardX, rawOrigin.x + scaledGutter))

        let desiredWindowTopY = rawOrigin.y + frame.height
        let desiredCardTopY = desiredWindowTopY - scaledGutter
        let minCardTopY = visible.minY + 64.0
        let maxCardTopY = visible.maxY - 2.0
        let clampedCardTopY = min(maxCardTopY, max(minCardTopY, desiredCardTopY))

        return NSPoint(
            x: (clampedCardX - scaledGutter).rounded(),
            y: (clampedCardTopY + scaledGutter - frame.height).rounded()
        )
    }

    private func normalizedCardAnchorOnCurrentScreen() -> (midX: Double, topY: Double)? {
        let cardCenter = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first {
            NSMakeRect($0.frame.origin.x, $0.frame.origin.y, $0.frame.width, $0.frame.height).contains(cardCenter)
        }
            ?? self.screen
            ?? lastPresentedScreen
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame, visible.width > 1, visible.height > 1 else {
            return nil
        }
        self.lastPresentedScreen = screen
        let scaledGutter = (Self.shadowGutter * currentEffectiveScale).rounded()
        let visibleCardTopY = frame.maxY - scaledGutter
        let midXRatio = Double((frame.midX - visible.minX) / visible.width)
        let topYRatio = Double((visibleCardTopY - visible.minY) / visible.height)
        return (
            midX: CapiPreferences.clampNormalizedPosition(midXRatio) ?? 0.5,
            topY: CapiPreferences.clampNormalizedPosition(topYRatio) ?? 0.78
        )
    }

    /// Focuses the active `CapiFocusableInputView` (`SearchTextField` or `ExpandingComposerField`)
    /// immediately and activates its `NSTextInputContext` so typing & Chinese IME work on the first keystroke.
    func focusPrimaryTextField(preferredIdentifier: String? = nil) {
        if let preferredIdentifier {
            self.preferredFocusIdentifier = preferredIdentifier
        }
        let targetID = preferredIdentifier ?? self.preferredFocusIdentifier
        if !isKeyWindow {
            makeKey()
        }
        guard let inputView = Self.findPrimaryInputView(in: zoomHostView, matching: targetID) else { return }
        inputView.claimPrimaryFocus(in: self)
    }

    /// Updates the preferred search field identifier and hands first-responder focus to it once
    /// SwiftUI mounts the switched surface (e.g., `.launcher <-> .clipboard`).
    func syncPreferredFocusIdentifier(_ identifier: String) {
        guard preferredFocusIdentifier != identifier else { return }
        preferredFocusIdentifier = identifier
        guard isVisible else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible, self.preferredFocusIdentifier == identifier else { return }
            if !self.isPrimaryFieldFocused(targetIdentifier: identifier) {
                self.focusPrimaryTextField(preferredIdentifier: identifier)
            }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(25))
            guard let self, self.isVisible, self.preferredFocusIdentifier == identifier else { return }
            if !self.isPrimaryFieldFocused(targetIdentifier: identifier) {
                self.focusPrimaryTextField(preferredIdentifier: identifier)
            }
        }
    }

    private func isPrimaryFieldFocused(targetIdentifier: String?) -> Bool {
        guard let inputView = Self.findPrimaryInputView(in: zoomHostView, matching: targetIdentifier) else {
            return false
        }
        return inputView.ownsFirstResponder(firstResponder)
    }

    private func scheduleSummonFocusAssertion(preferredIdentifier: String?) {
        self.preferredFocusIdentifier = preferredIdentifier
        focusPrimaryTextField(preferredIdentifier: preferredIdentifier)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isVisible else { return }
            if !self.isKeyWindow {
                self.makeKey()
            }
            if !self.isPrimaryFieldFocused(targetIdentifier: preferredIdentifier) {
                self.focusPrimaryTextField(preferredIdentifier: preferredIdentifier)
            }
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(35))
            guard let self, self.isVisible else { return }
            if !self.isKeyWindow {
                self.makeKey()
            }
            if !self.isPrimaryFieldFocused(targetIdentifier: preferredIdentifier) {
                self.focusPrimaryTextField(preferredIdentifier: preferredIdentifier)
            }
        }
    }

    private static func findPrimaryInputView(
        in root: NSView,
        matching identifier: String?
    ) -> CapiFocusableInputView? {
        findInputView(in: root, requiredIdentifier: identifier)
    }

    private static func findInputView(
        in root: NSView,
        requiredIdentifier: String?
    ) -> CapiFocusableInputView? {
        if let inputView = root as? (NSView & CapiFocusableInputView),
           !inputView.isHidden,
           inputView.alphaValue > 0.01
        {
            if let requiredIdentifier {
                if inputView.inputFieldIdentifier == requiredIdentifier {
                    return inputView
                }
            } else {
                return inputView
            }
        }
        for subview in root.subviews {
            if let match = findInputView(in: subview, requiredIdentifier: requiredIdentifier) {
                return match
            }
        }
        return nil
    }

    private static func clampEffectiveScale(
        desiredScale: CGFloat,
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        visibleFrame: NSRect
    ) -> CGFloat {
        let maxW = max(0.85, (visibleFrame.width - 24.0) / max(1.0, contentWidth))
        let maxH = max(0.85, (visibleFrame.height - 32.0) / max(1.0, contentHeight))
        let clampedDesired = CGFloat(CapiPreferences.clampZoomScale(Double(desiredScale)))
        return max(0.85, min(clampedDesired, min(maxW, maxH)))
    }

    /// Positions the panel on the screen currently containing `NSEvent.mouseLocation`,
    /// restoring the user's custom dragged position when available or anchoring horizontally centered at 22% from top.
    func presentAtCursorScreen(
        width: CGFloat = LauncherPanel.launcherWidth,
        height: CGFloat,
        zoomScale: CGFloat = 1.0,
        normalizedMidX: Double? = nil,
        normalizedTopY: Double? = nil,
        reduceMotion: Bool,
        preferredFocusIdentifier: String? = nil,
        animated: Bool = true
    ) {
        visibilityGeneration &+= 1
        resizeGeneration &+= 1
        isDismissing = false
        lastPresentedReduceMotion = reduceMotion

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first {
            NSMakeRect($0.frame.origin.x, $0.frame.origin.y, $0.frame.width, $0.frame.height)
                .contains(mouseLocation)
        }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        self.lastPresentedScreen = screen

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gutter = Self.shadowGutter
        let effectiveScale = Self.clampEffectiveScale(
            desiredScale: zoomScale,
            contentWidth: width,
            contentHeight: height,
            visibleFrame: visible
        )
        let logicalW = width + gutter * 2.0
        let logicalH = height + gutter * 2.0
        let windowWidth = (logicalW * effectiveScale).rounded()
        let windowHeight = (logicalH * effectiveScale).rounded()
        let scaledGutter = (gutter * effectiveScale).rounded()
        let scaledCardWidth = windowWidth - scaledGutter * 2.0

        let desiredMidX: CGFloat = {
            if let normalizedMidX {
                return visible.minX + visible.width * CGFloat(normalizedMidX)
            }
            return visible.midX
        }()
        let minCardOriginX = visible.minX + 8.0
        let maxCardOriginX = max(minCardOriginX, visible.maxX - 8.0 - scaledCardWidth)
        let clampedCardOriginX = min(maxCardOriginX, max(minCardOriginX, (desiredMidX - scaledCardWidth / 2.0).rounded()))
        let originX = clampedCardOriginX - scaledGutter

        let visibleTopY: CGFloat = {
            if let normalizedTopY {
                let rawTop = (visible.minY + visible.height * CGFloat(normalizedTopY)).rounded()
                return min(visible.maxY - 4.0, max(visible.minY + 64.0, rawTop))
            }
            return (visible.maxY - visible.height * 0.22).rounded()
        }()
        let windowTopY = visibleTopY + scaledGutter
        let originY = max(visible.minY + 24.0 - scaledGutter, windowTopY - windowHeight)
        let targetFrame = NSRect(x: originX, y: originY, width: windowWidth, height: windowHeight)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            self.setFrame(targetFrame, display: false)
            self.zoomHostView.applyLayout(
                logicalSize: NSSize(width: logicalW, height: logicalH),
                effectiveScale: effectiveScale
            )
        }
        invalidateShadow()
        if isVisible {
            displayIfNeeded()
        }
        currentEffectiveScale = effectiveScale
        lastContentWidth = width

        let wasAlreadyVisible = isVisible
        if !animated {
            alphaValue = 1.0
            makeKeyAndOrderFront(nil)
        } else {
            if !wasAlreadyVisible {
                alphaValue = 0.0
            }
            makeKeyAndOrderFront(nil)
            // Keep alpha dissolve under Reduce Motion per §6.1 / P-10 (0.24s normal, 0.15s RM).
            let expectedGeneration = visibilityGeneration
            CapiMotion.runAppKitPresent(
                reduceMotion: reduceMotion,
                animations: {
                    self.animator().alphaValue = 1.0
                },
                completion: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.visibilityGeneration == expectedGeneration, !self.isDismissing else { return }
                        self.alphaValue = 1.0
                    }
                }
            )
        }
        scheduleSummonFocusAssertion(preferredIdentifier: preferredFocusIdentifier)
    }

    /// Positions the panel directly beneath the menu bar `NSStatusBarButton` (right/center-aligned inside `visibleFrame`)
    /// with transparent shadow gutter & DPI-crisp `FlippedZoomHostView` scaling.
    func presentAnchoredBelowStatusItem(
        statusButton: NSStatusBarButton?,
        width: CGFloat = 380,
        height: CGFloat,
        zoomScale: CGFloat = 1.0,
        reduceMotion: Bool,
        animated: Bool = true
    ) {
        visibilityGeneration &+= 1
        resizeGeneration &+= 1
        isDismissing = false
        lastPresentedReduceMotion = reduceMotion

        let anchorRect: NSRect = {
            if let button = statusButton, let buttonWindow = button.window {
                let inWindow = button.convert(button.bounds, to: nil)
                return buttonWindow.convertToScreen(inWindow)
            }
            let fallbackScreen = NSScreen.main ?? NSScreen.screens.first
            let vis = fallbackScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return NSRect(x: vis.maxX - 48, y: vis.maxY, width: 28, height: 24)
        }()

        let screen = NSScreen.screens.first {
            NSMakeRect($0.frame.origin.x, $0.frame.origin.y, $0.frame.width, $0.frame.height)
                .contains(NSPoint(x: anchorRect.midX, y: anchorRect.midY))
        }
            ?? statusButton?.window?.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
        self.lastPresentedScreen = screen

        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gutter = Self.shadowGutter
        let effectiveScale = Self.clampEffectiveScale(
            desiredScale: zoomScale,
            contentWidth: width,
            contentHeight: height,
            visibleFrame: visible
        )
        let logicalW = width + gutter * 2.0
        let logicalH = height + gutter * 2.0
        let windowWidth = (logicalW * effectiveScale).rounded()
        let windowHeight = (logicalH * effectiveScale).rounded()
        let scaledGutter = (gutter * effectiveScale).rounded()
        let scaledCardWidth = (width * effectiveScale).rounded()

        let minCardOriginX = visible.minX + 12.0
        let maxCardOriginX = max(minCardOriginX, visible.maxX - 12.0 - scaledCardWidth)
        let desiredCardOriginX = (anchorRect.midX - scaledCardWidth / 2.0).rounded()
        let clampedCardOriginX = min(maxCardOriginX, max(minCardOriginX, desiredCardOriginX))
        let originX = clampedCardOriginX - scaledGutter

        let visibleTopY = min(visible.maxY - 6.0, anchorRect.minY - 6.0).rounded()
        let windowTopY = visibleTopY + scaledGutter
        let originY = max(visible.minY + 12.0 - scaledGutter, windowTopY - windowHeight)
        let targetFrame = NSRect(x: originX, y: originY, width: windowWidth, height: windowHeight)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            self.setFrame(targetFrame, display: false)
            self.zoomHostView.applyLayout(
                logicalSize: NSSize(width: logicalW, height: logicalH),
                effectiveScale: effectiveScale
            )
        }
        invalidateShadow()
        if isVisible {
            displayIfNeeded()
        }
        currentEffectiveScale = effectiveScale
        lastContentWidth = width

        let wasAlreadyVisible = isVisible
        if !animated {
            alphaValue = 1.0
            makeKeyAndOrderFront(nil)
        } else {
            if !wasAlreadyVisible {
                alphaValue = 0.0
            }
            makeKeyAndOrderFront(nil)
            let expectedGeneration = visibilityGeneration
            CapiMotion.runAppKitPresent(
                reduceMotion: reduceMotion,
                animations: {
                    self.animator().alphaValue = 1.0
                },
                completion: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.visibilityGeneration == expectedGeneration, !self.isDismissing else { return }
                        self.alphaValue = 1.0
                    }
                }
            )
        }
        scheduleSummonFocusAssertion(preferredIdentifier: nil)
    }

    /// Updates panel dimensions keeping the visible card's top edge & horizontal center pinned across stage morphs and live zoom.
    /// Grow expands the transparent window canvas immediately so SwiftUI's `0.28s` spring card is never clipped;
    /// shrink and zoom animate smoothly via `CapiMotion.runAppKitResize` (`P-07`, `M-03`, `M-04`, `M-49`).
    func updateSizeKeepingTopCenter(
        width: CGFloat,
        height: CGFloat,
        zoomScale: CGFloat = 1.0,
        reduceMotion: Bool? = nil,
        animated: Bool = true
    ) {
        let visible = (self.screen ?? lastPresentedScreen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gutter = Self.shadowGutter
        let effectiveScale = Self.clampEffectiveScale(
            desiredScale: zoomScale,
            contentWidth: width,
            contentHeight: height,
            visibleFrame: visible
        )
        let logicalW = width + gutter * 2.0
        let logicalH = height + gutter * 2.0
        let targetWidth = (logicalW * effectiveScale).rounded()
        let targetHeight = (logicalH * effectiveScale).rounded()

        guard abs(frame.width - targetWidth) > 0.5
            || abs(frame.height - targetHeight) > 0.5
            || abs(currentEffectiveScale - effectiveScale) > 0.001
            || abs(lastContentWidth - width) > 0.5
        else {
            return
        }

        let prevScaledGutter = (gutter * currentEffectiveScale).rounded()
        let newScaledGutter = (gutter * effectiveScale).rounded()
        let visibleCardTopY = frame.maxY - prevScaledGutter
        let newTopY = visibleCardTopY + newScaledGutter
        let midX = frame.midX
        let scaledCardWidth = targetWidth - newScaledGutter * 2.0
        let desiredX: CGFloat = {
            let rawX = (midX - targetWidth / 2.0).rounded()
            guard abs(lastContentWidth - width) > 0.5 || abs(currentEffectiveScale - effectiveScale) > 0.001 else {
                return rawX
            }
            let minCardOriginX = visible.minX + 8.0
            let maxCardOriginX = max(minCardOriginX, visible.maxX - 8.0 - scaledCardWidth)
            let clampedCardX = min(maxCardOriginX, max(minCardOriginX, rawX + newScaledGutter))
            return clampedCardX - newScaledGutter
        }()
        let originY = max(visible.minY + 12.0 - newScaledGutter, newTopY - targetHeight)
        let nextFrame = NSRect(
            x: desiredX,
            y: originY,
            width: targetWidth,
            height: targetHeight
        )

        let isGrowingOrReflowingWidthOrScale =
            (targetWidth > frame.width + 0.5)
            || (targetHeight > frame.height + 0.5)
            || (abs(lastContentWidth - width) > 0.5)
            || (abs(currentEffectiveScale - effectiveScale) > 0.001)
        let effectiveRM = reduceMotion ?? (lastPresentedReduceMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)

        resizeGeneration &+= 1
        currentEffectiveScale = effectiveScale
        lastContentWidth = width

        if !animated || effectiveRM || isGrowingOrReflowingWidthOrScale {
            // Top-pinned synchronous bounds update: never animate AppKit's bottom-left window origin
            // (which causes vertical top-edge bounce). SwiftUI handles card reveal inside `shadowGutter`.
            CapiMotion.runAppKitResize(reduceMotion: true) {
                self.setFrame(nextFrame, display: true)
                self.zoomHostView.applyLayout(
                    logicalSize: NSSize(width: logicalW, height: logicalH),
                    effectiveScale: effectiveScale,
                    layoutImmediately: true
                )
            }
            invalidateShadow()
            return
        }

        // Pure vertical shrink phase (curtain from bottom): keep the transparent `NSPanel` and
        // top-aligned `zoomHostView` at the current taller bounds while SwiftUI smoothly contracts
        // `scaledCardHeight` upward (`alignment: .top`), then trim the window bounds once settled.
        let expectedResize = resizeGeneration
        let trimDelay = CapiMotion.appKitResizeDuration(reduceMotion: false) + 0.02
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(trimDelay))
            guard let self,
                  self.resizeGeneration == expectedResize,
                  self.isVisible,
                  !self.isDismissing
            else { return }
            CapiMotion.runAppKitResize(reduceMotion: true) {
                self.setFrame(nextFrame, display: false)
                self.zoomHostView.applyLayout(
                    logicalSize: NSSize(width: logicalW, height: logicalH),
                    effectiveScale: effectiveScale,
                    layoutImmediately: true
                )
            }
            self.invalidateShadow()
        }
    }

    /// Backward-compatible wrapper preserving current visible width while keeping top edge pinned.
    func updateHeightKeepingTopEdge(
        _ newHeight: CGFloat,
        zoomScale: CGFloat = 1.0,
        reduceMotion: Bool? = nil,
        animated: Bool = true
    ) {
        updateSizeKeepingTopCenter(
            width: lastContentWidth,
            height: newHeight,
            zoomScale: zoomScale,
            reduceMotion: reduceMotion,
            animated: animated
        )
    }

    /// Dismisses the panel via `CapiMotion.runAppKitDismiss` (0.18s normal / 0.12s RM) and orders out
    /// only inside the completion handler guarded by `visibilityGeneration` (`P-09`, `M-02`, `M-27`, Gate G-6).
    func dismiss(
        animated: Bool = true,
        reduceMotion: Bool? = nil
    ) {
        visibilityGeneration &+= 1
        let expectedGeneration = visibilityGeneration
        guard isVisible else {
            isDismissing = false
            orderOut(nil)
            alphaValue = 1.0
            return
        }
        if !animated {
            isDismissing = false
            orderOut(nil)
            alphaValue = 1.0
            return
        }
        isDismissing = true
        let effectiveRM = reduceMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CapiMotion.runAppKitDismiss(
            reduceMotion: effectiveRM,
            animations: {
                self.animator().alphaValue = 0.0
            },
            completion: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.visibilityGeneration == expectedGeneration else { return }
                    self.isDismissing = false
                    self.orderOut(nil)
                    self.alphaValue = 1.0
                }
            }
        )
    }
}
