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
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.A") && $0.contains("feDisplacementMap") }, "Expected missing feDisplacementMap rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.L") && $0.contains("k-grok-loader") }, "Expected missing 4-node Grok loader rejection, got \(htmlFailures)")
        XCTAssertTrue(htmlFailures.contains { $0.contains("G-16.L") && $0.contains("jump cut") }, "Expected 1-frame jump-cut height rejection, got \(htmlFailures)")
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
