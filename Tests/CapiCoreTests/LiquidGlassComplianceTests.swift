import AppKit
import CapiCore
import CoreGraphics
import Foundation
import XCTest

/// Automated Apple HIG & Liquid Glass compliance suite (`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`).
/// Enforces Release Acceptance Gates `G-1`..`G-14` in code: layer isolation (no glass-on-glass),
/// concentric `CapiRadius` tokens, sliding-pill scope + Reduce Motion, zero selection weight jitter,
/// Accessibility trio fallbacks, native Settings `TabView`, and 100% valid official SF Symbols.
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

    // MARK: - Automated Source & Runtime Apple HIG Gates (Zero-Loophole Enforcement)

    func testGateG1AndG11_LayerIsolationNoGlassOnGlassAndAvailabilityGuards() throws {
        let root = try Self.repoRootURL()
        let sources = try Self.swiftFiles(under: "Sources")

        for url in sources {
            let relPath = Self.relativePath(url, root: root)
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))

            // .glassEffect(...) is permitted ONLY inside the L1 shell surface modifier.
            if relPath != "Sources/Capi/Theme/LauncherSurfaceTheme.swift" {
                let hits = try Self.allMatches(pattern: #"\.glassEffect\s*\("#, in: stripped)
                for hit in hits {
                    XCTFail("Gate G-11 (No Glass-on-Glass / Content-Layer Glass) violation at \(relPath):\(hit.line) — move shell glass to LauncherPanelSurfaceModifier or remove nested glass.")
                }
            }

            // `.glassEffect(.clear)` / `Glass.clear` is prohibited (§3.4).
            let clearHits = try Self.allMatches(pattern: #"(?:\.glassEffect\(\s*\.clear\b|\bGlass\.clear\b)"#, in: stripped)
            for hit in clearHits {
                XCTFail("Gate G-1 / §3.4 violation at \(relPath):\(hit.line) — Glass.clear is forbidden on floating shells; use .regular.")
            }

            // In Views/, AppKit NSGlassEffectView is permitted only on standalone banner window L1 host.
            if relPath.hasPrefix("Sources/Capi/Views/") && relPath != "Sources/Capi/Views/Notification/CapiNotificationBanner.swift" {
                let nsGlassHits = try Self.allMatches(pattern: #"\bNSGlassEffectView\b"#, in: stripped)
                for hit in nsGlassHits {
                    XCTFail("Gate G-1 / G-11 violation at \(relPath):\(hit.line) — NSGlassEffectView is restricted to standalone floating L1 shells.")
                }
            }
        }

        // Floating glass panel views must never use .buttonStyle(.glass) / .glassProminent (glass-on-glass).
        for relPath in try Self.floatingGlassViewPaths() {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            for hit in try Self.allMatches(pattern: #"\.buttonStyle\(\s*\.glass(?:Prominent)?\b"#, in: stripped) {
                XCTFail("Gate G-11 violation at \(relPath):\(hit.line) — floating L1 glass shells must use L2 vibrant fills (.capiGlassPillButton), never .buttonStyle(.glass*).")
            }
        }

        // Verify T1/T2/T3 availability guards & zero simulated sheen/rim/tint on T1 path.
        let themePath = "Sources/Capi/Theme/LauncherSurfaceTheme.swift"
        let theme = Self.stripSwiftCommentsPreservingLines(try Self.readSource(themePath))
        XCTAssertTrue(theme.contains("#if compiler(>=6.2)"), "Gate G-1: LauncherSurfaceTheme must guard macOS 26 APIs with #if compiler(>=6.2)")
        XCTAssertTrue(theme.contains("if #available(macOS 26.0, *)"), "Gate G-1: LauncherSurfaceTheme must guard .glassEffect with #available(macOS 26.0, *)")
        XCTAssertTrue(theme.contains(".glassEffect(.regular"), "Gate G-2: T1 shell must use native .glassEffect(.regular, ...)")
        XCTAssertTrue(theme.contains("fallbackVibrancyBody("), "Gate G-1: T2 macOS 14–15 vibrancy fallback required")
        XCTAssertTrue(theme.contains("opaqueBody("), "Gate G-1 / G-9: T3 Reduce Transparency opaque fallback required")

        if let r1 = theme.range(of: "if #available(macOS 26.0, *)"),
           let r2 = theme.range(of: "} else {", range: r1.upperBound..<theme.endIndex)
        {
            let t1Block = String(theme[r1.lowerBound..<r2.lowerBound])
            XCTAssertFalse(t1Block.contains("glassSheen"), "Gate G-2 / §3.3: T1 native Liquid Glass must not paint simulated sheen")
            XCTAssertFalse(t1Block.contains("rimGradient"), "Gate G-2 / §3.3: T1 native Liquid Glass must not paint simulated rim gradient")
            XCTAssertFalse(t1Block.contains(".tint("), "Gate G-2 / §3.3: T1 shell must not apply whole-surface .tint(...)")
        } else {
            XCTFail("Unable to locate T1 #available(macOS 26.0, *) -> else branch in \(themePath)")
        }

        let bannerPath = "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        let banner = Self.stripSwiftCommentsPreservingLines(try Self.readSource(bannerPath))
        XCTAssertTrue(banner.contains("#if compiler(>=6.2)"), "Gate G-1: CapiNotificationBanner must guard NSGlassEffectView with #if compiler(>=6.2)")
        XCTAssertTrue(banner.contains("#available(macOS 26.0, *)"), "Gate G-1: CapiNotificationBanner must guard NSGlassEffectView with #available(macOS 26.0, *)")
    }

    func testGateG7_FloatingViewsUseCanonicalConcentricRadiusTokens() throws {
        for relPath in try Self.floatingGlassViewPaths() {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            let hits = try Self.allMatches(pattern: #"cornerRadius:\s*([0-9]+(?:\.[0-9]+)?)"#, in: stripped)
            for hit in hits {
                let rawValue = hit.groups.first ?? "0"
                let numericValue = Double(rawValue) ?? 0
                if numericValue > 2.0 {
                    XCTFail("Gate G-7 concentricity violation at \(relPath):\(hit.line) — hardcoded cornerRadius \(rawValue)pt; use CapiRadius.* tokens or Capsule/Circle.")
                }
            }
        }
    }

    func testGateHIGSegmentedAndSlidingPill_ScopeReduceMotionAndZeroWeightJitter() throws {
        let root = try Self.repoRootURL()
        let allowedSlidingPillFiles: Set<String> = [
            "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"
        ]

        // 1. Sliding pill (`matchedGeometryEffect`) strictly limited to low-frequency peer/popover switchers & gated by Reduce Motion.
        for url in try Self.swiftFiles(under: "Sources") {
            let relPath = Self.relativePath(url, root: root)
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))
            let mgeHits = try Self.allMatches(pattern: #"\bmatchedGeometryEffect\s*\("#, in: stripped)
            guard !mgeHits.isEmpty else { continue }

            XCTAssertTrue(
                allowedSlidingPillFiles.contains(relPath),
                "HIG-MOT / M-12 violation at \(relPath):\(mgeHits[0].line) — matchedGeometryEffect sliding pill is only allowed on approved low-frequency peer switchers, never high-frequency lists."
            )
            XCTAssertTrue(
                stripped.contains("!reduceMotion"),
                "HIG-ACC violation in \(relPath): sliding pill matchedGeometryEffect must disable motion under Reduce Motion (!reduceMotion)."
            )
            XCTAssertTrue(
                stripped.contains("!isSnapshotMode") || stripped.contains("!model.isSnapshotMode"),
                "Gate G-10 violation in \(relPath): sliding pill matchedGeometryEffect must be disabled in isSnapshotMode."
            )
        }

        let launcherView = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Views/RootLauncherView.swift"))
        XCTAssertFalse(launcherView.contains("matchedGeometryEffect("), "HIG-MOT / M-12: high-frequency launcher list must never use matchedGeometryEffect trail")

        let clipboardView = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Views/ClipboardHistoryView.swift"))
        let clipboardMGECount = try Self.allMatches(pattern: #"\bmatchedGeometryEffect\s*\("#, in: clipboardView).count
        XCTAssertEqual(clipboardMGECount, 1, "HIG-MOT / M-11: ClipboardHistoryView should animate only the top filter strip (1 matchedGeometryEffect), never list rows")
        XCTAssertTrue(clipboardView.contains("id: \"clipFilter\""), "ClipboardHistoryView matchedGeometryEffect must remain scoped to clipFilter header tabs")

        // 2. Zero selection font-weight jitter (HIG Segmented Controls / M-45) across all Views.
        for url in try Self.swiftFiles(under: "Sources/Capi/Views") {
            let relPath = Self.relativePath(url, root: root)
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))
            let weightJitterHits = try Self.allMatches(
                pattern: #"weight:\s*(?:isSelected|isActive|selected|hovered|isHovered)\b\s*\?"#,
                in: stripped
            )
            for hit in weightJitterHits {
                XCTFail("HIG-SEG / M-45 font-weight jitter violation at \(relPath):\(hit.line) — keep font weight constant across selected/hover states.")
            }
        }

        // 3. Zero legacy `.pickerStyle(.segmented)` / `.menuStyle(.borderlessButton)` on floating glass panels.
        for relPath in try Self.floatingGlassViewPaths() {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            for hit in try Self.allMatches(pattern: #"\.pickerStyle\(\s*\.segmented\s*\)"#, in: stripped) {
                XCTFail("AGENTS.md §2 violation at \(relPath):\(hit.line) — forbidden .pickerStyle(.segmented) on floating glass shell; use L2 sliding capsule pills.")
            }
            for hit in try Self.allMatches(pattern: #"\.menuStyle\(\s*\.borderlessButton\s*\)"#, in: stripped) {
                XCTFail("AGENTS.md §2 violation at \(relPath):\(hit.line) — forbidden .menuStyle(.borderlessButton) on floating glass shell.")
            }
        }
    }

    func testGateG3AndG6_AppKitDurationAndDismissDiscipline() throws {
        let root = try Self.repoRootURL()
        for url in try Self.swiftFiles(under: "Sources") {
            let relPath = Self.relativePath(url, root: root)
            if relPath == "Sources/Capi/Theme/FlexokiTheme.swift" { continue }
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))
            let hits = try Self.allMatches(pattern: #"ctx\.duration\s*=\s*(?!0(?:\.0+)?\b)[0-9]"#, in: stripped)
            for hit in hits {
                XCTFail("Gate G-3 violation at \(relPath):\(hit.line) — non-zero AppKit ctx.duration must route through CapiMotion.")
            }
        }

        let launcherPanel = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/App/LauncherPanel.swift"))
        XCTAssertTrue(launcherPanel.contains("CapiMotion.runAppKitPresent("), "Gate G-6: LauncherPanel summon must route through CapiMotion.runAppKitPresent")
        XCTAssertTrue(launcherPanel.contains("CapiMotion.runAppKitDismiss("), "Gate G-6: LauncherPanel dismiss must route through CapiMotion.runAppKitDismiss")

        let banner = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Views/Notification/CapiNotificationBanner.swift"))
        XCTAssertTrue(banner.contains("CapiMotion.runAppKitPresent("), "Gate G-6: Notification banner show must route through CapiMotion.runAppKitPresent")
        XCTAssertTrue(banner.contains("CapiMotion.runAppKitDismiss("), "Gate G-6: Notification banner hide must route through CapiMotion.runAppKitDismiss")
    }

    func testGateG9AndG10_AccessibilityTrioAndSnapshotDeterminismContract() throws {
        let trioShellPaths = [
            "Sources/Capi/Theme/LauncherSurfaceTheme.swift",
            "Sources/Capi/Views/SettingsView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ]
        for relPath in trioShellPaths {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            XCTAssertTrue(stripped.contains("@Environment(\\.accessibilityReduceTransparency)"), "Gate G-9: \(relPath) must observe accessibilityReduceTransparency")
            XCTAssertTrue(stripped.contains("@Environment(\\.colorSchemeContrast)"), "Gate G-9: \(relPath) must observe colorSchemeContrast")
            XCTAssertTrue(stripped.contains("@Environment(\\.accessibilityReduceMotion)"), "Gate G-9: \(relPath) must observe accessibilityReduceMotion")
        }

        let contrastAwarePaths = [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Theme/FlexokiTheme.swift"
        ]
        for relPath in contrastAwarePaths {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            XCTAssertTrue(stripped.contains("@Environment(\\.colorSchemeContrast)"), "Gate G-9: \(relPath) must observe colorSchemeContrast")
        }

        let appKitAccessibilityPaths = [
            "Sources/Capi/App/AppDelegate.swift",
            "Sources/Capi/State/CapiAppModel.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift",
            "Sources/Capi/Views/Mascot/MascotController.swift"
        ]
        for relPath in appKitAccessibilityPaths {
            let stripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(relPath))
            XCTAssertTrue(
                stripped.contains("accessibilityDisplayOptionsDidChangeNotification"),
                "Gate G-9: AppKit controller \(relPath) must observe accessibilityDisplayOptionsDidChangeNotification"
            )
            XCTAssertTrue(
                stripped.contains("accessibilityDisplayShouldReduceMotion"),
                "Gate G-9: AppKit controller \(relPath) must read accessibilityDisplayShouldReduceMotion"
            )
        }

        let theme = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Theme/LauncherSurfaceTheme.swift"))
        XCTAssertTrue(theme.contains("transaction.disablesAnimations = true"), "Gate G-10: snapshot shell must disable animations")
    }

    func testGateHIGSettings_NativeTabViewAndGroupedForm() throws {
        let settings = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Views/SettingsView.swift"))
        XCTAssertTrue(settings.contains("TabView(selection:"), "HIG-SET / §7.6: SettingsView must use native TabView(selection:)")
        XCTAssertTrue(settings.contains(".tabItem"), "HIG-SET / §7.6: SettingsView tabs must use native .tabItem")
        XCTAssertTrue(settings.contains(".formStyle(.grouped)"), "HIG-SET / §7.6: SettingsView panes must use native .formStyle(.grouped)")
    }

    func testGateHIGIcons_AllSFSymbolsExistOnMacOSAndZeroHandDrawnViewIcons() throws {
        let root = try Self.repoRootURL()
        var discoveredSymbols: [(symbol: String, origin: String)] = []

        for cmd in BuiltInCommand.allCases {
            discoveredSymbols.append((cmd.symbolName, "BuiltInCommand.\(cmd)"))
        }
        for snap in WindowSnapAction.allCases {
            discoveredSymbols.append((snap.symbolName, "WindowSnapAction.\(snap)"))
        }

        let literalPattern = #"(?:systemName|systemSymbolName|systemImage|symbolName|iconSymbol)\s*(?::|=)\s*"([^"]+)""#
        let ternaryPattern = #"(?:systemName|symbolName|systemImage)\s*:\s*[^,\)\n]*\?\s*"([^"]+)"\s*:\s*"([^"]+)""#

        for url in try Self.swiftFiles(under: "Sources") {
            let relPath = Self.relativePath(url, root: root)
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))

            for hit in try Self.allMatches(pattern: literalPattern, in: stripped) {
                let sym = hit.groups.first ?? ""
                if sym.isEmpty || sym.contains("\\(") { continue }
                discoveredSymbols.append((sym, "\(relPath):\(hit.line)"))
            }
            for hit in try Self.allMatches(pattern: ternaryPattern, in: stripped) {
                for sym in hit.groups where !sym.isEmpty && !sym.contains("\\(") {
                    discoveredSymbols.append((sym, "\(relPath):\(hit.line)"))
                }
            }
        }

        // Also validate every `SettingsTab.symbolName` return literal in SettingsView.swift.
        let settingsPath = "Sources/Capi/Views/SettingsView.swift"
        let settingsStripped = Self.stripSwiftCommentsPreservingLines(try Self.readSource(settingsPath))
        if let tabRange = settingsStripped.range(of: "enum SettingsTab"),
           let bodyStart = settingsStripped.range(of: "var symbolName: String", range: tabRange.upperBound..<settingsStripped.endIndex),
           let bodyEnd = settingsStripped.range(of: "struct SettingsView:", range: bodyStart.upperBound..<settingsStripped.endIndex)
        {
            let symbolPropSlice = String(settingsStripped[bodyStart.lowerBound..<bodyEnd.lowerBound])
            let tabHits = try Self.allMatches(pattern: #"return\s+"([^"]+)""#, in: symbolPropSlice)
            XCTAssertGreaterThanOrEqual(tabHits.count, 4, "Expected at least 4 SettingsTab symbolName literals in \(settingsPath)")
            for hit in tabHits {
                if let sym = hit.groups.first, !sym.isEmpty {
                    discoveredSymbols.append((sym, "\(settingsPath)(SettingsTab.symbolName)"))
                }
            }
        } else {
            XCTFail("Unable to locate SettingsTab.symbolName in \(settingsPath)")
        }

        let uniqueSymbols = Set(discoveredSymbols.map(\.symbol))
        XCTAssertGreaterThanOrEqual(
            uniqueSymbols.count,
            75,
            "SF Symbol audit coverage unexpectedly low (\(uniqueSymbols.count) < 75)"
        )

        for entry in discoveredSymbols {
            XCTAssertNotNil(
                NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil),
                "HIG-SFS Official Apple Icon Gate failed at \(entry.origin): SF Symbol '\(entry.symbol)' does not exist in macOS AppKit NSImage(systemSymbolName:)."
            )
        }

        // Forbid custom hand-drawn Canvas/Path vector icons in Views/ (only MascotRenderer.swift is exempt per AGENTS.md §1).
        for url in try Self.swiftFiles(under: "Sources/Capi/Views") {
            let relPath = Self.relativePath(url, root: root)
            if relPath == "Sources/Capi/Views/Mascot/MascotRenderer.swift" { continue }
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))
            for hit in try Self.allMatches(pattern: #"\b(?:Canvas|Path)\s*[\(\{]"#, in: stripped) {
                XCTFail("HIG-SFS / AGENTS.md §1 violation at \(relPath):\(hit.line) — custom hand-drawn Canvas/Path graphic forbidden in Views/; use official SF Symbols or NSWorkspace app/file icons.")
            }
        }

        // Clipboard file rows & preview pane must render genuine macOS Finder icons via AppIconCache.iconForFile(.
        let clipboardSource = Self.stripSwiftCommentsPreservingLines(try Self.readSource("Sources/Capi/Views/ClipboardHistoryView.swift"))
        XCTAssertTrue(
            clipboardSource.contains("iconForFile("),
            "HIG-SFS Official Apple Icon Gate failed: ClipboardHistoryView.swift must render genuine macOS file icons via AppIconCache.shared.iconForFile("
        )
    }

    // MARK: - Gate G-15: Apple Live Activities / Dynamic Island HIG Compliance

    func testGateG15_DynamicIslandAndLiveActivitiesHIGCompliance() throws {
        let root = try Self.repoRootURL()
        let standardSource = try Self.readSource("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        for token in [
            "HIG-LA",
            "API-DI",
            "compactLeading",
            "compactTrailing",
            "DynamicIslandExpandedRegion",
            "#000000",
            "G-15"
        ] {
            XCTAssertTrue(
                standardSource.contains(token),
                "LIQUID_GLASS_HIG_STANDARD.md must document Apple Live Activities / Dynamic Island spec token '\(token)'"
            )
        }

        // 1. Enforce HIG-LA / API-DI rules on any Swift Dynamic Island / Notch view files under Sources/Capi/Views
        let allViewFiles = try Self.swiftFiles(under: "Sources/Capi/Views")
        let islandSwiftFiles = allViewFiles.filter { url in
            let lower = url.lastPathComponent.lowercased()
            return lower.contains("notch") || lower.contains("island") || lower.contains("liveactivity")
        }
        for url in islandSwiftFiles {
            let relPath = Self.relativePath(url, root: root)
            let stripped = Self.stripSwiftCommentsPreservingLines(try String(contentsOf: url, encoding: .utf8))
            XCTAssertTrue(
                stripped.contains("0x000000") || stripped.contains("Color.black") || stripped.contains(".black"),
                "G-15 violation in \(relPath): Dynamic Island must fuse using pure #000000 black"
            )
            XCTAssertTrue(
                stripped.contains("compactLeading") && stripped.contains("compactTrailing"),
                "G-15 violation in \(relPath): Dynamic Island must structure compactLeading + compactTrailing regions"
            )
            XCTAssertTrue(
                stripped.contains("expanded") || stripped.contains("DynamicIslandExpandedRegion"),
                "G-15 violation in \(relPath): Dynamic Island must define Apple expanded regions (.leading, .trailing, .center, .bottom)"
            )
            for forbidden in ["ScrollView", "LazyVStack", "List(", "List {", "TextField", "Divider()", "Toggle("] {
                XCTAssertFalse(
                    stripped.contains(forbidden),
                    "G-15 HIG-LA violation in \(relPath): '\(forbidden)' is forbidden inside Dynamic Island (don't scroll / no multi-row checklists)"
                )
            }
            let buttonMatches = try Self.allMatches(pattern: #"\bButton\s*[\(\{]"#, in: stripped)
            XCTAssertLessThanOrEqual(
                buttonMatches.count,
                2,
                "G-15 HIG-LA violation in \(relPath): Dynamic Island expanded bottom supports at most 2 concentric capsule action buttons"
            )
        }

        // 2. Enforce Gate G-15 on .private/*island*.html and .private/*notch*.html prototypes when present
        let privateDir = root.appendingPathComponent(".private", isDirectory: true)
        if FileManager.default.fileExists(atPath: privateDir.path),
           let items = try? FileManager.default.contentsOfDirectory(at: privateDir, includingPropertiesForKeys: nil)
        {
            let islandPrototypes = items.filter { url in
                let lower = url.lastPathComponent.lowercased()
                return url.pathExtension == "html" && (lower.contains("island") || lower.contains("notch"))
            }
            for htmlURL in islandPrototypes {
                let html = try String(contentsOf: htmlURL, encoding: .utf8)
                let name = htmlURL.lastPathComponent
                XCTAssertFalse(
                    html.contains("#050608"),
                    "G-15 violation in \(name): off-black #050608 forbidden; Dynamic Island must fuse with pure #000000 hardware black"
                )
                XCTAssertTrue(
                    html.contains("#000000"),
                    "G-15 violation in \(name): Dynamic Island surface must specify pure #000000"
                )
                let islandCSSMatches = try Self.allMatches(
                    pattern: #"\.(?:notch-island|dynamic-island)(?:\.expanded)?\s*\{([^\}]*)\}"#,
                    in: html
                )
                for block in islandCSSMatches {
                    let css = block.groups.first ?? ""
                    XCTAssertFalse(
                        css.contains("border: 1px") || css.contains("border:1px") || css.contains("border-color:"),
                        "G-15 violation in \(name): Dynamic Island shell must have 0pt outer border (found stroke in .notch-island/.dynamic-island CSS)"
                    )
                }
                for forbidden in ["nd-check", "nd-row", "type=\"checkbox\"", "notch-drawer"] {
                    XCTAssertFalse(
                        html.contains(forbidden),
                        "G-15 HIG-LA violation in \(name): multi-row checklist / drawer pattern '\(forbidden)' is forbidden in Dynamic Island"
                    )
                }
                for requiredToken in [
                    "di-ear",
                    "di-compact-leading",
                    "di-compact-trailing",
                    "di-expanded-leading",
                    "di-expanded-trailing",
                    "di-expanded-center",
                    "di-expanded-bottom"
                ] {
                    XCTAssertTrue(
                        html.contains(requiredToken),
                        "G-15 HIG-LA / API-DI violation in \(name): missing required Apple Dynamic Island region '\(requiredToken)'"
                    )
                }
                XCTAssertTrue(
                    html.contains("⌘⌘"),
                    "G-15 product entry violation in \(name): Launcher entry must showcase Kooro's core ⌘⌘ trigger"
                )
                XCTAssertFalse(
                    html.contains("⌥Space") || html.contains("⌥ Space"),
                    "G-15 product entry violation in \(name): ⌥Space must never replace Kooro's core ⌘⌘ Launcher entry"
                )
            }
        }
    }

    // MARK: - Source Compliance Helpers

    private static func repoRootURL(filePath: String = #filePath) throws -> URL {
        let url = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = url.appendingPathComponent("Sources/Capi", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourcesDir.path) else {
            throw NSError(
                domain: "LiquidGlassComplianceTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to locate Sources/Capi from \(filePath)"]
            )
        }
        return url
    }

    private static func readSource(_ relativePath: String) throws -> String {
        let url = try repoRootURL().appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func relativePath(_ url: URL, root: URL) -> String {
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        if url.path.hasPrefix(prefix) {
            return String(url.path.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    private static func swiftFiles(under relativeDir: String) throws -> [URL] {
        let base = try repoRootURL().appendingPathComponent(relativeDir, isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        var urls: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            urls.append(fileURL)
        }
        return urls.sorted { $0.path < $1.path }
    }

    private static func floatingGlassViewPaths() throws -> [String] {
        let root = try repoRootURL()
        var paths = [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/CapiPanelRootView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/ExpandingComposerField.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ]
        paths.append(contentsOf: try swiftFiles(under: "Sources/Capi/Views/Launcher").map { relativePath($0, root: root) })
        return paths
    }

    private static func allMatches(
        pattern: String,
        in text: String
    ) throws -> [(line: Int, match: NSTextCheckingResult, groups: [String])] {
        let regex = try NSRegularExpression(pattern: pattern)
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        return regex.matches(in: text, range: range).map { m in
            var groups: [String] = []
            if m.numberOfRanges > 1 {
                for idx in 1..<m.numberOfRanges {
                    let r = m.range(at: idx)
                    groups.append(r.location != NSNotFound ? nsText.substring(with: r) : "")
                }
            }
            return (lineNumber(forUTF16Location: m.range.location, in: nsText), m, groups)
        }
    }

    private static func lineNumber(forUTF16Location location: Int, in text: NSString) -> Int {
        let capped = min(max(0, location), text.length)
        var line = 1
        for i in 0..<capped where text.character(at: i) == 10 { // '\n'
            line += 1
        }
        return line
    }

    private static func stripSwiftCommentsPreservingLines(_ source: String) -> String {
        let chars = Array(source)
        var out = chars
        var i = 0
        while i < chars.count {
            if chars[i] == "\"" {
                if i + 2 < chars.count && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    i += 3
                    while i < chars.count {
                        if chars[i] == "\\" {
                            i += min(2, chars.count - i)
                            continue
                        }
                        if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                            i += 3
                            break
                        }
                        i += 1
                    }
                    continue
                } else {
                    i += 1
                    while i < chars.count {
                        if chars[i] == "\\" {
                            i += min(2, chars.count - i)
                            continue
                        }
                        let ch = chars[i]
                        i += 1
                        if ch == "\"" || ch == "\n" {
                            break
                        }
                    }
                    continue
                }
            }
            if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" {
                    out[i] = " "
                    i += 1
                }
                continue
            }
            if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "*" {
                out[i] = " "
                out[i + 1] = " "
                i += 2
                var depth = 1
                while i < chars.count && depth > 0 {
                    if i + 1 < chars.count && chars[i] == "/" && chars[i + 1] == "*" {
                        depth += 1
                        out[i] = " "
                        out[i + 1] = " "
                        i += 2
                    } else if i + 1 < chars.count && chars[i] == "*" && chars[i + 1] == "/" {
                        depth -= 1
                        out[i] = " "
                        out[i + 1] = " "
                        i += 2
                    } else {
                        if chars[i] != "\n" {
                            out[i] = " "
                        }
                        i += 1
                    }
                }
                continue
            }
            i += 1
        }
        return String(out)
    }
}
