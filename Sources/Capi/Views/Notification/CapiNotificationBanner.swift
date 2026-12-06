import AppKit
import CapiCore
import QuartzCore
import SwiftUI

/// Payload displayed by Capi's native Liquid Glass Notification HUD.
struct CapiBannerNotification: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable, Equatable {
        case agentDone
        case agentApproval
        case meetingReady
        case todoReminder
        case updateReady
        case info
    }

    let id: String
    let title: String
    let body: String
    let kind: Kind
    let categoryIdentifier: String
    let primaryActionTitle: String
    let secondaryActionTitle: String?
    let userInfo: [String: String]
}

/// Top-right Liquid Glass notification HUD (`356pt` wide, `CapiRadius.banner` corners)
/// matching Capi's Launcher and Cockpit visual system without stealing focus from active apps.
struct CapiNotificationBannerView: View {
    let notification: CapiBannerNotification
    let surface: LauncherSurfacePalette
    var materialStyle: MaterialStyle = .liquidGlass
    var isSnapshotMode: Bool = false
    var gutter: CGFloat = 32
    var zoomState: PanelZoomState? = nil
    var usesExternalGlassHost: Bool = false
    var onPrimaryAction: () -> Void = {}
    var onSecondaryAction: () -> Void = {}
    var onDismiss: () -> Void = {}
    var onHoverChanged: (Bool) -> Void = { _ in }

    static let bannerWidth: CGFloat = 356

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var isDismissHovered: Bool = false
    @State private var mascotHopOffset: CGFloat = 0

    private var mascotRig: MascotRig {
        switch notification.kind {
        case .agentDone, .updateReady:
            return MascotRig(
                yaw: 0.24,
                pitch: 0.08,
                roll: -0.05,
                happy: 0.85
            )
        case .agentApproval:
            return MascotRig(
                yaw: 0.36,
                pitch: 0.16,
                roll: 0.08,
                eyeWide: 0.65
            )
        case .meetingReady, .todoReminder, .info:
            return .resting
        }
    }

    private func badgeSpec(for resolvedSurface: LauncherSurfacePalette) -> (symbol: String, color: Color, foreground: Color) {
        switch notification.kind {
        case .agentDone:
            return ("checkmark", resolvedSurface.accentGreen, .white)
        case .agentApproval:
            return ("exclamationmark", resolvedSurface.accentAmber, Color.black.opacity(0.85))
        case .meetingReady:
            return ("waveform", resolvedSurface.accentSky, .white)
        case .todoReminder:
            return ("bell.fill", resolvedSurface.accentAmber, Color.black.opacity(0.85))
        case .updateReady:
            return ("arrow.down", resolvedSurface.accentSky, .white)
        case .info:
            return ("sparkles", resolvedSurface.accentSky, .white)
        }
    }

    var body: some View {
        let increaseContrast = (colorSchemeContrast == .increased)
        let resolvedSurface = surface.resolved(
            contrast: colorSchemeContrast,
            reduceTransparency: reduceTransparency
        )
        let resolvedGutter = (isSnapshotMode || usesExternalGlassHost) ? 0 : gutter
        let badge = badgeSpec(for: resolvedSurface)
        let scale: CGFloat = isSnapshotMode ? 1.0 : (zoomState?.effectiveScale ?? 1.0)
        let scaledGutter = (resolvedGutter * scale).rounded()
        let scaledBannerWidth = (Self.bannerWidth * scale).rounded()
        let scaledCorner = CapiRadius.banner.z(scale)

        let cardBody = HStack(alignment: .center, spacing: 11.z(scale)) {
            ZStack(alignment: .bottomTrailing) {
                TitaniumMascotView(size: 32, radius: 11.4, rig: mascotRig)
                    .offset(y: mascotHopOffset.z(scale))

                Image(systemName: badge.symbol)
                    .font(.system(size: 8.5.z(scale), weight: .semibold))
                    .foregroundStyle(badge.foreground)
                    .symbolEffect(
                        .bounce,
                        value: (reduceMotion || isSnapshotMode) ? "" : notification.id
                    )
                    .frame(width: 15.z(scale), height: 15.z(scale))
                    .background {
                        Circle()
                            .fill(badge.color)
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(resolvedSurface.panelOpaqueFallback, lineWidth: 1.5.z(scale))
                    }
                    .offset(x: 2.5.z(scale), y: 2.5.z(scale))
            }
            .frame(width: 34.z(scale), height: 34.z(scale))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2.z(scale)) {
                Text(notification.title)
                    .font(.system(size: 13.z(scale), weight: .semibold))
                    .foregroundStyle(usesExternalGlassHost ? AnyShapeStyle(.primary) : AnyShapeStyle(resolvedSurface.ink))
                    .lineLimit(1)

                Text(notification.body)
                    .font(.system(size: 11.5.z(scale), weight: .regular))
                    .foregroundStyle(
                        usesExternalGlassHost
                            ? (increaseContrast ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            : AnyShapeStyle(resolvedSurface.ink2)
                    )
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6.z(scale)) {
                if let secondary = notification.secondaryActionTitle, !secondary.isEmpty {
                    Button {
                        onSecondaryAction()
                    } label: {
                        Text(secondary)
                            .font(.system(size: 11.z(scale), weight: .medium))
                    }
                    .capiGlassPillButton(
                        prominent: false,
                        shape: .capsule,
                        reduceMotion: reduceMotion,
                        isSnapshotMode: isSnapshotMode
                    )
                }

                Button {
                    onPrimaryAction()
                } label: {
                    Text(notification.primaryActionTitle)
                        .font(.system(size: 11.z(scale), weight: .semibold))
                }
                .capiGlassPillButton(
                    prominent: true,
                    shape: .capsule,
                    tintKind: .accent,
                    reduceMotion: reduceMotion,
                    isSnapshotMode: isSnapshotMode
                )

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5.z(scale), weight: .semibold))
                        .foregroundStyle(isDismissHovered ? resolvedSurface.ink : resolvedSurface.ink2)
                        .frame(width: 24.z(scale), height: 24.z(scale))
                        .background {
                            Circle()
                                .fill(isDismissHovered ? resolvedSurface.hoverBg : .clear)
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    isDismissHovered = hovering
                }
                .animation(
                    CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                    value: isDismissHovered
                )
                .help("关闭通知")
                .accessibilityLabel("关闭通知")
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 13.z(scale))
        .padding(.vertical, 11.z(scale))
        .frame(width: scaledBannerWidth)

        bannerContainer(
            content: cardBody,
            resolvedSurface: resolvedSurface,
            scaledCorner: scaledCorner,
            resolvedGutter: resolvedGutter,
            increaseContrast: increaseContrast
        )
        .contentShape(RoundedRectangle(cornerRadius: scaledCorner, style: .continuous))
        .onTapGesture {
            onPrimaryAction()
        }
        .onHover { hovering in
            onHoverChanged(hovering)
        }
        .padding(scaledGutter)
        .environment(\.capiZoom, scale)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(notification.title)，\(notification.body)")
        .onAppear {
            guard notification.kind == .agentDone, !reduceMotion, !isSnapshotMode else { return }
            mascotHopOffset = -3.5
            if let anim = CapiMotion.emphasized(reduceMotion: false, isSnapshot: false) {
                withAnimation(anim) {
                    mascotHopOffset = 0
                }
            } else {
                mascotHopOffset = 0
            }
        }
    }

    @ViewBuilder
    private func bannerContainer<Content: View>(
        content: Content,
        resolvedSurface: LauncherSurfacePalette,
        scaledCorner: CGFloat,
        resolvedGutter: CGFloat,
        increaseContrast: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: scaledCorner, style: .continuous)

        if usesExternalGlassHost {
            // AppKit `NSGlassEffectView` already provides the single T1 Liquid Glass shell (Gate G-11).
            content
                .overlay {
                    if increaseContrast {
                        shape
                            .strokeBorder(resolvedSurface.cardBorderHC, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .capiContainerShape(cornerRadius: scaledCorner)
        } else if isSnapshotMode {
            // Deterministic opaque snapshot surface (N-01, N-02, §3.5) with crisp legibility in both polarities.
            content
                .background {
                    shape
                        .fill(resolvedSurface.panelOpaqueFallback)
                        .allowsHitTesting(false)
                }
                .clipShape(shape)
                .overlay {
                    shape
                        .strokeBorder(
                            increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.panelBorder,
                            lineWidth: 1
                        )
                        .allowsHitTesting(false)
                }
                .capiContainerShape(cornerRadius: scaledCorner)
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
        } else {
            // T2 macOS 14–15 fallback or T3 opaque (Reduce Transparency / Solid Ink & Paper)
            content
                .launcherPanelSurface(
                    surface: resolvedSurface,
                    materialStyle: materialStyle,
                    isSnapshotMode: false,
                    cornerRadius: scaledCorner,
                    hasShadow: resolvedGutter > 0
                )
        }
    }
}

/// Non-activating borderless notification HUD panel that never becomes key or main window.
/// On macOS 26+, hosts the SwiftUI view directly inside a native `NSGlassEffectView` (`contentView`)
/// with system window shadow and zero gutter; supports rightward pan swipe-to-dismiss (`N-02`, `N-03`).
@MainActor
final class NonActivatingBannerPanel: NSPanel {
    let zoomHostView: FlippedZoomHostView
    var zoomState: PanelZoomState { zoomHostView.zoomState }

    var restingOrigin: NSPoint = .zero
    var effectiveScale: CGFloat = 1.0
    var onSwipeDismiss: (() -> Void)?
    var onSwipeSnapBack: (() -> Void)?

    private var panStartOrigin: NSPoint = .zero

    init(
        contentView: NSView,
        zoomState: PanelZoomState = PanelZoomState(),
        logicalSize: NSSize,
        usesNativeGlass: Bool = false,
        cornerRadius: CGFloat = CapiRadius.banner
    ) {
        let wrappedView: NSView
        let nativeShadow: Bool
        #if compiler(>=6.2)
        if usesNativeGlass, #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView()
            glassView.cornerRadius = cornerRadius * zoomState.effectiveScale
            glassView.contentView = contentView
            wrappedView = glassView
            nativeShadow = true
        } else {
            wrappedView = contentView
            nativeShadow = false
        }
        #else
        wrappedView = contentView
        nativeShadow = false
        #endif

        let host = FlippedZoomHostView(
            hostingView: wrappedView,
            zoomState: zoomState,
            logicalSize: logicalSize,
            scale: zoomState.effectiveScale
        )
        self.zoomHostView = host
        super.init(
            contentRect: NSRect(origin: .zero, size: logicalSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.hasShadow = nativeShadow
        self.isOpaque = false
        self.backgroundColor = .clear
        self.animationBehavior = .none
        self.contentView = host

        let pan = NSPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        host.addGestureRecognizer(pan)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    @objc private func handlePan(_ recognizer: NSPanGestureRecognizer) {
        let translation = recognizer.translation(in: nil)
        let dx = max(0, translation.x)
        let dismissThreshold = 60.0 * max(0.5, effectiveScale)

        switch recognizer.state {
        case .began:
            panStartOrigin = restingOrigin
        case .changed:
            let nextFrame = NSRect(
                x: (panStartOrigin.x + dx).rounded(),
                y: panStartOrigin.y,
                width: frame.width,
                height: frame.height
            )
            setFrame(nextFrame, display: true)
            let fadeFraction = min(0.55, dx / max(1.0, dismissThreshold * 2.0))
            alphaValue = 1.0 - fadeFraction
        case .ended, .cancelled:
            if dx > dismissThreshold {
                onSwipeDismiss?()
            } else {
                onSwipeSnapBack?()
            }
        default:
            break
        }
    }
}

/// Manages top-right presentation, hover-aware auto-dismiss, swipe-to-dismiss, VoiceOver announcements,
/// fading-panel tracking, and zoom scaling for `CapiBannerNotification`.
@MainActor
final class CapiNotificationBannerController {
    static let gutter: CGFloat = 32

    private(set) var activePanel: NonActivatingBannerPanel?
    private var fadingPanels: Set<NonActivatingBannerPanel> = []
    private var dismissTask: Task<Void, Never>?
    private var isHovered: Bool = false
    private var reduceMotionEnabled: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    nonisolated(unsafe) private var accessibilityObserver: NSObjectProtocol?

    init() {
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
    }

    deinit {
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
    }

    func present(
        notification: CapiBannerNotification,
        themeMode: ThemeMode,
        materialStyle: MaterialStyle,
        zoomScale: CGFloat,
        isSnapshotMode: Bool = false,
        onAction: @escaping @MainActor (_ categoryIdentifier: String, _ isSecondary: Bool, _ userInfo: [String: String]) -> Void
    ) {
        if isSnapshotMode {
            dismissImmediately()
        } else {
            // Order out any stale fading panels so replaced banners can never stack or overlap (N-01).
            for stalePanel in fadingPanels {
                stalePanel.orderOut(nil)
            }
            fadingPanels.removeAll()
            if activePanel != nil {
                dismissAnimated(slideOut: false)
            }
        }

        let colorScheme: ColorScheme = {
            switch themeMode {
            case .darkInk:
                return .dark
            case .lightPaper:
                return .light
            case .system:
                let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
                return match == .darkAqua ? .dark : .light
            }
        }()
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let baseSurface: LauncherSurfacePalette = (colorScheme == .dark) ? .smokedDark : .frostedLight
        let surface = baseSurface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let effectiveMaterial = materialStyle.effective(reduceTransparency: reduceTransparency)
        let useNativeGlass: Bool = {
            guard !isSnapshotMode, effectiveMaterial == .liquidGlass else { return false }
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                return true
            }
            #endif
            return false
        }()

        let activeGutter: CGFloat = (isSnapshotMode || useNativeGlass) ? 0 : Self.gutter
        let bannerZoomState = PanelZoomState()

        let bannerView = CapiNotificationBannerView(
            notification: notification,
            surface: surface,
            materialStyle: effectiveMaterial,
            isSnapshotMode: isSnapshotMode,
            gutter: activeGutter,
            zoomState: bannerZoomState,
            usesExternalGlassHost: useNativeGlass,
            onPrimaryAction: { [weak self] in
                self?.dismissAnimated()
                onAction(notification.categoryIdentifier, false, notification.userInfo)
            },
            onSecondaryAction: { [weak self] in
                self?.dismissAnimated()
                onAction(notification.categoryIdentifier, true, notification.userInfo)
            },
            onDismiss: { [weak self] in
                self?.dismissAnimated()
            },
            onHoverChanged: { [weak self] hovering in
                self?.setHovering(hovering)
            }
        )
        .preferredColorScheme(colorScheme)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let effectiveScale = isSnapshotMode ? 1.0 : CGFloat(CapiPreferences.clampZoomScale(Double(zoomScale)))
        bannerZoomState.effectiveScale = effectiveScale

        let hostingView = NSHostingView(rootView: bannerView)
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)

        let baseLogicalW = CapiNotificationBannerView.bannerWidth + activeGutter * 2.0
        let scaledLogicalW = (baseLogicalW * effectiveScale).rounded()
        hostingView.frame = NSRect(x: 0, y: 0, width: scaledLogicalW, height: (180 * effectiveScale).rounded())
        hostingView.layoutSubtreeIfNeeded()
        let minScaledH = ((60.0 + activeGutter * 2.0) * effectiveScale).rounded()
        let measuredScaledH = max(minScaledH, ceil(hostingView.fittingSize.height))
        let unscaledHeight = measuredScaledH / max(0.5, effectiveScale)
        let unscaledLogicalSize = NSSize(width: baseLogicalW, height: unscaledHeight)

        let panel = NonActivatingBannerPanel(
            contentView: hostingView,
            zoomState: bannerZoomState,
            logicalSize: unscaledLogicalSize,
            usesNativeGlass: useNativeGlass,
            cornerRadius: CapiRadius.banner
        )
        panel.appearance = hostingView.appearance

        let windowW = scaledLogicalW
        let windowH = measuredScaledH
        let scaledGutter = (activeGutter * effectiveScale).rounded()

        let visibleCardRightX = visible.maxX - 16.0
        let originX = (visibleCardRightX - (CapiNotificationBannerView.bannerWidth * effectiveScale).rounded() - scaledGutter).rounded()
        let visibleCardTopY = visible.maxY - 12.0
        let windowTopY = visibleCardTopY + scaledGutter
        let originY = (windowTopY - windowH).rounded()
        let finalFrame = NSRect(x: originX, y: originY, width: windowW, height: windowH)

        panel.restingOrigin = finalFrame.origin
        panel.effectiveScale = effectiveScale
        panel.onSwipeDismiss = { [weak self] in
            self?.dismissAnimated(slideOut: true)
        }
        panel.onSwipeSnapBack = { [weak self, weak panel] in
            guard let self, let panel, self.activePanel === panel else { return }
            let rm = self.reduceMotionEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let target = NSRect(origin: panel.restingOrigin, size: panel.frame.size)
            CapiMotion.runAppKitPresent(reduceMotion: rm) {
                panel.animator().setFrame(target, display: true)
                panel.animator().alphaValue = 1.0
            } completion: {
                Task { @MainActor in
                    panel.invalidateShadow()
                }
            }
        }

        let rm = reduceMotionEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let entryFrame = (!isSnapshotMode && !rm)
            ? NSRect(
                x: (originX + 24.0 * effectiveScale).rounded(),
                y: originY,
                width: windowW,
                height: windowH
            )
            : finalFrame

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            panel.setFrame(entryFrame, display: false)
            panel.zoomHostView.applyLayout(logicalSize: unscaledLogicalSize, effectiveScale: effectiveScale)
        }
        panel.invalidateShadow()

        self.activePanel = panel

        if isSnapshotMode {
            panel.alphaValue = 1.0
            panel.orderFrontRegardless()
            return
        }

        panel.alphaValue = 0.0
        panel.orderFrontRegardless()

        CapiMotion.runAppKitPresent(reduceMotion: rm) {
            if !rm {
                panel.animator().setFrame(finalFrame, display: true)
            }
            panel.animator().alphaValue = 1.0
        } completion: {
            Task { @MainActor in
                panel.invalidateShadow()
            }
        }

        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: "\(notification.title)：\(notification.body)",
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )

        scheduleAutoDismiss()
    }

    func dismissImmediately() {
        dismissTask?.cancel()
        dismissTask = nil
        isHovered = false
        activePanel?.orderOut(nil)
        activePanel = nil
        for panel in fadingPanels {
            panel.orderOut(nil)
        }
        fadingPanels.removeAll()
    }

    func dismissAnimated(slideOut: Bool = true) {
        dismissTask?.cancel()
        dismissTask = nil
        isHovered = false
        guard let panel = activePanel else { return }
        activePanel = nil
        panel.ignoresMouseEvents = true
        fadingPanels.insert(panel)

        let rm = reduceMotionEnabled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let exitFrame = NSRect(
            x: (panel.frame.origin.x + 24.0 * panel.effectiveScale).rounded(),
            y: panel.frame.origin.y,
            width: panel.frame.width,
            height: panel.frame.height
        )

        CapiMotion.runAppKitDismiss(reduceMotion: rm) {
            if !rm && slideOut {
                panel.animator().setFrame(exitFrame, display: true)
            }
            panel.animator().alphaValue = 0.0
        } completion: { [weak self] in
            Task { @MainActor [weak self] in
                panel.orderOut(nil)
                self?.fadingPanels.remove(panel)
            }
        }
    }

    private func setHovering(_ hovering: Bool) {
        isHovered = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else if activePanel != nil {
            scheduleAutoDismiss()
        }
    }

    private func scheduleAutoDismiss() {
        dismissTask?.cancel()
        let delaySeconds: Double = NSWorkspace.shared.isVoiceOverEnabled ? 12.0 : 5.5
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled else { return }
            guard let self, !self.isHovered else { return }
            self.dismissAnimated()
        }
    }
}
