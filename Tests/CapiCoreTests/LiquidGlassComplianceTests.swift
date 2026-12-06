import AppKit
import CapiCore
import CoreGraphics
import Foundation
import XCTest

/// Automated Apple HIG & Liquid Glass compliance suite (`Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md`).
/// Enforces Release Acceptance Gates `G-1`..`G-15` in code: layer isolation (no glass-on-glass),
/// concentric `CapiRadius` tokens, sliding-pill scope + Reduce Motion, zero selection weight jitter,
/// Accessibility trio fallbacks, native Settings `TabView`, 100% valid official SF Symbols, and
/// Apple Live Activities / Dynamic Island (`HIG-LA` / `API-DI`) parity.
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
        let sources = try Self.swiftFiles(under: "Sources").map { url in
            (relPath: Self.relativePath(url, root: root), content: try String(contentsOf: url, encoding: .utf8))
        }
        let floatingPanels = try Self.floatingGlassViewPaths().map { rel in
            (relPath: rel, content: try Self.readSource(rel))
        }
        let theme = try Self.readSource("Sources/Capi/Theme/LauncherSurfaceTheme.swift")
        let banner = try Self.readSource("Sources/Capi/Views/Notification/CapiNotificationBanner.swift")

        let failures = try Self.validateLayerIsolation(
            sources: sources,
            floatingPanels: floatingPanels,
            themeSource: theme,
            bannerSource: banner
        )
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateLayerIsolation(
        sources: [(relPath: String, content: String)],
        floatingPanels: [(relPath: String, content: String)],
        themeSource: String,
        bannerSource: String
    ) throws -> [String] {
        var failures: [String] = []

        for file in sources {
            let relPath = file.relPath
            let stripped = stripSwiftCommentsPreservingLines(file.content)

            if relPath != "Sources/Capi/Theme/LauncherSurfaceTheme.swift" {
                for hit in try allMatches(pattern: #"\.glassEffect\s*\("#, in: stripped) {
                    failures.append("Gate G-11 (No Glass-on-Glass / Content-Layer Glass) violation at \(relPath):\(hit.line) — move shell glass to LauncherPanelSurfaceModifier or remove nested glass.")
                }
            }

            for hit in try allMatches(pattern: #"(?:\.glassEffect\(\s*\.clear\b|\bGlass\.clear\b)"#, in: stripped) {
                failures.append("Gate G-1 / §3.4 violation at \(relPath):\(hit.line) — Glass.clear is forbidden on floating shells; use .regular.")
            }

            if relPath.hasPrefix("Sources/Capi/Views/") && relPath != "Sources/Capi/Views/Notification/CapiNotificationBanner.swift" {
                for hit in try allMatches(pattern: #"\bNSGlassEffectView\b"#, in: stripped) {
                    failures.append("Gate G-1 / G-11 violation at \(relPath):\(hit.line) — NSGlassEffectView is restricted to standalone floating L1 shells.")
                }
            }
        }

        for panel in floatingPanels {
            let stripped = stripSwiftCommentsPreservingLines(panel.content)
            for hit in try allMatches(pattern: #"\.buttonStyle\(\s*\.glass(?:Prominent)?\b"#, in: stripped) {
                failures.append("Gate G-11 violation at \(panel.relPath):\(hit.line) — floating L1 glass shells must use L2 vibrant fills (.capiGlassPillButton), never .buttonStyle(.glass*).")
            }
        }

        let theme = stripSwiftCommentsPreservingLines(themeSource)
        if !theme.contains("#if compiler(>=6.2)") { failures.append("Gate G-1: LauncherSurfaceTheme must guard macOS 26 APIs with #if compiler(>=6.2)") }
        if !theme.contains("if #available(macOS 26.0, *)") { failures.append("Gate G-1: LauncherSurfaceTheme must guard .glassEffect with #available(macOS 26.0, *)") }
        if !theme.contains(".glassEffect(.regular") { failures.append("Gate G-2: T1 shell must use native .glassEffect(.regular, ...)") }
        if !theme.contains("fallbackVibrancyBody(") { failures.append("Gate G-1: T2 macOS 14–15 vibrancy fallback required") }
        if !theme.contains("opaqueBody(") { failures.append("Gate G-1 / G-9: T3 Reduce Transparency opaque fallback required") }

        if let r1 = theme.range(of: "if #available(macOS 26.0, *)"),
           let r2 = theme.range(of: "} else {", range: r1.upperBound..<theme.endIndex)
        {
            let t1Block = String(theme[r1.lowerBound..<r2.lowerBound])
            if t1Block.contains("glassSheen") { failures.append("Gate G-2 / §3.3: T1 native Liquid Glass must not paint simulated sheen") }
            if t1Block.contains("rimGradient") { failures.append("Gate G-2 / §3.3: T1 native Liquid Glass must not paint simulated rim gradient") }
            if t1Block.contains(".tint(") { failures.append("Gate G-2 / §3.3: T1 shell must not apply whole-surface .tint(...)") }
        } else {
            failures.append("Unable to locate T1 #available(macOS 26.0, *) -> else branch in LauncherSurfaceTheme.swift")
        }

        let banner = stripSwiftCommentsPreservingLines(bannerSource)
        if !banner.contains("#if compiler(>=6.2)") { failures.append("Gate G-1: CapiNotificationBanner must guard NSGlassEffectView with #if compiler(>=6.2)") }
        if !banner.contains("#available(macOS 26.0, *)") { failures.append("Gate G-1: CapiNotificationBanner must guard NSGlassEffectView with #available(macOS 26.0, *)") }

        return failures
    }

    func testGateG7_FloatingViewsUseCanonicalConcentricRadiusTokens() throws {
        let floatingPanels = try Self.floatingGlassViewPaths().map { rel in
            (relPath: rel, content: try Self.readSource(rel))
        }
        let failures = try Self.validateFloatingCornerRadii(floatingPanels: floatingPanels)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateFloatingCornerRadii(floatingPanels: [(relPath: String, content: String)]) throws -> [String] {
        var failures: [String] = []
        for panel in floatingPanels {
            let stripped = stripSwiftCommentsPreservingLines(panel.content)
            for hit in try allMatches(pattern: #"cornerRadius:\s*([0-9]+(?:\.[0-9]+)?)"#, in: stripped) {
                let rawValue = hit.groups.first ?? "0"
                let numericValue = Double(rawValue) ?? 0
                if numericValue > 2.0 {
                    failures.append("Gate G-7 concentricity violation at \(panel.relPath):\(hit.line) — hardcoded cornerRadius \(rawValue)pt; use CapiRadius.* tokens or Capsule/Circle.")
                }
            }
        }
        return failures
    }

    func testGateHIGSegmentedAndSlidingPill_ScopeReduceMotionAndZeroWeightJitter() throws {
        let root = try Self.repoRootURL()
        let allSources = try Self.swiftFiles(under: "Sources").map { url in
            (relPath: Self.relativePath(url, root: root), content: try String(contentsOf: url, encoding: .utf8))
        }
        let viewSources = try Self.swiftFiles(under: "Sources/Capi/Views").map { url in
            (relPath: Self.relativePath(url, root: root), content: try String(contentsOf: url, encoding: .utf8))
        }
        let floatingPanels = try Self.floatingGlassViewPaths().map { rel in
            (relPath: rel, content: try Self.readSource(rel))
        }
        let launcherView = try Self.readSource("Sources/Capi/Views/RootLauncherView.swift")
        let clipboardView = try Self.readSource("Sources/Capi/Views/ClipboardHistoryView.swift")

        let failures = try Self.validateSegmentedAndSlidingPills(
            allSources: allSources,
            viewSources: viewSources,
            floatingPanels: floatingPanels,
            launcherViewSource: launcherView,
            clipboardViewSource: clipboardView
        )
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateSegmentedAndSlidingPills(
        allSources: [(relPath: String, content: String)],
        viewSources: [(relPath: String, content: String)],
        floatingPanels: [(relPath: String, content: String)],
        launcherViewSource: String,
        clipboardViewSource: String
    ) throws -> [String] {
        var failures: [String] = []
        let allowedSlidingPillFiles: Set<String> = [
            "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/ActionsPopoverView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift"
        ]

        for file in allSources {
            let relPath = file.relPath
            let stripped = stripSwiftCommentsPreservingLines(file.content)
            let mgeHits = try allMatches(pattern: #"\bmatchedGeometryEffect\s*\("#, in: stripped)
            guard !mgeHits.isEmpty else { continue }

            if !allowedSlidingPillFiles.contains(relPath) {
                failures.append("HIG-MOT / M-12 violation at \(relPath):\(mgeHits[0].line) — matchedGeometryEffect sliding pill is only allowed on approved low-frequency peer switchers, never high-frequency lists.")
            }
            if !stripped.contains("!reduceMotion") {
                failures.append("HIG-ACC violation in \(relPath): sliding pill matchedGeometryEffect must disable motion under Reduce Motion (!reduceMotion).")
            }
            if !(stripped.contains("!isSnapshotMode") || stripped.contains("!model.isSnapshotMode")) {
                failures.append("Gate G-10 violation in \(relPath): sliding pill matchedGeometryEffect must be disabled in isSnapshotMode.")
            }
        }

        let launcherView = stripSwiftCommentsPreservingLines(launcherViewSource)
        if launcherView.contains("matchedGeometryEffect(") {
            failures.append("HIG-MOT / M-12: high-frequency launcher list must never use matchedGeometryEffect trail")
        }

        let clipboardView = stripSwiftCommentsPreservingLines(clipboardViewSource)
        let clipboardMGECount = try allMatches(pattern: #"\bmatchedGeometryEffect\s*\("#, in: clipboardView).count
        if clipboardMGECount != 1 {
            failures.append("HIG-MOT / M-11: ClipboardHistoryView should animate only the top filter strip (1 matchedGeometryEffect), never list rows")
        }
        if !clipboardView.contains("id: \"clipFilter\"") {
            failures.append("ClipboardHistoryView matchedGeometryEffect must remain scoped to clipFilter header tabs")
        }

        for view in viewSources {
            let stripped = stripSwiftCommentsPreservingLines(view.content)
            for hit in try allMatches(pattern: #"weight:\s*(?:isSelected|isActive|selected|hovered|isHovered)\b\s*\?"#, in: stripped) {
                failures.append("HIG-SEG / M-45 font-weight jitter violation at \(view.relPath):\(hit.line) — keep font weight constant across selected/hover states.")
            }
        }

        for panel in floatingPanels {
            let stripped = stripSwiftCommentsPreservingLines(panel.content)
            for hit in try allMatches(pattern: #"\.pickerStyle\(\s*\.segmented\s*\)"#, in: stripped) {
                failures.append("AGENTS.md §2 violation at \(panel.relPath):\(hit.line) — forbidden .pickerStyle(.segmented) on floating glass shell; use L2 sliding capsule pills.")
            }
            for hit in try allMatches(pattern: #"\.menuStyle\(\s*\.borderlessButton\s*\)"#, in: stripped) {
                failures.append("AGENTS.md §2 violation at \(panel.relPath):\(hit.line) — forbidden .menuStyle(.borderlessButton) on floating glass shell.")
            }
        }

        return failures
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

        let viewSources = try Self.swiftFiles(under: "Sources/Capi/Views").map { url in
            (relPath: Self.relativePath(url, root: root), content: try String(contentsOf: url, encoding: .utf8))
        }
        let clipboardSource = try Self.readSource("Sources/Capi/Views/ClipboardHistoryView.swift")
        let failures = try Self.validateOfficialIcons(
            viewSources: viewSources,
            symbolEntries: discoveredSymbols,
            clipboardSource: clipboardSource
        )
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "\n"))
    }

    static func validateOfficialIcons(
        viewSources: [(relPath: String, content: String)],
        symbolEntries: [(symbol: String, origin: String)],
        clipboardSource: String
    ) throws -> [String] {
        var failures: [String] = []
        for entry in symbolEntries {
            if NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil) == nil {
                failures.append("HIG-SFS Official Apple Icon Gate failed at \(entry.origin): SF Symbol '\(entry.symbol)' does not exist in macOS AppKit NSImage(systemSymbolName:).")
            }
        }

        for view in viewSources {
            if view.relPath == "Sources/Capi/Views/Mascot/MascotRenderer.swift" { continue }
            let stripped = stripSwiftCommentsPreservingLines(view.content)
            for hit in try allMatches(pattern: #"\b(?:Canvas|Path)\s*[\(\{]"#, in: stripped) {
                failures.append("HIG-SFS / AGENTS.md §1 violation at \(view.relPath):\(hit.line) — custom hand-drawn Canvas/Path graphic forbidden in Views/; use official SF Symbols or NSWorkspace app/file icons.")
            }
        }

        let strippedClipboard = stripSwiftCommentsPreservingLines(clipboardSource)
        if !strippedClipboard.contains("iconForFile(") {
            failures.append("HIG-SFS Official Apple Icon Gate failed: ClipboardHistoryView.swift must render genuine macOS file icons via AppIconCache.shared.iconForFile(")
        }
        return failures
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
        let islandSwiftFiles = try allViewFiles.compactMap { url -> (relPath: String, content: String)? in
            let lower = url.lastPathComponent.lowercased()
            guard lower.contains("notch") || lower.contains("island") || lower.contains("liveactivity") else {
                return nil
            }
            return (relPath: Self.relativePath(url, root: root), content: try String(contentsOf: url, encoding: .utf8))
        }
        let swiftFailures = try Self.validateDynamicIslandSwift(islandFiles: islandSwiftFiles)
        XCTAssertTrue(swiftFailures.isEmpty, swiftFailures.joined(separator: "\n"))

        // 2. Enforce Gate G-15 across ALL non-archived HTML files under .private/ (no filename filter loophole!)
        let privateDir = root.appendingPathComponent(".private", isDirectory: true)
        for htmlURL in Self.activePrivateHTMLFiles(under: privateDir) {
            let html = try String(contentsOf: htmlURL, encoding: .utf8)
            let name = htmlURL.lastPathComponent
            let lower = name.lowercased()
            let mentionsIsland = lower.contains("island")
                || lower.contains("notch")
                || html.contains("notch-island")
                || html.contains("dynamic-island")
                || html.contains("notch-drawer")
            guard mentionsIsland else { continue }

            let htmlFailures = try Self.validateDynamicIslandHTML(name: name, html: html)
            XCTAssertTrue(htmlFailures.isEmpty, htmlFailures.joined(separator: "\n"))
        }
    }

    static func validateDynamicIslandSwift(islandFiles: [(relPath: String, content: String)]) throws -> [String] {
        var failures: [String] = []
        for file in islandFiles {
            let relPath = file.relPath
            let stripped = stripSwiftCommentsPreservingLines(file.content)
            if !(stripped.contains("0x000000") || stripped.contains("Color.black") || stripped.contains(".black")) {
                failures.append("G-15 violation in \(relPath): Dynamic Island must fuse using pure #000000 black")
            }
            if !(stripped.contains("compactLeading") && stripped.contains("compactTrailing")) {
                failures.append("G-15 violation in \(relPath): Dynamic Island must structure compactLeading + compactTrailing regions")
            }
            if !(stripped.contains("expanded") || stripped.contains("DynamicIslandExpandedRegion")) {
                failures.append("G-15 violation in \(relPath): Dynamic Island must define Apple expanded regions (.leading, .trailing, .center, .bottom)")
            }
            for forbidden in ["ScrollView", "LazyVStack", "List(", "List {", "TextField", "Divider()", "Toggle("] {
                if stripped.contains(forbidden) {
                    failures.append("G-15 HIG-LA violation in \(relPath): '\(forbidden)' is forbidden inside Dynamic Island (don't scroll / no multi-row checklists)")
                }
            }
            let buttonMatches = try allMatches(pattern: #"\bButton\s*[\(\{]"#, in: stripped)
            if buttonMatches.count > 2 {
                failures.append("G-15 HIG-LA violation in \(relPath): Dynamic Island expanded bottom supports at most 2 concentric capsule action buttons")
            }
        }
        return failures
    }

    static func validateDynamicIslandHTML(name: String, html: String) throws -> [String] {
        var failures: [String] = []
        if html.contains("#050608") {
            failures.append("G-15 violation in \(name): off-black #050608 forbidden; Dynamic Island must fuse with pure #000000 hardware black")
        }
        if !html.contains("#000000") {
            failures.append("G-15 violation in \(name): Dynamic Island surface must specify pure #000000")
        }
        let islandCSSMatches = try allMatches(
            pattern: #"\.(?:notch-island|dynamic-island)(?:\.expanded)?\s*\{([^\}]*)\}"#,
            in: html
        )
        for block in islandCSSMatches {
            let css = block.groups.first ?? ""
            if css.contains("border: 1px") || css.contains("border:1px") || css.contains("border-color:") {
                failures.append("G-15 violation in \(name): Dynamic Island shell must have 0pt outer border (found stroke in .notch-island/.dynamic-island CSS)")
            }
        }
        for forbidden in ["nd-check", "nd-row", "type=\"checkbox\"", "notch-drawer"] {
            if html.contains(forbidden) {
                failures.append("G-15 HIG-LA violation in \(name): multi-row checklist / drawer pattern '\(forbidden)' is forbidden in Dynamic Island")
            }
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
            if !html.contains(requiredToken) {
                failures.append("G-15 HIG-LA / API-DI violation in \(name): missing required Apple Dynamic Island region '\(requiredToken)'")
            }
        }
        if !html.contains("⌘⌘") {
            failures.append("G-15 product entry violation in \(name): Launcher entry must showcase Kooro's core ⌘⌘ trigger")
        }
        if html.contains("⌥Space") || html.contains("⌥ Space") {
            failures.append("G-15 product entry violation in \(name): ⌥Space must never replace Kooro's core ⌘⌘ Launcher entry")
        }
        return failures
    }

    static func activePrivateHTMLFiles(under privateDir: URL) -> [URL] {
        guard FileManager.default.fileExists(atPath: privateDir.path),
              let enumerator = FileManager.default.enumerator(
                  at: privateDir,
                  includingPropertiesForKeys: [.isDirectoryKey]
              )
        else {
            return []
        }
        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            let comps = fileURL.pathComponents
            if comps.contains("archive-pre-g16")
                || comps.contains("brand-bakeoff")
                || comps.contains("node_modules")
                || comps.contains(where: { $0.hasPrefix("exp-r") })
            {
                continue
            }
            let ext = fileURL.pathExtension.lowercased()
            if ext == "html" || ext == "htm" {
                results.append(fileURL)
            }
        }
        return results.sorted { $0.path < $1.path }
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
        for i in 0..<capped where text.character(at: i) == 10 {
            line += 1
        }
        return line
    }

    private static func stripSwiftCommentsPreservingLines(_ source: String) -> String {
        UIUXPhilosophyGateTests.stripSwiftCommentsPreservingLines(source)
    }
}
