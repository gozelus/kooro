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
                { name: "summon", startMs: 0, endMs: 1100 },
                { name: "input", startMs: 1100, endMs: 4400 },
                { name: "result", startMs: 4400, endMs: 10800 }
              ]
              """
            : """
              [
                { name: "summon", startMs: 0, endMs: 1100 },
                { name: "input", startMs: 1100, endMs: 4400 },
                { name: "process", startMs: 4400, endMs: 6800 },
                { name: "result", startMs: 6800, endMs: 10800 }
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
          * { box-sizing: border-box; }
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
          .kooro-mascot-wrap { position: relative; width: 30px; height: 30px; display: inline-flex; align-items: center; justify-content: center; overflow: visible; }
          .kooro-mascot-img { position: absolute; left: -3px; top: -3px; width: 36px; height: 36px; opacity: 0.001; display: block; }
          .kooro-mascot-canvas { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill { height: 26px; display: inline-flex; align-items: center; gap: 4px; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; align-items: center; justify-content: space-between; }
          .k-route-opt, .k-menu-pill { display: inline-flex; align-items: center; gap: 4px; }
          .k-send-circle { width: 24px; height: 24px; display: inline-flex; align-items: center; justify-content: center; }
          .k-idle-tray { height: 300px; display: block; }
          .k-empty-match { height: 300px; display: none; }
          .k-settled-q { font-size: 13px; font-weight: 600; }
          .kooro-fast-card { border-radius: var(--capi-radius-inner); }
          #keystrokeProOverlay { opacity: \(keystrokeAlwaysOpaque ? "1" : "0"); }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <div>
            <button id="loopModeBtn" type="button">连播</button>
            <button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button>
            <button class="k-speed-btn active" data-rate="1" type="button">1×</button>
          </div>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mascotCanvas" width="72" height="72"></canvas></div>
                <div class="kooro-search-input" id="queryEl"></div>
                <span class="k-placeholder" id="placeholderEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipboardPill"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="2" y="2" width="8" height="8"/></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="agentRow2">
                <div>
                  <span class="k-route-opt active" id="routeBgEl"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="1" y="2" width="10" height="7"/></svg><span>后台</span></span>
                  <span class="k-route-opt" id="routeFastEl"><svg width="10" height="10" viewBox="0 0 12 12"><path d="M7 1L3 7h3l-1 4 4-6H6z"/></svg><span>快答</span></span>
                </div>
                <div>
                  <span class="k-menu-pill"><span>Antigravity · Gemini 4 Neon</span><svg width="8" height="10" viewBox="0 0 10 12"><path d="M2 4l3-2 3 2M2 8l3 2 3-2"/></svg></span>
                  <span class="k-menu-pill"><span>Auto</span><svg width="8" height="10" viewBox="0 0 10 12"><path d="M2 4l3-2 3 2M2 8l3 2 3-2"/></svg></span>
                  <span class="k-send-circle"><svg width="10" height="10" viewBox="0 0 12 12"><path d="M6 10V2M3 5l3-3 3 3"/></svg></span>
                </div>
              </div>
            </div>
            <div class="k-idle-tray" id="idleTrayEl"></div>
            <div class="k-empty-match" id="emptyMatchEl"><div>未找到匹配应用</div><div>继续输入问题，或按 Return / ? 向 Kooro 提问</div></div>
            <div class="kooro-process-active" id="processEl" style="display:none;">
              <div id="procSkel">loading</div>
              <div id="procStream" style="display:none;"><div class="k-settled-q">刚才看的云服务报价是多少</div><div>正在流式生成</div><div id="streamBodyEl"></div></div>
            </div>
            <div id="fastStageEl" style="display:none;">
              <div class="k-settled-head"><div class="k-settled-q">刚才看的云服务报价是多少</div><div class="k-settled-meta" id="settledMetaEl">命中 2 条本地记录</div></div>
              <div class="kooro-fast-card" id="resultEl"></div>
            </div>
            <div class="kooro-stage-footer" id="footerEl" style="display:none;">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <div class="scene-curtain-banner" id="sceneCurtainBanner"><span id="scbTitle">下一幕</span></div>
          \(kbDeckBlock)
          <script>
            const launcherEl = document.getElementById("launcherEl");
            const overlay = document.getElementById("keystrokeProOverlay");
            const curtainEl = document.getElementById("sceneCurtainBanner");
            const scbTitleEl = document.getElementById("scbTitle");
            const queryEl = document.getElementById("queryEl");
            const placeholderEl = document.getElementById("placeholderEl");
            const clipboardPill = document.getElementById("clipboardPill");
            const agentRow2 = document.getElementById("agentRow2");
            const routeBgEl = document.getElementById("routeBgEl");
            const routeFastEl = document.getElementById("routeFastEl");
            const idleTrayEl = document.getElementById("idleTrayEl");
            const emptyMatchEl = document.getElementById("emptyMatchEl");
            const processEl = document.getElementById("processEl");
            const procSkel = document.getElementById("procSkel");
            const procStream = document.getElementById("procStream");
            const streamBodyEl = document.getElementById("streamBodyEl");
            const fastStageEl = document.getElementById("fastStageEl");
            const footerEl = document.getElementById("footerEl");
            const mctx = document.getElementById("mascotCanvas").getContext("2d");
            mctx.fillStyle = "#ECEAE3"; mctx.fillRect(10, 10, 52, 52);
            const sampleText = "刚才看的云服务报价是多少";
            const includeTyped = \(includeInputTypingSamples ? "true" : "false");
            window.__KOORO_FLOW__ = {
              getSpec() {
                const mkScenario = (id, idx) => ({
                  id,
                  durationMs: 10800,
                  expectsTypedQuery: idx < 3,
                  expectsProcessStage: !\(omitProcessPhase ? "true" : "false") && idx < 3,
                  expectsDeleteZeroFlash: idx === 3,
                  phases: \(phasesBlock),
                  keystrokes: idx % 2 === 0
                    ? [
                        { tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘", "⌘"] },
                        { tStart: 3600, tPeak: 3820, tEnd: 4120, fadeOutMs: 260, keycaps: ["⌘", "↵"] }
                      ]
                    : [
                        { tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘", "⌘"] },
                        { tStart: 3000, tPeak: 3200, tEnd: 3480, fadeOutMs: 260, keycaps: ["⇥"] },
                        { tStart: 3850, tPeak: 4050, tEnd: 4320, fadeOutMs: 260, keycaps: ["↵"] }
                      ]
                });
                return {
                  transitionDwellMs: 1250,
                  supportedRates: [0.5, 0.75, 1],
                  scenarios: [
                    mkScenario("s0", 0),
                    mkScenario("s1", 1),
                    mkScenario("s2", 2),
                    mkScenario("s3", 3)
                  ]
                };
              },
              seek(scIdx, t) {
                curtainEl.style.opacity = "0";
                const endFade = 10200;
                launcherEl.style.opacity = t >= endFade ? Math.max(0, 1 - (t - endFade) / 500).toFixed(3) : "1";
                launcherEl.style.transform = "translateX(-50%)";
                const isZeroFlash = scIdx === 3;
                const isIdle = t < 1100 || (isZeroFlash && t >= 4400);
                const isOneChar = !isZeroFlash && t >= 1100 && t < 1900;
                const isZOneChar = isZeroFlash && t >= 1100 && t < 1900;
                const isInput = t >= 1100 && t < 4400;
                const isProc = !isZeroFlash && t >= 4400 && t < 6800;
                const isRes = !isZeroFlash && t >= 6800;
                if (includeTyped && isInput) {
                  if (isOneChar || isZOneChar) {
                    queryEl.textContent = "刚";
                  } else {
                    const frac = Math.min(1, Math.max(0, (t - 1900) / 2100));
                    const count = Math.max(2, Math.round(frac * sampleText.length));
                    queryEl.textContent = sampleText.slice(0, count);
                  }
                } else {
                  queryEl.textContent = (!includeTyped && t >= 4400 && !isZeroFlash) ? sampleText : "";
                }
                const qLen = queryEl.textContent.length;
                const isCompose = isInput && qLen >= 2;
                const isFast = scIdx === 1 && t >= 3200;
                routeBgEl.classList.toggle("active", !isFast);
                routeFastEl.classList.toggle("active", isFast);
                placeholderEl.textContent = (isProc || isRes) ? "追问…" : "搜索…";
                placeholderEl.style.display = qLen > 0 ? "none" : "inline";
                clipboardPill.style.display = isIdle ? "inline-flex" : "none";
                agentRow2.style.display = isCompose ? "flex" : "none";
                idleTrayEl.style.display = isIdle ? "block" : "none";
                emptyMatchEl.style.display = (isInput && qLen === 1) ? "block" : "none";
                processEl.style.display = isProc ? "block" : "none";
                const isStream = isProc && t >= 5400;
                procSkel.style.display = isStream ? "none" : "block";
                procStream.style.display = isStream ? "block" : "none";
                if (isStream) {
                  const sf = Math.min(1, Math.max(0, (t - 5400) / 1300));
                  streamBodyEl.textContent = "流式生成本地记忆检索结果与实时响应内容".slice(0, Math.max(3, Math.round(sf * 20)));
                }
                fastStageEl.style.display = isRes ? "block" : "none";
                footerEl.style.display = (isProc || isRes) ? "flex" : "none";
                if (\(keystrokeAlwaysOpaque ? "true" : "false")) {
                  overlay.style.opacity = "1";
                } else if ((t >= 150 && t <= 650) || (scIdx % 2 === 0 && t >= 3600 && t <= 4120) || (scIdx % 2 === 1 && ((t >= 3000 && t <= 3480) || (t >= 3850 && t <= 4320)))) {
                  overlay.style.opacity = "1";
                } else {
                  overlay.style.opacity = "0";
                }
              },
              seekTransition(fromScIdx, progress01) {
                launcherEl.style.opacity = "0";
                overlay.style.opacity = "0";
                curtainEl.style.opacity = "1";
                scbTitleEl.textContent = "下一幕 · s" + ((fromScIdx + 1) % 4);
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
        let launcherBg: String
        let launcherBorderTopWidth: String
        let launcherBorderTopColor: String
        let hasSearchInput: Bool
        let searchInputFontSize: String
        let mascotSrc: String
        let mascotWidth: Double
        let mascotHeight: Double
        let mascotWrapWidth: Double
        let mascotWrapHeight: Double
        let hasClipboardPill: Bool
        let clipboardPillText: String
        let hasAgentRow2: Bool
        let agentRow2Text: String
        let hasIdleTray: Bool
        let hasEmptyMatch: Bool
        let hasEngineModelSeparator: Bool
        let settledQFontSize: String
        let hasMascotCanvas: Bool
        let hasFastCard: Bool
        let fastCardRadiusTL: String
        let hasStageFooter: Bool
        let stageFooterText: String
        let kbDeckCount: Int
        let forbiddenStandinIcons: [String]
        let missingVectorControls: [String]
        let hasSceneCurtainBanner: Bool
        let speedButtonCount: Int
        let hasLoopModeControl: Bool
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
            let openDocAtMs: Double?
            let expectsTypedQuery: Bool?
            let expectsProcessStage: Bool?
            let expectsDeleteZeroFlash: Bool?
            let phases: [PhaseSpec]
            let keystrokes: [KeystrokeSpec]
        }

        let transitionDwellMs: Double?
        let supportedRates: [Double]?
        let scenarios: [ScenarioSpec]
    }

    private struct SweepSummary: Decodable {
        let sawScaleDrift: Bool
        let maxTopDrift: Double
        let intermediateHeightSamples: [Double]
        let overlapFrameCount: Int
        let sawOneCharEmptyMatch: Bool
        let oneCharFrameCount: Int
        let sawOneCharWrongHeight: Bool
        let composeStartedFast: Bool
        let hadDualActiveRoute: Bool
        let canvasNonTransparentPixels: Int
        let streamingLabelsSeen: Bool
        let streamCharCounts: [Int]
        let settledMetaText: String
        let deleteReturnedIdle: Bool
    }

    private struct SeekProbeSnapshot: Decodable {
        let queryText: String
        let placeholderText: String
        let overlayOpacity: Double
        let overlayKeycapCount: Int
        let hasActiveProcessView: Bool
        let hasSettledResultView: Bool
        let footerVisible: Bool
        let launcherHeight: Double
        let launcherOpacity: Double
        let sceneCurtainOpacity: Double
        let bgWindowVisible: Bool
    }

    private struct TransitionProbeSnapshot: Decodable {
        let curtainOpacity: Double
        let curtainText: String
        let launcherOpacity: Double
        let bgWindowVisible: Bool
    }

    private static func parseCSSRGBA(_ raw: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = trimmed.firstIndex(of: "("),
              let close = trimmed.lastIndex(of: ")"),
              open < close
        else { return nil }
        let parts = trimmed[trimmed.index(after: open)..<close]
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 3 else { return nil }
        return (parts[0], parts[1], parts[2], parts.count >= 4 ? parts[3] : 1.0)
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

        // Check A & B + G-16.A/B/C: Exact CapiCore tokens + Computed WKWebView geometry, surface RGB, rim, mascot sizing & crisp SVG vectors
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
          const mascotWrap = document.querySelector(".kooro-search-well .kooro-mascot-wrap");
          const clipPill = document.querySelector(".kooro-clipboard-pill");
          const row2 = document.querySelector(".kooro-agent-row2");
          const idleTray = document.querySelector(".k-idle-tray");
          const emptyMatch = document.querySelector(".k-empty-match");
          const settledQ = document.querySelector(".k-settled-q");
          const mascotCanvas = document.querySelector(".kooro-mascot-canvas");
          const fastCard = document.querySelector(".kooro-fast-card");
          const menuTexts = row2 ? Array.from(row2.querySelectorAll(".k-menu-pill")).map(el => el.textContent || "").join("|") : "";
          const footer = document.querySelector(".kooro-stage-footer");

          const standins = [];
          const badGlyphs = ["⌄", "⚡", "⎘", "ılı"];
          if (launcher) {
            const txt = launcher.textContent || "";
            for (const g of badGlyphs) {
              if (txt.includes(g)) standins.push(g);
            }
            const sendBtn = launcher.querySelector(".k-send-circle");
            if (sendBtn && (sendBtn.textContent || "").trim() === "↑" && !sendBtn.querySelector("svg")) {
              standins.push("↑(send)");
            }
          }

          const missingVectors = [];
          const needVectorSelectors = [
            ".kooro-clipboard-pill",
            ".k-route-opt",
            ".k-menu-pill",
            ".k-send-circle",
            ".k-squircle-icon",
            ".k-cite-pill"
          ];
          if (launcher) {
            for (const sel of needVectorSelectors) {
              launcher.querySelectorAll(sel).forEach((el, i) => {
                if (!el.querySelector("svg, img")) {
                  missingVectors.push(sel + "[" + i + "]:" + (el.textContent || "").trim().slice(0, 18));
                }
              });
            }
          }

          const lst = launcher ? getComputedStyle(launcher) : null;
          const mr = mascotImg ? mascotImg.getBoundingClientRect() : null;
          const mwr = mascotWrap ? mascotWrap.getBoundingClientRect() : null;
          return JSON.stringify({
            tokens,
            hasLauncher: !!launcher,
            launcherWidth: lst ? lst.width : "",
            launcherRadiusTL: lst ? lst.borderTopLeftRadius : "",
            launcherBg: lst ? lst.backgroundColor : "",
            launcherBorderTopWidth: lst ? lst.borderTopWidth : "",
            launcherBorderTopColor: lst ? lst.borderTopColor : "",
            hasSearchInput: !!input,
            searchInputFontSize: input ? getComputedStyle(input).fontSize : "",
            mascotSrc: mascotImg ? (mascotImg.getAttribute("src") || "") : "",
            mascotWidth: mr ? mr.width : 0,
            mascotHeight: mr ? mr.height : 0,
            mascotWrapWidth: mwr ? mwr.width : 0,
            mascotWrapHeight: mwr ? mwr.height : 0,
            hasClipboardPill: !!clipPill,
            clipboardPillText: clipPill ? clipPill.textContent : "",
            hasAgentRow2: !!row2,
            agentRow2Text: row2 ? row2.textContent : "",
            hasIdleTray: !!idleTray,
            hasEmptyMatch: !!emptyMatch,
            hasEngineModelSeparator: menuTexts.includes(" · "),
            settledQFontSize: settledQ ? getComputedStyle(settledQ).fontSize : "",
            hasMascotCanvas: !!mascotCanvas,
            hasFastCard: !!fastCard,
            fastCardRadiusTL: fastCard ? getComputedStyle(fastCard).borderTopLeftRadius : "",
            hasStageFooter: !!footer,
            stageFooterText: footer ? footer.textContent : "",
            kbDeckCount: document.querySelectorAll(".kb-deck").length,
            forbiddenStandinIcons: standins,
            missingVectorControls: missingVectors,
            hasSceneCurtainBanner: !!document.getElementById("sceneCurtainBanner"),
            speedButtonCount: document.querySelectorAll(".k-speed-btn").length,
            hasLoopModeControl: !!document.getElementById("loopModeBtn")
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

        // G-16.A: Computed surface RGB (#131619 smoked slate, never olive rgba(40,44,42)) + 1px specular glass rim
        if dom.hasLauncher {
            if let bg = parseCSSRGBA(dom.launcherBg) {
                let isWashedOlive = bg.r >= 35 || bg.g > bg.b + 0.5 || bg.a < 0.85
                if isWashedOlive {
                    failures.append("[\(contextName)] G-16.A .kooro-launcher surface RGB must match T1 smokedDark slate (~rgba(19,22,25,0.90)), got washed/olive '\(dom.launcherBg)'")
                }
            } else {
                failures.append("[\(contextName)] G-16.A unable to parse .kooro-launcher backgroundColor '\(dom.launcherBg)'")
            }
            let borderPx = Double(dom.launcherBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
            let borderAlpha = parseCSSRGBA(dom.launcherBorderTopColor)?.a ?? 0
            if borderPx < 0.9 || borderPx > 1.6 || borderAlpha < 0.12 {
                failures.append("[\(contextName)] G-16.A .kooro-launcher must render 1px specular glass rim (got width='\(dom.launcherBorderTopWidth)' color='\(dom.launcherBorderTopColor)')")
            }
        }

        if !dom.hasSearchInput || dom.searchInputFontSize != "15.5px" {
            failures.append("[\(contextName)] .kooro-search-input fontSize must be '15.5px' (got '\(dom.searchInputFontSize)')")
        }
        if !dom.mascotSrc.contains("mascot_") || dom.mascotSrc.contains("sys_kooro") {
            failures.append("[\(contextName)] Launcher mascot must use bare exported mascot_*.png ('\(dom.mascotSrc)'), never boxed app icon sys_kooro.png")
        }

        // G-16.C: Mascot 36x36px (@2x 72px asset) overflowing 30x30px slot matching LauncherSearchWellView
        if dom.mascotWidth < 34 || dom.mascotHeight < 34 {
            failures.append("[\(contextName)] G-16.C .kooro-mascot-img must render at 36x36px inside 30x30px wrap matching LauncherSearchWellView (got \(dom.mascotWidth)x\(dom.mascotHeight))")
        }
        if dom.mascotWrapWidth > 0 && (dom.mascotWrapWidth < 29 || dom.mascotWrapWidth > 31) {
            failures.append("[\(contextName)] G-16.C .kooro-mascot-wrap width must stay 30px (got \(dom.mascotWrapWidth))")
        }

        if !dom.hasClipboardPill || !dom.clipboardPillText.contains("剪贴板") || !dom.clipboardPillText.contains("⇧⌘V") {
            failures.append("[\(contextName)] Missing authentic idle clipboard pill ('剪贴板 ⇧⌘V')")
        }
        if !dom.hasAgentRow2 || !dom.agentRow2Text.contains("后台") || !dom.agentRow2Text.contains("快答") {
            failures.append("[\(contextName)] Missing authentic Row 2 route pills ('后台' / '快答')")
        }

        // G-16.B: Authentic vector <svg>/<img> icons on controls & zero Unicode/emoji stand-ins
        if !dom.forbiddenStandinIcons.isEmpty {
            failures.append("[\(contextName)] G-16.B Forbidden Unicode/emoji UI icon stand-ins found \(dom.forbiddenStandinIcons); use crisp inline SVG SF Symbol vectors")
        }
        if !dom.missingVectorControls.isEmpty {
            failures.append("[\(contextName)] G-16.B Controls missing <svg>/<img> icon vector: \(dom.missingVectorControls)")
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
        if !dom.hasSceneCurtainBanner {
            failures.append("[\(contextName)] G-16.J Missing inter-scene transition curtain '#sceneCurtainBanner' for graceful 转幕")
        }
        if dom.speedButtonCount < 2 {
            failures.append("[\(contextName)] G-16.J Missing playback speed controls '.k-speed-btn' (need >= 2 rates e.g. 0.5x/0.75x/1x)")
        }
        if !dom.hasLoopModeControl {
            failures.append("[\(contextName)] G-16.J Missing continuous vs single-scene loop toggle '#loopModeBtn'")
        }
        if !dom.hasEngineModelSeparator && dom.hasAgentRow2 {
            failures.append("[\(contextName)] G-16.F Row 2 engine pill must show 'Engine · Model' format (e.g. 'Antigravity · Gemini 4 Neon'), got missing ' · '")
        }
        if !dom.settledQFontSize.isEmpty && dom.settledQFontSize != "13px" {
            failures.append("[\(contextName)] G-16.F .k-settled-q heading must be '13px' matching LauncherFastStageView (got '\(dom.settledQFontSize)')")
        }

        // Check C + G-16.D..I: Runtime window.__KOORO_FLOW__ 60fps sweep, heights, composer clear, routes, Canvas mascot, streaming & Keystroke-Pro fade audit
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

        // G-16.J: Inter-scene 转幕 breathing dwell & curtain banner contract
        if (spec.transitionDwellMs ?? 0) < 1000 {
            failures.append("[\(contextName)] G-16.J spec.transitionDwellMs must be >= 1000ms for readable 转幕 transitions (got \(spec.transitionDwellMs ?? 0)ms)")
        }
        let hasSeekTransition = try await evalBool(webView: webView, script: "typeof window.__KOORO_FLOW__.seekTransition === 'function'")
        if !hasSeekTransition {
            failures.append("[\(contextName)] G-16.J Missing window.__KOORO_FLOW__.seekTransition(fromScIdx, progress01) inter-scene transition bridge")
        } else {
            let trJSON = try await evalString(webView: webView, script: """
            (() => {
              window.__KOORO_FLOW__.seekTransition(0, 0.5);
              const curtain = document.getElementById("sceneCurtainBanner");
              const launcher = document.querySelector(".kooro-launcher");
              const bgWin = document.querySelector(".bg-window");
              const bgVis = !!(bgWin && getComputedStyle(bgWin).display !== "none" && Number(getComputedStyle(bgWin).opacity) > 0.1);
              return JSON.stringify({
                curtainOpacity: curtain ? Number(getComputedStyle(curtain).opacity) : -1,
                curtainText: curtain ? (curtain.textContent || "").trim() : "",
                launcherOpacity: launcher ? Number(getComputedStyle(launcher).opacity) : 0,
                bgWindowVisible: bgVis
              });
            })()
            """)
            let tr = try JSONDecoder().decode(TransitionProbeSnapshot.self, from: Data(trJSON.utf8))
            if tr.curtainOpacity < 0.75 || tr.curtainText.isEmpty {
                failures.append("[\(contextName)] G-16.J seekTransition(0, 0.5) must visibly render '#sceneCurtainBanner' chapter card (opacity=\(tr.curtainOpacity), text='\(tr.curtainText)')")
            }
            if tr.launcherOpacity > 0.05 || tr.bgWindowVisible {
                failures.append("[\(contextName)] G-16.J During 转幕 curtain, prior launcher/windows must be dismissed cleanly (launcherOpacity=\(tr.launcherOpacity), bgWindowVisible=\(tr.bgWindowVisible))")
            }
        }

        if dom.hasIdleTray && !dom.hasEmptyMatch {
            failures.append("[\(contextName)] G-16.G Missing 1-char emptyAppMatchView container '.k-empty-match' ('未找到匹配应用') matching RootLauncherView")
        }
        if dom.hasIdleTray && !dom.hasMascotCanvas {
            failures.append("[\(contextName)] G-16.I Launcher mascot must render live 60fps 3D superellipsoid on <canvas class='kooro-mascot-canvas'>")
        }

        let requiredPhases = ["summon", "input", "process", "result"]
        var sawComboKeystroke = false
        var sawSingleKeystroke = false
        var sawAnyTypedFlow = false
        var sawOneCharEmptyMatchOverall = false
        var sawStreamingOverall = false
        var sawDeleteZeroFlashOverall = false

        for (scIdx, sc) in spec.scenarios.enumerated() {
            if sc.durationMs < 9500 {
                failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] '\(sc.id)' durationMs \(sc.durationMs)ms is too rushed; must be >= 9500ms")
            }
            if let resPhase = sc.phases.first(where: { $0.name == "result" }), (resPhase.endMs - resPhase.startMs) < 3400 {
                failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] '\(sc.id)' result hold \(resPhase.endMs - resPhase.startMs)ms is too brief; must be >= 3400ms")
            }
            if let openDocAtMs = sc.openDocAtMs, (sc.durationMs - openDocAtMs) < 2800 {
                failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] '\(sc.id)' opened doc dwell \(sc.durationMs - openDocAtMs)ms is too brief; must be >= 2800ms")
            }
            for (kIdx, ev) in sc.keystrokes.enumerated() where (ev.tEnd - ev.tStart + ev.fadeOutMs) < 700 {
                failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] keystroke[\(kIdx)] hold+fade \((ev.tEnd - ev.tStart + ev.fadeOutMs))ms is too fleeting; must be >= 700ms")
            }

            let phaseNames = sc.phases.map(\.name)
            for req in requiredPhases where !phaseNames.contains(req) {
                failures.append("[\(contextName)] Scenario[\(scIdx)] '\(sc.id)' missing lifecycle phase '\(req)' (has \(phaseNames))")
            }

            if sc.expectsTypedQuery == true {
                sawAnyTypedFlow = true
            }
            if sc.expectsDeleteZeroFlash == true {
                sawDeleteZeroFlashOverall = true
            }

            // G-16.H: Process fast-answer flows must trigger either Tab (⇥) or Command+Return (⌘ + ↵), never auto-select 快答 without Tab
            if sc.expectsTypedQuery == true, sc.expectsProcessStage == true {
                let hasTab = sc.keystrokes.contains { $0.keycaps == ["⇥"] || $0.keycaps.contains("⇥") }
                let hasCmdReturn = sc.keystrokes.contains { $0.keycaps.contains("⌘") && $0.keycaps.contains("↵") }
                if !hasTab && !hasCmdReturn {
                    failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' fast answer must route via Tab (⇥ -> ↵) or Command+Return (⌘+↵), never auto-highlight 快答")
                }
            }

            // Dense 60fps (16.67ms) frame sweep validating scale=1.0, topDrift=0px, no intermediate resize heights, no stage overlap, 1-char emptyMatch, Canvas mascot, & streaming
            let sweepJSON = try await evalString(webView: webView, script: """
            (() => {
              const duration = \(sc.durationMs);
              const dt = 16.6667;
              let baselineTop = null;
              let sawScaleDrift = false;
              let maxTopDrift = 0;
              const interHeights = [];
              let overlapFrames = 0;
              let sawOneCharEmpty = false;
              let oneCharFrames = 0;
              let sawOneCharBadH = false;
              let firstComposeChecked = false;
              let composeStartedFast = false;
              let hadDualActiveRoute = false;
              let maxNonTransparent = 0;
              let streamingSeen = false;
              const streamLens = [];
              let lastSettledMeta = "";
              let sawComposePhase = false;
              let returnedIdleAfterCompose = false;

              const launcher = document.querySelector(".kooro-launcher");
              const qEl = document.querySelector(".kooro-search-input");
              const idleEl = document.querySelector(".k-idle-tray");
              const emptyEl = document.querySelector(".k-empty-match");
              const row2El = document.querySelector(".kooro-agent-row2");
              const fastEl = document.querySelector(".k-fast-stage") || document.querySelector(".kooro-fast-card");
              const rBg = document.querySelectorAll(".k-route-opt")[0];
              const rFast = document.querySelectorAll(".k-route-opt")[1];
              const cvs = document.querySelector(".kooro-mascot-canvas");

              const vis = (el) => {
                if (!el) return false;
                let c = el;
                while (c && c.nodeType === 1) {
                  const st = getComputedStyle(c);
                  if (st.display === "none" || Number(st.opacity) <= 0.1) return false;
                  c = c.parentElement;
                }
                return true;
              };

              for (let t = 0; t <= duration; t += dt) {
                window.__KOORO_FLOW__.seek(\(scIdx), t);
                if (!launcher) continue;
                const st = getComputedStyle(launcher);
                const alpha = Number(st.opacity);
                if (alpha > 0.11) {
                  const tr = st.transform;
                  if (tr && tr !== "none") {
                    const m = tr.match(/matrix\\(([^)]+)\\)/);
                    if (m) {
                      const p = m[1].split(",").map(Number);
                      if (Math.abs(p[0] - 1) > 0.01 || Math.abs(p[3] - 1) > 0.01) {
                        sawScaleDrift = true;
                      }
                    }
                  }
                  const top = launcher.getBoundingClientRect().top;
                  if (baselineTop === null) baselineTop = top;
                  maxTopDrift = Math.max(maxTopDrift, Math.abs(top - baselineTop));

                  const qTxt = qEl ? (qEl.textContent || "") : "";
                  const idleVis = vis(idleEl);
                  const emptyVis = vis(emptyEl);
                  const row2Vis = vis(row2El);
                  const fastVis = vis(fastEl);
                  const procVis = vis(document.querySelector(".kooro-process-active"));
                  const activeContainers = (idleVis ? 1 : 0) + (emptyVis ? 1 : 0) + (row2Vis ? 1 : 0) + ((fastVis || procVis) ? 1 : 0);
                  if (activeContainers > 1) overlapFrames++;

                  const h = launcher.offsetHeight;
                  if (!fastVis && !procVis && \(dom.hasIdleTray ? "true" : "false")) {
                    if (h > 106 && h < 364 && interHeights.length < 4) interHeights.push(h);
                  }
                  if (qTxt.length === 1 && emptyEl) {
                    if (emptyVis && h >= 364 && h <= 372 && (emptyEl.textContent || "").includes("未找到匹配应用")) {
                      sawOneCharEmpty = true;
                      oneCharFrames++;
                    } else {
                      sawOneCharBadH = true;
                    }
                  }
                  if (row2Vis && qTxt.length >= 2) {
                    sawComposePhase = true;
                    if (!firstComposeChecked) {
                      firstComposeChecked = true;
                      if (rFast && rFast.classList.contains("active")) composeStartedFast = true;
                    }
                    if (rBg && rFast && rBg.classList.contains("active") && rFast.classList.contains("active")) {
                      hadDualActiveRoute = true;
                    }
                  }
                  if (sawComposePhase && qTxt.length === 0 && idleVis && h >= 364 && h <= 372) {
                    returnedIdleAfterCompose = true;
                  }
                  const procEl = document.querySelector(".kooro-process-active");
                  const procStreamEl = document.getElementById("procStream") || procEl;
                  if (vis(procEl) && vis(procStreamEl)) {
                    const txt = procStreamEl.textContent || "";
                    if (txt.includes("正在流式生成")) {
                      streamingSeen = true;
                      const streamCard = document.getElementById("streamCard") || document.getElementById("streamBodyEl") || procStreamEl;
                      streamLens.push((streamCard.textContent || "").length);
                    }
                  }
                  const metaEl = document.querySelector(".k-settled-meta");
                  if (vis(metaEl)) lastSettledMeta = (metaEl.textContent || "").trim();
                  if (cvs && maxNonTransparent === 0) {
                    const ctx = cvs.getContext("2d");
                    if (ctx) {
                      const d = ctx.getImageData(0, 0, cvs.width, cvs.height).data;
                      let cnt = 0;
                      for (let i = 3; i < d.length; i += 4) if (d[i] > 180) cnt++;
                      maxNonTransparent = Math.max(maxNonTransparent, cnt);
                    }
                  }
                }
              }

              return JSON.stringify({
                sawScaleDrift,
                maxTopDrift,
                intermediateHeightSamples: interHeights,
                overlapFrameCount: overlapFrames,
                sawOneCharEmptyMatch: sawOneCharEmpty,
                oneCharFrameCount: oneCharFrames,
                sawOneCharWrongHeight: sawOneCharBadH,
                composeStartedFast,
                hadDualActiveRoute,
                canvasNonTransparentPixels: maxNonTransparent,
                streamingLabelsSeen: streamingSeen,
                streamCharCounts: streamLens,
                settledMetaText: lastSettledMeta,
                deleteReturnedIdle: returnedIdleAfterCompose
              });
            })()
            """)
            let sweep = try JSONDecoder().decode(SweepSummary.self, from: Data(sweepJSON.utf8))
            if sweep.sawScaleDrift {
                failures.append("[\(contextName)] G-16.F Scenario[\(scIdx)] '\(sc.id)' must not scale .kooro-launcher (found transform scale != 1.0)")
            }
            if sweep.maxTopDrift > 0.5 {
                failures.append("[\(contextName)] G-16.G Scenario[\(scIdx)] '\(sc.id)' top edge drifted \(sweep.maxTopDrift)px during 60fps sweep (must be <= 0.5px)")
            }
            if !sweep.intermediateHeightSamples.isEmpty {
                failures.append("[\(contextName)] G-16.G Scenario[\(scIdx)] '\(sc.id)' emitted intermediate resize heights \(sweep.intermediateHeightSamples) between 102px & 368px")
            }
            if sweep.overlapFrameCount > 0 {
                failures.append("[\(contextName)] G-16.G Scenario[\(scIdx)] '\(sc.id)' had \(sweep.overlapFrameCount) frames with overlapping stage containers")
            }
            if sweep.sawOneCharWrongHeight {
                failures.append("[\(contextName)] G-16.G Scenario[\(scIdx)] '\(sc.id)' 1-char typing frame must stay at 368px with '.k-empty-match' ('未找到匹配应用')")
            }
            if sweep.sawOneCharEmptyMatch {
                sawOneCharEmptyMatchOverall = true
                if sweep.oneCharFrameCount < 30 {
                    failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] '\(sc.id)' 1-char 未找到匹配应用 dwell lasted \(sweep.oneCharFrameCount) frames (< 30 frames / 500ms); too fast to read")
                }
            }
            if sweep.composeStartedFast {
                failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' compose must default to '后台' active first, never '快答'")
            }
            if sweep.hadDualActiveRoute {
                failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' had both 后台 and 快答 active concurrently")
            }
            if dom.hasMascotCanvas && sc.expectsTypedQuery == true && sweep.canvasNonTransparentPixels < 150 {
                failures.append("[\(contextName)] G-16.I Scenario[\(scIdx)] .kooro-mascot-canvas did not draw live titanium pixels (got \(sweep.canvasNonTransparentPixels))")
            }
            if sc.expectsProcessStage == true {
                if sweep.streamingLabelsSeen {
                    sawStreamingOverall = true
                    let incStream = zip(sweep.streamCharCounts, sweep.streamCharCounts.dropFirst()).allSatisfy { $0 <= $1 }
                    if Set(sweep.streamCharCounts).count < 3 || !incStream {
                        failures.append("[\(contextName)] G-16.I Scenario[\(scIdx)] streaming phase must progressively grow output characters (\(sweep.streamCharCounts))")
                    }
                }
                if !sweep.settledMetaText.isEmpty {
                    let validMeta = (sweep.settledMetaText.contains("命中") && sweep.settledMetaText.contains("条本地记录")) || sweep.settledMetaText == "本地记忆库"
                    if !validMeta {
                        failures.append("[\(contextName)] G-16.F Scenario[\(scIdx)] settled meta subline must match Swift copy ('命中 X 条本地记录' / '本地记忆库'), got '\(sweep.settledMetaText)'")
                    }
                }
            }
            if sc.expectsDeleteZeroFlash == true && !sweep.deleteReturnedIdle {
                failures.append("[\(contextName)] G-16.G Scenario[\(scIdx)] '\(sc.id)' delete-zero-flash scenario must return from 102px compose back to 368px idle tray")
            }

            if sc.expectsTypedQuery == true,
               let summonPhase = sc.phases.first(where: { $0.name == "summon" }),
               let inputPhase = sc.phases.first(where: { $0.name == "input" })
            {
                let sampleCount = 7
                var lengths: [Int] = []
                let inputSampleEnd = max(inputPhase.startMs, inputPhase.endMs - 20.0)
                for step in 0...sampleCount {
                    let t = inputPhase.startMs + (inputSampleEnd - inputPhase.startMs) * (Double(step) / Double(sampleCount))
                    let probe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: t)
                    lengths.append(probe.queryText.count)
                }
                let distinctIncreasing = Set(lengths.filter { $0 > 0 }).count
                let isMonotonic = zip(lengths, lengths.dropFirst()).allSatisfy { $0 <= $1 }
                if distinctIncreasing < 4 || !isMonotonic {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'input' phase must animate character-by-character typing (sampled query lengths \(lengths))")
                }

                // G-16.D: Exact 368px idle launcher & 102px 1-line compose heights matching canonical CapiAppModel geometry
                if dom.hasIdleTray {
                    let idleProbeT = max(summonPhase.startMs + 20, summonPhase.endMs - 60)
                    let idleProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: idleProbeT)
                    if idleProbe.launcherHeight > 0 && (idleProbe.launcherHeight < 364 || idleProbe.launcherHeight > 372) {
                        failures.append("[\(contextName)] G-16.D Scenario[\(scIdx)] idle .kooro-launcher height must equal 368px (±4px) matching canonicalLauncherIdleHeight (got \(idleProbe.launcherHeight)px)")
                    }
                    let composeMidT = (inputPhase.startMs + inputSampleEnd) * 0.5
                    let composeProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: composeMidT)
                    if composeProbe.launcherHeight > 0 && (composeProbe.launcherHeight < 98 || composeProbe.launcherHeight > 106) {
                        failures.append("[\(contextName)] G-16.D Scenario[\(scIdx)] 1-line compose .kooro-launcher height must equal 102px (±4px) matching CapiAppModel (got \(composeProbe.launcherHeight)px)")
                    }
                    if sc.expectsProcessStage == true && composeProbe.bgWindowVisible {
                        failures.append("[\(contextName)] G-16.D Scenario[\(scIdx)] unrelated .bg-window must stay hidden during 102px Spotlight query compose so no grey slab sticks out")
                    }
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
                // G-16.E: Post-↵ search well clears duplicated query -> "追问…" & keeps StageKeycapFooterBar visible
                if !procProbe.queryText.isEmpty || procProbe.placeholderText != "追问…" || !procProbe.footerVisible {
                    failures.append("[\(contextName)] G-16.E Scenario[\(scIdx)] 'process' phase must clear submitted query -> placeholder '追问…' & keep footer visible (query='\(procProbe.queryText)', placeholder='\(procProbe.placeholderText)', footer=\(procProbe.footerVisible))")
                }

                let resMid = (resPhase.startMs + resPhase.endMs) * 0.5
                let resProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: resMid)
                if !resProbe.hasSettledResultView {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'result' phase must settle into result view")
                }
                if !resProbe.queryText.isEmpty || resProbe.placeholderText != "追问…" || !resProbe.footerVisible {
                    failures.append("[\(contextName)] G-16.E Scenario[\(scIdx)] 'result' phase must keep query cleared -> placeholder '追问…' & footer visible (query='\(resProbe.queryText)', placeholder='\(resProbe.placeholderText)', footer=\(resProbe.footerVisible))")
                }
            }

            // Idle before any keystroke must have Keystroke-Pro opacity == 0 and transition banner hidden
            let t0 = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: 0)
            if t0.overlayOpacity > 0.02 {
                failures.append("[\(contextName)] Scenario[\(scIdx)] t=0 Keystroke-Pro overlay must start hidden (opacity == 0, got \(t0.overlayOpacity))")
            }
            if t0.sceneCurtainOpacity > 0.02 {
                failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] t=0 scene curtain banner must stay hidden during scenario playback (got \(t0.sceneCurtainOpacity))")
            }

            // G-16.J: End-of-scene graceful dissolve (zero hard-cut at sc.durationMs before 转幕)
            if dom.hasIdleTray {
                let endProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: sc.durationMs)
                if endProbe.launcherOpacity > 0.10 || endProbe.bgWindowVisible {
                    failures.append("[\(contextName)] G-16.J Scenario[\(scIdx)] '\(sc.id)' must softly dissolve launcher/windows before 转幕 by t=\(sc.durationMs)ms (launcherOpacity=\(endProbe.launcherOpacity), bgVisible=\(endProbe.bgWindowVisible))")
                }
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
        if dom.hasIdleTray && sawAnyTypedFlow && !sawOneCharEmptyMatchOverall {
            failures.append("[\(contextName)] G-16.G Typed Spotlight prototype must include 1-char emptyAppMatchView ('未找到匹配应用') at 368px before switching to 102px compose")
        }
        if dom.hasIdleTray && spec.scenarios.contains(where: { $0.expectsProcessStage == true }) && !sawStreamingOverall {
            failures.append("[\(contextName)] G-16.I Process stage must include progressive streaming phase ('正在流式生成') matching LauncherFastStageView")
        }
        if dom.hasIdleTray && spec.scenarios.contains(where: { $0.expectsProcessStage == true }) && !sawDeleteZeroFlashOverall {
            failures.append("[\(contextName)] G-16.G Interactive prototype must include a ⌘⌫ delete-zero-flash (102px -> 368px) verification scenario")
        }

        return failures
    }

    private static func seekAndProbe(webView: WKWebView, scIdx: Int, timeMs: Double) async throws -> SeekProbeSnapshot {
        let json = try await evalString(webView: webView, script: """
        (() => {
          window.__KOORO_FLOW__.seek(\(scIdx), \(timeMs));
          const launcher = document.querySelector(".kooro-launcher");
          const q = document.querySelector(".kooro-search-input");
          const ph = document.querySelector(".k-placeholder");
          const ov = document.getElementById("keystrokeProOverlay");
          const curtain = document.getElementById("sceneCurtainBanner");
          const proc = document.querySelector(".kooro-process-active");
          const res = document.querySelector(".kooro-fast-card");
          const footer = document.querySelector(".kooro-stage-footer");
          const bgWin = document.querySelector(".bg-window");
          const isVis = (el) => {
            if (!el) return false;
            let cur = el;
            while (cur && cur.nodeType === 1) {
              const st = getComputedStyle(cur);
              if (st.display === "none" || Number(st.opacity) <= 0.1) return false;
              cur = cur.parentElement;
            }
            return true;
          };
          return JSON.stringify({
            queryText: q ? (q.textContent || "") : "",
            placeholderText: isVis(ph) ? (ph.textContent || "").trim() : "",
            overlayOpacity: ov ? Number(getComputedStyle(ov).opacity) : -1,
            overlayKeycapCount: ov ? ov.querySelectorAll(".kp-keycap").length : 0,
            hasActiveProcessView: isVis(proc),
            hasSettledResultView: isVis(res),
            footerVisible: isVis(footer),
            launcherHeight: launcher ? launcher.offsetHeight : 0,
            launcherOpacity: launcher ? Number(getComputedStyle(launcher).opacity) : 0,
            sceneCurtainOpacity: curtain ? Number(getComputedStyle(curtain).opacity) : 0,
            bgWindowVisible: isVis(bgWin)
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
