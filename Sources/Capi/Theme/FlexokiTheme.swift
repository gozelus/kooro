import AppKit
import CapiCore
import QuartzCore
import SwiftUI

/// Exact Flexoki warm ink-and-paper palette defined in DESIGN.md, upgraded with Apple semantic
/// accents, WCAG 2.1 compliant secondary/placeholder contrast, and Increase Contrast resolution.
struct FlexokiPalette: Sendable {
    let isDark: Bool

    let ground: Color
    let elevated: Color
    let hoverFill: Color
    let border: Color
    let borderStrong: Color

    let textPrimary: Color
    let textSecondary: Color
    /// Reserved strictly for structural dividers or subtle icon strokes — never readable text.
    let faint: Color

    let accent: Color
    let running: Color
    let link: Color
    let media: Color
    let pinned: Color
    let danger: Color

    let popoverShadow: Color
    let caretNSColor: NSColor
    let primaryTextNSColor: NSColor
    let placeholderNSColor: NSColor

    static let light = FlexokiPalette(
        isDark: false,
        ground: Color(rgba: CapiSurfaceColorSpec.frostedLight.flexokiGround),
        elevated: Color(hex: 0xE8ECE9),
        hoverFill: Color(hex: 0x141A16, alpha: 0.08),
        border: Color(hex: 0x141A16, alpha: 0.11),
        borderStrong: Color(hex: 0x141A16, alpha: 0.18),
        textPrimary: Color(rgba: CapiSurfaceColorSpec.frostedLight.ink),
        textSecondary: Color(rgba: CapiSurfaceColorSpec.frostedLight.ink2),
        faint: Color(hex: 0x161A18, alpha: 0.34),
        accent: .accentColor,
        running: Color(nsColor: .systemGreen),
        link: .accentColor,
        media: .accentColor,
        pinned: Color(nsColor: .systemOrange),
        danger: Color(nsColor: .systemRed),
        popoverShadow: Color(hex: 0x141A16).opacity(0.16),
        caretNSColor: .textInsertionPointColor,
        primaryTextNSColor: NSColor(rgba: CapiSurfaceColorSpec.frostedLight.ink),
        placeholderNSColor: NSColor(rgba: CapiSurfaceColorSpec.frostedLight.placeholder)
    )

    static let dark = FlexokiPalette(
        isDark: true,
        ground: Color(rgba: CapiSurfaceColorSpec.smokedDark.flexokiGround),
        elevated: Color(hex: 0x242826),
        hoverFill: Color.white.opacity(0.09),
        border: Color.white.opacity(0.12),
        borderStrong: Color.white.opacity(0.18),
        textPrimary: Color(rgba: CapiSurfaceColorSpec.smokedDark.ink),
        textSecondary: Color(rgba: CapiSurfaceColorSpec.smokedDark.ink2),
        faint: Color(hex: 0xF5F7F6, alpha: 0.36),
        accent: .accentColor,
        running: Color(nsColor: .systemGreen),
        link: .accentColor,
        media: .accentColor,
        pinned: Color(nsColor: .systemOrange),
        danger: Color(nsColor: .systemRed),
        popoverShadow: Color.black.opacity(0.36),
        caretNSColor: .textInsertionPointColor,
        primaryTextNSColor: NSColor(rgba: CapiSurfaceColorSpec.smokedDark.ink),
        placeholderNSColor: NSColor(rgba: CapiSurfaceColorSpec.smokedDark.placeholder)
    )

    /// Returns a high-contrast variant when macOS Increase Contrast is enabled (`P-04`, §8).
    func resolved(increaseContrast: Bool) -> FlexokiPalette {
        guard increaseContrast else { return self }
        let spec = isDark ? CapiSurfaceColorSpec.smokedDark : CapiSurfaceColorSpec.frostedLight
        return FlexokiPalette(
            isDark: isDark,
            ground: ground,
            elevated: isDark ? Color(hex: 0x2C312F) : Color(hex: 0xDFE5E1),
            hoverFill: isDark ? Color.white.opacity(0.18) : Color(hex: 0x141A16, alpha: 0.14),
            border: Color(rgba: spec.flexokiBorderHC),
            borderStrong: Color(rgba: spec.flexokiBorderStrongHC),
            textPrimary: textPrimary,
            textSecondary: textPrimary,
            faint: textSecondary,
            accent: accent,
            running: running,
            link: link,
            media: media,
            pinned: pinned,
            danger: danger,
            popoverShadow: popoverShadow,
            caretNSColor: caretNSColor,
            primaryTextNSColor: primaryTextNSColor,
            placeholderNSColor: primaryTextNSColor
        )
    }

    static func resolve(
        colorScheme: ColorScheme,
        themeMode: ThemeMode,
        increaseContrast: Bool = false
    ) -> FlexokiPalette {
        let base: FlexokiPalette = switch themeMode {
        case .darkInk:
            .dark
        case .lightPaper:
            .light
        case .system:
            colorScheme == .dark ? .dark : .light
        }
        return base.resolved(increaseContrast: increaseContrast)
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init(rgba: CapiRGBA) {
        self.init(.sRGB, red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1.0) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    convenience init(rgba: CapiRGBA) {
        self.init(
            srgbRed: CGFloat(rgba.r),
            green: CGFloat(rgba.g),
            blue: CGFloat(rgba.b),
            alpha: CGFloat(rgba.a)
        )
    }
}

/// Canonical tokenized motion system (§6.1 of `LIQUID_GLASS_HIG_STANDARD.md`).
/// Every SwiftUI view and AppKit window animation must route through `CapiMotion` (Gate G-3 / G-5).
enum CapiMotion {
    static func glide(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        if reduceMotion {
            return .easeInOut(duration: CapiMotionMetrics.glideReduceMotionDuration)
        }
        return .smooth(duration: CapiMotionMetrics.glideDuration)
    }

    static func glidePosition(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot, !reduceMotion else { return nil }
        return .smooth(duration: CapiMotionMetrics.glideDuration)
    }

    static func standard(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        if reduceMotion {
            return .easeInOut(duration: CapiMotionMetrics.standardReduceMotionDuration)
        }
        return .smooth(duration: CapiMotionMetrics.standardDuration)
    }

    static func emphasized(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        if reduceMotion {
            return .easeInOut(duration: CapiMotionMetrics.emphasizedReduceMotionDuration)
        }
        return .snappy(duration: CapiMotionMetrics.emphasizedDuration)
    }

    static func present(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        if reduceMotion {
            return .easeOut(duration: CapiMotionMetrics.presentReduceMotionDuration)
        }
        return .smooth(duration: CapiMotionMetrics.presentDuration)
    }

    static func dismiss(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        if reduceMotion {
            return .easeIn(duration: CapiMotionMetrics.dismissReduceMotionDuration)
        }
        return .smooth(duration: CapiMotionMetrics.dismissDuration)
    }

    static func microFade(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot else { return nil }
        return .easeInOut(duration: CapiMotionMetrics.microFade(reduceMotion: reduceMotion))
    }

    static func transition(reduceMotion: Bool) -> Animation {
        if reduceMotion {
            return .easeInOut(duration: CapiMotionMetrics.standardReduceMotionDuration)
        }
        return .smooth(duration: CapiMotionMetrics.standardDuration)
    }

    /// Geometry-only layout animation (snaps under Reduce Motion & snapshot mode).
    static func layout(reduceMotion: Bool, isSnapshot: Bool = false) -> Animation? {
        guard !isSnapshot, !reduceMotion else { return nil }
        return .smooth(duration: CapiMotionMetrics.standardDuration)
    }

    static func layout(_ reduceMotion: Bool) -> Animation? {
        layout(reduceMotion: reduceMotion, isSnapshot: false)
    }

    static func select(_ reduceMotion: Bool) -> Animation? {
        glidePosition(reduceMotion: reduceMotion, isSnapshot: false)
    }

    static func fade(_ reduceMotion: Bool) -> Animation {
        .easeInOut(duration: CapiMotionMetrics.dismiss(reduceMotion: reduceMotion))
    }

    static func revealTransition(reduceMotion: Bool, edge: Edge = .top) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: edge))
    }

    static func stageTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .top)),
            removal: .opacity
        )
    }

    static func popTransition(
        reduceMotion: Bool,
        scale: CGFloat = 0.98,
        anchor: UnitPoint = .center
    ) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: scale, anchor: anchor))
    }

    static func appKitPresentDuration(reduceMotion: Bool) -> TimeInterval {
        CapiMotionMetrics.present(reduceMotion: reduceMotion)
    }

    static func appKitDismissDuration(reduceMotion: Bool) -> TimeInterval {
        CapiMotionMetrics.dismiss(reduceMotion: reduceMotion)
    }

    static func appKitResizeDuration(reduceMotion: Bool) -> TimeInterval {
        CapiMotionMetrics.resize(reduceMotion: reduceMotion)
    }

    @MainActor
    static func runAppKitPresent(
        reduceMotion: Bool,
        animations: () -> Void,
        completion: (@Sendable () -> Void)? = nil
    ) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = appKitPresentDuration(reduceMotion: reduceMotion)
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            ctx.allowsImplicitAnimation = true
            animations()
        }, completionHandler: completion)
    }

    @MainActor
    static func runAppKitDismiss(
        reduceMotion: Bool,
        animations: () -> Void,
        completion: (@Sendable () -> Void)? = nil
    ) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = appKitDismissDuration(reduceMotion: reduceMotion)
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            ctx.allowsImplicitAnimation = true
            animations()
        }, completionHandler: completion)
    }

    @MainActor
    static func runAppKitResize(
        reduceMotion: Bool,
        animations: () -> Void,
        completion: (@Sendable () -> Void)? = nil
    ) {
        let duration = appKitResizeDuration(reduceMotion: reduceMotion)
        if duration <= 0 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0
                ctx.allowsImplicitAnimation = false
                animations()
            }
            completion?()
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ctx.allowsImplicitAnimation = true
            animations()
        }, completionHandler: completion)
    }
}

/// ScrollView in live mode; top-aligned clipped container in headless `ImageRenderer` snapshot mode
/// (since macOS `ImageRenderer` skips AppKit-backed `NSScrollView`).
struct SnapshotSafeScrollView<Content: View>: View {
    let isSnapshotMode: Bool
    let showsIndicators: Bool
    @ViewBuilder let content: () -> Content

    init(
        isSnapshotMode: Bool,
        showsIndicators: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.isSnapshotMode = isSnapshotMode
        self.showsIndicators = showsIndicators
        self.content = content
    }

    var body: some View {
        if isSnapshotMode {
            Color.clear
                .overlay(alignment: .topLeading) {
                    content()
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .clipped()
        } else {
            ScrollView(.vertical, showsIndicators: showsIndicators) {
                content()
            }
        }
    }
}

/// Compact SF Mono content-layer keycap pill (`5pt` minimum radius, `19pt` height, `20pt` min width, `1pt` border).
/// Never uses Liquid Glass; honors Increase Contrast and exposes spoken VoiceOver shortcut labels (`P-15`).
struct KeycapBadge: View {
    let text: String
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil
    var emphasized: Bool = false
    @Environment(\.capiZoom) private var z
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let increaseContrast = (contrast == .increased)
        let resolvedSurface = surface?.resolved(increaseContrast: increaseContrast)
        let resolvedPalette = palette.resolved(increaseContrast: increaseContrast)

        let fg: Color = {
            if increaseContrast {
                return .primary
            }
            if let resolvedSurface {
                return emphasized ? resolvedSurface.ink : resolvedSurface.ink2
            }
            return emphasized ? resolvedPalette.textPrimary : resolvedPalette.textSecondary
        }()
        let fill: Color = resolvedSurface?.pillBg ?? resolvedPalette.elevated
        let border: Color = {
            if increaseContrast {
                return resolvedSurface?.pillBorderHC ?? Color(nsColor: .separatorColor)
            }
            return resolvedSurface?.pillBorder ?? (resolvedPalette.isDark ? resolvedPalette.borderStrong : resolvedPalette.border)
        }()

        Text(text)
            .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(fg)
            .padding(.horizontal, 6.z(z))
            .frame(minWidth: 20.z(z), minHeight: 19.z(z))
            .background {
                RoundedRectangle(cornerRadius: CapiRadius.keycap.z(z), style: .continuous)
                    .fill(fill)
            }
            .overlay {
                if increaseContrast {
                    RoundedRectangle(cornerRadius: CapiRadius.keycap.z(z), style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                }
            }
            .accessibilityLabel(Self.spokenShortcutLabel(for: text))
    }

    static func spokenShortcutLabel(for keycap: String) -> String {
        let trimmed = keycap.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "Esc", "⎋": return "Escape"
        case "Tab", "⇥": return "Tab"
        case "Space": return "Space"
        default: break
        }
        var parts: [String] = []
        for scalar in trimmed {
            switch scalar {
            case "⌘": parts.append("Command")
            case "⇧": parts.append("Shift")
            case "⌥": parts.append("Option")
            case "⌃": parts.append("Control")
            case "↵", "↩": parts.append("Return")
            case "⌫": parts.append("Delete")
            case "⎋": parts.append("Escape")
            case "⇥": parts.append("Tab")
            case "↑": parts.append("Up Arrow")
            case "↓": parts.append("Down Arrow")
            case "←": parts.append("Left Arrow")
            case "→": parts.append("Right Arrow")
            case " ": continue
            default: parts.append(String(scalar))
            }
        }
        return parts.isEmpty ? trimmed : parts.joined(separator: " ")
    }
}

/// Border shape variants supported by `capiSystemButton` for native runtime and snapshot fallback rendering.
enum CapiButtonBorderShapeKind: Sendable {
    case roundedRect
    case capsule
    case circle
}

/// Semantic tint variants supported by `capiSystemButton` matching Apple HIG prominent/bordered buttons.
enum CapiButtonTintKind: Sendable {
    case neutral
    case accent
    case destructive
}

/// Pure SwiftUI system button style used exclusively in offline `ImageRenderer` snapshots
/// (where AppKit-backed `.bordered` / `.borderedProminent` bezels fail to draw).
private struct SnapshotSystemButtonStyle: ButtonStyle {
    let prominent: Bool
    let shape: CapiButtonBorderShapeKind
    let tintKind: CapiButtonTintKind

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.capiZoom) private var z

    func makeBody(configuration: Configuration) -> some View {
        let isDark = (colorScheme == .dark)
        let increaseContrast = (colorSchemeContrast == .increased)

        let fill: Color = {
            if prominent {
                return tintKind == .destructive ? Color(hex: 0xC62828) : Color(hex: 0x005EC4)
            }
            switch tintKind {
            case .accent:
                return Color(hex: isDark ? 0x66B2FF : 0x005EC4, alpha: isDark ? 0.18 : 0.12)
            case .destructive:
                return Color(hex: isDark ? 0xFF7A70 : 0xB81D1D, alpha: isDark ? 0.16 : 0.10)
            case .neutral:
                return isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.06)
            }
        }()

        let fg: Color = {
            if prominent {
                return .white
            }
            switch tintKind {
            case .accent:
                return isDark ? Color(hex: 0x66B2FF) : Color(hex: 0x0052A8)
            case .destructive:
                return isDark ? Color(hex: 0xFF7A70) : Color(hex: 0xB81D1D)
            case .neutral:
                return isDark ? Color(hex: 0xF3F5F4) : Color(hex: 0x141A16)
            }
        }()

        let border: Color = {
            if prominent {
                return Color.white.opacity(increaseContrast ? 0.55 : 0.18)
            }
            switch tintKind {
            case .accent:
                return Color(hex: isDark ? 0x66B2FF : 0x0052A8, alpha: increaseContrast ? 0.78 : 0.42)
            case .destructive:
                return Color(hex: isDark ? 0xFF7A70 : 0xB81D1D, alpha: increaseContrast ? 0.75 : 0.38)
            case .neutral:
                return isDark
                    ? Color.white.opacity(increaseContrast ? 0.46 : 0.18)
                    : Color.black.opacity(increaseContrast ? 0.40 : 0.15)
            }
        }()

        let baseLabel = configuration.label
            .font(.system(size: 11.5.z(z), weight: prominent ? .semibold : .medium))
            .foregroundStyle(fg)

        Group {
            switch shape {
            case .circle:
                baseLabel
                    .padding(3.z(z))
                    .frame(minWidth: 22.z(z), minHeight: 22.z(z))
                    .background { Circle().fill(fill) }
                    .overlay { Circle().strokeBorder(border, lineWidth: 1) }
            case .capsule:
                baseLabel
                    .padding(.horizontal, 10.z(z))
                    .frame(minHeight: 22.z(z))
                    .background { Capsule().fill(fill) }
                    .overlay { Capsule().strokeBorder(border, lineWidth: 1) }
            case .roundedRect:
                let rectShape = RoundedRectangle(cornerRadius: 6.z(z), style: .continuous)
                baseLabel
                    .padding(.horizontal, 9.z(z))
                    .frame(minHeight: 22.z(z))
                    .background { rectShape.fill(fill) }
                    .overlay { rectShape.strokeBorder(border, lineWidth: 1) }
            }
        }
        .opacity(isEnabled ? 1.0 : 0.45)
    }
}

/// Zero-fork L2 vibrant fill / capsule / circle button style for floating Liquid Glass panels,
/// rendering identical geometry and colors in both live runtime and snapshot mode (`G-11` no glass-on-glass).
private struct CapiGlassPillButtonStyle: ButtonStyle {
    let prominent: Bool
    let shape: CapiButtonBorderShapeKind
    let tintKind: CapiButtonTintKind
    let reduceMotion: Bool
    let isSnapshotMode: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.capiZoom) private var z

    func makeBody(configuration: Configuration) -> some View {
        let isDark = (colorScheme == .dark)
        let increaseContrast = (colorSchemeContrast == .increased)

        let fill: Color = {
            if prominent {
                return tintKind == .destructive
                    ? Color(hex: 0xC62828)
                    : Color(hex: isDark ? 0x0A7AFF : 0x0062CC)
            }
            switch tintKind {
            case .accent:
                return Color(hex: isDark ? 0x66B2FF : 0x005EC4, alpha: isDark ? 0.18 : 0.12)
            case .destructive:
                return Color(hex: isDark ? 0xFF7A70 : 0xB81D1D, alpha: isDark ? 0.16 : 0.10)
            case .neutral:
                return isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.06)
            }
        }()

        let fg: Color = {
            if prominent {
                return .white
            }
            switch tintKind {
            case .accent:
                return isDark ? Color(hex: 0x66B2FF) : Color(hex: 0x0052A8)
            case .destructive:
                return isDark ? Color(hex: 0xFF7A70) : Color(hex: 0xB81D1D)
            case .neutral:
                return isDark ? Color(hex: 0xF3F5F4) : Color(hex: 0x141A16)
            }
        }()

        let hcBorder: Color = {
            if prominent {
                return Color.white.opacity(0.55)
            }
            switch tintKind {
            case .accent:
                return Color(hex: isDark ? 0x66B2FF : 0x0052A8, alpha: 0.78)
            case .destructive:
                return Color(hex: isDark ? 0xFF7A70 : 0xB81D1D, alpha: 0.75)
            case .neutral:
                return isDark ? Color.white.opacity(0.46) : Color.black.opacity(0.40)
            }
        }()

        let baseLabel = configuration.label
            .font(.system(size: 11.5.z(z), weight: prominent ? .semibold : .medium))
            .foregroundStyle(fg)

        Group {
            switch shape {
            case .circle:
                baseLabel
                    .padding(3.z(z))
                    .frame(minWidth: 24.z(z), minHeight: 24.z(z))
                    .background { Circle().fill(fill) }
                    .overlay {
                        if increaseContrast {
                            Circle().strokeBorder(hcBorder, lineWidth: 1)
                        }
                    }
                    .contentShape(Circle())
            case .capsule:
                baseLabel
                    .padding(.horizontal, 10.z(z))
                    .frame(minHeight: 23.z(z))
                    .background { Capsule(style: .continuous).fill(fill) }
                    .overlay {
                        if increaseContrast {
                            Capsule(style: .continuous).strokeBorder(hcBorder, lineWidth: 1)
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
            case .roundedRect:
                let rectShape = RoundedRectangle(cornerRadius: 6.z(z), style: .continuous)
                baseLabel
                    .padding(.horizontal, 9.z(z))
                    .frame(minHeight: 23.z(z))
                    .background { rectShape.fill(fill) }
                    .overlay {
                        if increaseContrast {
                            rectShape.strokeBorder(hcBorder, lineWidth: 1)
                        }
                    }
                    .contentShape(rectShape)
            }
        }
        .opacity(isEnabled ? (configuration.isPressed ? 0.80 : 1.0) : 0.45)
        .scaleEffect(configuration.isPressed && !reduceMotion && !isSnapshotMode ? 0.97 : 1.0)
        .animation(
            CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: configuration.isPressed
        )
    }
}

extension View {
    /// Applies unified L2 glass-pill/circle fills on floating Liquid Glass panels with zero live/snapshot divergence.
    func capiGlassPillButton(
        prominent: Bool = false,
        shape: CapiButtonBorderShapeKind = .capsule,
        tintKind: CapiButtonTintKind = .neutral,
        reduceMotion: Bool = false,
        isSnapshotMode: Bool = false
    ) -> some View {
        self.buttonStyle(
            CapiGlassPillButtonStyle(
                prominent: prominent,
                shape: shape,
                tintKind: tintKind,
                reduceMotion: reduceMotion,
                isSnapshotMode: isSnapshotMode
            )
        )
    }

    /// Applies native macOS `.bordered` / `.borderedProminent` button chrome for standard `NSWindow` panes (Settings).
    @ViewBuilder
    func capiSystemButton(
        prominent: Bool = false,
        shape: CapiButtonBorderShapeKind = .roundedRect,
        tintKind: CapiButtonTintKind = .neutral,
        isSnapshotMode: Bool
    ) -> some View {
        if isSnapshotMode {
            self.buttonStyle(
                SnapshotSystemButtonStyle(
                    prominent: prominent,
                    shape: shape,
                    tintKind: tintKind
                )
            )
        } else {
            let tintColor: Color? = {
                switch tintKind {
                case .neutral: return nil
                case .accent: return .accentColor
                case .destructive: return .red
                }
            }()
            let borderShape: ButtonBorderShape = {
                switch shape {
                case .roundedRect: return .roundedRectangle
                case .capsule: return .capsule
                case .circle: return .circle
                }
            }()
            let configured = self
                .controlSize(.small)
                .buttonBorderShape(borderShape)
                .tint(tintColor)
            if prominent {
                configured.buttonStyle(.borderedProminent)
            } else {
                configured.buttonStyle(.bordered)
            }
        }
    }

    /// Declares the mandatory keyboard shortcut equivalent for an interactive control.
    /// Verified statically by `UIUXPhilosophyGateTests` and behaviorally by `--verify-uiux-gates`.
    func capiKeyboardBinding(_ shortcut: String) -> some View {
        self
            .help("快捷键：\(shortcut)")
            .accessibilityHint("快捷键 \(shortcut)")
    }
}
