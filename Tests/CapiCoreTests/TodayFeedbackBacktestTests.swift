import AppKit
import CapiCore
import Foundation
import XCTest

/// Regression backtest suite reproducing EVERY concrete mistake reported by user feedback on Dec 6–7
/// (`Gate G-17`). Proves every hard gate in `UIUXPhilosophyGateTests`, `LiquidGlassComplianceTests`,
/// `PrototypeFidelityGateTests`, and `scripts/agent_guard.py` intercepts bad agent mutations cleanly.
final class TodayFeedbackBacktestTests: XCTestCase {
    private static func repoRootURL(filePath: String = #filePath) throws -> URL {
        let url = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = url.appendingPathComponent("Sources/CapiCore", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourcesDir.path) else {
            throw NSError(
                domain: "TodayFeedbackBacktestTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to locate Sources/CapiCore from \(filePath)"]
            )
        }
        return url
    }

    private func readRepoFile(_ relativePath: String) throws -> String {
        let url = try Self.repoRootURL().appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - 1. ⌥Space Hijacking Core ⌘⌘ Launcher Entry

    func testBacktest01_OptionSpaceHijackRejectedInDocsPrefsAndPrototypes() async throws {
        let agentsDoc = try readRepoFile("AGENTS.md")
        let higDoc = try readRepoFile("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        let readmeDoc = try readRepoFile("README.md")
        let contributingDoc = try readRepoFile("CONTRIBUTING.md")
        let ciYml = try readRepoFile(".github/workflows/ci.yml")
        let mascot = try readRepoFile("Sources/Capi/Views/Mascot/MascotRenderer.swift")
        let buildScript = try readRepoFile("scripts/build_kooro.sh")

        // Today's error #1a: docs or HIG proposing Option+Space / ⌥Space Spotlight as Launcher trigger
        let hijackedAgents = agentsDoc.replacingOccurrences(of: "⌘⌘", with: "⌥Space Spotlight")
        let docFailures = UIUXPhilosophyGateTests.validateBrandAndEntry(
            mascotSource: mascot,
            buildScript: buildScript,
            agentsDoc: hijackedAgents,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: ciYml,
            swiftSources: [],
            defaultLauncherHotkey: .doubleModifier(.command)
        )
        XCTAssertTrue(docFailures.contains { $0.contains("⌘⌘") || $0.contains("⌥Space") }, "Expected ⌥Space doc hijack rejection, got \(docFailures)")

        // Today's error #1b: default launcher hotkey changed from ⌘⌘ to Option+Space
        let prefFailures = UIUXPhilosophyGateTests.validateBrandAndEntry(
            mascotSource: mascot,
            buildScript: buildScript,
            agentsDoc: agentsDoc,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: ciYml,
            swiftSources: [],
            defaultLauncherHotkey: .keyChord(keyCode: 49, modifiers: [.option])
        )
        XCTAssertTrue(prefFailures.contains { $0.contains("⌘⌘") }, "Expected ⌥Space default hotkey rejection, got \(prefFailures)")

        // Today's error #1c: HTML prototype showcasing ⌥Space instead of ⌘⌘
        let baseHTML = Self.minimalValidPrototypeHTML()
        let optSpaceHTML = baseHTML.replacingOccurrences(of: "⌘⌘ 唤起", with: "⌥Space 唤起")
        let htmlFailures = try await PrototypeFidelityValidator.validate(
            html: optSpaceHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-opt-space.html"
        )
        XCTAssertTrue(htmlFailures.contains { $0.contains("⌥Space") }, "Expected ⌥Space prototype rejection, got \(htmlFailures)")
    }

    // MARK: - 2. Capibara Naming Regression, Stale Capi.app & Mascot Alterations

    func testBacktest02_BrandCapibaraCapiAppAndMascotMutationRejected() throws {
        let agentsDoc = try readRepoFile("AGENTS.md")
        let higDoc = try readRepoFile("Sources/Capi/Theme/LIQUID_GLASS_HIG_STANDARD.md")
        let readmeDoc = try readRepoFile("README.md")
        let contributingDoc = try readRepoFile("CONTRIBUTING.md")
        let ciYml = try readRepoFile(".github/workflows/ci.yml")
        let mascot = try readRepoFile("Sources/Capi/Views/Mascot/MascotRenderer.swift")
        let buildScript = try readRepoFile("scripts/build_kooro.sh")

        // Mutation A: User-facing "Capibara" in Sources/
        let brandFail = UIUXPhilosophyGateTests.validateBrandAndEntry(
            mascotSource: mascot,
            buildScript: buildScript,
            agentsDoc: agentsDoc,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: ciYml,
            swiftSources: [("Sources/Capi/Views/Banner.swift", "let appTitle = \"Capibara\"")],
            defaultLauncherHotkey: .doubleModifier(.command)
        )
        XCTAssertTrue(brandFail.contains { $0.contains("Capibara") }, "Expected Capibara string rejection, got \(brandFail)")

        // Mutation B: Stale Capi.app & build_app.sh in CI / README
        let staleCI = ciYml.replacingOccurrences(of: "Kooro.app", with: "Capi.app").replacingOccurrences(of: "build_kooro.sh", with: "build_app.sh")
        let ciFail = UIUXPhilosophyGateTests.validateBrandAndEntry(
            mascotSource: mascot,
            buildScript: buildScript,
            agentsDoc: agentsDoc,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: staleCI,
            swiftSources: [],
            defaultLauncherHotkey: .doubleModifier(.command)
        )
        XCTAssertTrue(ciFail.contains { $0.contains("Capi.app") }, "Expected stale Capi.app rejection, got \(ciFail)")
        XCTAssertTrue(ciFail.contains { $0.contains("build_app.sh") }, "Expected stale build_app.sh rejection, got \(ciFail)")

        // Mutation C: Replacing locked Titanium Silver mascot palette / seams / adding mouth geometry
        let alteredMascot = mascot
            .replacingOccurrences(of: "0xECEAE3", with: "0xFFFFFF")
            .replacingOccurrences(of: "dash:", with: "solid:")
            + "\nlet mouthPath = CGPath(rect: .zero, transform: nil)\n"
        let mascotFail = UIUXPhilosophyGateTests.validateBrandAndEntry(
            mascotSource: alteredMascot,
            buildScript: buildScript,
            agentsDoc: agentsDoc,
            higDoc: higDoc,
            readmeDoc: readmeDoc,
            contributingDoc: contributingDoc,
            ciYml: ciYml,
            swiftSources: [],
            defaultLauncherHotkey: .doubleModifier(.command)
        )
        XCTAssertTrue(mascotFail.contains { $0.contains("0xECEAE3") }, "Expected mascot palette lock rejection, got \(mascotFail)")
        XCTAssertTrue(mascotFail.contains { $0.contains("dash:") }, "Expected mascot seam lock rejection, got \(mascotFail)")
        XCTAssertTrue(mascotFail.contains { $0.contains("mouthless") }, "Expected mouthless mascot lock rejection, got \(mascotFail)")
    }

    // MARK: - 3. Pre-PR#5 AI-Slop Capability Pills & Mouse Nag Bars

    func testBacktest03_AISlopPillsAndMouseNagBarFromTodayRejected() {
        let slopSamples: [(String, String)] = [
            ("Sources/Capi/Views/Assistant/MenuBarCockpitView.swift", #"HStack { compactTag("Auto 权限"); compactTag("跨引擎不断流"); compactTag("本地记忆") }"#),
            ("Sources/Capi/Views/Assistant/MenuBarCockpitView.swift", #"compactTag("\(config.permissionModeLabel) · 换引擎不断流")"#),
            ("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift", #"let bar = frontmostContextBar"#),
            ("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift", #"Text("点击附带当前窗口")"#),
            ("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift", #"Text("随查随到")"#),
            ("Sources/Capi/Views/Notch/NotchIslandView.swift", #"Text("感知正常 · 待办 2")"#)
        ]
        for (path, code) in slopSamples {
            let failures = UIUXPhilosophyGateTests.validateSlopAndMouseGestures(
                viewAndStateSources: [(path, code)],
                interactiveViews: []
            )
            XCTAssertFalse(failures.isEmpty, "Expected AI-slop/nag rejection for: \(code)")
        }
    }

    // MARK: - 4. Pre-PR#4 Mouse-Only Buttons, `<` Back Chevrons & Stage Buttons

    func testBacktest04_MouseOnlyButtonsBackChevronAndStageButtonsFromTodayRejected() {
        var btns = 0
        var binds = 0

        // Error 4a: Pre-PR#4 clickable `<` back button in LauncherSearchWellView
        let backChevronCode = """
        struct LauncherSearchWellView {
            var body: some View {
                Button { model.back() } label: { Image(systemName: "chevron.left") }
                    .capiKeyboardBinding("Esc")
            }
        }
        """
        let chevronFail = UIUXPhilosophyGateTests.validateZeroMouseOnlySurface(
            relPath: "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift",
            rawSource: backChevronCode,
            buttonsAudited: &btns,
            bindingsChecked: &binds
        )
        XCTAssertTrue(chevronFail.contains { $0.contains("chevron.left") }, "Expected chevron.left back button rejection, got \(chevronFail)")

        // Error 4b: Pre-PR#4 standalone Button inside LauncherStageDetailViews.swift
        let stageBtnCode = """
        struct LauncherStageDetailViews {
            var body: some View {
                Button("停止任务") { stop() }
                    .capiKeyboardBinding("⌘.")
            }
        }
        """
        let stageFail = UIUXPhilosophyGateTests.validateZeroMouseOnlySurface(
            relPath: "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift",
            rawSource: stageBtnCode,
            buttonsAudited: &btns,
            bindingsChecked: &binds
        )
        XCTAssertTrue(stageFail.contains { $0.contains("0 standalone Buttons") }, "Expected stage Button rejection, got \(stageFail)")

        // Error 4c: Standalone Button missing .capiKeyboardBinding + hover-gated Button + "点击" copy
        let mouseOnlyCode = """
        struct RootLauncherView {
            var body: some View {
                VStack {
                    Button("Mouse Only") { run() }
                    if isHovered { Button("Hover Only") { run() }.capiKeyboardBinding("↵") }
                    Text("请点击确认")
                }
            }
        }
        """
        let mouseFail = UIUXPhilosophyGateTests.validateZeroMouseOnlySurface(
            relPath: "Sources/Capi/Views/RootLauncherView.swift",
            rawSource: mouseOnlyCode,
            buttonsAudited: &btns,
            bindingsChecked: &binds
        )
        XCTAssertTrue(mouseFail.contains { $0.contains(".capiKeyboardBinding") }, "Expected missing keyboard binding rejection, got \(mouseFail)")
        XCTAssertTrue(mouseFail.contains { $0.contains("Hover-gated") }, "Expected hover-gated Button rejection, got \(mouseFail)")
        XCTAssertTrue(mouseFail.contains { $0.contains("点击") }, "Expected '点击' copy rejection, got \(mouseFail)")

        // Error 4d: .onTapGesture & ContextualAction with empty shortcut
        let tapFail = UIUXPhilosophyGateTests.validateSlopAndMouseGestures(
            viewAndStateSources: [],
            interactiveViews: [("RootLauncherView.swift", "Text(\"Row\").onTapGesture { open() }")]
        )
        XCTAssertFalse(tapFail.isEmpty, "Expected .onTapGesture rejection")

        let emptyShortcutModel = """
        func handlePanelKeyCommand() {}
        func acts() {
            let ids = ["toggleRoute","cycleEngine","cycleModel","cycleEffort","stopWorker","approvePending","ignorePending","guardrailPending","saveRecallMemory","markRead","openPrivacy"]
            let a = ContextualAction(id: "x", title: "Do", symbolName: "star", shortcut: "") {}
        }
        """
        let ctxFail = UIUXPhilosophyGateTests.validateAppModelContextualShortcuts(emptyShortcutModel)
        XCTAssertTrue(ctxFail.contains { $0.contains("empty literal shortcut") }, "Expected empty ⌘K shortcut rejection, got \(ctxFail)")
    }

    // MARK: - 5. Outer Black Rim, Box-in-Box, Segmented Blue Chrome & Glass-on-Glass

    func testBacktest05_OuterBlackRimBoxInBoxSegmentedAndGlassOnGlassRejected() throws {
        let rimFail = UIUXPhilosophyGateTests.validateWindowShadowContract("final class LauncherPanel { func setup() { self.hasShadow = true } }")
        XCTAssertEqual(rimFail.count, 2, "Expected missing hasShadow=false and explicit hasShadow=true rejection, got \(rimFail)")

        let singleSheetFail = UIUXPhilosophyGateTests.validateSingleSheetGlassControls(
            searchWellSource: "let a = wellBackgroundShape; let b = Picker() {}.pickerStyle(.segmented); let c = Menu() {}.menuStyle(.borderlessButton)",
            floatingPanels: [("RootLauncherView.swift", "Picker() {}.pickerStyle(.segmented)")]
        )
        XCTAssertTrue(singleSheetFail.contains { $0.contains("nested well box") }, "Got \(singleSheetFail)")
        XCTAssertTrue(singleSheetFail.contains { $0.contains(".pickerStyle(.segmented)") || $0.contains("segmented") }, "Got \(singleSheetFail)")
        XCTAssertTrue(singleSheetFail.contains { $0.contains(".borderlessButton") }, "Got \(singleSheetFail)")

        let layerFail = try LiquidGlassComplianceTests.validateLayerIsolation(
            sources: [
                ("Sources/Capi/Views/RootLauncherView.swift", "Text(\"hi\").glassEffect(.clear, in: Capsule())"),
                ("Sources/Capi/Views/ClipboardHistoryView.swift", "let x = NSGlassEffectView()")
            ],
            floatingPanels: [("Sources/Capi/Views/RootLauncherView.swift", "Button(\"x\") {}.buttonStyle(.glass)")],
            themeSource: "#if compiler(>=6.2)\nif #available(macOS 26.0, *) {\n  content.glassEffect(.regular).tint(.blue)\n} else {\n  fallbackVibrancyBody()\n  opaqueBody()\n}\n",
            bannerSource: "#if compiler(>=6.2)\nif #available(macOS 26.0, *) {}\n"
        )
        XCTAssertTrue(layerFail.contains { $0.contains("G-11") }, "Expected nested .glassEffect rejection, got \(layerFail)")
        XCTAssertTrue(layerFail.contains { $0.contains("Glass.clear") }, "Expected Glass.clear rejection, got \(layerFail)")
        XCTAssertTrue(layerFail.contains { $0.contains("NSGlassEffectView") }, "Expected NSGlassEffectView rejection, got \(layerFail)")
        XCTAssertTrue(layerFail.contains { $0.contains(".buttonStyle(.glass*)") }, "Expected .buttonStyle(.glass) rejection, got \(layerFail)")
        XCTAssertTrue(layerFail.contains { $0.contains(".tint") }, "Expected T1 .tint rejection, got \(layerFail)")

        let radiiFail = try LiquidGlassComplianceTests.validateFloatingCornerRadii(
            floatingPanels: [("Sources/Capi/Views/RootLauncherView.swift", "RoundedRectangle(cornerRadius: 12)")]
        )
        XCTAssertFalse(radiiFail.isEmpty, "Expected hardcoded cornerRadius: 12 rejection")
    }

    // MARK: - 6. Frame Jitter, Raw Animations, Weight Toggle, Scroll Lag & Fuzzy Typo "ww"

    func testBacktest06_MotionJitterRawSpringWeightToggleScrollAndFuzzyTypoRejected() throws {
        let motionFail = UIUXPhilosophyGateTests.validateZeroJitterMotion(
            panelSource: "panel.animator().setFrame(rect, display: true)",
            modelSource: "func notifyDesiredPanelHeight() { Task.yield() }\nprivate func flushDesiredPanelSize() {}",
            launcherViewSource: #"List().animation(.default, value: itemIDs).matchedGeometryEffect(id: "launcherSel", in: ns)"#
        )
        XCTAssertTrue(motionFail.contains { $0.contains("animator().setFrame") }, "Got \(motionFail)")
        XCTAssertTrue(motionFail.contains { $0.contains("canonicalLauncherIdleHeight") }, "Got \(motionFail)")
        XCTAssertTrue(motionFail.contains { $0.contains("notifyDesiredPanelHeight()") }, "Got \(motionFail)")
        XCTAssertTrue(motionFail.contains { $0.contains("keystroke filtering must not animate row diffs") }, "Got \(motionFail)")
        XCTAssertTrue(motionFail.contains { $0.contains("Row highlight must update instantaneously") }, "Got \(motionFail)")

        let rawAnimFail = UIUXPhilosophyGateTests.validateRawAnimations(
            viewFiles: [("Sources/Capi/Views/RootLauncherView.swift", "withAnimation(.spring(response: 0.3)) {}")]
        )
        XCTAssertFalse(rawAnimFail.isEmpty, "Expected raw .spring( rejection")

        let pillFail = try LiquidGlassComplianceTests.validateSegmentedAndSlidingPills(
            allSources: [("Sources/Capi/Views/RootLauncherView.swift", "Text(\"Row\").matchedGeometryEffect(id: \"x\", in: ns)")],
            viewSources: [("Sources/Capi/Views/RootLauncherView.swift", "Font.system(size: 13, weight: isSelected ? .semibold : .regular)")],
            floatingPanels: [],
            launcherViewSource: "Text(\"Row\").matchedGeometryEffect(id: \"x\", in: ns)",
            clipboardViewSource: ""
        )
        XCTAssertTrue(pillFail.contains { $0.contains("weight jitter") }, "Got \(pillFail)")
        XCTAssertTrue(pillFail.contains { $0.contains("matchedGeometryEffect") }, "Got \(pillFail)")

        let scrollFail = UIUXPhilosophyGateTests.validateScrollPerformance(
            launcherViewSource: "VStack { let d = appShortcutDigit(for: item); @State private var scrollHoverSuppressedUntil = 0 }",
            clipboardViewSource: "VStack {}.animation(.default, value: entryIDs).animation(.default, value: hoveredClipboardID)",
            iconCacheSource: "final class AppIconCache {}"
        )
        XCTAssertTrue(scrollFail.contains { $0.contains("LazyVStack") }, "Got \(scrollFail)")
        XCTAssertTrue(scrollFail.contains { $0.contains("appShortcutDigit") }, "Got \(scrollFail)")
        XCTAssertTrue(scrollFail.contains { $0.contains("NSBitmapImageRep") }, "Got \(scrollFail)")

        // Backtest today's Stage-3 smoke-test failure: "ww" MUST NOT fuzzy-match "Window Management" built-in item
        let naiveFuzzy = SearchMatcher.match(
            query: "ww",
            displayName: BuiltInCommand.windowManagement.displayName,
            alternateNames: BuiltInCommand.windowManagement.alternateNames,
            allowFuzzy: true
        )
        XCTAssertNotNil(naiveFuzzy, "Sanity proof: naive allowFuzzy=true used to falsely match 'ww' against Window Management")

        for typo in ["ww", "1", "123", "sss", "wjw"] {
            let ranked = SearchMatcher.rank(items: LauncherItem.builtInItems, query: typo)
            XCTAssertTrue(ranked.isEmpty, "Built-in items must NOT fuzzy-false-match short typo '\(typo)' (matched: \(ranked.map(\.item.displayName)))")
        }
    }

    // MARK: - 7. Hand-Drawn Canvas/Path Icons & Invalid SF Symbols

    func testBacktest07_HandDrawnCanvasPathIconsAndInvalidSFSymbolRejected() throws {
        let iconFail = try LiquidGlassComplianceTests.validateOfficialIcons(
            viewSources: [("Sources/Capi/Views/RootLauncherView.swift", "Path { p in p.move(to: .zero) }")],
            symbolEntries: [("nonexistent.fake.symbol.2099", "RootLauncherView.swift:42")],
            clipboardSource: "struct ClipboardHistoryView { var body: some View { Image(systemName: \"doc\") } }"
        )
        XCTAssertTrue(iconFail.contains { $0.contains("Canvas/Path") }, "Got \(iconFail)")
        XCTAssertTrue(iconFail.contains { $0.contains("nonexistent.fake.symbol.2099") }, "Got \(iconFail)")
        XCTAssertTrue(iconFail.contains { $0.contains("iconForFile(") }, "Got \(iconFail)")
    }

    // MARK: - 8. PR#5 Ad-Hoc TCC Loop, Missing Menu Shortcuts & Green Warning Toast

    func testBacktest08_AdHocTCCLoopMissingMenuBarShortcutsAndGreenWarningToastRejected() throws {
        let tccFail = UIUXPhilosophyGateTests.validateTCCAndMenuBarShortcuts(
            pasteServiceSource: "enum PasteService { static func req() { _ = AXIsProcessTrusted() } }",
            buildScript: "codesign --force --deep --sign - Kooro.app",
            appModelSource: "final class CapiAppModel {}",
            panelRootViewSource: #"struct CapiPanelRootView { Image(systemName: "checkmark.circle.fill") }"#,
            appDelegateSource: "final class AppDelegate { func showMenu() {} }"
        )
        XCTAssertTrue(tccFail.contains { $0.contains("tccutil") }, "Got \(tccFail)")
        XCTAssertTrue(tccFail.contains { $0.contains("OLD_CDHASH") }, "Got \(tccFail)")
        XCTAssertTrue(tccFail.contains { $0.contains("com.apple.accessibility.api") }, "Got \(tccFail)")
        XCTAssertTrue(tccFail.contains { $0.contains("exclamationmark.triangle.fill") }, "Got \(tccFail)")
        XCTAssertTrue(tccFail.contains { $0.contains("buildStatusBarContextMenu") }, "Got \(tccFail)")

        // Verify legacy empty windowSnapHotkeys migration preserves all 15 classic shortcuts instead of silently disabling them
        let legacyJSON = Data(#"{"themeMode":"system","materialStyle":"liquidGlass","windowSnapHotkeys":{}}"#.utf8)
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: legacyJSON)
        XCTAssertEqual(decoded.windowSnapHotkeys.count, 15)
        XCTAssertEqual(decoded.windowSnapHotkeys[WindowSnapAction.leftHalf.rawValue]?.compactLabel, "⌃⌥←")
    }

    // MARK: - 9. Today's Hand-Rolled #050608 Dynamic Island Drawer Rejected by G-15 & G-16

    func testBacktest09_HandRolledNotchDrawerDynamicIslandViolationsFromTodayRejected() async throws {
        // Swift Notch view violation: multi-row ScrollView + 3 Buttons + missing compact regions
        let badSwiftIsland = """
        struct NotchIslandView: View {
            var body: some View {
                VStack {
                    ScrollView { Text("Checklist") }
                    Button("1") {}
                    Button("2") {}
                    Button("3") {}
                }
                .background(Color(hex: 0x050608))
            }
        }
        """
        let swiftFail = try LiquidGlassComplianceTests.validateDynamicIslandSwift(
            islandFiles: [("Sources/Capi/Views/Notch/NotchIslandView.swift", badSwiftIsland)]
        )
        XCTAssertTrue(swiftFail.contains { $0.contains("#000000") }, "Got \(swiftFail)")
        XCTAssertTrue(swiftFail.contains { $0.contains("compactLeading") }, "Got \(swiftFail)")
        XCTAssertTrue(swiftFail.contains { $0.contains("ScrollView") }, "Got \(swiftFail)")
        XCTAssertTrue(swiftFail.contains { $0.contains("at most 2") }, "Got \(swiftFail)")

        // Today's exact broken HTML notch-drawer pattern (#050608 + border + nd-check checklist + "感知正常")
        let badNotchHTML = """
        <style>.notch-island { background: #050608; border: 1px solid rgba(255,255,255,0.2); }</style>
        <div class="notch-island"><div class="notch-drawer"><input type="checkbox" class="nd-check"><span>感知正常</span></div></div>
        """
        let g15Fail = try LiquidGlassComplianceTests.validateDynamicIslandHTML(name: "personal-agent-interactive-flows.html", html: badNotchHTML)
        XCTAssertTrue(g15Fail.contains { $0.contains("#050608") }, "Got \(g15Fail)")
        XCTAssertTrue(g15Fail.contains { $0.contains("0pt outer border") }, "Got \(g15Fail)")
        XCTAssertTrue(g15Fail.contains { $0.contains("nd-check") }, "Got \(g15Fail)")
        XCTAssertTrue(g15Fail.contains { $0.contains("di-ear") }, "Got \(g15Fail)")
        XCTAssertTrue(g15Fail.contains { $0.contains("⌘⌘") }, "Got \(g15Fail)")

        let g16Fail = try await PrototypeFidelityValidator.validate(
            html: badNotchHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "personal-agent-interactive-flows.html"
        )
        XCTAssertTrue(g16Fail.contains { $0.contains("#050608") }, "Expected WKWebView Gate G-16 to reject non-notch filename island drawer, got \(g16Fail)")
    }

    // MARK: - 10. Today's 3 Broken HTML Prototypes & Opt-Out Bypass Rejected in Live WKWebView

    @MainActor
    func testBacktest10_TodayThreeBrokenHTMLPrototypesAndOptOutBypassRejectedInWKWebView() async throws {
        // Reproduction 1: personal-agent-interactive-flows.html (no data-kooro-prototype, 486px, 18px, ⌥Space, .kb-deck, #050608)
        let proto1 = """
        <!doctype html><html><head><style>
        .launcher { width: 486px; border-radius: 18px; }
        .notch-island { background: #050608; border: 1px solid rgba(255,255,255,0.2); }
        </style></head><body>
        <div class="launcher"><input placeholder="随查随到 · ⌥Space"></div>
        <div class="notch-island"><div class="notch-drawer"><div class="nd-check">100% 本地</div></div></div>
        <div class="kb-deck">Fake Key Deck</div>
        </body></html>
        """
        let fail1 = try await PrototypeFidelityValidator.validate(
            html: proto1,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "personal-agent-interactive-flows.html"
        )
        XCTAssertFalse(fail1.isEmpty)
        XCTAssertTrue(fail1.contains { $0.contains("data-kooro-prototype") })
        XCTAssertTrue(fail1.contains { $0.contains("⌥Space") })
        XCTAssertTrue(fail1.contains { $0.contains(".kb-deck") })

        // Reproduction 2: official-icons-and-window-anim.html (lacks Keystroke-Pro & 4-phase lifecycle)
        let proto2 = """
        <!doctype html><html><body>
        <div class="window-anim-demo">Window Animation Demo without __KOORO_FLOW__ or keystrokes</div>
        </body></html>
        """
        let fail2 = try await PrototypeFidelityValidator.validate(
            html: proto2,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "official-icons-and-window-anim.html"
        )
        XCTAssertTrue(fail2.contains { $0.contains("560px") })
        XCTAssertTrue(fail2.contains { $0.contains("__KOORO_FLOW__") })

        // Reproduction 3: standard-keystroke-window-demo.html (lacks 1:1 Kooro Launcher 560px / 22px / CapiCore tokens)
        let proto3 = """
        <!doctype html><html><body>
        <div class="keystroke-pill">⌘</div>
        <script>
          window.__KOORO_FLOW__ = { getSpec: () => ({ scenarios: [] }), seek: () => {} };
        </script>
        </body></html>
        """
        let fail3 = try await PrototypeFidelityValidator.validate(
            html: proto3,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "standard-keystroke-window-demo.html"
        )
        XCTAssertTrue(fail3.contains { $0.contains("560px") })
        XCTAssertTrue(fail3.contains { $0.contains(">= 4 interactive flow scenarios") })

        // Also validate the real archived local HTML artifacts from today when `.private/archive-pre-g16` is present locally
        let root = try Self.repoRootURL()
        let archiveDir = root.appendingPathComponent(".private/archive-pre-g16", isDirectory: true)
        for archivedName in [
            "personal-agent-interactive-flows.html",
            "official-icons-and-window-anim.html",
            "standard-keystroke-window-demo.html"
        ] {
            let fileURL = archiveDir.appendingPathComponent(archivedName)
            guard FileManager.default.fileExists(atPath: fileURL.path) else { continue }
            let rawHTML = try String(contentsOf: fileURL, encoding: .utf8)
            let realFailures = try await PrototypeFidelityValidator.validate(
                html: rawHTML,
                baseURL: archiveDir,
                contextName: archivedName
            )
            XCTAssertFalse(
                realFailures.isEmpty,
                "Historical broken prototype \(archivedName) MUST be rejected by Gate G-16"
            )
        }
    }

    // MARK: - 11. Real-Time Agent Guard Hook Interception Self-Test

    func testBacktest11_RealTimeAgentGuardHookBlocksActionsEditsAndForcesStopCorrection() throws {
        let root = try Self.repoRootURL()
        let scriptURL = root.appendingPathComponent("scripts/agent_guard.py")
        XCTAssertTrue(FileManager.default.fileExists(atPath: scriptURL.path), "scripts/agent_guard.py must exist")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", scriptURL.path, "--self-test"]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()

        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(process.terminationStatus, 0, "agent_guard.py --self-test failed: stdout=\(stdout)\nstderr=\(stderr)")
        XCTAssertTrue(stdout.contains("AGENT_GUARD_SELFTEST_OK"), "Expected AGENT_GUARD_SELFTEST_OK, got \(stdout)")
    }

    // MARK: - 12. Duplicate Cockpit Loading Indicators & Vertical Input Misalignment Rejected (Gate G-18)

    func testBacktest12_DuplicateCockpitLoadingAndMisalignedComposerRejected() throws {
        // Reproduce the exact broken patterns from user feedback (screenshot `clipboard-1796577419129.png`):
        // 1) Duplicate top activeWorkersStrip (`resolvedActiveWorkers`) alongside bottom inline `liveStreamingCard` + filler text
        // 2) Unconditional `VStack(spacing: 0) { if !draftPastedChips.isEmpty ... }` inside spaced `VStack(spacing: 6)` + `.bottom` HStack alignment
        // 3) Missing `opticalBaselineOffset` in `ExpandingComposerField` & missing `CapiCenteredTextFieldCell` in `SearchTextField`
        let brokenCockpit = """
        struct MenuBarCockpitView: View {
            var body: some View {
                VStack(spacing: 0) {
                    if !resolvedActiveWorkers.isEmpty {
                        ForEach(resolvedActiveWorkers) { _ in EmptyView() }
                    }
                    Text("Kooro 正在思考与输出…")
                    Text("正在 Auto 权限下读取记忆并执行推理…")
                    VStack(alignment: .leading, spacing: 6) {
                        VStack(spacing: 0) {
                            if !draftPastedChips.isEmpty {
                                Text("chip")
                            }
                        }
                        HStack(alignment: .bottom, spacing: 8) {
                            ExpandingComposerField()
                        }
                    }
                }
            }
        }
        """
        let brokenComposer = """
        final class CapiComposerTextView {
            func applyUniformTypingAttributes() {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13)]
                _ = attrs
            }
            override func draw(_ dirtyRect: NSRect) {}
        }
        """
        let brokenSearchField = "final class CapiNativeTextField: NSTextField {}"

        let failures = UIUXPhilosophyGateTests.validateSingleLoadingAndInputAlignment(
            cockpitSource: brokenCockpit,
            expandingComposerSource: brokenComposer,
            searchFieldSource: brokenSearchField,
            viewFiles: [("Sources/Capi/Views/Assistant/MenuBarCockpitView.swift", brokenCockpit)]
        )
        XCTAssertTrue(failures.contains { $0.contains("backgroundOnlyWorkers") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("resolvedActiveWorkers") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("正在 Auto 权限下读取记忆并执行推理") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("isSingleLineComposer ? .center : .bottom") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("hardcode HStack(alignment: .bottom)") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("Phantom empty conditional wrapper 'VStack' inside spaced 'VStack'") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("opticalBaselineOffset") }, "Got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("CapiCenteredTextFieldCell") }, "Got \(failures)")
    }

    // MARK: - Clean Baseline HTML Fixture Helper

    @MainActor
    func testBacktest13_ShallowOliveSlabFakeUnicodeShrunkMascotAndDuplicateQueryHTMLRejected() async throws {
        // Reproduces exact clipboard-1796617042628.png HTML prototype defects against real Kooro.app
        let brokenProto = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; }
          :root {
            --capi-launcher-width: 560px;
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px;
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px;
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .bg-window { width: 320px; height: 220px; opacity: 1; display: block; }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(40, 44, 42, 0.84);
            border: none;
            color: var(--capi-ink);
          }
          .kooro-mascot-wrap { width: 30px; height: 30px; }
          .kooro-mascot-img { width: 30px; height: 30px; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-idle-tray { height: 220px; }
          .kooro-agent-row2 { height: 24px; display: none; }
          .kooro-fast-card { border-radius: var(--capi-radius-inner); }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <div class="bg-window" id="bgWin">grey background slab</div>
          <div class="kooro-launcher">
            <div class="kooro-search-well">
              <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"></div>
              <div class="kooro-search-input" id="queryEl"></div>
              <span class="k-placeholder" id="phEl">搜索…</span>
              <div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div>
              <div class="kooro-agent-row2" id="row2El">
                <span class="k-route-opt">后台</span>
                <span class="k-route-opt">⚡ 快答</span>
                <span class="k-menu-pill">Claude ⌄</span>
                <span class="k-menu-pill">Auto ⌄</span>
                <span class="k-send-circle">↑</span>
              </div>
            </div>
            <div class="k-idle-tray" id="trayEl"><span class="k-squircle-icon">⎘</span></div>
            <div class="kooro-process-active" id="procEl" style="display:none;">loading</div>
            <div class="kooro-fast-card" id="resEl" style="display:none;">answer</div>
            <div class="kooro-stage-footer" id="footEl" style="display:none;">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const q = document.getElementById("queryEl");
            const ph = document.getElementById("phEl");
            const tray = document.getElementById("trayEl");
            const row2 = document.getElementById("row2El");
            const proc = document.getElementById("procEl");
            const res = document.getElementById("resEl");
            const foot = document.getElementById("footEl");
            const ov = document.getElementById("keystrokeProOverlay");
            const txt = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                scenarios: [
                  {
                    id: "s0", durationMs: 3200, expectsTypedQuery: true, expectsProcessStage: true,
                    phases: [
                      { name: "summon", startMs: 0, endMs: 400 },
                      { name: "input", startMs: 400, endMs: 1400 },
                      { name: "process", startMs: 1400, endMs: 2200 },
                      { name: "result", startMs: 2200, endMs: 3200 }
                    ],
                    keystrokes: [
                      { tStart: 120, tPeak: 220, tEnd: 360, fadeOutMs: 220, keycaps: ["⌘", "⌘"] },
                      { tStart: 1200, tPeak: 1280, tEnd: 1400, fadeOutMs: 220, keycaps: ["↵"] }
                    ]
                  },
                  {
                    id: "s1", durationMs: 3200, expectsTypedQuery: false, expectsProcessStage: false,
                    phases: [
                      { name: "summon", startMs: 0, endMs: 400 },
                      { name: "input", startMs: 400, endMs: 1400 },
                      { name: "process", startMs: 1400, endMs: 2200 },
                      { name: "result", startMs: 2200, endMs: 3200 }
                    ],
                    keystrokes: [{ tStart: 1200, tPeak: 1280, tEnd: 1400, fadeOutMs: 220, keycaps: ["↵"] }]
                  },
                  {
                    id: "s2", durationMs: 3200, expectsTypedQuery: false, expectsProcessStage: false,
                    phases: [
                      { name: "summon", startMs: 0, endMs: 400 },
                      { name: "input", startMs: 400, endMs: 1400 },
                      { name: "process", startMs: 1400, endMs: 2200 },
                      { name: "result", startMs: 2200, endMs: 3200 }
                    ],
                    keystrokes: []
                  },
                  {
                    id: "s3", durationMs: 3200, expectsTypedQuery: false, expectsProcessStage: false,
                    phases: [
                      { name: "summon", startMs: 0, endMs: 400 },
                      { name: "input", startMs: 400, endMs: 1400 },
                      { name: "process", startMs: 1400, endMs: 2200 },
                      { name: "result", startMs: 2200, endMs: 3200 }
                    ],
                    keystrokes: []
                  }
                ]
              }),
              seek(scIdx, t) {
                const isIdle = t < 400;
                const isIn = t >= 400 && t < 1400;
                const isProc = t >= 1400 && t < 2200;
                const isRes = t >= 2200;
                if (isIn) {
                  q.textContent = txt.slice(0, Math.max(1, Math.round(((t - 400) / 900) * txt.length)));
                } else {
                  q.textContent = (isProc || isRes) ? txt : "";
                }
                ph.textContent = "搜索…";
                ph.style.display = q.textContent ? "none" : "inline";
                tray.style.display = isIdle ? "block" : "none";
                row2.style.display = isIn ? "flex" : "none";
                proc.style.display = isProc ? "block" : "none";
                res.style.display = isRes ? "block" : "none";
                foot.style.display = isRes ? "flex" : "none";
                ov.style.opacity = ((t >= 120 && t <= 360) || (t >= 1200 && t <= 1400)) ? "1" : "0";
              }
            };
          </script>
        </body></html>
        """

        let failures = try await PrototypeFidelityValidator.validate(
            html: brokenProto,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-13-clipboard-1796617042628.html"
        )
        XCTAssertTrue(failures.contains { $0.contains("G-16.A") && $0.contains("olive") }, "Expected olive surface rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.A") && $0.contains("rim") }, "Expected missing 1px glass rim rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.B") }, "Expected fake Unicode glyph / missing vector SVG rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.C") }, "Expected shrunk 30px mascot rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.D") && $0.contains("368px") }, "Expected shallow idle height rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.D") && $0.contains("102px") }, "Expected shallow compose height rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.D") && $0.contains(".bg-window") }, "Expected exposed .bg-window slab rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.E") }, "Expected duplicated query / missing 追问… / missing process footer rejection, got \(failures)")
    }

    func testBacktest14_DeleteInputFlashBottomOriginDropAndGhostOverlapRejected() {
        // Reproduces exact 20261207121925.mp4 bottom-origin drop + ghost overlap + CJK backspace hysteresis failure
        let badRoot = """
        struct CapiPanelRootView: View {
            var body: some View {
                ZStack { EmptyView() }
                    .frame(width: scaledCardWidth, height: scaledCardHeight)
                    .animation(CapiMotion.layout(reduceMotion: false), value: model.desiredPanelWidth)
                    .animation(CapiMotion.layout(reduceMotion: false), value: model.desiredPanelHeight)
            }
        }
        """
        let badWell = """
        struct LauncherSearchWellView: View {
            var body: some View {
                VStack { EmptyView() }
                    .animation(CapiMotion.standard(reduceMotion: false), value: model.isAgentComposeIntent)
                    .animation(CapiMotion.emphasized(reduceMotion: false), value: trailingWellAction)
            }
        }
        """
        let badLauncher = """
        struct RootLauncherView: View {
            var body: some View {
                Group { EmptyView() }
                    .animation(CapiMotion.standard(reduceMotion: false), value: model.launcherStageMode)
            }
        }
        """
        let badPanel = """
        func updateSizeKeepingTopCenter(width: CGFloat, height: CGFloat) {
            self.setFrame(nextFrame, display: true)
            self.zoomHostView.applyLayout(logicalSize: .zero, effectiveScale: 1.0)
            Task { try? await Task.sleep(for: .seconds(0.3)) }
        }
        func updateHeightKeepingTopEdge(_ h: CGFloat) {}
        """
        let badModel = """
        var isAgentComposeIntent: Bool {
            if wasAgentIntent && trimmed.count >= 8 { return true }
            return false
        }
        """

        let failures = UIUXPhilosophyGateTests.validateZeroFlashResizeAndDeleteGate(
            panelSource: badPanel,
            modelSource: badModel,
            capiPanelRootSource: badRoot,
            searchWellSource: badWell,
            launcherViewSource: badLauncher
        )
        XCTAssertTrue(failures.contains { $0.contains("alignment: .top") }, "Expected top alignment enforcement, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("desiredPanelHeight") }, "Expected desiredPanelHeight animation rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("isAgentComposeIntent") }, "Expected isAgentComposeIntent animation rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("launcherStageMode") }, "Expected launcherStageMode animation rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("CoreAnimation actions") }, "Expected CATransaction requirement, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("Task.sleep") }, "Expected Task.sleep shrink rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("applyLayout BEFORE setFrame") }, "Expected applyLayout-before-setFrame enforcement, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("CJK backspace") }, "Expected CJK hysteresis enforcement, got \(failures)")
    }

    @MainActor
    func testBacktest15_FakeScaleAutoFastRouteSkippedEmptyMatchAndStaticJumpHTMLRejected() async throws {
        // Reproduces drifted prototype behavior: scale(0.97), auto 快答 without Tab/⌘↵,
        // skipped 1-char 未找到匹配应用, missing 正在流式生成, invented copy, and 220px resize flash
        let driftedBehaviorHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; }
          :root {
            --capi-launcher-width: 560px;
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px;
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px;
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(19, 22, 25, 0.90);
            border: 1px solid rgba(255, 255, 255, 0.18);
            color: var(--capi-ink);
            padding: 8px 0;
            position: absolute;
            left: 50%;
            top: 44px;
            transform: translateX(-50%) scale(0.97);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; }
          .kooro-mascot-img { width: 36px; height: 36px; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill, .k-route-opt, .k-menu-pill, .k-send-circle { display: inline-flex; align-items: center; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; }
          .k-idle-tray { height: 300px; display: block; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; }
          .kooro-agent-thread { max-height: 248px; overflow-y: auto; }
          .k-followup-composer { display: flex; flex-direction: column; }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well" id="searchWellEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"></div>
                <div class="kooro-search-input" id="queryEl"></div>
                <span class="k-placeholder" id="phEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="row2El">
                <span class="k-route-opt" id="rBg"><svg width="10" height="10"></svg><span>后台</span></span>
                <span class="k-route-opt active" id="rFast"><svg width="10" height="10"></svg><span>快答</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Claude</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span>
                <span class="k-send-circle"><svg width="10" height="10"></svg></span>
              </div>
            </div>
            <div class="k-idle-tray" id="trayEl"></div>
            <div class="k-fast-stage" id="fastStageEl" style="display:none;">
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div><div class="k-user-bubble">今天天气怎么样</div></div>
                  <div class="k-agent-turn"><div class="k-agent-answer"><span id="ansTxt">21°C 多云</span><span class="k-stream-caret" id="caretEl"></span></div></div>
                </div>
              </div>
              <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input" id="fIn"></span><span class="k-placeholder" id="fPh">追问…</span></div>
              <div class="kooro-stage-footer" id="footEl">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
            </div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const q = document.getElementById("queryEl");
            const ph = document.getElementById("phEl");
            const clip = document.getElementById("clipEl");
            const tray = document.getElementById("trayEl");
            const row2 = document.getElementById("row2El");
            const fastEl = document.getElementById("fastStageEl");
            const fPh = document.getElementById("fPh");
            const ov = document.getElementById("keystrokeProOverlay");
            const txt = "今天天气怎么样需要带伞吗";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                scenarios: [0, 1, 2, 3].map(idx => ({
                  id: "s" + idx, durationMs: 3200, expectsTypedQuery: idx < 3, expectsProcessStage: idx < 3,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 400 },
                    { name: "input", startMs: 400, endMs: 1400 },
                    { name: "process", startMs: 1400, endMs: 2200 },
                    { name: "result", startMs: 2200, endMs: 3200 }
                  ],
                  keystrokes: [
                    { tStart: 120, tPeak: 220, tEnd: 360, fadeOutMs: 220, keycaps: ["⌘", "⌘"] },
                    { tStart: 1200, tPeak: 1280, tEnd: 1400, fadeOutMs: 220, keycaps: ["↵"] }
                  ]
                }))
              }),
              seek(scIdx, t) {
                const isIdle = t < 400;
                const isIn = t >= 400 && t < 1400;
                const isFast = t >= 1400;
                if (isIn) {
                  q.textContent = txt.slice(0, Math.max(1, Math.round(((t - 400) / 900) * txt.length)));
                } else {
                  q.textContent = "";
                }
                ph.textContent = "搜索…";
                ph.style.display = q.textContent ? "none" : "inline";
                fPh.style.display = "inline";
                clip.style.display = isIdle ? "inline-flex" : "none";
                tray.style.display = (isIdle || (t >= 1100 && t < 1200)) ? "block" : "none";
                if (t >= 1100 && t < 1200) tray.style.height = "152px"; else tray.style.height = "300px";
                row2.style.display = isIn ? "flex" : "none";
                fastEl.style.display = isFast ? "flex" : "none";
                ov.style.opacity = ((t >= 120 && t <= 360) || (t >= 1200 && t <= 1400)) ? "1" : "0";
              }
            };
          </script>
        </body></html>
        """

        let failures = try await PrototypeFidelityValidator.validate(
            html: driftedBehaviorHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-15-fake-scale-auto-fast.html"
        )
        XCTAssertTrue(failures.contains { $0.contains("G-16.F") && $0.contains("scale") }, "Expected scale(0.97) rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.F") && $0.contains("Engine · Model") }, "Expected missing Engine · Model rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.G") && $0.contains("emptyAppMatchView") }, "Expected missing emptyMatch rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.G") && $0.contains("intermediate") }, "Expected intermediate resize height rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.H") && $0.contains("快答") }, "Expected wrong default route order rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.I") }, "Expected missing Canvas / streaming rejection, got \(failures)")
    }

    @MainActor
    func testBacktest16_RushedPlaybackZeroSceneTransitionDwellAndMissingSpeedControlsRejected() async throws {
        // Reproduces exact user feedback: "播放速度太快了，尤其是转幕，来不及看"
        // (6800ms rushed scenario, 1700ms result dwell, 200ms 1-char flash, 460ms keycap flash,
        // 0ms hard-cut 转幕 lacking #sceneCurtainBanner / transitionDwellMs / endFade / speed+loop controls)
        let rushedHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; }
          :root {
            --capi-launcher-width: 560px;
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px;
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px;
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(19, 22, 25, 0.90);
            border: 1px solid rgba(255, 255, 255, 0.18);
            color: var(--capi-ink);
            padding: 8px 0;
            position: absolute;
            left: 50%;
            top: 44px;
            transform: translateX(-50%);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; position: relative; }
          .kooro-mascot-img { width: 36px; height: 36px; opacity: 0.001; position: absolute; }
          .kooro-mascot-canvas { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill, .k-route-opt, .k-menu-pill, .k-send-circle { display: inline-flex; align-items: center; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; }
          .k-idle-tray { height: 300px; display: block; }
          .k-empty-match { height: 300px; display: none; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; }
          .kooro-agent-thread { max-height: 248px; overflow-y: auto; }
          .k-followup-composer { display: flex; flex-direction: column; }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well" id="searchWellEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mascotCanvas" width="72" height="72"></canvas></div>
                <div class="kooro-search-input" id="queryEl"></div>
                <span class="k-placeholder" id="phEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="row2El">
                <span class="k-route-opt active" id="rFast"><svg width="10" height="10"></svg><span>快答</span></span>
                <span class="k-route-opt" id="rBg"><svg width="10" height="10"></svg><span>后台</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4 Neon</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span>
                <span class="k-send-circle"><svg width="10" height="10"></svg></span>
              </div>
            </div>
            <div class="k-idle-tray" id="trayEl"></div>
            <div class="k-empty-match" id="emptyEl"><div>未找到匹配应用</div></div>
            <div id="fastStageEl" class="k-fast-stage" style="display:none;">
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div><div class="k-user-bubble">刚才看的云服务报价是多少</div></div>
                  <div class="k-agent-turn"><div class="k-agent-answer"><span id="ansTxt"></span><span class="k-stream-caret" id="caretEl"></span></div></div>
                </div>
              </div>
              <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input" id="fIn"></span><span class="k-placeholder" id="fPh">追问…</span></div>
              <div class="kooro-stage-footer" id="footEl">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
            </div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const launcherEl = document.getElementById("launcherEl");
            const searchWellEl = document.getElementById("searchWellEl");
            const q = document.getElementById("queryEl");
            const ph = document.getElementById("phEl");
            const clip = document.getElementById("clipEl");
            const tray = document.getElementById("trayEl");
            const empty = document.getElementById("emptyEl");
            const row2 = document.getElementById("row2El");
            const rFast = document.getElementById("rFast");
            const rBg = document.getElementById("rBg");
            const fastEl = document.getElementById("fastStageEl");
            const ansTxt = document.getElementById("ansTxt");
            const caretEl = document.getElementById("caretEl");
            const fPh = document.getElementById("fPh");
            const ov = document.getElementById("keystrokeProOverlay");
            const mctx = document.getElementById("mascotCanvas").getContext("2d");
            mctx.fillStyle = "#ECEAE3"; mctx.fillRect(10, 10, 52, 52);
            const txt = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                scenarios: [0, 1, 2, 3].map(idx => ({
                  id: "rushed-" + idx,
                  durationMs: 6800,
                  openDocAtMs: idx === 2 ? 6000 : null,
                  expectsTypedQuery: idx < 3,
                  expectsProcessStage: idx < 3,
                  expectsDeleteZeroFlash: idx === 3,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 850 },
                    { name: "input", startMs: 850, endMs: 3600 },
                    { name: "process", startMs: 3600, endMs: 5100 },
                    { name: "result", startMs: 5100, endMs: 6800 }
                  ],
                  keystrokes: [
                    { tStart: 120, tPeak: 220, tEnd: 360, fadeOutMs: 220, keycaps: ["⌘", "⌘"] },
                    { tStart: 3300, tPeak: 3420, tEnd: 3560, fadeOutMs: 180, keycaps: ["↵"] }
                  ]
                }))
              }),
              seek(scIdx, t) {
                launcherEl.style.opacity = "1";
                launcherEl.style.transform = "translateX(-50%)";
                const isZeroFlash = scIdx === 3;
                const isIdle = t < 850 || (isZeroFlash && t >= 3600);
                const isIn = t >= 850 && t < 3600;
                const isFast = !isZeroFlash && t >= 3600;
                if (isFast) {
                  searchWellEl.style.display = "none";
                  fastEl.style.display = "flex";
                  q.textContent = "";
                  if (t < 3950) { ansTxt.textContent = ""; caretEl.style.display = "block"; }
                  else if (t < 5100) {
                    ansTxt.textContent = "高出 ¥3.5 万/年：刚才报价高于上限。".slice(0, Math.max(3, Math.round(((t - 3950) / 1100) * 18)));
                    caretEl.style.display = "inline-block";
                  } else {
                    ansTxt.textContent = "高出 ¥3.5 万/年：刚才报价高于上限。";
                    caretEl.style.display = "none";
                  }
                } else {
                  searchWellEl.style.display = "block";
                  fastEl.style.display = "none";
                  if (isIn) {
                    if (t < 1050) q.textContent = "刚";
                    else q.textContent = txt.slice(0, Math.max(2, Math.round(((t - 1050) / 2000) * txt.length)));
                  } else {
                    q.textContent = "";
                  }
                  const qLen = q.textContent.length;
                  const isComp = isIn && qLen >= 2;
                  rFast.classList.add("active"); rBg.classList.remove("active");
                  ph.textContent = "搜索…"; ph.style.display = qLen > 0 ? "none" : "inline";
                  fPh.style.display = "inline";
                  clip.style.display = isIdle ? "inline-flex" : "none";
                  tray.style.display = isIdle ? "block" : "none";
                  empty.style.display = (isIn && qLen === 1) ? "block" : "none";
                  row2.style.display = isComp ? "flex" : "none";
                }
                ov.style.opacity = ((t >= 120 && t <= 360) || (t >= 3300 && t <= 3560)) ? "1" : "0";
              }
            };
          </script>
        </body></html>
        """

        let failures = try await PrototypeFidelityValidator.validate(
            html: rushedHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-16-rushed-playback.html"
        )
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("sceneCurtainBanner") }, "Expected missing 转幕 curtain banner rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("k-speed-btn") }, "Expected missing speed controls rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("loopModeBtn") }, "Expected missing loop toggle rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("transitionDwellMs") }, "Expected 0ms transition dwell rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("seekTransition") }, "Expected missing seekTransition bridge rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("durationMs") }, "Expected rushed scenario durationMs rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("result hold") }, "Expected rushed result dwell rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("opened doc dwell") }, "Expected rushed opened-doc dwell rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("hold+fade") }, "Expected fleeting keycap duration rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("未找到匹配应用") }, "Expected fleeting 1-char emptyMatch rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-16.J") && $0.contains("softly dissolve") }, "Expected hard-cut end-of-scene rejection, got \(failures)")
    }

    @MainActor
    func testBacktest17_SelfExplanatoryStreamingUIAndUpsideDownBoxedAgentFlowRejected() async throws {
        // Reproduces exact user feedback (`clipboard-1796628577112.png`):
        // 1) Self-explanatory UI labels ("正在流式生成", "命中 2 条本地记录", "正在思考…", "实时输出流", .logic-grid pitch cards)
        // 2) Upside-down fast stage ("追问…" above question), vanishing question behind skeleton bars,
        //    and box-in-box prose wrapping instead of direct-on-glass conversational thread.
        let badFastStage = """
        struct LauncherFastStageView: View {
            var body: some View {
                VStack {
                    shimmerSkeleton()
                    Text("正在流式生成")
                    Text("命中 \\(count) 条本地记录")
                    ScrollableOrFitMarkdownCard(markdown: model.assistantAnswerMarkdown)
                }
            }
        }
        """
        let badRoot = """
        struct RootLauncherView: View {
            var body: some View {
                VStack(spacing: 0) {
                    LauncherSearchWellView(model: model, palette: palette, surface: surface)
                    LauncherFastStageView(model: model, surface: surface)
                }
            }
        }
        """
        let badWell = """
        struct LauncherSearchWellView: View {
            func routeSelectorGroup() -> some View {
                HStack {
                    routeOptionButton(title: "后台", symbol: "desktopcomputer", route: .background)
                    routeOptionButton(title: "快答", symbol: "bolt", route: .fastAnswer)
                }
            }
        }
        """
        let badCockpit = """
        struct MenuBarCockpitView: View {
            var body: some View { Text("正在思考…") }
        }
        """
        let badModel = """
        final class CapiAppModel {
            var launcherAgentRoute: LauncherAgentRoute = .background
        }
        """

        let swiftFailures = UIUXPhilosophyGateTests.validatePersonalAgentConversationalStageAndZeroExplanatoryUI(
            viewSources: [
                "Sources/Capi/Views/Launcher/LauncherStageDetailViews.swift": badFastStage,
                "Sources/Capi/Views/RootLauncherView.swift": badRoot,
                "Sources/Capi/Views/Launcher/LauncherSearchWellView.swift": badWell,
                "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift": badCockpit
            ],
            modelSource: badModel
        )
        XCTAssertTrue(swiftFailures.contains { $0.contains("正在流式生成") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("正在思考…") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("fastAnswer") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("fastConversationHistory") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("shimmerSkeleton") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("ScrollableOrFitMarkdownCard") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("above LauncherSearchWellView") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains(".fastAnswer (快答) first") }, "Got \(swiftFailures)")

        // Part B: Broken upside-down boxed self-explanatory HTML prototype in live WKWebView
        let badMetaHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; }
          :root {
            --capi-launcher-width: 560px;
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px;
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px;
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(19, 22, 25, 0.90);
            border: 1px solid rgba(255, 255, 255, 0.18);
            color: var(--capi-ink);
            position: absolute; left: 50%; top: 44px; transform: translateX(-50%);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; }
          .kooro-mascot-img { width: 36px; height: 36px; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); }
          .k-agent-answer { background: rgba(255,255,255,0.08); border: 1px solid rgba(255,255,255,0.16); padding: 11px; }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well"><div class="k-well-row1"><div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"></div><div class="kooro-search-input" id="qEl"></div><span class="k-placeholder">搜索…</span></div></div>
            <div class="k-fast-stage" id="fastEl" style="display:flex; flex-direction:column;">
              <div class="k-followup-composer" id="followUpTop"><span class="k-followup-input"></span><span class="k-placeholder">追问…</span></div>
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div class="k-user-bubble" id="uBubble" style="display:none;"></div>
                  <div class="k-agent-turn"><div class="k-agent-answer" id="ansEl">正在流式生成 ··· 命中 2 条本地记录</div><span class="k-stream-caret"></span></div>
                </div>
              </div>
              <div class="kooro-stage-footer">Esc ⌘K</div>
            </div>
          </div>
          <div class="logic-grid"><div class="logic-card">102pt Compose ⇄ 368pt Idle 零闪烁删空 · 全程零抢焦点</div></div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const uB = document.getElementById("uBubble");
            const ans = document.getElementById("ansEl");
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                scenarios: [0,1,2,3].map(idx => ({
                  id: "meta-" + idx, durationMs: 10000, expectsTypedQuery: false, expectsProcessStage: idx === 0,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 1000 },
                    { name: "input", startMs: 1000, endMs: 3000 },
                    { name: "process", startMs: 3000, endMs: 6000 },
                    { name: "result", startMs: 6000, endMs: 10000 }
                  ],
                  keystrokes: [{ tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 2400, tPeak: 2600, tEnd: 2900, fadeOutMs: 260, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                uB.style.display = t >= 6000 ? "block" : "none";
                uB.textContent = "今天天气怎么样";
                ans.textContent = t >= 3000 ? "上海 21°C 多云转小雨" : "";
              }
            };
          </script>
        </body></html>
        """

        let htmlFailures = try await PrototypeFidelityValidator.validate(
            html: badMetaHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-17-clipboard-1796628577112.html"
        )
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("正在流式生成") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("条本地记录") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("logic-grid") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("directly on single-sheet glass") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("vanished") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.K") && $0.contains("chronological") }, "Got \(htmlFailures)")
    }

    @MainActor
    func testBacktest18_OpaqueFlatGlassJumpCutAndFrozenSingleStickLoadingRejected() async throws {
        // Reproduces exact user feedback:
        // 1) Dead-opaque dark slab lacking Apple Liquid Glass refraction/morphing (alpha=0.90, 0 GlassEffectContainer, 1-frame jump cut)
        // 2) Frozen .fastLoading mascot + lonely single vertical stick caret instead of Grok Bot 4-node neural wave loader + dynamic saccades.
        let badThemeNoMorph = """
        struct LauncherPanelSurfaceModifier: ViewModifier {
            func body(content: Content) -> some View {
                content.glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
        }
        """
        let badMascotFrozen = """
        final class MascotController {
            func stepFrame(now: TimeInterval) {
                let hasActiveTimeline = (behaviorContext.stage == .running)
                if !hasActiveTimeline {}
            }
        }
        """
        let badDetailStageStick = """
        struct LauncherFastStageView: View {
            var body: some View {
                let shouldHugCompact = model.fastConversationHistory.isEmpty
                if isPreTokenBeat {
                    FastStreamCaretView(color: .blue, isAnimating: true)
                } else {
                    EmptyView()
                }
            }
        }
        """
        let badModelReset = """
        final class CapiAppModel {
            func answerInlineInLauncher() {
                measuredLauncherStageHeight = nil
            }
        }
        """

        let swiftFailures = UIUXPhilosophyGateTests.validateGrokLoadingAndLiquidGlassMorph(
            themeSource: badThemeNoMorph,
            mascotControllerSource: badMascotFrozen,
            detailStageSource: badDetailStageStick,
            appModelSource: badModelReset
        )
        XCTAssertTrue(swiftFailures.contains { $0.contains("GlassEffectContainer(") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains(".fastLoading") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("FastGrokLoadingPulseView") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("FastThreadIntrinsicHeightKey") }, "Got \(swiftFailures)")
        XCTAssertTrue(swiftFailures.contains { $0.contains("fastTurnGeneration") }, "Got \(swiftFailures)")

        // Part B: Dead-opaque 0.90 slab + missing feDisplacementMap + jump-cut height + stick caret without Grok wave loader
        let badOpaqueJumpHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; }
          :root {
            --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px; --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width); border-radius: var(--capi-radius-shell);
            background: rgba(19, 22, 25, 0.90); border: 1px solid rgba(255,255,255,0.18);
            color: var(--capi-ink); padding: 8px 0; position: absolute; left: 50%; top: 44px; transform: translateX(-50%);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; position: relative; }
          .kooro-mascot-img { width: 36px; height: 36px; opacity: 0.001; position: absolute; }
          .kooro-mascot-canvas { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill, .k-route-opt, .k-menu-pill, .k-send-circle { display: inline-flex; align-items: center; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; }
          .k-idle-tray { height: 300px; display: block; }
          .k-empty-match { height: 300px; display: none; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; min-height: 22px; }
          .kooro-agent-thread { max-height: 248px; }
          .k-followup-composer { display: flex; }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <div><button id="loopModeBtn" type="button">连播</button><button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button><button class="k-speed-btn active" data-rate="1" type="button">1×</button></div>
          <div class="kooro-launcher" id="lEl">
            <div class="kooro-search-well" id="swEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mcEl" width="72" height="72"></canvas></div>
                <div class="kooro-search-input" id="qEl"></div><span class="k-placeholder" id="phEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="row2El">
                <span class="k-route-opt active"><svg width="10" height="10"></svg><span>快答</span></span>
                <span class="k-route-opt"><svg width="10" height="10"></svg><span>后台</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4 Neon</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span>
                <span class="k-send-circle"><svg width="10" height="10"></svg></span>
              </div>
            </div>
            <div class="k-idle-tray" id="trayEl"></div>
            <div class="k-empty-match" id="empEl"><div>未找到匹配应用</div></div>
            <div class="k-fast-stage" id="fsEl" style="display:none;">
              <div class="kooro-agent-thread"><div class="k-turn"><div><div class="k-user-bubble">报价多少</div></div><div class="k-agent-turn"><div class="k-agent-answer"><span id="aTxt"></span><span class="k-stream-caret" id="cEl"></span></div></div></div></div>
              <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input"></span><span class="k-placeholder" id="fPh">追问…</span></div>
              <div class="kooro-stage-footer">⌘⌘ Esc ⌘K</div>
            </div>
          </div>
          <div class="scene-curtain-banner" id="sceneCurtainBanner"><span>下一幕</span></div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const ctx = document.getElementById("mcEl").getContext("2d"); ctx.fillStyle = "#ECEAE3"; ctx.fillRect(10,10,52,52);
            const l = document.getElementById("lEl"), sw = document.getElementById("swEl"), q = document.getElementById("qEl"), ph = document.getElementById("phEl"),
              clip = document.getElementById("clipEl"), tray = document.getElementById("trayEl"), emp = document.getElementById("empEl"),
              row2 = document.getElementById("row2El"), fs = document.getElementById("fsEl"), aTxt = document.getElementById("aTxt"),
              cEl = document.getElementById("cEl"), ov = document.getElementById("keystrokeProOverlay"), scb = document.getElementById("sceneCurtainBanner");
            const s = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                transitionDwellMs: 1200,
                scenarios: [0,1,2,3].map(idx => ({
                  id: "flat-" + idx, durationMs: 10000, expectsTypedQuery: idx < 2, expectsProcessStage: idx === 0,
                  expectsDeleteZeroFlash: idx === 3,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 1000 },
                    { name: "input", startMs: 1000, endMs: 4000 },
                    { name: "process", startMs: 4000, endMs: 6200 },
                    { name: "result", startMs: 6200, endMs: 10000 }
                  ],
                  keystrokes: [{ tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3600, tPeak: 3800, tEnd: 4100, fadeOutMs: 260, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                scb.style.opacity = "0";
                l.style.opacity = t >= 9500 ? "0" : "1";
                l.style.transform = "translateX(-50%)";
                const isZ = scIdx === 3;
                if (!isZ && scIdx === 0 && t >= 4000) {
                  sw.style.display = "none"; fs.style.display = "flex"; q.textContent = "";
                  aTxt.textContent = t < 4800 ? "" : "高出 ¥3.5 万/年";
                  cEl.style.display = t < 6200 ? "inline-block" : "none";
                } else {
                  sw.style.display = "block"; fs.style.display = "none";
                  q.textContent = (!isZ && t >= 1000 && t < 4000) ? (t < 1700 ? "刚" : s.slice(0, Math.max(2, Math.round(((t-1700)/2000)*s.length)))) : "";
                  ph.style.display = q.textContent ? "none" : "inline";
                  clip.style.display = q.textContent.length === 0 ? "inline-flex" : "none";
                  tray.style.display = q.textContent.length === 0 ? "block" : "none";
                  emp.style.display = q.textContent.length === 1 ? "block" : "none";
                  row2.style.display = q.textContent.length >= 2 ? "flex" : "none";
                }
                ov.style.opacity = ((t >= 150 && t <= 650) || (t >= 3600 && t <= 4100)) ? "1" : "0";
              },
              seekTransition() { l.style.opacity = "0"; scb.style.opacity = "1"; }
            };
          </script>
        </body></html>
        """

        let htmlFailures = try await PrototypeFidelityValidator.validate(
            html: badOpaqueJumpHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-18-opaque-jump-stick.html"
        )
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.A") && $0.contains("0.42..0.84") }, "Expected opaque 0.90 surface rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.A") && $0.contains("kooro-liquid-glass-canvas") }, "Expected missing kooro-liquid-glass-canvas rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.L") && $0.contains("k-grok-loader") }, "Expected missing 4-node Grok loader rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.L") && $0.contains("jump cut") }, "Expected 1-frame jump-cut height rejection, got \(htmlFailures)")
    }

    @MainActor
    func testBacktest19_FakeTurbulencePurpleGlassBrokenIconsFakeMascotAndOrphanCitationKeycapRejected() async throws {
        // Reproduces exact user feedback:
        // 1) CSS `backdrop-filter: url(#...)` + `<feTurbulence>` drops blur in WebKit, letting unblurred bright text bleed through + purple wash `#7B61FF`
        // 2) Broken `<img>` icons (`naturalWidth == 0`), `.k-mascot-halo` + white seams + `const fov =` fake mascot
        // 3) Missing `剪贴板历史`, missing footer hairline, orphaned `⌘2` citation keycap.
        let brokenGlassHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          :root {
            --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px; --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
          }
          body { background: #7B61FF; }
          .bg-text { position: absolute; left: 240px; top: 56px; font-size: 20px; font-weight: 700; color: #ffffff; letter-spacing: 3px; }
          .kooro-launcher {
            width: var(--capi-launcher-width); border-radius: var(--capi-radius-shell);
            background: rgba(16, 20, 28, 0.58);
            backdrop-filter: url(#kooroLiquidGlassLens) blur(26px);
            border: 1px solid rgba(255,255,255,0.22);
            color: var(--capi-ink); padding: 8px 0; position: absolute; left: 50%; top: 42px; transform: translateX(-50%);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; position: relative; }
          .kooro-mascot-img { width: 36px; height: 36px; opacity: 0.001; position: absolute; }
          .kooro-mascot-canvas { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); margin-left: 8px; }
          .kooro-clipboard-pill { margin-left: auto; height: 26px; display: inline-flex; align-items: center; gap: 4px; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; }
          .k-route-opt, .k-menu-pill, .k-send-circle { display: inline-flex; align-items: center; }
          .k-idle-tray { height: 300px; display: block; }
          .k-empty-match { height: 300px; display: none; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; min-height: 22px; }
          .k-grok-loader { display: inline-flex; align-items: center; gap: 5px; height: 24px; }
          .k-grok-node { width: 4.5px; height: 4.5px; border-radius: 999px; background: #fff; }
          .k-stream-caret { display: inline-block; width: 3px; height: 14px; background: #0A84FF; }
          .kooro-agent-thread { max-height: 248px; }
          .k-followup-composer { display: flex; border-top: 1px solid rgba(255,255,255,0.12); }
          .kooro-stage-footer { border-top: 0px solid transparent; }
          .k-citations { display: flex; gap: 6px; }
          .k-cite-pill { display: inline-flex; align-items: center; gap: 4px; }
          .k-app-dot { width: 4px; height: 4px; background: rgba(255,255,255,0.7); }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <svg style="position:absolute;width:0;height:0"><filter id="kooroLiquidGlassLens"><feTurbulence type="fractalNoise" baseFrequency="0.01"/></filter></svg>
          <div class="bg-text">UNBLURRED | CONTRAST | STRIPE</div>
          <div><button id="loopModeBtn" type="button">连播</button><button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button><button class="k-speed-btn active" data-rate="1" type="button">1×</button></div>
          <div class="kooro-launcher" id="lEl">
            <div class="kooro-search-well" id="swEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><div class="k-mascot-halo"></div><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mcEl" width="72" height="72"></canvas></div>
                <div class="kooro-search-input" id="qEl"></div><span class="k-placeholder" id="phEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="row2El">
                <span class="k-route-opt active"><svg width="10" height="10"></svg><span>快答</span></span>
                <span class="k-route-opt"><svg width="10" height="10"></svg><span>后台</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4 Neon</span></span>
                <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span>
                <span class="k-send-circle"><svg width="10" height="10"></svg></span>
              </div>
            </div>
            <div class="k-idle-tray" id="trayEl"><img src="missing_finder_icon.png" alt="finder"><span class="k-app-dot"></span></div>
            <div class="k-empty-match" id="empEl"><div>未找到匹配应用</div></div>
            <div class="k-fast-stage" id="fsEl" style="display:none;">
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div><div class="k-user-bubble">报价多少</div></div>
                  <div class="k-agent-turn">
                    <div class="k-agent-answer"><span class="k-grok-loader" id="glEl"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span></span><span id="aTxt"></span><span class="k-stream-caret" id="cEl"></span></div>
                    <div class="k-citations" id="citesEl">
                      <span class="k-cite-pill"><span class="k-keycap-badge" id="k1El" style="display:none;">⌘1</span><svg width="8" height="8"></svg><span>Doc1</span></span>
                      <span class="k-cite-pill"><span class="k-keycap-badge" id="k2El">⌘2</span><svg width="8" height="8"></svg><span>Doc2</span></span>
                    </div>
                  </div>
                </div>
              </div>
              <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input"></span><span class="k-placeholder">追问…</span></div>
              <div class="kooro-stage-footer">⌘⌘ Esc ⌘K</div>
            </div>
          </div>
          <div class="scene-curtain-banner" id="sceneCurtainBanner"><span>下一幕</span></div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            const fov = 4.4;
            const seamColor = "rgba(255, 255, 255, 0.46)";
            const ctx = document.getElementById("mcEl").getContext("2d");
            ctx.fillStyle = "#ECEAE3"; ctx.fillRect(10, 10, 52, 52);
            const l = document.getElementById("lEl"), sw = document.getElementById("swEl"), q = document.getElementById("qEl"), ph = document.getElementById("phEl"),
              clip = document.getElementById("clipEl"), tray = document.getElementById("trayEl"), emp = document.getElementById("empEl"),
              row2 = document.getElementById("row2El"), fs = document.getElementById("fsEl"), gl = document.getElementById("glEl"),
              aTxt = document.getElementById("aTxt"), cEl = document.getElementById("cEl"), cites = document.getElementById("citesEl"),
              ov = document.getElementById("keystrokeProOverlay"), scb = document.getElementById("sceneCurtainBanner");
            const s = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                transitionDwellMs: 1200,
                scenarios: [0,1,2,3].map(idx => ({
                  id: "fake-glass-" + idx, durationMs: 10000, expectsTypedQuery: idx < 2, expectsProcessStage: idx === 0, expectsDeleteZeroFlash: idx === 3,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 1000 },
                    { name: "input", startMs: 1000, endMs: 4000 },
                    { name: "process", startMs: 4000, endMs: 6200 },
                    { name: "result", startMs: 6200, endMs: 10000 }
                  ],
                  keystrokes: [{ tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3600, tPeak: 3800, tEnd: 4100, fadeOutMs: 260, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                scb.style.opacity = "0";
                l.style.opacity = t >= 9500 ? "0" : "1";
                l.style.transform = "translateX(-50%)";
                const isZ = scIdx === 3;
                if (!isZ && scIdx === 0 && t >= 4000) {
                  sw.style.display = "none"; fs.style.display = "flex"; q.textContent = "";
                  if (t < 4700) { gl.style.display = "inline-flex"; aTxt.textContent = ""; cEl.style.display = "none"; cites.style.display = "none"; }
                  else if (t < 6200) { gl.style.display = "none"; aTxt.textContent = "高出 ¥3.5 万/年"; cEl.style.display = "inline-block"; cites.style.display = "none"; }
                  else { gl.style.display = "none"; aTxt.textContent = "高出 ¥3.5 万/年"; cEl.style.display = "none"; cites.style.display = "flex"; }
                } else {
                  sw.style.display = "block"; fs.style.display = "none";
                  q.textContent = (!isZ && t >= 1000 && t < 4000) ? (t < 1700 ? "刚" : s.slice(0, Math.max(2, Math.round(((t-1700)/2000)*s.length)))) : "";
                  ph.style.display = q.textContent ? "none" : "inline";
                  clip.style.display = q.textContent.length === 0 ? "inline-flex" : "none";
                  tray.style.display = q.textContent.length === 0 ? "block" : "none";
                  emp.style.display = q.textContent.length === 1 ? "block" : "none";
                  row2.style.display = q.textContent.length >= 2 ? "flex" : "none";
                }
                ov.style.opacity = ((t >= 150 && t <= 650) || (t >= 3600 && t <= 4100)) ? "1" : "0";
              },
              seekTransition() { l.style.opacity = "0"; scb.style.opacity = "1"; }
            };
          </script>
        </body></html>
        """

        let htmlFailures = try await PrototypeFidelityValidator.validate(
            html: brokenGlassHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-19-fake-turbulence-purple-broken.html"
        )
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.A1") && $0.contains("feTurbulence") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.A1") && $0.contains("backdrop-filter: url(#") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.A2") }, "Expected real WKWebView pixel rejection for purple wash/bleed-through, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.B") && $0.contains("Broken <img>") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.B") && $0.contains("剪贴板历史") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.B") && $0.contains(".kooro-stage-footer") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.B") && $0.contains("orphan ⌘2") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.C") && $0.contains(".k-mascot-halo") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.C") && $0.contains("fov") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.C") && $0.contains("white Mascot") }, "Got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-22.C") && $0.contains("dark eye pixel mass") }, "Got \(htmlFailures)")
    }

    // MARK: - Backtest 20 (User Feedback #10: Focus-Stealing Live GUI Suite Blocked During Agent Turns)

    func testBacktest20_FocusStealingLiveGUISuiteBlockedDuringAgentTurnsAndBackgroundOpenEnforced() throws {
        let root = try Self.repoRootURL()
        let buildScript = try String(contentsOf: root.appendingPathComponent("scripts/build_kooro.sh"), encoding: .utf8)
        XCTAssertTrue(
            buildScript.contains("open -g /Applications/Kooro.app"),
            "scripts/build_kooro.sh must pass -g so app installation launches in background without stealing foreground focus"
        )
        XCTAssertFalse(
            buildScript.contains("\n  open /Applications/Kooro.app"),
            "scripts/build_kooro.sh must not launch Kooro in foreground during agent install turns"
        )

        let guardPath = root.appendingPathComponent("scripts/agent_guard.py").path
        let scratchRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("backtest20-focus-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratchRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratchRoot) }

        func invokePreToolUseCommand(_ cmd: String) throws -> [String: Any] {
            let payload: [String: Any] = [
                "hookEventName": "PreToolUse",
                "toolCall": [
                    "name": "run_command",
                    "args": ["CommandLine": cmd]
                ]
            ]
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [guardPath, "--agy-hook"]
            var env = ProcessInfo.processInfo.environment
            env["KOORO_GUARD_ROOT"] = scratchRoot.path
            env.removeValue(forKey: "CI")
            env.removeValue(forKey: "GITHUB_ACTIONS")
            proc.environment = env

            let inPipe = Pipe()
            let outPipe = Pipe()
            proc.standardInput = inPipe
            proc.standardOutput = outPipe
            try proc.run()
            let jsonData = try JSONSerialization.data(withJSONObject: payload)
            inPipe.fileHandleForWriting.write(jsonData)
            inPipe.fileHandleForWriting.closeFile()
            proc.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            return (try JSONSerialization.jsonObject(with: outData) as? [String: Any]) ?? [:]
        }

        for cmd in [
            "bash ./scripts/verify_kooro.sh",
            "/tmp/kooro-build-stage/Kooro.app/Contents/MacOS/Kooro --verify-uiux-gates",
            "bash ./scripts/build_kooro.sh release --install"
        ] {
            let decision = try invokePreToolUseCommand(cmd)
            XCTAssertEqual(decision["decision"] as? String, "deny", "Expected PreToolUse deny for focus-stealing command '\(cmd)', got \(decision)")
            XCTAssertTrue((decision["reason"] as? String)?.contains("AG-FOCUS-23") == true, "Expected AG-FOCUS-23 in reason: \(decision)")
        }

        let allowed = try invokePreToolUseCommand("KOORO_ALLOW_GUI_FOCUS=1 bash ./scripts/verify_kooro.sh")
        XCTAssertEqual(allowed["decision"] as? String, "allow", "Explicit GUI verification opt-in must be allowed: \(allowed)")
    }

    // MARK: - Backtest 21 (User Feedback #12: Metric-Gamed Black Void, 2D Egg Mascot, Plain Footer, Double Blue, 5 Static Dots & Misaligned Anatomy Rejected)

    @MainActor
    func testBacktest21_MetricGamedBlackVoidEggMascotPlainFooterDoubleBlueAnd5DotStaticHTMLRejected() async throws {
        // Reproduces every regression from the rejected HTML that gamed earlier proxy checks:
        // 1) Pitch-black #05070B exterior desktop void (`G-23.A1`) & flat bevel (`G-23.A2`)
        // 2) 2D round white egg mascot clipped at bottom (`G-23.B` IoU / RGB MAE / bottom clip)
        // 3) Double `#007AFF` blue route button without `.k-route-track`, 5 static neutral dots without Y wave,
        //    plain-text footer with `⌥↵` & 0 `<kbd>`, multi-turn missing `.k-turn-sparkle`,
        //    6px rectangular citation with right-side keycap, 558px full-bleed hairlines, floating `.k-app-dot`, raw `<input type='range'>` (`G-23.C`)
        let metricGamedHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          :root {
            --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px; --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
          }
          body { width: 724px; background: #05070B; }
          .proto-stage { position: relative; width: 724px; height: 520px; background: #05070B; }
          .kooro-liquid-glass-canvas { position: absolute; inset: 0; width: 724px; height: 520px; }
          .kooro-launcher {
            width: var(--capi-launcher-width); border-radius: var(--capi-radius-shell);
            background: rgba(16, 20, 28, 0.58); border: 1px solid rgba(255,255,255,0.22);
            color: var(--capi-ink); padding: 8px 0; position: absolute; left: 50%; top: 54px; transform: translateX(-50%);
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; position: relative; }
          .kooro-mascot-img { width: 36px; height: 36px; opacity: 0.001; position: absolute; }
          .kooro-mascot-canvas { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill { margin-left: auto; height: 26px; display: inline-flex; align-items: center; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; justify-content: space-between; align-items: center; }
          .k-route-opt { display: inline-flex; align-items: center; padding: 0 10px; height: 22px; border-radius: 999px; background: rgba(255,255,255,0.08); }
          .k-route-opt.active { background: #007AFF; color: #FFF; }
          .k-menu-pill { display: inline-flex; align-items: center; }
          .k-send-circle { width: 24px; height: 24px; border-radius: 999px; background: #0A84FF; display: inline-flex; align-items: center; }
          .k-hairline { width: 558px; height: 1px; background: rgba(255,255,255,0.1); }
          .k-idle-tray { height: 300px; display: block; }
          .k-row { display: flex; align-items: center; height: 34px; position: relative; }
          .k-squircle-icon { width: 24px; height: 24px; border-radius: 6px; display: inline-flex; }
          .k-app-dot { position: absolute; right: 16px; width: 6px; height: 6px; border-radius: 999px; background: #32D74B; }
          .k-empty-match { height: 300px; display: none; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; min-height: 22px; }
          .k-grok-loader { display: inline-flex; align-items: center; gap: 5px; height: 24px; }
          .k-grok-node { width: 4.5px; height: 4.5px; border-radius: 999px; background: rgb(245, 247, 246); display: inline-block; }
          .k-stream-caret { display: inline-block; width: 3px; height: 14px; background: #0A84FF; }
          .kooro-agent-thread { max-height: 248px; }
          .k-cite-pill { display: inline-flex; align-items: center; gap: 4px; border-radius: 6px; height: 24px; padding: 0 8px; }
          .k-followup-composer { width: 558px; display: flex; border-top: 1px solid rgba(255,255,255,0.12); }
          .kooro-stage-footer { width: 558px; border-top: 1px solid rgba(255,255,255,0.12); }
          #keystrokeProOverlay { opacity: 0; }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <div><button id="loopModeBtn" type="button">连播</button><button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button><button class="k-speed-btn active" data-rate="1" type="button">1×</button><input type="range" min="0" max="100" value="10"></div>
          <div class="proto-stage">
            <canvas class="kooro-liquid-glass-canvas" id="glCanvas" width="724" height="520"></canvas>
            <div class="kooro-launcher" id="lEl">
              <div class="kooro-search-well" id="swEl">
                <div class="k-well-row1">
                  <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mcEl" width="72" height="72"></canvas></div>
                  <div class="kooro-search-input" id="qEl"></div><span class="k-placeholder" id="phEl">搜索…</span>
                  <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
                </div>
                <div class="kooro-agent-row2" id="row2El">
                  <div>
                    <span class="k-route-opt active" id="rFast"><svg width="10" height="10"></svg><span>快答</span></span>
                    <span class="k-route-opt" id="rBg"><svg width="10" height="10"></svg><span>后台</span></span>
                  </div>
                  <div>
                    <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4 Neon</span></span>
                    <span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span>
                    <span class="k-send-circle"><svg width="10" height="10"></svg></span>
                  </div>
                </div>
              </div>
              <div class="k-hairline"></div>
              <div class="k-idle-tray" id="trayEl">
                <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><span>剪贴板历史</span><span class="k-app-dot"></span></div>
                <div>窗口管理 · 开始会议录音 · 私人助理驾驶舱</div>
              </div>
              <div class="k-empty-match" id="empEl"><div>未找到匹配应用</div></div>
              <div class="k-fast-stage" id="fsEl" style="display:none;">
                <div class="kooro-agent-thread">
                  <div class="k-turn" id="t1">
                    <div><div class="k-user-bubble">报价多少</div></div>
                    <div class="k-agent-turn">
                      <div class="k-agent-answer"><span class="k-grok-loader" id="glEl"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span></span><span id="aTxt"></span><span class="k-stream-caret" id="cEl"></span></div>
                      <div class="k-citations" id="citesEl">
                        <span class="k-cite-pill"><svg width="8" height="8"></svg><span class="k-cite-title">报价单</span><span class="k-keycap-badge">⌘1</span></span>
                      </div>
                    </div>
                  </div>
                  <div class="k-turn" id="t2" style="display:none;">
                    <div><div class="k-user-bubble">高出多少</div></div>
                    <div class="k-agent-turn">
                      <div class="kooro-mascot-wrap"><canvas class="kooro-mascot-canvas" id="mcEl2" width="72" height="72"></canvas></div>
                      <div class="k-agent-answer">高出 ¥3.5 万</div>
                    </div>
                  </div>
                </div>
                <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input"></span><span class="k-placeholder">追问…</span></div>
                <div class="kooro-stage-footer">⌘⌘ 唤起 · ⌥↵ 转后台 · Esc 返回 · ⌘K 更多</div>
              </div>
            </div>
          </div>
          <div class="scene-curtain-banner" id="sceneCurtainBanner"><span>下一幕</span></div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <script>
            // WebGL stub over pitch-black #05070B void (no bright exterior gradients or bevel curve)
            const glCvs = document.getElementById("glCanvas");
            const gl = glCvs.getContext("webgl2") || glCvs.getContext("webgl");
            if (gl) {
              gl.clearColor(0.02, 0.027, 0.043, 1.0);
              gl.clear(gl.COLOR_BUFFER_BIT);
            }
            window.__KOORO_GLASS_DIAG__ = {
              webglActive: !!gl, shaderCompiled: true, hasSnellRefraction: true,
              hasChromaticDispersion: true, hasFrostedBlur: true, hasFresnelRim: true,
              bevelWidthPx: 14.0, frameCount: 1
            };
            // Draw oversized clipped flat white oval/egg at y=71
            ["mcEl", "mcEl2"].forEach(id => {
              const ctx = document.getElementById(id).getContext("2d");
              ctx.fillStyle = "#FFFFFF";
              ctx.beginPath(); ctx.arc(36, 40, 35, 0, Math.PI * 2); ctx.fill();
              ctx.fillStyle = "#161817";
              ctx.fillRect(24, 30, 5, 11); ctx.fillRect(43, 30, 5, 11);
            });
            const l = document.getElementById("lEl"), sw = document.getElementById("swEl"), q = document.getElementById("qEl"), ph = document.getElementById("phEl"),
              clip = document.getElementById("clipEl"), tray = document.getElementById("trayEl"), emp = document.getElementById("empEl"),
              row2 = document.getElementById("row2El"), fs = document.getElementById("fsEl"), glEl = document.getElementById("glEl"),
              aTxt = document.getElementById("aTxt"), cEl = document.getElementById("cEl"), cites = document.getElementById("citesEl"),
              t2 = document.getElementById("t2"), ov = document.getElementById("keystrokeProOverlay"), scb = document.getElementById("sceneCurtainBanner");
            const s = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                transitionDwellMs: 1200,
                scenarios: [0,1,2,3].map(idx => ({
                  id: "gamed-" + idx, durationMs: 10000, expectsTypedQuery: idx < 3, expectsProcessStage: idx < 2,
                  expectsFollowUpTurn: idx === 0, expectsBackgroundHandoff: idx === 2, expectsDeleteZeroFlash: idx === 3,
                  phases: [
                    { name: "summon", startMs: 0, endMs: 1100 },
                    { name: "input", startMs: 1100, endMs: 4200 },
                    { name: "process", startMs: 4200, endMs: 6400 },
                    { name: "result", startMs: 6400, endMs: 10000 }
                  ],
                  keystrokes: idx === 2
                    ? [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3000, tPeak: 3200, tEnd: 3500, fadeOutMs: 280, keycaps: ["⇥"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }]
                    : [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                scb.style.opacity = "0";
                l.style.opacity = t >= 9400 ? "0" : "1";
                l.style.transform = "translateX(-50%)";
                const isZ = scIdx === 3, isBg = scIdx === 2;
                if (!isZ && !isBg && t >= 4200) {
                  sw.style.display = "none"; fs.style.display = "flex"; q.textContent = "";
                  if (t < 4700) {
                    glEl.style.display = "inline-flex";
                    glEl.querySelectorAll(".k-grok-node").forEach((nd, i) => {
                      nd.style.opacity = (0.35 + 0.65 * (0.5 + 0.5 * Math.sin(t * 0.01 - i))).toFixed(2);
                    });
                    aTxt.textContent = ""; cEl.style.display = "none"; cites.style.display = "none";
                  } else if (t < 6400) {
                    glEl.style.display = "none";
                    aTxt.textContent = "企业版报价 ¥28.5 万/年".slice(0, Math.max(3, Math.round(((t-4700)/1500)*15)));
                    cEl.style.display = "inline-block"; cites.style.display = "none";
                  } else {
                    glEl.style.display = "none"; aTxt.textContent = "企业版报价 ¥28.5 万/年";
                    cEl.style.display = "none"; cites.style.display = "flex";
                  }
                  t2.style.display = (scIdx === 0 && t >= 7400) ? "block" : "none";
                  l.style.height = t < 4540 ? (102 + (t - 4200) * 0.45) + "px" : "260px";
                } else {
                  sw.style.display = "block"; fs.style.display = "none";
                  q.textContent = (!isZ && t >= 1100 && t < 4200)
                    ? (t < 1800 ? "刚" : s.slice(0, Math.max(2, Math.round(((t-1800)/2000)*s.length))))
                    : (isZ && t >= 1100 && t < 4200 ? s : "");
                  const qLen = q.textContent.length;
                  ph.style.display = qLen > 0 ? "none" : "inline";
                  clip.style.display = qLen === 0 ? "inline-flex" : "none";
                  tray.style.display = qLen === 0 ? "block" : "none";
                  emp.style.display = qLen === 1 ? "block" : "none";
                  row2.style.display = qLen >= 2 ? "flex" : "none";
                  l.style.height = qLen >= 2 ? "102px" : "368px";
                }
                ov.style.opacity = ((t >= 120 && t <= 620) || (scIdx === 2 && ((t >= 3000 && t <= 3500) || (t >= 3700 && t <= 4160))) || (scIdx !== 2 && t >= 3700 && t <= 4160)) ? "1" : "0";
              },
              seekTransition() { l.style.opacity = "0"; scb.style.opacity = "1"; }
            };
          </script>
        </body></html>
        """

        let htmlFailures = try await PrototypeFidelityValidator.validate(
            html: metricGamedHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-21-metric-gamed-html.html"
        )
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.A1") }, "Expected pitch-black exterior void rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.B") && $0.contains("IoU") }, "Expected 2D egg mascot IoU rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.B") && $0.contains("bottom") }, "Expected clipped mascot bottom row rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("Y offsets") }, "Expected static Grok dots Y-wave rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("544px") }, "Expected full-bleed 558px hairline rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains(".k-app-dot") }, "Expected floating .k-app-dot rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("<input type='range'>") }, "Expected unstyled range slider rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains(".k-route-track") }, "Expected missing .k-route-track rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("#007AFF") }, "Expected blue active route pill rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("strictly 1 prominent blue") }, "Expected double blue CTA rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("exact 4 .k-grok-node") }, "Expected 5-dot loader rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("accentSky") }, "Expected non-sky 4th dot rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("StageKeycapFooterBar") }, "Expected plain-text footer rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains(".k-turn-sparkle") }, "Expected missing Turn 1 sparkle rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-23.C") && $0.contains("Citation pills") }, "Expected rectangular/right-keycap citation rejection, got \(htmlFailures)")
    }

    // MARK: - Backtest 22 (User Feedback #13: Newly Installed Devin.app Not Found Without Restart & Forked CFBundleIdentifier Collision)

    func testBacktest22_NewlyInstalledDevinAppDiscoveredLiveWithoutRestartAndForkBundleIDCollisionPreserved() throws {
        // 1. Structural gate G-24 check rejects boot-only scanning and naive CFBundleIdentifier drops
        let bootOnlyFailures = UIUXPhilosophyGateTests.validateLiveAppDiscoveryContract(
            modelSource: "final class CapiAppModel { func scanApplications() { allLauncherItems = appScanner.scan() } }",
            scannerSource: "struct AppScanner { func scan() { let dedupKey = item.bundleIdentifier?.lowercased() ?? resolvedPath.lowercased() } }",
            watcherSource: "final class AppDirectoryWatcher {}",
            actionServiceSource: "enum AppActionService { static func findRunningApplication(for item: LauncherItem) { _ = bundleIdentifier == bundleID; _ = bundleURL?.standardizedFileURL == url } }"
        )
        XCTAssertTrue(bootOnlyFailures.contains { $0.contains("AppDirectoryWatcher") }, "Got \(bootOnlyFailures)")
        XCTAssertTrue(bootOnlyFailures.contains { $0.contains("CFBundleIdentifier") }, "Got \(bootOnlyFailures)")
        XCTAssertTrue(bootOnlyFailures.contains { $0.contains("O_EVTONLY") }, "Got \(bootOnlyFailures)")
        XCTAssertTrue(bootOnlyFailures.contains { $0.contains("prioritize exact bundleURL") }, "Got \(bootOnlyFailures)")

        // 2. End-to-end filesystem simulation reproducing Devin.app sharing Windsurf's com.exafunction.windsurf
        let fm = FileManager.default
        let tempAppsDir = fm.temporaryDirectory
            .appendingPathComponent("backtest22-live-apps-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempAppsDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempAppsDir) }

        func writeFakeApp(name: String, bundleName: String, bundleID: String, writePlist: Bool = true) throws -> URL {
            let appURL = tempAppsDir.appendingPathComponent("\(bundleName).app", isDirectory: true)
            let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
            try fm.createDirectory(at: contentsURL, withIntermediateDirectories: true)
            if writePlist {
                let plist: [String: Any] = [
                    "CFBundleIdentifier": bundleID,
                    "CFBundleDisplayName": name,
                    "CFBundleName": name
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: contentsURL.appendingPathComponent("Info.plist"))
            }
            return appURL
        }

        _ = try writeFakeApp(name: "Windsurf", bundleName: "Windsurf", bundleID: "com.exafunction.windsurf")
        let scanner = AppScanner(
            searchDirectories: [tempAppsDir],
            additionalAppURLs: [],
            includeBuiltInCommands: false
        )

        let initialItems = scanner.scan(runningBundleIDs: [], runningBundleURLs: [])
        XCTAssertEqual(initialItems.map(\.displayName), ["Windsurf"])
        XCTAssertTrue(SearchMatcher.rank(items: initialItems, query: "devin").isEmpty)
        let fpBeforeInstall = scanner.directoryFingerprint()

        // Start AppDirectoryWatcher before installing Devin.app post-launch
        let changedExpectation = expectation(description: "AppDirectoryWatcher detects post-launch Devin.app install")
        changedExpectation.assertForOverFulfill = false
        let watcher = AppDirectoryWatcher(
            directories: [tempAppsDir],
            debounceInterval: 0.03,
            settleInterval: 0.10
        ) {
            changedExpectation.fulfill()
        }
        watcher.start()
        defer { watcher.stop() }

        // Stage A: directory created; Stage B: Contents/Info.plist lands with forked Windsurf bundle ID
        _ = try writeFakeApp(name: "Devin", bundleName: "Devin", bundleID: "com.exafunction.windsurf", writePlist: false)
        let fpMidCopy = scanner.directoryFingerprint()
        _ = try writeFakeApp(name: "Devin", bundleName: "Devin", bundleID: "com.exafunction.windsurf", writePlist: true)
        let fpAfterPlist = scanner.directoryFingerprint()

        wait(for: [changedExpectation], timeout: 2.0)

        XCTAssertNotEqual(fpBeforeInstall, fpMidCopy, "directoryFingerprint must detect newly created .app bundle")
        XCTAssertNotEqual(fpMidCopy, fpAfterPlist, "directoryFingerprint must detect Info.plist landing during multi-step install")

        let liveRescanned = scanner.scan(runningBundleIDs: [], runningBundleURLs: [])
        XCTAssertEqual(Set(liveRescanned.map(\.displayName)), Set(["Windsurf", "Devin"]))
        XCTAssertEqual(Set(liveRescanned.map(\.id)).count, 2, "Apps sharing CFBundleIdentifier must retain unique LauncherItem IDs")

        let devinHits = SearchMatcher.rank(items: liveRescanned, query: "devin")
        XCTAssertEqual(devinHits.first?.item.displayName, "Devin")

        // 3. Verify host /Applications/Devin.app (when installed on this Mac) is discovered and ranked #1
        let hostDevinURL = URL(fileURLWithPath: "/Applications/Devin.app")
        if fm.fileExists(atPath: hostDevinURL.path) {
            let hostItems = AppScanner().scan(runningBundleIDs: [], runningBundleURLs: [])
            let hostDevinHits = SearchMatcher.rank(items: hostItems, query: "devin")
            XCTAssertEqual(hostDevinHits.first?.item.displayName, "Devin", "Host /Applications/Devin.app must rank #1 for 'devin', got \(hostDevinHits.map(\.item.displayName))")
        }
    }

    // MARK: - Backtest 23 (User Feedback #14: Double-Layer Milky Halo, Squashed Rows, Fake EmptyMatch Poster, Lopsided Compose & Anisotropic Canvas Rejected)

    @MainActor
    func testBacktest23_DoubleLayerMilkyHaloSquashedRowsFakeEmptyPosterLopsidedComposeAndAnisotropicCanvasRejected() async throws {
        // Reproduces every root-cause defect from the rejected prototype (`clipboard-1796656382913.png` / Gate G-23 failure):
        // 1) `.kooro-launcher` stacking translucent CSS background + CSS border + box-shadow on top of `.kooro-liquid-glass-canvas` (`G-25.A1`)
        // 2) Blinding 160-luma milky 14px inner halo fog + flat charcoal interior + unblurred text bleed (`G-25.A2`)
        // 3) Squashed 34px tray rows with 18px misaligned status icon spine + empty bottom void (`G-25.B`)
        // 4) 1-char emptyAppMatchView hiding top hairline & showing centered 310px poster instead of top-aligned 46px .k-empty-card (`G-25.B`)
        // 5) Lopsided 10px/28px compose & follow-up missing blue send CTA (`G-25.B`)
        // 6) `.proto-controls` stacked above `.proto-stage` + outer wrapper chrome + hardcoded non-isotropic canvas at 620px width (`G-25.C`)
        let rootCauseRegressionHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          :root {
            --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px; --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
          }
          body { width: 100%; background: transparent; color: var(--capi-ink); font-family: -apple-system, sans-serif; }
          .proto-shell { width: 100%; max-width: 724px; margin: 0 auto; background: rgba(20, 24, 28, 0.90); border: 1px solid rgba(255,255,255,0.2); }
          .proto-controls { padding: 10px 12px; display: flex; justify-content: space-between; }
          .proto-stage { position: relative; width: 100%; height: 528px; overflow: hidden; }
          .kooro-liquid-glass-canvas { position: absolute; inset: 0; width: 100%; height: 100%; display: block; }
          .kooro-launcher {
            position: absolute; left: 50%; top: 54px; transform: translateX(-50%);
            width: var(--capi-launcher-width); height: var(--capi-launcher-idle-height);
            border-radius: var(--capi-radius-shell);
            background: rgba(20, 22, 24, 0.44);
            border: 1px solid rgba(255, 255, 255, 0.22);
            box-shadow: 0 24px 60px rgba(0, 0, 0, 0.44);
            color: var(--capi-ink); display: flex; flex-direction: column; overflow: hidden;
          }
          .kooro-search-well { padding: 10px 16px 8px; display: flex; flex-direction: column; flex-shrink: 0; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { position: relative; width: 30px; height: 30px; margin-right: 10px; display: inline-flex; }
          .kooro-mascot-img { position: absolute; left: -3px; top: -3px; width: 36px; height: 36px; opacity: 0.001; }
          .kooro-mascot-canvas { position: absolute; left: -3px; top: -3px; width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill { margin-left: auto; height: 26px; display: inline-flex; align-items: center; gap: 4px; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; justify-content: space-between; align-items: center; }
          .k-route-track { display: inline-flex; height: 26px; border-radius: 999px; background: rgba(255,255,255,0.08); padding: 2px; }
          .k-route-opt { height: 22px; padding: 0 8px; border-radius: 999px; display: inline-flex; align-items: center; }
          .k-route-opt.active { background: rgba(255,255,255,0.16); }
          .k-menu-pill { height: 24px; padding: 0 9px; border-radius: 999px; background: rgba(255,255,255,0.09); display: inline-flex; align-items: center; }
          .k-send-circle { width: 24px; height: 24px; border-radius: 999px; background: #0A84FF; display: inline-flex; align-items: center; justify-content: center; }
          .k-hairline { height: 1px; margin: 2px 14px 4px; background: rgba(255,255,255,0.1); }
          .k-idle-tray { display: flex; flex-direction: column; padding: 0 8px; height: 310px; }
          .k-row { height: 34px; padding: 0 10px; display: flex; align-items: center; gap: 11px; flex-shrink: 0; position: relative; }
          .k-status-icon { width: 18px; height: 18px; display: inline-flex; }
          .k-squircle-icon { width: 24px; height: 24px; border-radius: 6px; display: inline-flex; position: relative; }
          .k-app-dot { position: absolute; right: -1.5px; bottom: -1.5px; width: 5.5px; height: 5.5px; border-radius: 999px; background: #32D74B; }
          .k-empty-match { display: none; height: 310px; align-items: center; justify-content: center; flex-direction: column; }
          .k-fast-stage { display: none; flex-direction: column; flex: 1; }
          .kooro-agent-thread { padding: 4px 14px 8px; display: flex; flex-direction: column; gap: 12px; max-height: 274px; }
          .k-turn { display: flex; flex-direction: column; gap: 8px; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); padding: 6px 12px; align-self: flex-end; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { background: transparent; border: 0; font-size: 13.5px; }
          .k-grok-loader { display: inline-flex; align-items: center; gap: 5px; height: 24px; }
          .k-grok-node { width: 4.5px; height: 4.5px; border-radius: 999px; background: rgb(245,247,246); }
          .k-grok-node.sky { background: #38BDF8; }
          .k-stream-caret { width: 3px; height: 14px; background: #38BDF8; display: inline-block; }
          .k-cite-pill { border-radius: 999px; height: 24px; padding: 0 8px; display: inline-flex; align-items: center; gap: 5px; }
          .k-keycap-badge { border-radius: 5px; padding: 0 5px; background: rgba(255,255,255,0.1); }
          .k-followup-composer { margin: 0 14px; border-top: 1px solid rgba(255,255,255,0.1); padding: 8px 2px; display: flex; align-items: center; gap: 8px; }
          .k-followup-input { font-size: 14px; }
          .kooro-stage-footer { margin: 0 14px; border-top: 1px solid rgba(255,255,255,0.1); padding: 7px 2px; display: flex; justify-content: space-between; }
          .kooro-stage-footer kbd { border-radius: 5px; background: rgba(255,255,255,0.1); padding: 0 5px; }
          .k-scrubber { -webkit-appearance: none; appearance: none; }
          #keystrokeProOverlay { opacity: 0; }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <div class="proto-shell">
            <div class="proto-controls">
              <button id="loopModeBtn" type="button">连播</button>
              <button class="k-speed-btn" data-rate="0.5" type="button">0.5x</button>
              <button class="k-speed-btn active" data-rate="1" type="button">1x</button>
              <input class="k-scrubber" type="range" min="0" max="100" value="10">
            </div>
            <div class="proto-stage" id="protoStage">
              <canvas class="kooro-liquid-glass-canvas" id="glCanvas" width="1448" height="1056"></canvas>
              <div class="kooro-launcher" id="launcherEl">
                <div class="kooro-search-well" id="swEl">
                  <div class="k-well-row1">
                    <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mc1" width="72" height="72"></canvas></div>
                    <div class="kooro-search-input" id="qEl"></div><span class="k-placeholder" id="phEl">搜索…</span>
                    <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
                  </div>
                  <div class="kooro-agent-row2" id="row2El">
                    <div class="k-route-track"><span class="k-route-opt active" id="rFast"><svg width="10" height="10"></svg><span>快答</span></span><span class="k-route-opt" id="rBg"><svg width="10" height="10"></svg><span>后台</span></span></div>
                    <div><span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4</span></span><span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span><span class="k-send-circle"><svg width="10" height="10"></svg></span></div>
                  </div>
                </div>
                <div class="k-hairline" id="topHairline"></div>
                <div class="k-idle-tray" id="trayEl">
                  <div class="k-row"><span class="k-status-icon"></span><div class="k-row-main"><span class="k-row-title">Cursor 摘要</span><span class="k-row-sub">刚刚</span></div></div>
                  <div class="k-row"><span class="k-status-icon"></span><div class="k-row-main"><span class="k-row-title">排查发热</span><span class="k-row-sub">00:24</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg><span class="k-app-dot"></span></span><div class="k-row-main"><span class="k-row-title">Arcky</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">窗口管理</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">剪贴板历史</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">开始会议录音</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">私人助理驾驶舱</span></div></div>
                </div>
                <div class="k-empty-match" id="empEl"><div>未找到匹配应用</div><div>继续输入问题，或按 Return / ? 向 Kooro 提问</div></div>
                <div class="k-fast-stage" id="fsEl">
                  <div class="kooro-agent-thread">
                    <div class="k-turn" id="t1">
                      <div class="k-user-bubble">云服务报价是多少</div>
                      <div class="k-agent-turn">
                        <span class="k-turn-sparkle" id="t1Sp" style="display:none;"><svg width="10" height="10"></svg></span>
                        <div class="kooro-mascot-wrap" id="t1Mw"><canvas class="kooro-mascot-canvas" id="mc2" width="72" height="72"></canvas></div>
                        <div><div class="k-agent-answer"><span class="k-grok-loader" id="gl1"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node sky"></span></span><span id="a1Txt"></span><span class="k-stream-caret" id="c1"></span></div><div class="k-citations" id="cites1"><span class="k-cite-pill"><span class="k-keycap-badge">⌘1</span><svg width="10" height="10"></svg><span class="k-cite-title">报价单</span></span></div></div>
                      </div>
                    </div>
                    <div class="k-turn" id="t2" style="display:none;">
                      <div class="k-user-bubble">超了多少</div>
                      <div class="k-agent-turn">
                        <div class="kooro-mascot-wrap"><canvas class="kooro-mascot-canvas" id="mc3" width="72" height="72"></canvas></div>
                        <div class="k-agent-answer">高出 ¥3.5 万</div>
                      </div>
                    </div>
                  </div>
                  <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input" id="fIn"></span><span class="k-placeholder" id="fPh">追问…</span></div>
                  <div class="kooro-stage-footer"><div><kbd>⌘S</kbd><kbd>⇧⌘C</kbd><kbd>⌘↵</kbd></div><div><kbd>Esc</kbd><kbd>⌘K</kbd></div></div>
                </div>
              </div>
              <div class="scene-curtain-banner" id="sceneCurtainBanner"><span>下一幕</span></div>
              <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
            </div>
          </div>
          <script>
            // Reproduce thick milky 160-luma 14px halo glow via 2D/WebGL render without ResizeObserver
            const c = document.getElementById("glCanvas");
            const gl = c.getContext("webgl");
            if (gl) {
              const vs = gl.createShader(gl.VERTEX_SHADER); gl.shaderSource(vs, "attribute vec2 p; varying vec2 u; void main(){ u=p*0.5+0.5; gl_Position=vec4(p,0,1); }"); gl.compileShader(vs);
              const fs = gl.createShader(gl.FRAGMENT_SHADER);
              gl.shaderSource(fs, "precision mediump float; varying vec2 u; void main(){ vec2 px=vec2(u.x*724.0,(1.0-u.y)*528.0); vec2 q=abs(px-vec2(362.0,238.0))-vec2(280.0,184.0)+22.0; float d=min(max(q.x,q.y),0.0)+length(max(q,0.0))-22.0; if(d>0.0){ gl_FragColor=vec4(0.08,0.16,0.24,1.0); return; } float b=clamp(1.0+d/14.0,0.0,1.0); vec3 col=mix(vec3(0.08), vec3(0.75), pow(b, 1.4)); gl_FragColor=vec4(col,1.0); }");
              gl.compileShader(fs);
              const pr = gl.createProgram(); gl.attachShader(pr, vs); gl.attachShader(pr, fs); gl.linkProgram(pr); gl.useProgram(pr);
              const bf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, bf); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1,1,-1,-1,1,1,1]), gl.STATIC_DRAW);
              const loc = gl.getAttribLocation(pr, "p"); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
              gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
            }
            window.__KOORO_GLASS_DIAG__ = { webglActive: true, shaderCompiled: true, hasSnellRefraction: true, hasChromaticDispersion: true, hasFrostedBlur: true, hasFresnelRim: true, bevelWidthPx: 14.0, frameCount: 1 };
            ["mc1","mc2","mc3"].forEach(id => { const x = document.getElementById(id).getContext("2d"); x.fillStyle="#ECEAE3"; x.fillRect(10,10,52,52); x.fillStyle="#161817"; x.fillRect(24,24,6,14); x.fillRect(42,24,6,14); });
            const l = document.getElementById("launcherEl"), sw = document.getElementById("swEl"), h1 = document.getElementById("topHairline"),
              q = document.getElementById("qEl"), ph = document.getElementById("phEl"), clip = document.getElementById("clipEl"),
              tray = document.getElementById("trayEl"), emp = document.getElementById("empEl"), row2 = document.getElementById("row2El"),
              fs = document.getElementById("fsEl"), gl1 = document.getElementById("gl1"), a1 = document.getElementById("a1Txt"),
              c1 = document.getElementById("c1"), ct1 = document.getElementById("cites1"), t1Sp = document.getElementById("t1Sp"),
              t1Mw = document.getElementById("t1Mw"), t2 = document.getElementById("t2"), fIn = document.getElementById("fIn"),
              fPh = document.getElementById("fPh"), ov = document.getElementById("keystrokeProOverlay"), scb = document.getElementById("sceneCurtainBanner");
            const txt = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                transitionDwellMs: 1200,
                scenarios: [0,1,2,3].map(idx => ({
                  id: "r-" + idx, durationMs: 12000, expectsTypedQuery: idx < 3, expectsProcessStage: idx < 2,
                  expectsFollowUpTurn: idx === 0, expectsBackgroundHandoff: idx === 2, expectsDeleteZeroFlash: idx === 3,
                  phases: [{ name: "summon", startMs: 0, endMs: 1100 }, { name: "input", startMs: 1100, endMs: 4200 }, { name: "process", startMs: 4200, endMs: 6800 }, { name: "result", startMs: 6800, endMs: 12000 }],
                  keystrokes: idx === 2 ? [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3000, tPeak: 3200, tEnd: 3500, fadeOutMs: 280, keycaps: ["⇥"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }] : [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                scb.style.opacity = "0";
                l.style.opacity = t >= 11400 ? "0" : "1";
                l.style.transform = "translateX(-50%)";
                const isZ = scIdx === 3, isBg = scIdx === 2;
                if (!isZ && !isBg && t >= 4200) {
                  sw.style.display = "none"; h1.style.display = "none"; fs.style.display = "flex"; q.textContent = "";
                  if (t < 4700) { gl1.style.display = "inline-flex"; gl1.querySelectorAll(".k-grok-node").forEach((n,i)=>{ n.style.opacity=(0.3+0.6*(0.5+0.5*Math.sin(t*0.01-i))).toFixed(2); n.style.transform="translateY("+(Math.sin(t*0.01-i)*2).toFixed(1)+"px)"; }); a1.textContent=""; c1.style.display="none"; ct1.style.display="none"; }
                  else if (t < 6800) { gl1.style.display = "none"; a1.textContent = "企业版报价 ¥28.5 万".slice(0, Math.max(3, Math.round(((t-4700)/1800)*12))); c1.style.display="inline-block"; ct1.style.display="none"; }
                  else { gl1.style.display = "none"; a1.textContent = "企业版报价 ¥28.5 万"; c1.style.display="none"; ct1.style.display="flex"; }
                  const typingFollow = scIdx === 0 && t >= 7300 && t < 9200;
                  fIn.textContent = typingFollow ? "比去年高了多少" : ""; fPh.style.display = typingFollow ? "none" : "inline";
                  t2.style.display = (scIdx === 0 && t >= 9200) ? "flex" : "none";
                  t1Sp.style.display = t2.style.display === "flex" ? "inline-flex" : "none";
                  t1Mw.style.display = t2.style.display === "flex" ? "none" : "inline-flex";
                  l.style.height = "auto";
                } else {
                  sw.style.display = "flex"; fs.style.display = "none";
                  q.textContent = (!isZ && t >= 1100 && t < 4200) ? (t < 1800 ? "刚" : txt.slice(0, Math.max(2, Math.round(((t-1800)/2000)*txt.length)))) : (isZ && t >= 1100 && t < 4200 ? txt : "");
                  const qLen = q.textContent.length;
                  ph.style.display = qLen > 0 ? "none" : "inline";
                  clip.style.display = qLen === 0 ? "inline-flex" : "none";
                  h1.style.display = qLen === 0 ? "block" : "none";
                  tray.style.display = qLen === 0 ? "flex" : "none";
                  emp.style.display = qLen === 1 ? "flex" : "none";
                  row2.style.display = qLen >= 2 ? "flex" : "none";
                  l.style.height = qLen >= 2 ? "102px" : "368px";
                }
                ov.style.opacity = ((t >= 120 && t <= 620) || (scIdx === 2 && ((t >= 3000 && t <= 3500) || (t >= 3700 && t <= 4160))) || (scIdx !== 2 && t >= 3700 && t <= 4160)) ? "1" : "0";
              },
              seekTransition() { l.style.opacity = "0"; scb.style.opacity = "1"; }
            };
          </script>
        </body></html>
        """

        let failures = try await PrototypeFidelityValidator.validate(
            html: rootCauseRegressionHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-23-root-cause-double-glass-squashed-lopsided.html"
        )
        XCTAssertTrue(failures.contains { $0.contains("G-25.A1") && $0.contains("background") }, "Expected double CSS+WebGL background rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.A1") && $0.contains("border") }, "Expected double CSS+WebGL border rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.A2") && ($0.contains("milky") || $0.contains("over-blown") || $0.contains("bevelWidthPx")) }, "Expected milky 14px halo / thick bevel rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("46pt") }, "Expected squashed 34px agent row rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("spine") }, "Expected misaligned left spine rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("emptyAppMatchView") }, "Expected fake centered empty poster rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("symmetric") }, "Expected lopsided 10px/28px compose rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("15.5px") }, "Expected 14px follow-up font rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.B") && $0.contains("send button") }, "Expected missing follow-up send button rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.C") && $0.contains(".proto-controls") }, "Expected top controls-before-stage rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.C") && $0.contains(".proto-shell") }, "Expected outer card chrome rejection, got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-25.C") && $0.contains("isotropic") }, "Expected non-isotropic 620px canvas rejection, got \(failures)")
    }

    // MARK: - Backtest 24 (User Feedback #15: Over-Blurred Opaque Gray Slab, Empty Backdrop & Dull Bottom/Side Rim Rejected)

    @MainActor
    func testBacktest24_OverBlurredOpaqueGraySlabEmptyBackdropAndInvisibleBottomRimRejected() async throws {
        // Reproduces the exact failure in clipboard-1796659012608.png Right:
        // - Stage leads properly and single-layer WebGL glass is active,
        // - BUT 1/4-res 6-pass over-blur + 58% desaturation + 56% opaque obsidian tint crushes interior to flat ~(30, 35, 39),
        // - Bottom rim (+5 luma) and side rims (+8 luma) are dull compared to real Kooro.app (+48 bottom, +28..33 sides).
        let overBlurredOpaqueHTML = """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          * { box-sizing: border-box; margin: 0; padding: 0; }
          :root {
            --capi-launcher-width: 560px; --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px; --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px; --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px; --capi-panel-opaque: #252927; --capi-ink: #F5F7F6;
          }
          body { width: 100%; background: transparent; color: var(--capi-ink); font-family: -apple-system, sans-serif; }
          .proto-root { width: 100%; max-width: 724px; margin: 0 auto; }
          .proto-stage { position: relative; width: 100%; height: 480px; overflow: hidden; }
          .kooro-liquid-glass-canvas { position: absolute; inset: 0; width: 100%; height: 100%; display: block; }
          .kooro-launcher {
            position: absolute; left: 50%; top: 54px; transform: translateX(-50%);
            width: var(--capi-launcher-width); height: var(--capi-launcher-idle-height);
            border-radius: var(--capi-radius-shell);
            background: rgba(18, 22, 26, 0.01);
            color: var(--capi-ink); display: flex; flex-direction: column; overflow: hidden;
          }
          .kooro-search-well { height: 58px; padding: 14px 16px; display: flex; flex-direction: column; flex-shrink: 0; }
          .kooro-search-well.compose-open { padding: 18px 16px 19px; height: 102px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { position: relative; width: 30px; height: 30px; margin-right: 10px; display: inline-flex; }
          .kooro-mascot-img { position: absolute; left: -3px; top: -3px; width: 36px; height: 36px; opacity: 0.001; }
          .kooro-mascot-canvas { position: absolute; left: -3px; top: -3px; width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill { margin-left: auto; height: 26px; display: inline-flex; align-items: center; gap: 4px; }
          .kooro-agent-row2 { margin-top: 9px; height: 26px; display: none; justify-content: space-between; align-items: center; }
          .k-route-track { display: inline-flex; height: 26px; border-radius: 999px; background: rgba(255,255,255,0.08); padding: 2px; }
          .k-route-opt { height: 22px; padding: 0 8px; border-radius: 999px; display: inline-flex; align-items: center; }
          .k-route-opt.active { background: rgba(255,255,255,0.16); }
          .k-menu-pill { height: 26px; padding: 0 9px; border-radius: 999px; background: rgba(255,255,255,0.08); display: inline-flex; align-items: center; }
          .k-send-circle { width: 24px; height: 24px; border-radius: 999px; background: #0A84FF; display: inline-flex; align-items: center; justify-content: center; }
          .k-hairline { height: 1px; width: 532px; margin: 0 auto; background: rgba(255,255,255,0.1); }
          .k-idle-tray { display: flex; flex-direction: column; padding: 6px 8px; height: 301px; }
          .k-row { height: 36px; padding: 0 11px; display: flex; align-items: center; gap: 11px; flex-shrink: 0; position: relative; }
          .k-row.agent-row { height: 46px; }
          .k-status-icon, .k-squircle-icon { width: 24px; height: 24px; border-radius: 6px; display: inline-flex; position: relative; flex-shrink: 0; }
          .k-app-dot { position: absolute; right: -1.5px; bottom: -1.5px; width: 5.5px; height: 5.5px; border-radius: 999px; background: #32D74B; }
          .k-empty-match { display: none; height: 301px; padding: 6px 8px; flex-direction: column; align-items: stretch; }
          .k-empty-card { width: 544px; height: 46px; padding: 0 11px; border-radius: var(--capi-radius-inner); display: flex; align-items: center; }
          .k-fast-stage { display: none; flex-direction: column; flex: 1; }
          .kooro-agent-thread { padding: 14px 14px 8px; display: flex; flex-direction: column; gap: 12px; max-height: 274px; }
          .k-turn { display: flex; flex-direction: column; gap: 8px; }
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); padding: 6px 12px; align-self: flex-end; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { background: transparent; border: 0; font-size: 13.5px; }
          .k-grok-loader { display: inline-flex; align-items: center; gap: 5px; height: 24px; }
          .k-grok-node { width: 4.5px; height: 4.5px; border-radius: 999px; background: rgb(245,247,246); }
          .k-grok-node.sky { background: #38BDF8; }
          .k-stream-caret { width: 3px; height: 14px; background: #38BDF8; display: inline-block; }
          .k-cite-pill { border-radius: 999px; height: 24px; padding: 0 8px; display: inline-flex; align-items: center; gap: 5px; }
          .k-keycap-badge { border-radius: 5px; padding: 0 5px; background: rgba(255,255,255,0.1); }
          .k-followup-composer { margin: 0 14px; border-top: 1px solid rgba(255,255,255,0.1); padding: 8px 2px; display: flex; align-items: center; gap: 8px; }
          .k-followup-input { font-size: 15.5px; }
          .kooro-stage-footer { margin: 0 14px; border-top: 1px solid rgba(255,255,255,0.1); padding: 7px 2px; display: flex; justify-content: space-between; }
          .kooro-stage-footer kbd { border-radius: 5px; background: rgba(255,255,255,0.1); padding: 0 5px; }
          .k-scrubber { -webkit-appearance: none; appearance: none; }
          #keystrokeProOverlay { opacity: 0; }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <div class="proto-root">
            <div class="proto-stage" id="protoStage">
              <canvas class="kooro-liquid-glass-canvas" id="glCanvas" width="1448" height="960"></canvas>
              <div class="kooro-launcher" id="launcherEl">
                <div class="kooro-search-well" id="swEl">
                  <div class="k-well-row1">
                    <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mc1" width="72" height="72"></canvas></div>
                    <div class="kooro-search-input" id="qEl"></div><span class="k-placeholder" id="phEl">搜索…</span>
                    <div class="kooro-clipboard-pill" id="clipEl"><svg width="10" height="10"></svg><span>剪贴板 ⇧⌘V</span></div>
                  </div>
                  <div class="kooro-agent-row2" id="row2El">
                    <div class="k-route-track"><span class="k-route-opt active" id="rFast"><svg width="10" height="10"></svg><span>快答</span></span><span class="k-route-opt" id="rBg"><svg width="10" height="10"></svg><span>后台</span></span></div>
                    <div><span class="k-menu-pill"><svg width="10" height="10"></svg><span>Antigravity · Gemini 4</span></span><span class="k-menu-pill"><svg width="10" height="10"></svg><span>Auto</span></span><span class="k-send-circle"><svg width="10" height="10"></svg></span></div>
                  </div>
                </div>
                <div class="k-hairline" id="topHairline"></div>
                <div class="k-idle-tray" id="trayEl">
                  <div class="k-row agent-row"><span class="k-status-icon"></span><div class="k-row-main"><span class="k-row-title">Cursor 摘要</span><span class="k-row-sub">刚刚</span></div></div>
                  <div class="k-row agent-row"><span class="k-status-icon"></span><div class="k-row-main"><span class="k-row-title">排查发热</span><span class="k-row-sub">00:24</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg><span class="k-app-dot"></span></span><div class="k-row-main"><span class="k-row-title">Arcky</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">窗口管理</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">剪贴板历史</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">开始会议录音</span></div></div>
                  <div class="k-row"><span class="k-squircle-icon"><svg width="10" height="10"></svg></span><div class="k-row-main"><span class="k-row-title">私人助理驾驶舱</span></div></div>
                </div>
                <div class="k-empty-match" id="empEl"><div class="k-empty-card"><div class="k-row-main">未找到匹配应用</div></div></div>
                <div class="k-fast-stage" id="fsEl">
                  <div class="kooro-agent-thread">
                    <div class="k-turn" id="t1">
                      <div class="k-user-bubble">云服务报价是多少</div>
                      <div class="k-agent-turn">
                        <span class="k-turn-sparkle" id="t1Sp" style="display:none;"><svg width="10" height="10"></svg></span>
                        <div class="kooro-mascot-wrap" id="t1Mw"><canvas class="kooro-mascot-canvas" id="mc2" width="72" height="72"></canvas></div>
                        <div><div class="k-agent-answer"><span class="k-grok-loader" id="gl1"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node sky"></span></span><span id="a1Txt"></span><span class="k-stream-caret" id="c1"></span></div><div class="k-citations" id="cites1"><span class="k-cite-pill"><span class="k-keycap-badge">⌘1</span><svg width="10" height="10"></svg><span class="k-cite-title">报价单</span></span></div></div>
                      </div>
                    </div>
                    <div class="k-turn" id="t2" style="display:none;">
                      <div class="k-user-bubble">超了多少</div>
                      <div class="k-agent-turn">
                        <div class="kooro-mascot-wrap"><canvas class="kooro-mascot-canvas" id="mc3" width="72" height="72"></canvas></div>
                        <div class="k-agent-answer">高出 ¥3.5 万</div>
                      </div>
                    </div>
                  </div>
                  <div class="k-followup-composer"><svg width="10" height="10"></svg><span class="k-followup-input" id="fIn"></span><span class="k-placeholder" id="fPh">追问…</span><span class="k-send-circle"></span></div>
                  <div class="kooro-stage-footer"><div><kbd>⌘S</kbd><kbd>⇧⌘C</kbd><kbd>⌘↵</kbd></div><div><kbd>Esc</kbd><kbd>⌘K</kbd></div></div>
                </div>
              </div>
              <div class="scene-curtain-banner" id="sceneCurtainBanner"><span>下一幕</span></div>
              <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
            </div>
            <div class="proto-controls">
              <button id="loopModeBtn" type="button">连播</button>
              <button class="k-speed-btn" data-rate="0.5" type="button">0.5x</button>
              <button class="k-speed-btn active" data-rate="1" type="button">1x</button>
              <input class="k-scrubber" type="range" min="0" max="100" value="10">
            </div>
          </div>
          <script>
            const c = document.getElementById("glCanvas");
            const st = document.getElementById("protoStage");
            function syncSize() {
              const r = st.getBoundingClientRect();
              c.width = Math.max(320, Math.round(r.width * 2));
              c.height = Math.max(240, Math.round(r.height * 2));
            }
            syncSize();
            if (typeof ResizeObserver === "function") new ResizeObserver(syncSize).observe(st);
            const gl = c.getContext("webgl2", { preserveDrawingBuffer: true }) || c.getContext("webgl", { preserveDrawingBuffer: true });
            if (gl) {
              const vs = gl.createShader(gl.VERTEX_SHADER);
              gl.shaderSource(vs, "attribute vec2 p; varying vec2 u; void main(){ u=p*0.5+0.5; gl_Position=vec4(p,0,1); }");
              gl.compileShader(vs);
              const fs = gl.createShader(gl.FRAGMENT_SHADER);
              // Reproduce opaque flat ~(30, 35, 39) over-blurred slab with dull +5 bottom rim & +8 side rim
              gl.shaderSource(fs, `
                precision highp float; varying vec2 u;
                void main() {
                  vec2 px = vec2(u.x * 724.0, (1.0 - u.y) * 480.0);
                  vec3 ext = mix(vec3(0.05, 0.14, 0.22), vec3(0.18, 0.42, 0.56), u.x);
                  vec2 q = abs(px - vec2(362.0, 238.0)) - vec2(280.0, 184.0) + 22.0;
                  float d = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - 22.0;
                  if (d > 0.0) { gl_FragColor = vec4(ext, 1.0); return; }
                  float id = max(0.0, -d);
                  vec3 flatObsidian = vec3(30.0, 35.0, 39.0) / 255.0;
                  float topBoost = smoothstep(2.2, 0.0, id) * smoothstep(200.0, 60.0, px.y) * 0.10;
                  float weakBotSide = smoothstep(2.2, 0.0, id) * 0.025;
                  gl_FragColor = vec4(flatObsidian + vec3(topBoost + weakBotSide), 1.0);
                }
              `);
              gl.compileShader(fs);
              const pr = gl.createProgram(); gl.attachShader(pr, vs); gl.attachShader(pr, fs); gl.linkProgram(pr); gl.useProgram(pr);
              const bf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, bf); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1,1,-1,-1,1,1,1]), gl.STATIC_DRAW);
              const loc = gl.getAttribLocation(pr, "p"); gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
              gl.viewport(0, 0, c.width, c.height);
              gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
            }
            window.__KOORO_GLASS_DIAG__ = { webglActive: true, shaderCompiled: true, hasSnellRefraction: true, hasChromaticDispersion: true, hasFrostedBlur: true, hasFresnelRim: true, bevelWidthPx: 5.0, frameCount: 1 };
            ["mc1","mc2","mc3"].forEach(id => { const x = document.getElementById(id).getContext("2d"); x.fillStyle="#ECEAE3"; x.fillRect(10,10,52,52); x.fillStyle="#161817"; x.fillRect(24,24,6,14); x.fillRect(42,24,6,14); });
            const l = document.getElementById("launcherEl"), sw = document.getElementById("swEl"), h1 = document.getElementById("topHairline"),
              q = document.getElementById("qEl"), ph = document.getElementById("phEl"), clip = document.getElementById("clipEl"),
              tray = document.getElementById("trayEl"), emp = document.getElementById("empEl"), row2 = document.getElementById("row2El"),
              fs = document.getElementById("fsEl"), gl1 = document.getElementById("gl1"), a1 = document.getElementById("a1Txt"),
              c1 = document.getElementById("c1"), ct1 = document.getElementById("cites1"), t1Sp = document.getElementById("t1Sp"),
              t1Mw = document.getElementById("t1Mw"), t2 = document.getElementById("t2"), fIn = document.getElementById("fIn"),
              fPh = document.getElementById("fPh"), ov = document.getElementById("keystrokeProOverlay"), scb = document.getElementById("sceneCurtainBanner");
            const txt = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec: () => ({
                transitionDwellMs: 1200,
                scenarios: [0,1,2,3].map(idx => ({
                  id: "flat-" + idx, durationMs: 12000, expectsTypedQuery: idx < 3, expectsProcessStage: idx < 2,
                  expectsFollowUpTurn: idx === 0, expectsBackgroundHandoff: idx === 2, expectsDeleteZeroFlash: idx === 3,
                  phases: [{ name: "summon", startMs: 0, endMs: 1100 }, { name: "input", startMs: 1100, endMs: 4200 }, { name: "process", startMs: 4200, endMs: 6800 }, { name: "result", startMs: 6800, endMs: 12000 }],
                  keystrokes: idx === 2 ? [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3000, tPeak: 3200, tEnd: 3500, fadeOutMs: 280, keycaps: ["⇥"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }] : [{ tStart: 120, tPeak: 300, tEnd: 620, fadeOutMs: 280, keycaps: ["⌘","⌘"] }, { tStart: 3700, tPeak: 3900, tEnd: 4160, fadeOutMs: 280, keycaps: ["↵"] }]
                }))
              }),
              seek(scIdx, t) {
                scb.style.opacity = "0";
                l.style.opacity = t >= 11400 ? "0" : "1";
                l.style.transform = "translateX(-50%)";
                const isZ = scIdx === 3, isBg = scIdx === 2;
                if (!isZ && !isBg && t >= 4200) {
                  sw.style.display = "none"; sw.classList.remove("compose-open"); h1.style.display = "none"; fs.style.display = "flex"; q.textContent = "";
                  if (t < 4700) { gl1.style.display = "inline-flex"; gl1.querySelectorAll(".k-grok-node").forEach((n,i)=>{ n.style.opacity=(0.3+0.6*(0.5+0.5*Math.sin(t*0.01-i))).toFixed(2); n.style.transform="translateY("+(Math.sin(t*0.01-i)*2).toFixed(1)+"px)"; }); a1.textContent=""; c1.style.display="none"; ct1.style.display="none"; }
                  else if (t < 6800) { gl1.style.display = "none"; a1.textContent = "企业版报价 ¥28.5 万".slice(0, Math.max(3, Math.round(((t-4700)/1800)*12))); c1.style.display="inline-block"; ct1.style.display="none"; }
                  else { gl1.style.display = "none"; a1.textContent = "企业版报价 ¥28.5 万"; c1.style.display="none"; ct1.style.display="flex"; }
                  const typingFollow = scIdx === 0 && t >= 7300 && t < 9200;
                  fIn.textContent = typingFollow ? "比去年高了多少" : ""; fPh.style.display = typingFollow ? "none" : "inline";
                  t2.style.display = (scIdx === 0 && t >= 9200) ? "flex" : "none";
                  t1Sp.style.display = t2.style.display === "flex" ? "inline-flex" : "none";
                  t1Mw.style.display = t2.style.display === "flex" ? "none" : "inline-flex";
                  l.style.height = "auto";
                } else {
                  sw.style.display = "flex"; fs.style.display = "none";
                  q.textContent = (!isZ && t >= 1100 && t < 4200) ? (t < 1800 ? "刚" : txt.slice(0, Math.max(2, Math.round(((t-1800)/2000)*txt.length)))) : (isZ && t >= 1100 && t < 4200 ? txt : "");
                  const qLen = q.textContent.length;
                  sw.classList.toggle("compose-open", qLen >= 2);
                  ph.style.display = qLen > 0 ? "none" : "inline";
                  clip.style.display = qLen === 0 ? "inline-flex" : "none";
                  h1.style.display = (qLen === 0 || qLen === 1) ? "block" : "none";
                  tray.style.display = qLen === 0 ? "flex" : "none";
                  emp.style.display = qLen === 1 ? "flex" : "none";
                  row2.style.display = qLen >= 2 ? "flex" : "none";
                  l.style.height = qLen >= 2 ? "102px" : "368px";
                }
                ov.style.opacity = ((t >= 120 && t <= 620) || (scIdx === 2 && ((t >= 3000 && t <= 3500) || (t >= 3700 && t <= 4160))) || (scIdx !== 2 && t >= 3700 && t <= 4160)) ? "1" : "0";
              },
              seekTransition() { l.style.opacity = "0"; scb.style.opacity = "1"; }
            };
          </script>
        </body></html>
        """

        let failures = try await PrototypeFidelityValidator.validate(
            html: overBlurredOpaqueHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "backtest-24-overblurred-opaque-slab.html"
        )
        XCTAssertTrue(failures.contains { $0.contains("G-26.A1") && $0.contains("Bottom") }, "Expected dull bottom rim rejection (G-26.A1), got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-26.A1") && $0.contains("Left/right") }, "Expected dull side rim rejection (G-26.A1), got \(failures)")
        XCTAssertTrue(failures.contains { $0.contains("G-26.A2") && $0.contains("flat/opaque") }, "Expected flat over-blurred interior rejection (G-26.A2), got \(failures)")
    }

    // MARK: - Backtest 25 (Product Rule: Permission-First Policy — Ask User Directly, Never Bypass With Lossy Fallbacks)

    func testBacktest25_PermissionFirstPolicyForbidsLossyPermissionBypassFallbacks() throws {
        let root = try Self.repoRootURL()
        let agentsText = try String(contentsOf: root.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        XCTAssertTrue(agentsText.contains("Permission-First Policy"), "AGENTS.md must codify the Permission-First Policy")
        XCTAssertTrue(agentsText.contains("禁止用有损方案兜底绕过"), "AGENTS.md must explicitly forbid lossy permission-bypass fallbacks")

        let eventTapSource = try String(
            contentsOf: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherEventTap.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(eventTapSource.contains("CGEvent.tapCreate"), "WindowSwitcherEventTap must use CGEvent.tapCreate")
        XCTAssertTrue(eventTapSource.contains(".cghidEventTap"), "WindowSwitcherEventTap must prefer .cghidEventTap before macOS Symbolic Hotkeys")
        XCTAssertFalse(eventTapSource.contains("RegisterEventHotKey"), "WindowSwitcherEventTap must not contain Carbon permission-bypass fallback")
        XCTAssertFalse(eventTapSource.contains("installCarbonFallback"), "WindowSwitcherEventTap must not contain Carbon permission-bypass fallback")

        let controllerSource = try String(
            contentsOf: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherController.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(controllerSource.contains("requestAccessibilityPermission"), "WindowSwitcherController must directly request Accessibility permission when missing")
        XCTAssertTrue(controllerSource.contains("CGRequestScreenCaptureAccess"), "WindowSwitcherController must directly request Screen Recording permission when missing")

        // Negative PreToolUse interception: AgentGuard must block adding a Carbon fallback or stripping permission prompts.
        let guardPath = root.appendingPathComponent("scripts/agent_guard.py").path
        func invokePreToolUseWrite(path: String, content: String) throws -> [String: Any] {
            let payload: [String: Any] = [
                "hookEventName": "PreToolUse",
                "toolCall": [
                    "name": "write_file",
                    "args": ["Path": path, "Content": content]
                ]
            ]
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            proc.arguments = [guardPath, "--agy-hook"]
            var env = ProcessInfo.processInfo.environment
            env["KOORO_GUARD_ROOT"] = root.path
            env.removeValue(forKey: "CI")
            env.removeValue(forKey: "GITHUB_ACTIONS")
            proc.environment = env

            let inPipe = Pipe()
            let outPipe = Pipe()
            proc.standardInput = inPipe
            proc.standardOutput = outPipe
            try proc.run()
            inPipe.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: payload))
            inPipe.fileHandleForWriting.closeFile()
            proc.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            return (try JSONSerialization.jsonObject(with: outData) as? [String: Any]) ?? [:]
        }

        let badTapDecision = try invokePreToolUseWrite(
            path: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherEventTap.swift").path,
            content: "import Carbon.HIToolbox\nfinal class WindowSwitcherEventTap { func installCarbonFallback() { RegisterEventHotKey(50, 0, EventHotKeyID(), nil, 0, nil) } }"
        )
        XCTAssertEqual(badTapDecision["decision"] as? String, "deny", "Expected AG-PERM-25 deny for Carbon fallback: \(badTapDecision)")
        XCTAssertTrue((badTapDecision["reason"] as? String)?.contains("AG-PERM-25") == true, "Expected AG-PERM-25 reason: \(badTapDecision)")

        let badCtrlDecision = try invokePreToolUseWrite(
            path: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherController.swift").path,
            content: "final class WindowSwitcherController { func configure() { _ = eventTap.start() } }"
        )
        XCTAssertEqual(badCtrlDecision["decision"] as? String, "deny", "Expected AG-PERM-25 deny for stripped permission prompt: \(badCtrlDecision)")
        XCTAssertTrue((badCtrlDecision["reason"] as? String)?.contains("AG-PERM-25") == true, "Expected AG-PERM-25 reason: \(badCtrlDecision)")
    }

    // MARK: - Backtest 26 (User Feedback #17: Repeated Screen Recording Prompt Loop On Stale Ad-Hoc TCC Entry)

    func testBacktest26_ScreenCaptureNeverLoopsOnStaleTCCEntryAndResetsGhostScreenCaptureOnCDHashChange() throws {
        let root = try Self.repoRootURL()

        // 1. Live WindowSwitcherService & WindowSwitcherController MUST NEVER gate SCShareableContent on hasTCCEntry().
        let svcSource = try String(contentsOf: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherService.swift"), encoding: .utf8)
        let ctrlSource = try String(contentsOf: root.appendingPathComponent("Sources/Capi/System/WindowSwitcherController.swift"), encoding: .utf8)
        XCTAssertFalse(
            svcSource.contains("isGranted() || WindowScreenRecordingAccess.hasTCCEntry()"),
            "WindowSwitcherService must never invoke SCShareableContent based on stale hasTCCEntry(); it causes repeated macOS Screen Recording dialogs"
        )
        XCTAssertFalse(
            ctrlSource.contains("isGranted() || WindowScreenRecordingAccess.hasTCCEntry()"),
            "WindowSwitcherController must never prewarm ScreenCapture based on stale hasTCCEntry()"
        )
        XCTAssertTrue(
            ctrlSource.contains("!WindowScreenRecordingAccess.isGranted()") && ctrlSource.contains("WindowScreenRecordingAccess.triggerSystemPermissionPrompt()"),
            "WindowSwitcherController.handleTrigger must raise the native Screen Recording prompt (with zero fallback HUD and zero uninvited System Settings hijack)"
        )
        XCTAssertTrue(
            svcSource.contains("runScreenCaptureTCCReset"),
            "WindowScreenRecordingAccess.requestOrOpenSettings must clear stale ScreenCapture ghost rows when user explicitly re-authorizes"
        )

        // 2. scripts/build_kooro.sh MUST reset stale ScreenCapture alongside Accessibility when ad-hoc CDHash changes.
        let buildScript = try String(contentsOf: root.appendingPathComponent("scripts/build_kooro.sh"), encoding: .utf8)
        XCTAssertTrue(
            buildScript.contains("tccutil reset ScreenCapture com.kooro.app"),
            "scripts/build_kooro.sh must reset stale ScreenCapture entry on ad-hoc CDHash change so System Settings never displays a lying blue switch"
        )

        // 3. Negative backtest: agent_guard.py MUST deny reintroducing `isGranted() || WindowScreenRecordingAccess.hasTCCEntry()`.
        let guardPath = root.appendingPathComponent("scripts/agent_guard.py").path
        let payload: [String: Any] = [
            "hookEventName": "PreToolUse",
            "toolCall": [
                "name": "write_file",
                "args": [
                    "Path": root.appendingPathComponent("Sources/Capi/System/WindowSwitcherService.swift").path,
                    "Content": "func loadThumbnails() { guard WindowScreenRecordingAccess.isGranted() || WindowScreenRecordingAccess.hasTCCEntry() else { return } }"
                ]
            ]
        ]
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [guardPath, "--agy-hook"]
        var env = ProcessInfo.processInfo.environment
        env["KOORO_GUARD_ROOT"] = root.path
        env.removeValue(forKey: "CI")
        env.removeValue(forKey: "GITHUB_ACTIONS")
        proc.environment = env
        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        try proc.run()
        inPipe.fileHandleForWriting.write(try JSONSerialization.data(withJSONObject: payload))
        inPipe.fileHandleForWriting.closeFile()
        proc.waitUntilExit()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let badSvcDecision = (try JSONSerialization.jsonObject(with: outData) as? [String: Any]) ?? [:]
        XCTAssertEqual(badSvcDecision["decision"] as? String, "deny", "Expected AG-PERM-26 deny: \(badSvcDecision)")
        XCTAssertTrue((badSvcDecision["reason"] as? String)?.contains("AG-PERM-26") == true, "Expected AG-PERM-26 reason: \(badSvcDecision)")
    }

    private static func minimalValidPrototypeHTML() -> String {
        """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          :root {
            --capi-launcher-width: 560px;
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: 22px;
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: 15.5px;
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(16, 20, 28, 0.58);
            color: var(--capi-ink);
          }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-user-bubble { border-radius: var(--capi-radius-inner); }
          .k-agent-answer { background: transparent; border: 0; }
          #keystrokeProOverlay { opacity: 0; }
        </style></head>
        <body>
          <svg><filter id="l"><feDisplacementMap/></filter></svg>
          <div class="kooro-launcher">
            <div class="kooro-search-well">
              <img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro">
              <div class="kooro-search-input" id="queryEl"></div>
              <div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div>
              <div class="kooro-agent-row2">快答 后台 Claude Auto</div>
            </div>
            <div class="k-fast-stage">
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div class="k-user-bubble">问题</div>
                  <div class="k-agent-turn"><div class="k-agent-answer"><span class="k-grok-loader"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span></span>答案</div><span class="k-stream-caret"></span></div>
                </div>
              </div>
              <div class="k-followup-composer">追问…</div>
              <div class="kooro-stage-footer">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
            </div>
          </div>
          <div id="keystrokeProOverlay"></div>
          <script>
            window.__KOORO_FLOW__ = { getSpec: () => ({ scenarios: [] }), seek: () => {} };
          </script>
        </body></html>
        """
    }
}
