import CoreGraphics
import Foundation

/// Canonical concentric corner-radius tokens for Capi's Liquid Glass & fallback surfaces.
/// Implements the concentric formula `R_inner = max(R_min, R_outer - p)` from
/// `Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md` (§4).
public enum CapiRadius {
    public static let shell: CGFloat = 22
    public static let banner: CGFloat = 20
    public static let popover: CGFloat = 14
    public static let popoverRow: CGFloat = 8
    public static let shellInset: CGFloat = 8
    public static let inner: CGFloat = 14
    public static let nested: CGFloat = 6
    public static let clipboardPaneInner: CGFloat = 8
    public static let minConcentric: CGFloat = 6
    public static let iconTile: CGFloat = 6
    public static let keycap: CGFloat = 5
    public static let thumbnail: CGFloat = 4

    public static func concentric(outer: CGFloat, inset: CGFloat, minimum: CGFloat = minConcentric) -> CGFloat {
        max(minimum, outer - inset)
    }
}

/// Canonical motion duration & spring parameters for `CapiMotion` (§6.1).
/// Shared between `Capi` (SwiftUI/AppKit motion engine) and `CapiCoreTests` (Gate G-5).
public enum CapiMotionMetrics {
    public static let glideDuration: Double = 0.16
    public static let glideReduceMotionDuration: Double = 0.10

    public static let standardDuration: Double = 0.28
    public static let standardReduceMotionDuration: Double = 0.18

    public static let emphasizedDuration: Double = 0.32
    public static let emphasizedBounce: Double = 0.15
    public static let emphasizedReduceMotionDuration: Double = 0.18

    public static let presentDuration: Double = 0.24
    public static let presentReduceMotionDuration: Double = 0.15

    public static let dismissDuration: Double = 0.18
    public static let dismissReduceMotionDuration: Double = 0.12

    public static let resizeDuration: Double = 0.28
    public static let resizeReduceMotionDuration: Double = 0.0

    public static let microFadeDuration: Double = 0.10

    public static func glide(reduceMotion: Bool) -> Double {
        reduceMotion ? glideReduceMotionDuration : glideDuration
    }

    public static func standard(reduceMotion: Bool) -> Double {
        reduceMotion ? standardReduceMotionDuration : standardDuration
    }

    public static func emphasized(reduceMotion: Bool) -> Double {
        reduceMotion ? emphasizedReduceMotionDuration : emphasizedDuration
    }

    public static func present(reduceMotion: Bool) -> Double {
        reduceMotion ? presentReduceMotionDuration : presentDuration
    }

    public static func dismiss(reduceMotion: Bool) -> Double {
        reduceMotion ? dismissReduceMotionDuration : dismissDuration
    }

    public static func resize(reduceMotion: Bool) -> Double {
        reduceMotion ? resizeReduceMotionDuration : resizeDuration
    }

    public static func microFade(reduceMotion: Bool) -> Double {
        microFadeDuration
    }
}

/// sRGB color tuple used by `CapiContrastMath` and canonical surface token specs.
public struct CapiRGBA: Equatable, Hashable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
        self.a = alpha
    }

    public var opaque: CapiRGBA {
        CapiRGBA(r: r, g: g, b: b, a: 1.0)
    }
}

/// WCAG 2.1 sRGB relative luminance, alpha compositing, and contrast-ratio calculations (Gate G-8).
public enum CapiContrastMath {
    /// Minimum WCAG 2.1 AA contrast ratio for regular text `<= 17pt`.
    public static let smallTextMinimum: Double = 4.5
    /// Minimum WCAG 2.1 contrast ratio for large/bold text, essential glyphs, and Increase Contrast borders.
    public static let nonTextMinimum: Double = 3.0

    /// WCAG 2.1 sRGB channel linearization (IEC 61966-2-1 threshold `0.04045`).
    public static func linearize(_ channel: Double) -> Double {
        let clamped = min(1.0, max(0.0, channel))
        if clamped <= 0.04045 {
            return clamped / 12.92
        }
        return pow((clamped + 0.055) / 1.055, 2.4)
    }

    /// Relative luminance `L in [0, 1]` for an opaque sRGB color.
    public static func relativeLuminance(_ color: CapiRGBA) -> Double {
        0.2126 * linearize(color.r)
            + 0.7152 * linearize(color.g)
            + 0.0722 * linearize(color.b)
    }

    /// Alpha-composites `foreground` over an opaque `background` in sRGB space.
    public static func composite(_ foreground: CapiRGBA, over background: CapiRGBA) -> CapiRGBA {
        let alpha = min(1.0, max(0.0, foreground.a))
        return CapiRGBA(
            r: foreground.r * alpha + background.r * (1.0 - alpha),
            g: foreground.g * alpha + background.g * (1.0 - alpha),
            b: foreground.b * alpha + background.b * (1.0 - alpha),
            a: 1.0
        )
    }

    /// Contrast ratio (`1.0 ... 21.0`) of `foreground` composited over an opaque `background`.
    public static func contrastRatio(foreground: CapiRGBA, over background: CapiRGBA) -> Double {
        let effectiveBackground = background.opaque
        let effectiveForeground = foreground.a < 1.0
            ? composite(foreground, over: effectiveBackground)
            : foreground
        let l1 = relativeLuminance(effectiveForeground)
        let l2 = relativeLuminance(effectiveBackground)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// Contrast ratio of `foreground` over a translucent `surface` blended on top of an opaque `backdrop`.
    public static func contrastRatio(
        foreground: CapiRGBA,
        overSurface surface: CapiRGBA,
        onBackdrop backdrop: CapiRGBA
    ) -> Double {
        let effectiveSurface = composite(surface, over: backdrop.opaque)
        return contrastRatio(foreground: foreground, over: effectiveSurface)
    }
}

/// Canonical sRGB palette values shared between `LauncherSurfacePalette`, `FlexokiPalette`,
/// and `LiquidGlassComplianceTests` so WCAG 2.1 contrast assertions test the exact shipped values.
public enum CapiSurfaceColorSpec {
    public struct PolarityTokens: Equatable, Sendable {
        public let panelOpaqueFallback: CapiRGBA
        public let panelBg: CapiRGBA
        public let flexokiGround: CapiRGBA
        public let ink: CapiRGBA
        public let ink2: CapiRGBA
        public let ink3: CapiRGBA
        public let placeholder: CapiRGBA
        public let sendBg: CapiRGBA
        public let sendFg: CapiRGBA
        public let hairlineHC: CapiRGBA
        public let cardBorderHC: CapiRGBA
        public let pillBorderHC: CapiRGBA
        public let selectedRowStroke: CapiRGBA
        public let flexokiBorderHC: CapiRGBA
        public let flexokiBorderStrongHC: CapiRGBA

        public init(
            panelOpaqueFallback: CapiRGBA,
            panelBg: CapiRGBA,
            flexokiGround: CapiRGBA,
            ink: CapiRGBA,
            ink2: CapiRGBA,
            ink3: CapiRGBA,
            placeholder: CapiRGBA,
            sendBg: CapiRGBA,
            sendFg: CapiRGBA,
            hairlineHC: CapiRGBA,
            cardBorderHC: CapiRGBA,
            pillBorderHC: CapiRGBA,
            selectedRowStroke: CapiRGBA,
            flexokiBorderHC: CapiRGBA,
            flexokiBorderStrongHC: CapiRGBA
        ) {
            self.panelOpaqueFallback = panelOpaqueFallback
            self.panelBg = panelBg
            self.flexokiGround = flexokiGround
            self.ink = ink
            self.ink2 = ink2
            self.ink3 = ink3
            self.placeholder = placeholder
            self.sendBg = sendBg
            self.sendFg = sendFg
            self.hairlineHC = hairlineHC
            self.cardBorderHC = cardBorderHC
            self.pillBorderHC = pillBorderHC
            self.selectedRowStroke = selectedRowStroke
            self.flexokiBorderHC = flexokiBorderHC
            self.flexokiBorderStrongHC = flexokiBorderStrongHC
        }
    }

    public static let smokedDark = PolarityTokens(
        panelOpaqueFallback: CapiRGBA(hex: 0x252927),
        panelBg: CapiRGBA(r: 40.0 / 255.0, g: 44.0 / 255.0, b: 42.0 / 255.0, a: 0.72),
        flexokiGround: CapiRGBA(hex: 0x1A1D1C),
        ink: CapiRGBA(hex: 0xF5F7F6, alpha: 1.0),
        ink2: CapiRGBA(hex: 0xF5F7F6, alpha: 0.72),
        ink3: CapiRGBA(hex: 0xF5F7F6, alpha: 0.58),
        placeholder: CapiRGBA(hex: 0xF5F7F6, alpha: 0.58),
        sendBg: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 1.0),
        sendFg: CapiRGBA(hex: 0x141716, alpha: 1.0),
        hairlineHC: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.42),
        cardBorderHC: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.46),
        pillBorderHC: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.50),
        selectedRowStroke: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.52),
        flexokiBorderHC: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.46),
        flexokiBorderStrongHC: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 0.62)
    )

    public static let frostedLight = PolarityTokens(
        panelOpaqueFallback: CapiRGBA(hex: 0xF4F6F4),
        panelBg: CapiRGBA(r: 247.0 / 255.0, g: 249.0 / 255.0, b: 247.0 / 255.0, a: 0.76),
        flexokiGround: CapiRGBA(hex: 0xF4F6F4),
        ink: CapiRGBA(hex: 0x161A18, alpha: 1.0),
        ink2: CapiRGBA(hex: 0x161A18, alpha: 0.72),
        ink3: CapiRGBA(hex: 0x161A18, alpha: 0.62),
        placeholder: CapiRGBA(hex: 0x161A18, alpha: 0.62),
        sendBg: CapiRGBA(hex: 0x161A18, alpha: 1.0),
        sendFg: CapiRGBA(r: 1.0, g: 1.0, b: 1.0, a: 1.0),
        hairlineHC: CapiRGBA(hex: 0x141A16, alpha: 0.50),
        cardBorderHC: CapiRGBA(hex: 0x141A16, alpha: 0.54),
        pillBorderHC: CapiRGBA(hex: 0x141A16, alpha: 0.58),
        selectedRowStroke: CapiRGBA(hex: 0x141A16, alpha: 0.60),
        flexokiBorderHC: CapiRGBA(hex: 0x141A16, alpha: 0.54),
        flexokiBorderStrongHC: CapiRGBA(hex: 0x141A16, alpha: 0.68)
    )
}
