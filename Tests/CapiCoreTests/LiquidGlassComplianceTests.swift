import CapiCore
import CoreGraphics
import XCTest

/// Unit-test compliance suite for `Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`
/// verifying Release Acceptance Gates `G-5` (Motion), `G-7` (Concentric Geometry), and `G-8` (WCAG 2.1 Contrast).
final class LiquidGlassComplianceTests: XCTestCase {
    // MARK: - Gate G-7: Concentric Corner Geometry (§4.3 & §4.4)

    func testConcentricRadiusTokensMatchCanonicalStandard() {
        XCTAssertEqual(CapiRadius.shell, 22)
        XCTAssertEqual(CapiRadius.banner, 20)
        XCTAssertEqual(CapiRadius.popover, 14)
        XCTAssertEqual(CapiRadius.popoverRow, 8)
        XCTAssertEqual(CapiRadius.shellInset, 8)
        XCTAssertEqual(CapiRadius.inner, 14)
        XCTAssertEqual(CapiRadius.nested, 6)
        XCTAssertEqual(CapiRadius.clipboardPaneInner, 8)
        XCTAssertEqual(CapiRadius.minConcentric, 6)
        XCTAssertEqual(CapiRadius.iconTile, 6)
        XCTAssertEqual(CapiRadius.keycap, 5)
        XCTAssertEqual(CapiRadius.thumbnail, 4)
    }

    func testConcentricFormulaSatisfiesAllStandardTableRows() {
        // Search well, tray/app/command rows, stage cards, clipboard feed rows, cockpit drawers/cards/composer (R22, p=8 -> 14)
        XCTAssertEqual(
            CapiRadius.concentric(outer: CapiRadius.shell, inset: CapiRadius.shellInset),
            CapiRadius.inner
        )

        // ⌘K popover rows (R14, p=6 -> 8)
        XCTAssertEqual(
            CapiRadius.concentric(outer: CapiRadius.popover, inset: 6),
            CapiRadius.popoverRow
        )

        // Nested inner blocks in stage / cockpit stream cards (R14, p=8..12 -> floored at R_min = 6)
        XCTAssertEqual(
            CapiRadius.concentric(outer: CapiRadius.inner, inset: 8),
            CapiRadius.nested
        )
        XCTAssertEqual(
            CapiRadius.concentric(outer: CapiRadius.inner, inset: 12),
            CapiRadius.nested
        )

        // Clipboard preview swatch & value rows inside 14pt padded pane (R22, p=14 -> 8)
        XCTAssertEqual(
            CapiRadius.concentric(outer: CapiRadius.shell, inset: 14),
            CapiRadius.clipboardPaneInner
        )

        // Zoom invariance across 0.85x, 1.0x, 1.6x (V-8 / P-14)
        for zoom in [0.85, 1.0, 1.6] as [CGFloat] {
            let innerScaled = CapiRadius.concentric(
                outer: CapiRadius.shell * zoom,
                inset: CapiRadius.shellInset * zoom,
                minimum: CapiRadius.minConcentric * zoom
            )
            XCTAssertEqual(innerScaled, CapiRadius.inner * zoom, accuracy: 0.0001)
        }
    }

    // MARK: - Gate G-5: CapiMotionMetrics Normal & Reduce Motion Contract (§6.1)

    func testMotionMetricsMatchStandardDurationsAndReduceMotionContract() {
        XCTAssertEqual(CapiMotionMetrics.glide(reduceMotion: false), 0.16, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.glide(reduceMotion: true), 0.10, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.standard(reduceMotion: false), 0.28, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.standard(reduceMotion: true), 0.18, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.emphasized(reduceMotion: false), 0.32, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.emphasizedBounce, 0.15, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.emphasized(reduceMotion: true), 0.18, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.present(reduceMotion: false), 0.24, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.present(reduceMotion: true), 0.15, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.dismiss(reduceMotion: false), 0.18, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.dismiss(reduceMotion: true), 0.12, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.resize(reduceMotion: false), 0.28, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.resize(reduceMotion: true), 0.0, accuracy: 0.0001)

        XCTAssertEqual(CapiMotionMetrics.microFade(reduceMotion: false), 0.10, accuracy: 0.0001)
        XCTAssertEqual(CapiMotionMetrics.microFade(reduceMotion: true), 0.10, accuracy: 0.0001)

        // HIG-Motion brevity & Reduce Motion monotonicity
        let normalDurations = [
            CapiMotionMetrics.glide(reduceMotion: false),
            CapiMotionMetrics.standard(reduceMotion: false),
            CapiMotionMetrics.emphasized(reduceMotion: false),
            CapiMotionMetrics.present(reduceMotion: false),
            CapiMotionMetrics.dismiss(reduceMotion: false),
            CapiMotionMetrics.resize(reduceMotion: false),
            CapiMotionMetrics.microFade(reduceMotion: false)
        ]
        let rmDurations = [
            CapiMotionMetrics.glide(reduceMotion: true),
            CapiMotionMetrics.standard(reduceMotion: true),
            CapiMotionMetrics.emphasized(reduceMotion: true),
            CapiMotionMetrics.present(reduceMotion: true),
            CapiMotionMetrics.dismiss(reduceMotion: true),
            CapiMotionMetrics.resize(reduceMotion: true),
            CapiMotionMetrics.microFade(reduceMotion: true)
        ]
        for (normal, rm) in zip(normalDurations, rmDurations) {
            XCTAssertLessThanOrEqual(normal, 0.35, "HIG-Motion requires brief launcher transitions")
            XCTAssertLessThanOrEqual(rm, normal, "Reduce Motion duration must never exceed normal duration")
        }
    }

    // MARK: - Gate G-8: WCAG 2.1 sRGB Contrast & Increase Contrast Compliance (§8.1 & §8.2)

    func testContrastMathSanity() {
        let black = CapiRGBA(r: 0, g: 0, b: 0)
        let white = CapiRGBA(r: 1, g: 1, b: 1)

        XCTAssertEqual(CapiContrastMath.contrastRatio(foreground: white, over: black), 21.0, accuracy: 0.01)
        XCTAssertEqual(CapiContrastMath.contrastRatio(foreground: black, over: white), 21.0, accuracy: 0.01)
        XCTAssertEqual(CapiContrastMath.contrastRatio(foreground: white, over: white), 1.0, accuracy: 0.001)
        XCTAssertEqual(CapiContrastMath.contrastRatio(foreground: black, over: black), 1.0, accuracy: 0.001)
    }

    func testSmokedDarkTextAndPlaceholderMeetWCAGSmallTextThreshold() {
        let dark = CapiSurfaceColorSpec.smokedDark
        let snapshotBackdrop = CapiRGBA(hex: 0x101412)
        let baselineOpaqueRef = CapiRGBA(hex: 0x2E3230)

        let textTokens: [(String, CapiRGBA)] = [
            ("ink", dark.ink),
            ("ink2", dark.ink2),
            ("ink3", dark.ink3),
            ("placeholder", dark.placeholder)
        ]

        for (name, token) in textTokens {
            let overOpaque = CapiContrastMath.contrastRatio(foreground: token, over: dark.panelOpaqueFallback)
            let overPanelSolid = CapiContrastMath.contrastRatio(foreground: token, over: dark.panelBg.opaque)
            let overPanelBlended = CapiContrastMath.contrastRatio(
                foreground: token,
                overSurface: dark.panelBg,
                onBackdrop: snapshotBackdrop
            )
            let overBaselineRef = CapiContrastMath.contrastRatio(foreground: token, over: baselineOpaqueRef)
            let overFlexokiGround = CapiContrastMath.contrastRatio(foreground: token, over: dark.flexokiGround)

            XCTAssertGreaterThanOrEqual(
                overOpaque,
                CapiContrastMath.smallTextMinimum,
                "smokedDark.\(name) over panelOpaqueFallback (\(overOpaque)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overPanelSolid,
                CapiContrastMath.smallTextMinimum,
                "smokedDark.\(name) over panelBg (\(overPanelSolid)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overPanelBlended,
                CapiContrastMath.smallTextMinimum,
                "smokedDark.\(name) over blended panelBg (\(overPanelBlended)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overBaselineRef,
                CapiContrastMath.smallTextMinimum,
                "smokedDark.\(name) over #2E3230 reference (\(overBaselineRef)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overFlexokiGround,
                CapiContrastMath.smallTextMinimum,
                "smokedDark.\(name) over flexokiGround (\(overFlexokiGround)) must be >= 4.5:1"
            )
        }

        let sendContrast = CapiContrastMath.contrastRatio(foreground: dark.sendFg, over: dark.sendBg)
        XCTAssertGreaterThanOrEqual(sendContrast, CapiContrastMath.smallTextMinimum)
    }

    func testFrostedLightTextAndPlaceholderMeetWCAGSmallTextThreshold() {
        let light = CapiSurfaceColorSpec.frostedLight
        let snapshotBackdrop = CapiRGBA(hex: 0xE6EAE7)
        let baselineOpaqueRef = CapiRGBA(hex: 0xF3F5F3)

        let textTokens: [(String, CapiRGBA)] = [
            ("ink", light.ink),
            ("ink2", light.ink2),
            ("ink3", light.ink3),
            ("placeholder", light.placeholder)
        ]

        for (name, token) in textTokens {
            let overOpaque = CapiContrastMath.contrastRatio(foreground: token, over: light.panelOpaqueFallback)
            let overPanelSolid = CapiContrastMath.contrastRatio(foreground: token, over: light.panelBg.opaque)
            let overPanelBlended = CapiContrastMath.contrastRatio(
                foreground: token,
                overSurface: light.panelBg,
                onBackdrop: snapshotBackdrop
            )
            let overBaselineRef = CapiContrastMath.contrastRatio(foreground: token, over: baselineOpaqueRef)
            let overFlexokiGround = CapiContrastMath.contrastRatio(foreground: token, over: light.flexokiGround)

            XCTAssertGreaterThanOrEqual(
                overOpaque,
                CapiContrastMath.smallTextMinimum,
                "frostedLight.\(name) over panelOpaqueFallback (\(overOpaque)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overPanelSolid,
                CapiContrastMath.smallTextMinimum,
                "frostedLight.\(name) over panelBg (\(overPanelSolid)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overPanelBlended,
                CapiContrastMath.smallTextMinimum,
                "frostedLight.\(name) over blended panelBg (\(overPanelBlended)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overBaselineRef,
                CapiContrastMath.smallTextMinimum,
                "frostedLight.\(name) over #F3F5F3 reference (\(overBaselineRef)) must be >= 4.5:1"
            )
            XCTAssertGreaterThanOrEqual(
                overFlexokiGround,
                CapiContrastMath.smallTextMinimum,
                "frostedLight.\(name) over flexokiGround (\(overFlexokiGround)) must be >= 4.5:1"
            )
        }

        let sendContrast = CapiContrastMath.contrastRatio(foreground: light.sendFg, over: light.sendBg)
        XCTAssertGreaterThanOrEqual(sendContrast, CapiContrastMath.smallTextMinimum)
    }

    func testIncreaseContrastBordersAndSelectionStrokesMeetNonTextThreshold() {
        for (label, spec) in [
            ("smokedDark", CapiSurfaceColorSpec.smokedDark),
            ("frostedLight", CapiSurfaceColorSpec.frostedLight)
        ] {
            let hcBorders: [(String, CapiRGBA)] = [
                ("hairlineHC", spec.hairlineHC),
                ("cardBorderHC", spec.cardBorderHC),
                ("pillBorderHC", spec.pillBorderHC),
                ("selectedRowStroke", spec.selectedRowStroke)
            ]

            for (name, border) in hcBorders {
                let overOpaque = CapiContrastMath.contrastRatio(foreground: border, over: spec.panelOpaqueFallback)
                XCTAssertGreaterThanOrEqual(
                    overOpaque,
                    CapiContrastMath.nonTextMinimum,
                    "\(label).\(name) over panelOpaqueFallback (\(overOpaque)) must be >= 3.0:1"
                )
            }

            let flexBorder = CapiContrastMath.contrastRatio(foreground: spec.flexokiBorderHC, over: spec.flexokiGround)
            let flexBorderStrong = CapiContrastMath.contrastRatio(foreground: spec.flexokiBorderStrongHC, over: spec.flexokiGround)
            XCTAssertGreaterThanOrEqual(flexBorder, CapiContrastMath.nonTextMinimum)
            XCTAssertGreaterThanOrEqual(flexBorderStrong, CapiContrastMath.nonTextMinimum)
        }
    }
}
