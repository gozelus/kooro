import AppKit
import CapiCore
import Foundation
@preconcurrency import WebKit
import XCTest

/// Gate G-16: Hard automated parity verifier for interactive HTML prototypes (`AGENTS.md §7`).
/// Inspects `:root` design tokens against `CapiCore` constants, loads the page inside an offscreen
/// `WKWebView` to assert 1:1 computed geometry & authentic Kooro component structure, and scrubs
/// `window.__KOORO_FLOW__` across all 4 lifecycle phases (`summon`, `input`, `process`, `result`)
/// plus Keystroke-Pro floating chord & single-key fade-in/fade-out keyframes.
final class PrototypeFidelityGateTests: XCTestCase {
    @MainActor
    func testValidatorRejectsUnalignedTokensStaticJumpsAndMissingKeystrokeFade() async throws {
        // Fixture 1: Legacy drifted 486px / 18px / boxed icon / permanent .kb-deck HTML
        let driftedHTML = Self.makeFixtureHTML(
            launcherWidth: "486px",
            radiusShell: "18px",
            searchFontSize: "13.5px",
            includeKbDeck: true,
            includeInputTypingSamples: true,
            keystrokeAlwaysOpaque: false,
            omitProcessPhase: false
        )
        let driftedFailures = try await PrototypeFidelityValidator.validate(
            html: driftedHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "drifted-fixture.html"
        )
        XCTAssertTrue(driftedFailures.contains { $0.contains("560px") }, "Expected width drift rejection, got \(driftedFailures)")
        XCTAssertTrue(driftedFailures.contains { $0.contains("22px") }, "Expected shell radius drift rejection, got \(driftedFailures)")
        XCTAssertTrue(driftedFailures.contains { $0.contains(".kb-deck") }, "Expected permanent .kb-deck rejection, got \(driftedFailures)")

        // Fixture 2: Result-only jump (no typing progression, no process phase, permanently opaque keystroke badge)
        let jumpCutHTML = Self.makeFixtureHTML(
            launcherWidth: "560px",
            radiusShell: "22px",
            searchFontSize: "15.5px",
            includeKbDeck: false,
            includeInputTypingSamples: false,
            keystrokeAlwaysOpaque: true,
            omitProcessPhase: true
        )
        let jumpFailures = try await PrototypeFidelityValidator.validate(
            html: jumpCutHTML,
            baseURL: URL(fileURLWithPath: NSTemporaryDirectory()),
            contextName: "jumpcut-fixture.html"
        )
        XCTAssertTrue(jumpFailures.contains { $0.contains("process") }, "Expected missing process phase rejection, got \(jumpFailures)")
        XCTAssertTrue(jumpFailures.contains { $0.contains("character-by-character") }, "Expected static typing jump rejection, got \(jumpFailures)")
        XCTAssertTrue(jumpFailures.contains { $0.contains("fade") || $0.contains("opacity") }, "Expected permanent non-fading keystroke overlay rejection, got \(jumpFailures)")
    }

    @MainActor
    func testWorkspaceInteractivePrototypesPassFullFidelityAndFlowGate() async throws {
        let envPath = ProcessInfo.processInfo.environment["KOORO_PROTOTYPE_HTML"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let envPath, !envPath.isEmpty {
            let url = URL(fileURLWithPath: envPath)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "KOORO_PROTOTYPE_HTML target does not exist: \(url.path)")
            let html = try String(contentsOf: url, encoding: .utf8)
            let failures = try await PrototypeFidelityValidator.validate(
                html: html,
                baseURL: url.deletingLastPathComponent(),
                contextName: url.lastPathComponent
            )
            XCTAssertTrue(failures.isEmpty, "Gate G-16 failed on \(url.lastPathComponent):\n\(failures.joined(separator: "\n"))")
            return
        }

        let root = try Self.repoRootURL()
        let privateDir = root.appendingPathComponent(".private", isDirectory: true)
        let activeHTMLFiles = LiquidGlassComplianceTests.activePrivateHTMLFiles(under: privateDir)
        guard !activeHTMLFiles.isEmpty else { return }

        var checkedCount = 0
        for fileURL in activeHTMLFiles {
            let html = try String(contentsOf: fileURL, encoding: .utf8)
            checkedCount += 1
            let failures = try await PrototypeFidelityValidator.validate(
                html: html,
                baseURL: fileURL.deletingLastPathComponent(),
                contextName: fileURL.lastPathComponent
            )
            XCTAssertTrue(
                failures.isEmpty,
                "Gate G-16 prototype fidelity failed for \(fileURL.lastPathComponent):\n\(failures.joined(separator: "\n"))"
            )
        }
        if FileManager.default.fileExists(atPath: privateDir.appendingPathComponent("kooro-notch-island-agent-flows.html").path) {
            XCTAssertGreaterThanOrEqual(checkedCount, 1)
        }
    }

    // MARK: - Helpers

    private static func repoRootURL(filePath: String = #filePath) throws -> URL {
        let url = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = url.appendingPathComponent("Sources/CapiCore", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourcesDir.path) else {
            throw NSError(
                domain: "PrototypeFidelityGateTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to locate Sources/CapiCore from \(filePath)"]
            )
        }
        return url
    }

    private static func makeFixtureHTML(
        launcherWidth: String,
        radiusShell: String,
        searchFontSize: String,
        includeKbDeck: Bool,
        includeInputTypingSamples: Bool,
        keystrokeAlwaysOpaque: Bool,
        omitProcessPhase: Bool
    ) -> String {
        let kbDeckBlock = includeKbDeck ? #"<div class="kb-deck">fake deck</div>"# : ""
        let phasesBlock = omitProcessPhase
            ? """
              [
                { name: "summon", startMs: 0, endMs: 400 },
                { name: "input", startMs: 400, endMs: 1200 },
                { name: "result", startMs: 1200, endMs: 2400 }
              ]
              """
            : """
              [
                { name: "summon", startMs: 0, endMs: 400 },
                { name: "input", startMs: 400, endMs: 1400 },
                { name: "process", startMs: 1400, endMs: 2200 },
                { name: "result", startMs: 2200, endMs: 3200 }
              ]
              """
        return """
        <!doctype html>
        <html lang="zh-CN" data-kooro-prototype="v1">
        <head><meta charset="utf-8"><style>
          :root {
            --capi-launcher-width: \(launcherWidth);
            --capi-launcher-idle-height: 368px;
            --capi-radius-shell: \(radiusShell);
            --capi-radius-inner: 14px;
            --capi-radius-icon-tile: 6px;
            --capi-radius-keycap: 5px;
            --capi-search-font-size: \(searchFontSize);
            --capi-panel-opaque: #252927;
            --capi-ink: #F5F7F6;
          }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: var(--capi-panel-opaque);
            color: var(--capi-ink);
          }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .kooro-fast-card { border-radius: var(--capi-radius-inner); }
          #keystrokeProOverlay { opacity: \(keystrokeAlwaysOpaque ? "1" : "0"); }
        </style></head>
        <body>
          <div class="kooro-launcher">
            <div class="kooro-search-well">
              <img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro">
              <div class="kooro-search-input" id="queryEl"></div>
              <div class="kooro-clipboard-pill">剪贴板 ⇧⌘V</div>
              <div class="kooro-agent-row2">后台 快答 Claude Auto</div>
            </div>
            <div class="kooro-process-active" id="processEl" style="display:none;"></div>
            <div class="kooro-fast-card" id="resultEl" style="display:none;"></div>
            <div class="kooro-stage-footer">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          \(kbDeckBlock)
          <script>
            const overlay = document.getElementById("keystrokeProOverlay");
            const queryEl = document.getElementById("queryEl");
            const processEl = document.getElementById("processEl");
            const resultEl = document.getElementById("resultEl");
            const sampleText = "刚才看的云服务报价是多少";
            window.__KOORO_FLOW__ = {
              getSpec() {
                const mkScenario = (id, expectsTypedQuery) => ({
                  id,
                  durationMs: 3200,
                  expectsTypedQuery,
                  expectsProcessStage: !\(omitProcessPhase ? "true" : "false"),
                  phases: \(phasesBlock),
                  keystrokes: [
                    { tStart: 120, tPeak: 220, tEnd: 360, fadeOutMs: 220, keycaps: ["⌘", "⌘"] },
                    { tStart: 1200, tPeak: 1280, tEnd: 1400, fadeOutMs: 220, keycaps: ["↵"] }
                  ]
                });
                return {
                  scenarios: [
                    mkScenario("s0", true),
                    mkScenario("s1", true),
                    mkScenario("s2", false),
                    mkScenario("s3", false)
                  ]
                };
              },
              seek(scIdx, t) {
                const isInput = t >= 400 && t < 1400;
                const isProc = t >= 1400 && t < 2200;
                const isRes = t >= 2200;
                if (\(includeInputTypingSamples ? "true" : "false") && isInput) {
                  const frac = Math.min(1, Math.max(0, (t - 400) / 900));
                  const count = Math.max(1, Math.round(frac * sampleText.length));
                  queryEl.textContent = sampleText.slice(0, count);
                } else {
                  queryEl.textContent = t >= 1400 ? sampleText : "";
                }
                processEl.style.display = isProc ? "block" : "none";
                resultEl.style.display = isRes ? "block" : "none";
                if (\(keystrokeAlwaysOpaque ? "true" : "false")) {
                  overlay.style.opacity = "1";
                } else if ((t >= 120 && t <= 360) || (t >= 1200 && t <= 1400)) {
                  overlay.style.opacity = "1";
                } else {
                  overlay.style.opacity = "0";
                }
              }
            };
          </script>
        </body></html>
        """
    }
}

// MARK: - Live WKWebView Prototype Fidelity Validator

@MainActor
enum PrototypeFidelityValidator {
    private final class NavigationWaiter: NSObject, WKNavigationDelegate {
        var continuation: CheckedContinuation<Void, Error>?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            continuation?.resume()
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }

    private struct StaticDOMSnapshot: Decodable {
        let tokens: [String: String]
        let hasLauncher: Bool
        let launcherWidth: String
        let launcherRadiusTL: String
        let hasSearchInput: Bool
        let searchInputFontSize: String
        let mascotSrc: String
        let hasClipboardPill: Bool
        let clipboardPillText: String
        let hasAgentRow2: Bool
        let agentRow2Text: String
        let hasFastCard: Bool
        let fastCardRadiusTL: String
        let hasStageFooter: Bool
        let stageFooterText: String
        let kbDeckCount: Int
    }

    private struct FlowSpec: Decodable {
        struct PhaseSpec: Decodable {
            let name: String
            let startMs: Double
            let endMs: Double
        }

        struct KeystrokeSpec: Decodable {
            let tStart: Double
            let tPeak: Double
            let tEnd: Double
            let fadeOutMs: Double
            let keycaps: [String]
        }

        struct ScenarioSpec: Decodable {
            let id: String
            let durationMs: Double
            let expectsTypedQuery: Bool?
            let expectsProcessStage: Bool?
            let phases: [PhaseSpec]
            let keystrokes: [KeystrokeSpec]
        }

        let scenarios: [ScenarioSpec]
    }

    private struct SeekProbeSnapshot: Decodable {
        let queryText: String
        let overlayOpacity: Double
        let overlayKeycapCount: Int
        let hasActiveProcessView: Bool
        let hasSettledResultView: Bool
    }

    static func validate(html: String, baseURL: URL, contextName: String) async throws -> [String] {
        var failures: [String] = []

        if !html.contains("data-kooro-prototype") {
            failures.append("[\(contextName)] Missing required marker attribute `data-kooro-prototype=\"v1\"`")
        }
        if !html.contains("⌘⌘") {
            failures.append("[\(contextName)] Missing required core Launcher trigger `⌘⌘`")
        }
        for badTrigger in ["⌥Space", "⌥ Space", "Option+Space"] where html.contains(badTrigger) {
            failures.append("[\(contextName)] Forbidden launcher trigger '\(badTrigger)'; Kooro core entry is ⌘⌘")
        }
        for slop in ["随查随到", "100% 本地", "跨引擎不断流", "换引擎不断流", "本地记忆", "毫秒检索", "感知正常"] where html.contains(slop) {
            failures.append("[\(contextName)] Forbidden AI-slop / marketing string '\(slop)'")
        }
        if html.contains("notch-island")
            || html.contains("dynamic-island")
            || html.contains("notch-drawer")
            || html.contains("nd-check")
            || html.contains("nd-row")
        {
            failures.append(contentsOf: try LiquidGlassComplianceTests.validateDynamicIslandHTML(name: contextName, html: html))
        }

        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 780, height: 640), configuration: config)
        let waiter = NavigationWaiter()
        webView.navigationDelegate = waiter

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            waiter.continuation = cont
            webView.loadHTMLString(html, baseURL: baseURL)
        }

        // Check A & B: Exact CapiCore tokens + Computed WKWebView geometry & authentic Kooro anatomy
        let domJSON = try await evalString(webView: webView, script: """
        (() => {
          const rs = getComputedStyle(document.documentElement);
          const tokenNames = [
            "--capi-launcher-width",
            "--capi-launcher-idle-height",
            "--capi-radius-shell",
            "--capi-radius-inner",
            "--capi-radius-icon-tile",
            "--capi-radius-keycap",
            "--capi-search-font-size",
            "--capi-panel-opaque",
            "--capi-ink"
          ];
          const tokens = {};
          for (const k of tokenNames) tokens[k] = rs.getPropertyValue(k).trim();
          const launcher = document.querySelector(".kooro-launcher");
          const input = document.querySelector(".kooro-search-input");
          const mascotImg = document.querySelector(".kooro-search-well .kooro-mascot-img");
          const clipPill = document.querySelector(".kooro-clipboard-pill");
          const row2 = document.querySelector(".kooro-agent-row2");
          const fastCard = document.querySelector(".kooro-fast-card");
          const footer = document.querySelector(".kooro-stage-footer");
          return JSON.stringify({
            tokens,
            hasLauncher: !!launcher,
            launcherWidth: launcher ? getComputedStyle(launcher).width : "",
            launcherRadiusTL: launcher ? getComputedStyle(launcher).borderTopLeftRadius : "",
            hasSearchInput: !!input,
            searchInputFontSize: input ? getComputedStyle(input).fontSize : "",
            mascotSrc: mascotImg ? (mascotImg.getAttribute("src") || "") : "",
            hasClipboardPill: !!clipPill,
            clipboardPillText: clipPill ? clipPill.textContent : "",
            hasAgentRow2: !!row2,
            agentRow2Text: row2 ? row2.textContent : "",
            hasFastCard: !!fastCard,
            fastCardRadiusTL: fastCard ? getComputedStyle(fastCard).borderTopLeftRadius : "",
            hasStageFooter: !!footer,
            stageFooterText: footer ? footer.textContent : "",
            kbDeckCount: document.querySelectorAll(".kb-deck").length
          });
        })()
        """)
        let dom = try JSONDecoder().decode(StaticDOMSnapshot.self, from: Data(domJSON.utf8))

        let expectedPanelHex = hexString(CapiSurfaceColorSpec.smokedDark.panelOpaqueFallback)
        let expectedInkHex = hexString(CapiSurfaceColorSpec.smokedDark.ink)
        let expectedTokens: [String: String] = [
            "--capi-launcher-width": "560px",
            "--capi-launcher-idle-height": "368px",
            "--capi-radius-shell": "\(Int(CapiRadius.shell))px",
            "--capi-radius-inner": "\(Int(CapiRadius.inner))px",
            "--capi-radius-icon-tile": "\(Int(CapiRadius.iconTile))px",
            "--capi-radius-keycap": "\(Int(CapiRadius.keycap))px",
            "--capi-search-font-size": "15.5px",
            "--capi-panel-opaque": expectedPanelHex,
            "--capi-ink": expectedInkHex
        ]
        for (key, expected) in expectedTokens.sorted(by: { $0.key < $1.key }) {
            let actual = dom.tokens[key] ?? ""
            if actual.lowercased() != expected.lowercased() {
                failures.append("[\(contextName)] CSS token '\(key)' expected '\(expected)', got '\(actual)'")
            }
        }

        if !dom.hasLauncher || dom.launcherWidth != "560px" {
            failures.append("[\(contextName)] .kooro-launcher computed width must be '560px' matching LauncherPanel.launcherWidth (got '\(dom.launcherWidth)')")
        }
        if dom.launcherRadiusTL != "\(Int(CapiRadius.shell))px" {
            failures.append("[\(contextName)] .kooro-launcher computed borderTopLeftRadius must be '22px' matching CapiRadius.shell (got '\(dom.launcherRadiusTL)')")
        }
        if !dom.hasSearchInput || dom.searchInputFontSize != "15.5px" {
            failures.append("[\(contextName)] .kooro-search-input fontSize must be '15.5px' (got '\(dom.searchInputFontSize)')")
        }
        if !dom.mascotSrc.contains("mascot_") || dom.mascotSrc.contains("sys_kooro") {
            failures.append("[\(contextName)] Launcher mascot must use bare exported mascot_*.png ('\(dom.mascotSrc)'), never boxed app icon sys_kooro.png")
        }
        if !dom.hasClipboardPill || !dom.clipboardPillText.contains("剪贴板") || !dom.clipboardPillText.contains("⇧⌘V") {
            failures.append("[\(contextName)] Missing authentic idle clipboard pill ('剪贴板 ⇧⌘V')")
        }
        if !dom.hasAgentRow2 || !dom.agentRow2Text.contains("后台") || !dom.agentRow2Text.contains("快答") {
            failures.append("[\(contextName)] Missing authentic Row 2 route pills ('后台' / '快答')")
        }
        if !dom.hasFastCard || dom.fastCardRadiusTL != "\(Int(CapiRadius.inner))px" {
            failures.append("[\(contextName)] .kooro-fast-card radius must match CapiRadius.inner ('14px', got '\(dom.fastCardRadiusTL)')")
        }
        if !dom.hasStageFooter || !dom.stageFooterText.contains("Esc") || !dom.stageFooterText.contains("⌘K") {
            failures.append("[\(contextName)] Missing passive StageKeycapFooterBar ('Esc' + '⌘K')")
        }
        if dom.kbDeckCount > 0 {
            failures.append("[\(contextName)] Forbidden permanent bottom fake keyboard strip '.kb-deck' found; must use floating Keystroke-Pro overlay")
        }

        // Check C: Runtime window.__KOORO_FLOW__ 4-phase animation & Keystroke-Pro fade audit
        let hasFlowAPI = try await evalBool(webView: webView, script: "Boolean(window.__KOORO_FLOW__ && typeof window.__KOORO_FLOW__.getSpec === 'function' && typeof window.__KOORO_FLOW__.seek === 'function')")
        guard hasFlowAPI else {
            failures.append("[\(contextName)] Missing deterministic timeline API window.__KOORO_FLOW__.getSpec()/seek()")
            return failures
        }

        let specJSON = try await evalString(webView: webView, script: "JSON.stringify(window.__KOORO_FLOW__.getSpec())")
        let spec = try JSONDecoder().decode(FlowSpec.self, from: Data(specJSON.utf8))
        if spec.scenarios.count < 4 {
            failures.append("[\(contextName)] Expected >= 4 interactive flow scenarios, got \(spec.scenarios.count)")
        }

        let requiredPhases = ["summon", "input", "process", "result"]
        var sawComboKeystroke = false
        var sawSingleKeystroke = false

        for (scIdx, sc) in spec.scenarios.enumerated() {
            let phaseNames = sc.phases.map(\.name)
            for req in requiredPhases where !phaseNames.contains(req) {
                failures.append("[\(contextName)] Scenario[\(scIdx)] '\(sc.id)' missing lifecycle phase '\(req)' (has \(phaseNames))")
            }

            if sc.expectsTypedQuery == true,
               let inputPhase = sc.phases.first(where: { $0.name == "input" })
            {
                let sampleCount = 7
                var lengths: [Int] = []
                for step in 0...sampleCount {
                    let t = inputPhase.startMs + (inputPhase.endMs - inputPhase.startMs) * (Double(step) / Double(sampleCount))
                    let probe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: t)
                    lengths.append(probe.queryText.count)
                }
                let distinctIncreasing = Set(lengths.filter { $0 > 0 }).count
                let isMonotonic = zip(lengths, lengths.dropFirst()).allSatisfy { $0 <= $1 }
                if distinctIncreasing < 4 || !isMonotonic {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'input' phase must animate character-by-character typing (sampled query lengths \(lengths))")
                }
            }

            if sc.expectsProcessStage == true,
               let procPhase = sc.phases.first(where: { $0.name == "process" }),
               let resPhase = sc.phases.first(where: { $0.name == "result" })
            {
                let procMid = (procPhase.startMs + procPhase.endMs) * 0.5
                let procProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: procMid)
                if !procProbe.hasActiveProcessView {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'process' phase must visibly show shimmer/streaming processing UI")
                }
                let resMid = (resPhase.startMs + resPhase.endMs) * 0.5
                let resProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: resMid)
                if !resProbe.hasSettledResultView {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'result' phase must settle into result view")
                }
            }

            // Idle before any keystroke must have Keystroke-Pro opacity == 0
            let t0 = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: 0)
            if t0.overlayOpacity > 0.02 {
                failures.append("[\(contextName)] Scenario[\(scIdx)] t=0 Keystroke-Pro overlay must start hidden (opacity == 0, got \(t0.overlayOpacity))")
            }

            for (kIdx, ev) in sc.keystrokes.enumerated() {
                if ev.keycaps.count >= 2 { sawComboKeystroke = true }
                if ev.keycaps.count == 1 { sawSingleKeystroke = true }

                let peakProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: ev.tPeak)
                if peakProbe.overlayOpacity < 0.85 || peakProbe.overlayKeycapCount < ev.keycaps.count {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] keystroke[\(kIdx)] did not fade in Keystroke-Pro caps at tPeak=\(ev.tPeak) (opacity=\(peakProbe.overlayOpacity), caps=\(peakProbe.overlayKeycapCount))")
                }

                let fadeDoneMs = ev.tEnd + ev.fadeOutMs + 25.0
                let nextStartsAfterFade = (kIdx + 1 >= sc.keystrokes.count) || (sc.keystrokes[kIdx + 1].tStart > fadeDoneMs + 5.0)
                if nextStartsAfterFade {
                    let fadedProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: fadeDoneMs)
                    if fadedProbe.overlayOpacity > 0.02 {
                        failures.append("[\(contextName)] Scenario[\(scIdx)] keystroke[\(kIdx)] did not fade back out to opacity 0 by t=\(fadeDoneMs) (got \(fadedProbe.overlayOpacity))")
                    }
                }
            }
        }

        if !sawComboKeystroke {
            failures.append("[\(contextName)] Expected >= 1 combo/chord keystroke (keycaps >= 2) displayed in Keystroke-Pro overlay")
        }
        if !sawSingleKeystroke {
            failures.append("[\(contextName)] Expected >= 1 single-key press (keycaps == 1) displayed in Keystroke-Pro overlay")
        }

        return failures
    }

    private static func seekAndProbe(webView: WKWebView, scIdx: Int, timeMs: Double) async throws -> SeekProbeSnapshot {
        let json = try await evalString(webView: webView, script: """
        (() => {
          window.__KOORO_FLOW__.seek(\(scIdx), \(timeMs));
          const q = document.querySelector(".kooro-search-input");
          const ov = document.getElementById("keystrokeProOverlay");
          const proc = document.querySelector(".kooro-process-active");
          const res = document.querySelector(".kooro-fast-card");
          const isVis = (el) => {
            if (!el) return false;
            const st = getComputedStyle(el);
            return st.display !== "none" && Number(st.opacity) > 0.1;
          };
          return JSON.stringify({
            queryText: q ? (q.textContent || "") : "",
            overlayOpacity: ov ? Number(getComputedStyle(ov).opacity) : -1,
            overlayKeycapCount: ov ? ov.querySelectorAll(".kp-keycap").length : 0,
            hasActiveProcessView: isVis(proc),
            hasSettledResultView: isVis(res)
          });
        })()
        """)
        return try JSONDecoder().decode(SeekProbeSnapshot.self, from: Data(json.utf8))
    }

    private static func evalString(webView: WKWebView, script: String) async throws -> String {
        let result = try await webView.evaluateJavaScript(script)
        return result as? String ?? ""
    }

    private static func evalBool(webView: WKWebView, script: String) async throws -> Bool {
        let result = try await webView.evaluateJavaScript(script)
        return (result as? NSNumber)?.boolValue ?? false
    }

    private static func hexString(_ rgba: CapiRGBA) -> String {
        let r = Int((rgba.r * 255.0).rounded())
        let g = Int((rgba.g * 255.0).rounded())
        let b = Int((rgba.b * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
