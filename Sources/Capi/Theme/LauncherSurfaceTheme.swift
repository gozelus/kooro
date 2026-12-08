import AppKit
import CapiCore
import QuartzCore
import SwiftUI

extension EnvironmentValues {
    /// Live UI zoom factor propagated to every floating panel view for 1:1 native vector scaling.
    @Entry var capiZoom: CGFloat = 1.0
}

extension CGFloat {
    @inline(__always) func z(_ scale: CGFloat) -> CGFloat { self * scale }
}

extension Double {
    @inline(__always) func z(_ scale: CGFloat) -> CGFloat { CGFloat(self) * scale }
}

extension Int {
    @inline(__always) func z(_ scale: CGFloat) -> CGFloat { CGFloat(self) * scale }
}

extension View {
    /// Propagates the macOS 26 concentric container shape so nested `ConcentricRectangle` fills
    /// derive exact concentric radii at every `capiZoom` scale (`P-14`, §4.1).
    @ViewBuilder
    func capiContainerShape(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.containerShape(.rect(cornerRadius: cornerRadius))
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// Behind-window AppKit vibrancy backdrop (macOS 14–15 T2 fallback) using a continuous squircle
/// `maskImage` without layer-tree clipping or offscreen groups on ancestors.
/// Uses `.popover` in both polarities without `isEmphasized = true` (`P-06`) and a generous
/// `ceil(r) + 4` 9-slice cap to prevent corner aliasing at 1.6× zoom (`P-14`).
struct RoundedVisualEffectBackdrop: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let cornerRadius: CGFloat
    var isDark: Bool? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        view.appearance = isDark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
        applyCornerMask(to: view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.isEmphasized = false
        let targetAppearance = isDark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
        if nsView.appearance?.name != targetAppearance?.name {
            nsView.appearance = targetAppearance
        }
        applyCornerMask(to: nsView, coordinator: context.coordinator)
    }

    private func applyCornerMask(to view: NSVisualEffectView, coordinator: Coordinator) {
        if cornerRadius > 0 {
            if abs(coordinator.cachedRadius - cornerRadius) > 0.25 || coordinator.cachedMask == nil {
                coordinator.cachedMask = Self.continuousSquircleMaskImage(cornerRadius: cornerRadius)
                coordinator.cachedRadius = cornerRadius
            }
            if view.maskImage !== coordinator.cachedMask {
                view.maskImage = coordinator.cachedMask
            }
        } else if view.maskImage != nil {
            view.maskImage = nil
            coordinator.cachedRadius = -1
            coordinator.cachedMask = nil
        }
    }

    private static func continuousSquircleMaskImage(cornerRadius r: CGFloat) -> NSImage {
        let cap = ceil(r) + 4.0
        let side = cap * 2.0 + 4.0
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.clear.setFill()
            rect.fill()
            if let cgContext = NSGraphicsContext.current?.cgContext {
                let path = RoundedRectangle(cornerRadius: r, style: .continuous)
                    .path(in: rect)
                    .cgPath
                cgContext.addPath(path)
                cgContext.setFillColor(NSColor.black.cgColor)
                cgContext.fillPath()
            }
            return true
        }
        image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        image.resizingMode = .stretch
        return image
    }

    final class Coordinator {
        var cachedRadius: CGFloat = -1
        var cachedMask: NSImage?
    }
}

/// Even-odd exterior cutout masking out the rounded interior of a card so macOS 14–15 fallback
/// drop shadows only paint outside the translucent surface with 0% interior darkening.
private struct ExteriorCutoutShape: Shape {
    let cornerRadius: CGFloat
    let inset: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        let innerRect = rect.insetBy(dx: inset, dy: inset)
        if innerRect.width > 0, innerRect.height > 0 {
            path.addPath(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: innerRect))
        }
        return path
    }
}

/// Adaptive Liquid Glass & fallback surface palette tokens with Apple semantic accents (`P-03`),
/// WCAG 2.1 AA small-text compliance (`F-10`, Gate G-8), and Increase Contrast / Reduce Transparency
/// resolution (`P-04`, `F-11`).
struct LauncherSurfacePalette: Sendable {
    let isDark: Bool

    let panelBg: Color
    let panelOpaqueFallback: Color
    let panelBorder: Color
    let panelTopInset: Color
    let panelBottomBorder: Color
    let wellBg: Color
    let wellBgFocus: Color
    let wellBorder: Color
    let wellBorderFocus: Color

    let ink: Color
    let ink2: Color
    let ink3: Color

    let pillBg: Color
    let pillBorder: Color
    let pillActiveBg: Color
    let pillActiveBorder: Color
    let hoverBg: Color

    let cardBg: Color
    let cardBorder: Color

    let sendBg: Color
    let sendFg: Color
    let hairline: Color

    let accentSky: Color
    let accentGreen: Color
    let accentAmber: Color
    let accentDanger: Color

    let textNSColor: NSColor
    let placeholderNSColor: NSColor
    let caretNSColor: NSColor

    // Semantic & Accessibility Tokens (S1 Frozen Contract / Ledger §2.6)
    let selectedRowStroke: Color
    let hoverBgHC: Color
    let pillBorderHC: Color
    let cardBorderHC: Color
    let hairlineHC: Color
    let selectedFill: Color
    let contentOpaque: Color
    let cardBgOpaque: Color
    let onAccentFg: Color

    static let smokedDark = LauncherSurfacePalette(
        isDark: true,
        panelBg: Color(rgba: CapiSurfaceColorSpec.smokedDark.panelBg),
        panelOpaqueFallback: Color(rgba: CapiSurfaceColorSpec.smokedDark.panelOpaqueFallback),
        panelBorder: .white.opacity(0.18),
        panelTopInset: .white.opacity(0.28),
        panelBottomBorder: .white.opacity(0.11),
        wellBg: .white.opacity(0.06),
        wellBgFocus: .white.opacity(0.09),
        wellBorder: .white.opacity(0.14),
        wellBorderFocus: .white.opacity(0.26),
        ink: Color(rgba: CapiSurfaceColorSpec.smokedDark.ink),
        ink2: Color(rgba: CapiSurfaceColorSpec.smokedDark.ink2),
        ink3: Color(rgba: CapiSurfaceColorSpec.smokedDark.ink3),
        pillBg: .white.opacity(0.08),
        pillBorder: .white.opacity(0.15),
        pillActiveBg: .white.opacity(0.16),
        pillActiveBorder: .white.opacity(0.42),
        hoverBg: .white.opacity(0.10),
        cardBg: .white.opacity(0.075),
        cardBorder: .white.opacity(0.13),
        sendBg: Color(rgba: CapiSurfaceColorSpec.smokedDark.sendBg),
        sendFg: Color(rgba: CapiSurfaceColorSpec.smokedDark.sendFg),
        hairline: .white.opacity(0.11),
        accentSky: .accentColor,
        accentGreen: Color(nsColor: .systemGreen),
        accentAmber: Color(nsColor: .systemOrange),
        accentDanger: Color(nsColor: .systemRed),
        textNSColor: NSColor(rgba: CapiSurfaceColorSpec.smokedDark.ink),
        placeholderNSColor: NSColor(rgba: CapiSurfaceColorSpec.smokedDark.placeholder),
        caretNSColor: .textInsertionPointColor,
        selectedRowStroke: Color(rgba: CapiSurfaceColorSpec.smokedDark.selectedRowStroke),
        hoverBgHC: .white.opacity(0.20),
        pillBorderHC: Color(rgba: CapiSurfaceColorSpec.smokedDark.pillBorderHC),
        cardBorderHC: Color(rgba: CapiSurfaceColorSpec.smokedDark.cardBorderHC),
        hairlineHC: Color(rgba: CapiSurfaceColorSpec.smokedDark.hairlineHC),
        selectedFill: .white.opacity(0.14),
        contentOpaque: Color(hex: 0x1E2220),
        cardBgOpaque: Color(hex: 0x2E3330),
        onAccentFg: .white
    )

    static let frostedLight = LauncherSurfacePalette(
        isDark: false,
        panelBg: Color(rgba: CapiSurfaceColorSpec.frostedLight.panelBg),
        panelOpaqueFallback: Color(rgba: CapiSurfaceColorSpec.frostedLight.panelOpaqueFallback),
        panelBorder: Color(hex: 0x141A16, alpha: 0.16),
        panelTopInset: .white.opacity(0.92),
        panelBottomBorder: Color(hex: 0x141A16, alpha: 0.14),
        wellBg: Color(hex: 0x141A16, alpha: 0.05),
        wellBgFocus: .white.opacity(0.72),
        wellBorder: Color(hex: 0x141A16, alpha: 0.12),
        wellBorderFocus: Color(hex: 0x141A16, alpha: 0.24),
        ink: Color(rgba: CapiSurfaceColorSpec.frostedLight.ink),
        ink2: Color(rgba: CapiSurfaceColorSpec.frostedLight.ink2),
        ink3: Color(rgba: CapiSurfaceColorSpec.frostedLight.ink3),
        pillBg: Color(hex: 0x141A16, alpha: 0.06),
        pillBorder: Color(hex: 0x141A16, alpha: 0.14),
        pillActiveBg: .white.opacity(0.90),
        pillActiveBorder: Color(hex: 0x141A16, alpha: 0.32),
        hoverBg: Color(hex: 0x141A16, alpha: 0.08),
        cardBg: .white.opacity(0.56),
        cardBorder: Color(hex: 0x141A16, alpha: 0.12),
        sendBg: Color(rgba: CapiSurfaceColorSpec.frostedLight.sendBg),
        sendFg: Color(rgba: CapiSurfaceColorSpec.frostedLight.sendFg),
        hairline: Color(hex: 0x141A16, alpha: 0.11),
        accentSky: .accentColor,
        accentGreen: Color(nsColor: .systemGreen),
        accentAmber: Color(nsColor: .systemOrange),
        accentDanger: Color(nsColor: .systemRed),
        textNSColor: NSColor(rgba: CapiSurfaceColorSpec.frostedLight.ink),
        placeholderNSColor: NSColor(rgba: CapiSurfaceColorSpec.frostedLight.placeholder),
        caretNSColor: .textInsertionPointColor,
        selectedRowStroke: Color(rgba: CapiSurfaceColorSpec.frostedLight.selectedRowStroke),
        hoverBgHC: Color(hex: 0x141A16, alpha: 0.16),
        pillBorderHC: Color(rgba: CapiSurfaceColorSpec.frostedLight.pillBorderHC),
        cardBorderHC: Color(rgba: CapiSurfaceColorSpec.frostedLight.cardBorderHC),
        hairlineHC: Color(rgba: CapiSurfaceColorSpec.frostedLight.hairlineHC),
        selectedFill: Color(hex: 0x141A16, alpha: 0.11),
        contentOpaque: .white,
        cardBgOpaque: Color(hex: 0xE8ECE9),
        onAccentFg: .white
    )

    /// Returns a palette adapted for macOS Increase Contrast and/or Reduce Transparency (`P-04`, §8).
    func resolved(increaseContrast: Bool, reduceTransparency: Bool = false) -> LauncherSurfacePalette {
        guard increaseContrast || reduceTransparency else { return self }

        let nextPanelBg = reduceTransparency ? panelOpaqueFallback : panelBg
        let nextCardBg = reduceTransparency ? cardBgOpaque : cardBg
        let nextWellBg = reduceTransparency
            ? (isDark ? Color(hex: 0x2C312E) : Color(hex: 0xECEFED))
            : wellBg
        let nextWellBgFocus = reduceTransparency
            ? (isDark ? Color(hex: 0x333936) : .white)
            : wellBgFocus
        let nextPillBg = reduceTransparency
            ? (isDark ? Color(hex: 0x313734) : Color(hex: 0xE5EAE6))
            : pillBg
        let nextPillActiveBg = reduceTransparency
            ? (isDark ? Color(hex: 0x3D4440) : .white)
            : pillActiveBg

        return LauncherSurfacePalette(
            isDark: isDark,
            panelBg: nextPanelBg,
            panelOpaqueFallback: panelOpaqueFallback,
            panelBorder: increaseContrast ? cardBorderHC : panelBorder,
            panelTopInset: increaseContrast ? selectedRowStroke : panelTopInset,
            panelBottomBorder: increaseContrast ? cardBorderHC : panelBottomBorder,
            wellBg: nextWellBg,
            wellBgFocus: nextWellBgFocus,
            wellBorder: increaseContrast ? cardBorderHC : wellBorder,
            wellBorderFocus: increaseContrast ? selectedRowStroke : wellBorderFocus,
            ink: ink,
            ink2: increaseContrast ? ink : ink2,
            ink3: increaseContrast ? ink2 : ink3,
            pillBg: nextPillBg,
            pillBorder: increaseContrast ? pillBorderHC : pillBorder,
            pillActiveBg: nextPillActiveBg,
            pillActiveBorder: increaseContrast ? selectedRowStroke : pillActiveBorder,
            hoverBg: increaseContrast ? hoverBgHC : hoverBg,
            cardBg: nextCardBg,
            cardBorder: increaseContrast ? cardBorderHC : cardBorder,
            sendBg: sendBg,
            sendFg: sendFg,
            hairline: increaseContrast ? hairlineHC : hairline,
            accentSky: accentSky,
            accentGreen: accentGreen,
            accentAmber: accentAmber,
            accentDanger: accentDanger,
            textNSColor: textNSColor,
            placeholderNSColor: increaseContrast ? textNSColor : placeholderNSColor,
            caretNSColor: caretNSColor,
            selectedRowStroke: selectedRowStroke,
            hoverBgHC: hoverBgHC,
            pillBorderHC: pillBorderHC,
            cardBorderHC: cardBorderHC,
            hairlineHC: hairlineHC,
            selectedFill: increaseContrast ? hoverBgHC : selectedFill,
            contentOpaque: contentOpaque,
            cardBgOpaque: cardBgOpaque,
            onAccentFg: onAccentFg
        )
    }

    func resolved(contrast: ColorSchemeContrast, reduceTransparency: Bool = false) -> LauncherSurfacePalette {
        resolved(increaseContrast: contrast == .increased, reduceTransparency: reduceTransparency)
    }

    static func resolve(
        colorScheme: ColorScheme,
        themeMode: ThemeMode,
        increaseContrast: Bool = false,
        reduceTransparency: Bool = false
    ) -> LauncherSurfacePalette {
        let base: LauncherSurfacePalette = switch themeMode {
        case .darkInk:
            .smokedDark
        case .lightPaper:
            .frostedLight
        case .system:
            colorScheme == .dark ? .smokedDark : .frostedLight
        }
        return base.resolved(increaseContrast: increaseContrast, reduceTransparency: reduceTransparency)
    }
}

private struct SurfaceAppearanceKey: Equatable {
    let materialStyle: MaterialStyle
    let reduceTransparency: Bool
    let increaseContrast: Bool
    let isDark: Bool
}

/// Applies the 4-tier floating shell surface defined in `LIQUID_GLASS_HIG_STANDARD.md` (§3.1):
/// - **T1 (macOS 26+ Liquid Glass):** native `.glassEffect(.regular, in: .rect(cornerRadius:))`
///   + `.containerShape(.rect(cornerRadius:))`, zero simulated sheen/tint/rim/double shadow.
/// - **T2 (macOS 14–15 Fallback):** `RoundedVisualEffectBackdrop(material: .popover)` + exterior shadow.
/// - **T3 (Opaque / Reduce Transparency):** solid `panelOpaqueFallback` + 1pt border.
/// - **T-Snap (`isSnapshotMode`):** deterministic flat `panelBg` with all animations disabled.
struct LauncherPanelSurfaceModifier: ViewModifier {
    let surface: LauncherSurfacePalette
    let materialStyle: MaterialStyle
    let isSnapshotMode: Bool
    var cornerRadius: CGFloat = CapiRadius.shell
    var hasShadow: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.capiZoom) private var zoom
    @Namespace private var shellGlassNamespace

    func body(content: Content) -> some View {
        let increaseContrast = (contrast == .increased)
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let appearanceKey = SurfaceAppearanceKey(
            materialStyle: materialStyle,
            reduceTransparency: reduceTransparency,
            increaseContrast: increaseContrast,
            isDark: surface.isDark
        )

        if isSnapshotMode {
            // T-Snap: deterministic opaque flat fill so clipped offscreen buffers never double-composite text.
            let snapFill = resolvedSurface.panelOpaqueFallback
            content
                .background {
                    shape
                        .fill(snapFill)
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
                .capiContainerShape(cornerRadius: cornerRadius)
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
        } else if materialStyle == .liquidGlass && !reduceTransparency {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                // T1 Native macOS 26 Liquid Glass: single untinted `.regular` glass shell inside
                // `GlassEffectContainer` with `glassEffectID` + `.matchedGeometry` morphing (P-01, P-02, §3.1-3.2).
                GlassEffectContainer(spacing: 16.z(zoom)) {
                    content
                        .clipShape(shape)
                        .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
                        .glassEffectID("kooro-launcher-shell", in: shellGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                        .overlay {
                            if increaseContrast {
                                shape
                                    .strokeBorder(resolvedSurface.cardBorderHC, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .capiContainerShape(cornerRadius: cornerRadius)
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: false),
                    value: appearanceKey
                )
            } else {
                fallbackVibrancyBody(
                    content: content,
                    shape: shape,
                    surface: resolvedSurface,
                    increaseContrast: increaseContrast,
                    appearanceKey: appearanceKey
                )
            }
            #else
            fallbackVibrancyBody(
                content: content,
                shape: shape,
                surface: resolvedSurface,
                increaseContrast: increaseContrast,
                appearanceKey: appearanceKey
            )
            #endif
        } else {
            // T3 Opaque (Reduce Transparency or Solid Ink & Paper)
            opaqueBody(
                content: content,
                shape: shape,
                surface: resolvedSurface,
                increaseContrast: increaseContrast,
                appearanceKey: appearanceKey
            )
        }
    }

    @ViewBuilder
    private func fallbackVibrancyBody(
        content: Content,
        shape: RoundedRectangle,
        surface: LauncherSurfacePalette,
        increaseContrast: Bool,
        appearanceKey: SurfaceAppearanceKey
    ) -> some View {
        ZStack {
            if hasShadow {
                fallbackExteriorShadow(shape: shape, isDark: surface.isDark)
            }

            RoundedVisualEffectBackdrop(
                material: .popover,
                cornerRadius: cornerRadius,
                isDark: nil
            )
            .allowsHitTesting(false)

            content
                .clipShape(shape)

            shape
                .strokeBorder(
                    increaseContrast ? surface.cardBorderHC : surface.panelBorder,
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        }
        .capiContainerShape(cornerRadius: cornerRadius)
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: false),
            value: appearanceKey
        )
    }

    @ViewBuilder
    private func opaqueBody(
        content: Content,
        shape: RoundedRectangle,
        surface: LauncherSurfacePalette,
        increaseContrast: Bool,
        appearanceKey: SurfaceAppearanceKey
    ) -> some View {
        ZStack {
            if hasShadow {
                fallbackExteriorShadow(shape: shape, isDark: surface.isDark)
            }

            shape
                .fill(surface.panelOpaqueFallback)
                .allowsHitTesting(false)

            content
                .clipShape(shape)

            shape
                .strokeBorder(
                    increaseContrast ? surface.cardBorderHC : surface.panelBorder,
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        }
        .capiContainerShape(cornerRadius: cornerRadius)
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: false),
            value: appearanceKey
        )
    }

    @ViewBuilder
    private func fallbackExteriorShadow(shape: RoundedRectangle, isDark: Bool) -> some View {
        GeometryReader { proxy in
            let pad = 46.z(zoom)
            let shadowColor = Color(hex: 0x080E0A)
            shape
                .fill(.black)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .shadow(
                    color: shadowColor.opacity(isDark ? 0.42 : 0.20),
                    radius: 16.z(zoom),
                    x: 0,
                    y: 7.z(zoom)
                )
                .shadow(
                    color: shadowColor.opacity(isDark ? 0.22 : 0.09),
                    radius: 4.5.z(zoom),
                    x: 0,
                    y: 2.z(zoom)
                )
                .frame(width: proxy.size.width + pad * 2.0, height: proxy.size.height + pad * 2.0)
                .mask {
                    ExteriorCutoutShape(cornerRadius: cornerRadius, inset: pad)
                        .fill(style: FillStyle(eoFill: true))
                        .frame(width: proxy.size.width + pad * 2.0, height: proxy.size.height + pad * 2.0)
                }
                .offset(x: -pad, y: -pad)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func launcherPanelSurface(
        surface: LauncherSurfacePalette,
        materialStyle: MaterialStyle,
        isSnapshotMode: Bool,
        cornerRadius: CGFloat = CapiRadius.shell,
        hasShadow: Bool = true
    ) -> some View {
        modifier(
            LauncherPanelSurfaceModifier(
                surface: surface,
                materialStyle: materialStyle,
                isSnapshotMode: isSnapshotMode,
                cornerRadius: cornerRadius,
                hasShadow: hasShadow
            )
        )
    }
}
