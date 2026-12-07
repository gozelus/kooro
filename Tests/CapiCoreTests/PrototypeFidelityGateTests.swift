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
        XCTAssertGreaterThanOrEqual(checkedCount, 1)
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
            background: rgba(16, 20, 28, 0.58);
            border: 1px solid rgba(255, 255, 255, 0.24);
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
          .k-user-bubble { border-radius: var(--capi-radius-inner); background: rgba(255,255,255,0.14); font-size: 13.5px; }
          .k-agent-turn { display: flex; gap: 10px; }
          .k-agent-answer { font-size: 13.5px; background: transparent; border: 0; min-height: 24px; }
          .k-grok-loader { display: inline-flex; align-items: center; gap: 5px; height: 24px; padding: 0 10px; border-radius: 999px; background: rgba(255,255,255,0.09); }
          .k-grok-node { width: 4.5px; height: 4.5px; border-radius: 999px; background: var(--capi-ink); display: inline-block; }
          .k-stream-caret { display: inline-block; width: 3px; height: 14px; background: #0A84FF; }
          .kooro-agent-thread { max-height: 248px; overflow-y: auto; }
          .k-followup-composer { display: flex; flex-direction: column; }
          #keystrokeProOverlay { opacity: \(keystrokeAlwaysOpaque ? "1" : "0"); }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <svg style="position:absolute;width:0;height:0" aria-hidden="true"><defs><filter id="kooroLiquidGlassLens"><feTurbulence type="fractalNoise" baseFrequency="0.01" numOctaves="1"/><feDisplacementMap in="SourceGraphic" scale="10"/></filter></defs></svg>
          <div>
            <button id="loopModeBtn" type="button">连播</button>
            <button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button>
            <button class="k-speed-btn active" data-rate="1" type="button">1×</button>
          </div>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well" id="searchWellEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mascotCanvas" width="72" height="72"></canvas></div>
                <div class="kooro-search-input" id="queryEl"></div>
                <span class="k-placeholder" id="placeholderEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipboardPill"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="2" y="2" width="8" height="8"/></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="agentRow2">
                <div>
                  <span class="k-route-opt active" id="routeFastEl"><svg width="10" height="10" viewBox="0 0 12 12"><path d="M7 1L3 7h3l-1 4 4-6H6z"/></svg><span>快答</span></span>
                  <span class="k-route-opt" id="routeBgEl"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="1" y="2" width="10" height="7"/></svg><span>后台</span></span>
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
            <div id="fastStageEl" class="k-fast-stage" style="display:none;">
              <div class="kooro-agent-thread">
                <div class="k-turn">
                  <div><div class="k-user-bubble" id="t1UserEl">刚才看的云服务报价是多少</div></div>
                  <div class="k-agent-turn">
                    <div class="kooro-mascot-wrap"><canvas class="kooro-mascot-canvas" id="fastCanvas1" width="72" height="72"></canvas></div>
                    <div><div class="k-agent-answer" id="t1AnsEl"><span class="k-grok-loader" id="t1Loader"><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span><span class="k-grok-node"></span></span><span id="t1AnsText"></span><span class="k-stream-caret" id="t1Caret"></span></div></div>
                  </div>
                </div>
                <div class="k-turn" id="turn2El" style="display:none;">
                  <div><div class="k-user-bubble" id="t2UserEl">超了多少预算</div></div>
                  <div class="k-agent-turn">
                    <div class="kooro-mascot-wrap"><canvas class="kooro-mascot-canvas" id="fastCanvas2" width="72" height="72"></canvas></div>
                    <div><div class="k-agent-answer" id="t2AnsEl">高出 ¥3.5 万</div></div>
                  </div>
                </div>
              </div>
              <div class="k-followup-composer" id="followupEl">
                <svg width="10" height="10" viewBox="0 0 12 12"><path d="M2 2v5h7"/></svg>
                <span class="k-followup-input" id="fInputEl"></span>
                <span class="k-placeholder" id="fPhEl">追问…</span>
              </div>
              <div class="kooro-stage-footer" id="footerEl">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
            </div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          <div class="scene-curtain-banner" id="sceneCurtainBanner"><span id="scbTitle">下一幕</span></div>
          \(kbDeckBlock)
          <script>
            const launcherEl = document.getElementById("launcherEl");
            const searchWellEl = document.getElementById("searchWellEl");
            const overlay = document.getElementById("keystrokeProOverlay");
            const curtainEl = document.getElementById("sceneCurtainBanner");
            const scbTitleEl = document.getElementById("scbTitle");
            const queryEl = document.getElementById("queryEl");
            const placeholderEl = document.getElementById("placeholderEl");
            const clipboardPill = document.getElementById("clipboardPill");
            const agentRow2 = document.getElementById("agentRow2");
            const routeFastEl = document.getElementById("routeFastEl");
            const routeBgEl = document.getElementById("routeBgEl");
            const idleTrayEl = document.getElementById("idleTrayEl");
            const emptyMatchEl = document.getElementById("emptyMatchEl");
            const fastStageEl = document.getElementById("fastStageEl");
            const t1Loader = document.getElementById("t1Loader");
            const t1AnsText = document.getElementById("t1AnsText");
            const t1Caret = document.getElementById("t1Caret");
            const turn2El = document.getElementById("turn2El");
            const fInputEl = document.getElementById("fInputEl");
            const fPhEl = document.getElementById("fPhEl");
            ["mascotCanvas", "fastCanvas1", "fastCanvas2"].forEach(id => {
              const ctx = document.getElementById(id).getContext("2d");
              ctx.fillStyle = "#ECEAE3"; ctx.fillRect(10, 10, 52, 52);
            });
            const sampleText = "刚才看的云服务报价是多少";
            const includeTyped = \(includeInputTypingSamples ? "true" : "false");
            window.__KOORO_FLOW__ = {
              getSpec() {
                const mkScenario = (id, idx) => ({
                  id,
                  durationMs: 11200,
                  expectsTypedQuery: idx < 3,
                  expectsProcessStage: !\(omitProcessPhase ? "true" : "false") && idx < 2,
                  expectsFollowUpTurn: !\(omitProcessPhase ? "true" : "false") && idx === 0,
                  expectsBackgroundHandoff: idx === 2,
                  expectsDeleteZeroFlash: idx === 3,
                  phases: \(phasesBlock),
                  keystrokes: idx === 2
                    ? [
                        { tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘", "⌘"] },
                        { tStart: 3000, tPeak: 3200, tEnd: 3480, fadeOutMs: 260, keycaps: ["⇥"] },
                        { tStart: 3850, tPeak: 4050, tEnd: 4320, fadeOutMs: 260, keycaps: ["↵"] }
                      ]
                    : [
                        { tStart: 150, tPeak: 350, tEnd: 650, fadeOutMs: 280, keycaps: ["⌘", "⌘"] },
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
                const endFade = 10500;
                launcherEl.style.opacity = t >= endFade ? Math.max(0, 1 - (t - endFade) / 500).toFixed(3) : "1";
                launcherEl.style.transform = "translateX(-50%)";
                const isZeroFlash = scIdx === 3;
                const isBg = scIdx === 2;
                const isIdle = t < 1100 || (isZeroFlash && t >= 4400);
                const isOneChar = !isZeroFlash && t >= 1100 && t < 1900;
                const isZOneChar = isZeroFlash && t >= 1100 && t < 1900;
                const isInput = t >= 1100 && t < 4400;
                const isProc = !isZeroFlash && !isBg && t >= 4400 && t < 6800;
                const isRes = !isZeroFlash && !isBg && t >= 6800;
                if (isProc || isRes) {
                  searchWellEl.style.display = "none";
                  fastStageEl.style.display = "flex";
                  queryEl.textContent = "";
                  if (t < 4900) {
                    t1Loader.style.display = "inline-flex";
                    t1Loader.querySelectorAll(".k-grok-node").forEach((nd, idx) => {
                      nd.style.opacity = (0.30 + 0.68 * (0.5 + 0.5 * Math.sin(t * 0.012 - idx * 0.85))).toFixed(3);
                    });
                    t1AnsText.textContent = "";
                    t1Caret.style.display = "none";
                  } else if (isProc) {
                    t1Loader.style.display = "none";
                    const sf = Math.min(1, Math.max(0, (t - 4900) / 1800));
                    t1AnsText.textContent = "高出 ¥3.5 万/年：刚才浏览的企业版报价高于昨日上限。".slice(0, Math.max(3, Math.round(sf * 28)));
                    t1Caret.style.display = "inline-block";
                  } else {
                    t1Loader.style.display = "none";
                    t1AnsText.textContent = "高出 ¥3.5 万/年：刚才浏览的企业版报价高于昨日上限。";
                    t1Caret.style.display = "none";
                  }
                  turn2El.style.display = (scIdx === 0 && t >= 7600) ? "block" : "none";
                  fInputEl.textContent = "";
                  fPhEl.style.display = "inline";
                  launcherEl.style.height = "auto";
                  const natH = launcherEl.offsetHeight;
                  if (t >= 4400 && t <= 4740) {
                    const p = Math.max(0, Math.min(1, (t - 4400) / 340));
                    launcherEl.style.height = (102 + (natH - 102) * (1 - Math.pow(1 - p, 3))).toFixed(1) + "px";
                  } else {
                    launcherEl.style.height = natH + "px";
                  }
                } else {
                  launcherEl.style.height = "auto";
                  searchWellEl.style.display = "block";
                  fastStageEl.style.display = "none";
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
                  const switchedBg = isBg && t >= 3200;
                  routeFastEl.classList.toggle("active", !switchedBg);
                  routeBgEl.classList.toggle("active", switchedBg);
                  placeholderEl.textContent = "搜索…";
                  placeholderEl.style.display = qLen > 0 ? "none" : "inline";
                  clipboardPill.style.display = isIdle ? "inline-flex" : "none";
                  agentRow2.style.display = isCompose ? "flex" : "none";
                  idleTrayEl.style.display = isIdle ? "flex" : "none";
                  emptyMatchEl.style.display = (isInput && qLen === 1) ? "block" : "none";
                }
                if (\(keystrokeAlwaysOpaque ? "true" : "false")) {
                  overlay.style.opacity = "1";
                } else if ((t >= 150 && t <= 650) || (scIdx === 2 && ((t >= 3000 && t <= 3480) || (t >= 3850 && t <= 4320))) || (scIdx !== 2 && t >= 3850 && t <= 4320)) {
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
        let routeOrderNames: [String]
        let hasIdleTray: Bool
        let hasEmptyMatch: Bool
        let hasEngineModelSeparator: Bool
        let hasMascotCanvas: Bool
        let hasUserBubble: Bool
        let userBubbleRadiusTL: String
        let hasAgentTurn: Bool
        let hasAgentAnswer: Bool
        let agentAnswerBg: String
        let agentAnswerBorderTopWidth: String
        let hasStreamCaret: Bool
        let hasGrokLoader: Bool
        let grokNodeCount: Int
        let hasDisplacementLens: Bool
        let hasFollowupComposer: Bool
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
            let expectsFollowUpTurn: Bool?
            let expectsBackgroundHandoff: Bool?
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
        let maxVisibleMascots: Int
        let sawPreTokenGrokLoader: Bool
        let grokNodeOpacityLevels: Int
        let sawGrokLoaderWhenSettled: Bool
        let fastMorphHeightLevels: Int
        let sawStreamingPhase: Bool
        let streamCharCounts: [Int]
        let sawCaretHiddenWhenSettled: Bool
        let badSpatialOrderFrames: Int
        let sawVanishedUserQuestion: Bool
        let sawBoxedAnswerDuringFast: Bool
        let maxVisibleUserBubbles: Int
        let deleteReturnedIdle: Bool
    }

    private struct SeekProbeSnapshot: Decodable {
        let queryText: String
        let searchQueryText: String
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
        for slop in [
            "随查随到", "100% 本地", "跨引擎不断流", "换引擎不断流", "本地记忆", "毫秒检索", "感知正常",
            "正在流式生成", "正在思考", "正在输出", "条本地记录", "本地记忆库", "本地记忆速答", "实时输出流",
            "只读采样分析中", "logic-grid", "logic-card", "零闪烁删空", "全程不打断", "不抢编辑器", "全程零抢焦点"
        ] where html.contains(slop) {
            failures.append("[\(contextName)] G-16.K Forbidden AI-slop / self-explanatory UI pattern '\(slop)'")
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
          const routeOrderNames = row2 ? Array.from(row2.querySelectorAll(".k-route-opt")).map(el => (el.textContent || "").trim()) : [];
          const idleTray = document.querySelector(".k-idle-tray");
          const emptyMatch = document.querySelector(".k-empty-match");
          const mascotCanvas = document.querySelector(".kooro-mascot-canvas");
          const userBubble = document.querySelector(".k-user-bubble");
          const agentTurn = document.querySelector(".k-agent-turn");
          const agentAnswer = document.querySelector(".k-agent-answer");
          const streamCaret = document.querySelector(".k-stream-caret");
          const followup = document.querySelector(".k-followup-composer");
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
            ".k-cite-pill",
            ".k-followup-composer"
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
          const ansStyle = agentAnswer ? getComputedStyle(agentAnswer) : null;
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
            routeOrderNames,
            hasIdleTray: !!idleTray,
            hasEmptyMatch: !!emptyMatch,
            hasEngineModelSeparator: menuTexts.includes(" · "),
            hasMascotCanvas: !!mascotCanvas,
            hasUserBubble: !!userBubble,
            userBubbleRadiusTL: userBubble ? getComputedStyle(userBubble).borderTopLeftRadius : "",
            hasAgentTurn: !!agentTurn,
            hasAgentAnswer: !!agentAnswer,
            agentAnswerBg: ansStyle ? ansStyle.backgroundColor : "",
            agentAnswerBorderTopWidth: ansStyle ? ansStyle.borderTopWidth : "",
            hasStreamCaret: !!streamCaret,
            hasGrokLoader: !!document.querySelector(".k-grok-loader"),
            grokNodeCount: document.querySelectorAll(".k-grok-loader .k-grok-node").length,
            hasDisplacementLens: !!document.querySelector("feDisplacementMap"),
            hasFollowupComposer: !!followup,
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

        // G-16.A: Computed Liquid Glass translucent RGB (#10141C alpha 0.42..0.84, never olive or dead-opaque 0.90) + 1px specular rim + feDisplacementMap
        if dom.hasLauncher {
            if let bg = parseCSSRGBA(dom.launcherBg) {
                let isWashedOlive = bg.r >= 35 || bg.g > bg.b + 0.5
                if isWashedOlive {
                    failures.append("[\(contextName)] G-16.A .kooro-launcher surface RGB must match T1 smoked slate, got washed/olive '\(dom.launcherBg)'")
                } else if bg.a < 0.42 || bg.a > 0.84 {
                    failures.append("[\(contextName)] G-16.A .kooro-launcher must use optical translucent Liquid Glass alpha 0.42..0.84 (got '\(dom.launcherBg)')")
                }
            } else {
                failures.append("[\(contextName)] G-16.A unable to parse .kooro-launcher backgroundColor '\(dom.launcherBg)'")
            }
            if dom.hasIdleTray && !dom.hasDisplacementLens {
                failures.append("[\(contextName)] G-16.A Liquid Glass prototype must declare inline SVG <feDisplacementMap> bevel refraction lens")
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
            failures.append("[\(contextName)] Missing authentic Row 2 route pills ('快答' / '后台')")
        }
        if dom.hasAgentRow2 && dom.routeOrderNames.first != "快答" {
            failures.append("[\(contextName)] G-16.H Row 2 route selector must place '快答' first left as Instant-Answer default (got \(dom.routeOrderNames))")
        }

        // G-16.B: Authentic vector <svg>/<img> icons on controls & zero Unicode/emoji stand-ins
        if !dom.forbiddenStandinIcons.isEmpty {
            failures.append("[\(contextName)] G-16.B Forbidden Unicode/emoji UI icon stand-ins found \(dom.forbiddenStandinIcons); use crisp inline SVG SF Symbol vectors")
        }
        if !dom.missingVectorControls.isEmpty {
            failures.append("[\(contextName)] G-16.B Controls missing <svg>/<img> icon vector: \(dom.missingVectorControls)")
        }

        // G-16.K / G-20 / G-21: Conversational Personal Agent anatomy + Grok Bot neural loader
        if dom.hasIdleTray && (!dom.hasGrokLoader || dom.grokNodeCount < 4) {
            failures.append("[\(contextName)] G-16.L Missing 4-node Grok Bot loading indicator '.k-grok-loader' with >= 4 '.k-grok-node' elements (hasLoader=\(dom.hasGrokLoader), nodes=\(dom.grokNodeCount))")
        }
        if !dom.hasUserBubble || dom.userBubbleRadiusTL != "\(Int(CapiRadius.inner))px" {
            failures.append("[\(contextName)] G-16.K .k-user-bubble radius must match CapiRadius.inner ('14px', got '\(dom.userBubbleRadiusTL)')")
        }
        if !dom.hasAgentTurn || !dom.hasAgentAnswer || !dom.hasStreamCaret || !dom.hasFollowupComposer {
            failures.append("[\(contextName)] G-16.K Missing conversational fast stage elements (.k-agent-turn / .k-agent-answer / .k-stream-caret / .k-followup-composer)")
        }
        if dom.hasAgentAnswer {
            let bgAlpha = parseCSSRGBA(dom.agentAnswerBg)?.a ?? 0
            let borderPx = Double(dom.agentAnswerBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
            if bgAlpha > 0.01 || borderPx > 0.1 {
                failures.append("[\(contextName)] G-16.K .k-agent-answer prose must sit directly on single-sheet glass (bg alpha=0, border=0, got bg='\(dom.agentAnswerBg)' border='\(dom.agentAnswerBorderTopWidth)')")
            }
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
        var sawFollowUpOverall = false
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

            // G-16.H: Instant-Answer default uses Return (↵) for fast answer; Background handoff uses Tab (⇥) or Command+Return (⌘+↵)
            if sc.expectsTypedQuery == true, sc.expectsProcessStage == true {
                let hasReturn = sc.keystrokes.contains { $0.keycaps.contains("↵") }
                if !hasReturn {
                    failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' fast answer must trigger via Return (↵)")
                }
            }
            if sc.expectsBackgroundHandoff == true {
                let hasTabOrCmdRet = sc.keystrokes.contains { $0.keycaps.contains("⇥") || ($0.keycaps.contains("⌘") && $0.keycaps.contains("↵")) }
                if !hasTabOrCmdRet {
                    failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' background handoff must route via Tab (⇥) or Command+Return (⌘+↵)")
                }
            }

            // Dense 60fps (16.67ms) frame sweep validating scale=1.0, topDrift=0px, Liquid Glass morphing, Grok loading wave & streaming
            let procStartMs = sc.phases.first(where: { $0.name == "process" })?.startMs ?? -1
            let resStartMs = sc.phases.first(where: { $0.name == "result" })?.startMs ?? -1
            let endFadeLimitMs = max(resStartMs + 500, sc.durationMs - 900)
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
              let composeStartedFast = true;
              let hadDualActiveRoute = false;
              let maxNonTransparent = 0;
              let maxVisibleMascots = 0;
              let sawPreTokenGrokLoader = false;
              const grokOpacities = new Set();
              let sawGrokLoaderWhenSettled = false;
              const morphHeights = new Set();
              let sawStreamingPhase = false;
              const streamLens = [];
              let sawCaretHiddenWhenSettled = false;
              let badSpatialOrderFrames = 0;
              let sawVanishedUserQuestion = false;
              let sawBoxedAnswerDuringFast = false;
              let maxVisibleUserBubbles = 0;
              let sawComposePhase = false;
              let returnedIdleAfterCompose = false;

              const launcher = document.querySelector(".kooro-launcher");
              const qEl = document.querySelector(".kooro-search-input");
              const idleEl = document.querySelector(".k-idle-tray");
              const emptyEl = document.querySelector(".k-empty-match");
              const row2El = document.querySelector(".kooro-agent-row2");
              const fastEl = document.querySelector(".k-fast-stage");
              const threadEl = document.querySelector(".kooro-agent-thread");
              const followupEl = document.querySelector(".k-followup-composer");
              const routeOpts = Array.from(document.querySelectorAll(".k-route-opt"));
              const rFirst = routeOpts[0] || null;
              const rSecond = routeOpts[1] || null;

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

              const parseAlpha = (cssBg) => {
                const m = (cssBg || "").match(/rgba?\\(([^)]+)\\)/);
                if (!m) return 0;
                const p = m[1].split(",").map(s => Number(s.trim()));
                return p.length >= 4 ? p[3] : 1;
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
                  const activeContainers = (idleVis ? 1 : 0) + (emptyVis ? 1 : 0) + (row2Vis ? 1 : 0) + (fastVis ? 1 : 0);
                  if (activeContainers > 1) overlapFrames++;

                  const h = launcher.offsetHeight;
                  if (!fastVis && \(dom.hasIdleTray ? "true" : "false")) {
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
                      const firstIsFast = rFirst && (rFirst.textContent || "").includes("快答") && rFirst.classList.contains("active");
                      composeStartedFast = !!firstIsFast;
                    }
                    if (rFirst && rSecond && rFirst.classList.contains("active") && rSecond.classList.contains("active")) {
                      hadDualActiveRoute = true;
                    }
                  }
                  if (sawComposePhase && qTxt.length === 0 && idleVis && h >= 364 && h <= 372) {
                    returnedIdleAfterCompose = true;
                  }

                  let visibleMascotCount = 0;
                  launcher.querySelectorAll(".kooro-mascot-canvas").forEach(cvs => {
                    if (vis(cvs)) {
                      visibleMascotCount++;
                      if (maxNonTransparent === 0) {
                        const ctx = cvs.getContext("2d");
                        if (ctx) {
                          const d = ctx.getImageData(0, 0, cvs.width, cvs.height).data;
                          let cnt = 0;
                          for (let i = 3; i < d.length; i += 4) if (d[i] > 180) cnt++;
                          maxNonTransparent = Math.max(maxNonTransparent, cnt);
                        }
                      }
                    }
                  });
                  maxVisibleMascots = Math.max(maxVisibleMascots, visibleMascotCount);

                  if (fastVis) {
                    if (\(sc.expectsProcessStage == true ? "true" : "false") && t >= \(procStartMs) && t <= \(procStartMs + 360.0)) {
                      morphHeights.add(Math.round(launcher.offsetHeight));
                    }
                    const visibleBubbles = Array.from(fastEl.querySelectorAll(".k-user-bubble")).filter(b => vis(b) && (b.textContent || "").trim().length > 0);
                    maxVisibleUserBubbles = Math.max(maxVisibleUserBubbles, visibleBubbles.length);
                    if (visibleBubbles.length === 0) {
                      sawVanishedUserQuestion = true;
                    }

                    const visibleAnswers = Array.from(fastEl.querySelectorAll(".k-agent-answer")).filter(vis);
                    const lastAns = visibleAnswers[visibleAnswers.length - 1] || null;
                    const visibleLoaders = Array.from(fastEl.querySelectorAll(".k-grok-loader")).filter(vis);
                    const visibleCarets = Array.from(fastEl.querySelectorAll(".k-stream-caret")).filter(vis);
                    if (lastAns) {
                      const ansChars = (lastAns.textContent || "").trim().length;
                      if (visibleLoaders.length > 0 && ansChars === 0) {
                        const firstNodes = visibleLoaders[0].querySelectorAll(".k-grok-node");
                        if (firstNodes.length >= 4) {
                          sawPreTokenGrokLoader = true;
                          firstNodes.forEach(nd => {
                            grokOpacities.add(Math.round(Number(getComputedStyle(nd).opacity) * 100));
                          });
                        }
                      } else if (visibleCarets.length > 0 && ansChars > 0) {
                        sawStreamingPhase = true;
                        streamLens.push(ansChars);
                      }
                    }
                    if (\(sc.expectsProcessStage == true ? "true" : "false") && t >= \(resStartMs) && t <= \(endFadeLimitMs) && lastAns && (lastAns.textContent || "").trim().length > 5) {
                      if (visibleCarets.length === 0) sawCaretHiddenWhenSettled = true;
                      if (visibleLoaders.length > 0) sawGrokLoaderWhenSettled = true;
                    }

                    for (const ansEl of visibleAnswers) {
                      const ast = getComputedStyle(ansEl);
                      const ab = parseAlpha(ast.backgroundColor);
                      const bw = parseFloat(ast.borderTopWidth) || 0;
                      if (ab > 0.01 || bw > 0.1) sawBoxedAnswerDuringFast = true;
                    }

                    // Spatial invariants: every visible user bubble strictly above its answer; thread strictly above bottom follow-up bar
                    const followVis = vis(followupEl);
                    const followRect = followVis ? followupEl.getBoundingClientRect() : null;
                    const threadRect = threadEl ? threadEl.getBoundingClientRect() : null;
                    if (!followVis) {
                      badSpatialOrderFrames++;
                    } else if (visibleBubbles.length > 0 && visibleAnswers.length > 0) {
                      const turns = Array.from(fastEl.querySelectorAll(".k-turn")).filter(vis);
                      if (turns.length > 0) {
                        for (const turn of turns) {
                          const tb = turn.querySelector(".k-user-bubble");
                          const ta = turn.querySelector(".k-agent-answer");
                          if (!tb || !ta || !vis(tb) || !vis(ta)) {
                            badSpatialOrderFrames++;
                            break;
                          }
                          if (tb.getBoundingClientRect().top >= ta.getBoundingClientRect().top - 1) {
                            badSpatialOrderFrames++;
                            break;
                          }
                        }
                      } else {
                        const firstU = visibleBubbles[0].getBoundingClientRect();
                        const firstA = visibleAnswers[0].getBoundingClientRect();
                        if (firstU.top >= firstA.top - 1) badSpatialOrderFrames++;
                      }
                      const bottomBound = threadRect ? threadRect.bottom : visibleAnswers[visibleAnswers.length - 1].getBoundingClientRect().bottom;
                      if (followRect.top < bottomBound - 2) {
                        badSpatialOrderFrames++;
                      }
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
                maxVisibleMascots,
                sawPreTokenGrokLoader,
                grokNodeOpacityLevels: grokOpacities.size,
                sawGrokLoaderWhenSettled,
                fastMorphHeightLevels: morphHeights.size,
                sawStreamingPhase,
                streamCharCounts: streamLens,
                sawCaretHiddenWhenSettled,
                badSpatialOrderFrames,
                sawVanishedUserQuestion,
                sawBoxedAnswerDuringFast,
                maxVisibleUserBubbles,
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
            if sweep.maxVisibleMascots > 1 {
                failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' showed \(sweep.maxVisibleMascots) live mascots simultaneously (must stay <= 1)")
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
            if !sweep.composeStartedFast {
                failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' compose must default to '快答' active first (left)")
            }
            if sweep.hadDualActiveRoute {
                failures.append("[\(contextName)] G-16.H Scenario[\(scIdx)] '\(sc.id)' had both 快答 and 后台 active concurrently")
            }
            if dom.hasMascotCanvas && sc.expectsTypedQuery == true && sweep.canvasNonTransparentPixels < 150 {
                failures.append("[\(contextName)] G-16.I Scenario[\(scIdx)] .kooro-mascot-canvas did not draw live titanium pixels (got \(sweep.canvasNonTransparentPixels))")
            }
            if sc.expectsProcessStage == true {
                if sweep.sawVanishedUserQuestion {
                    failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' user question vanished during process phase (must stay pinned at top-right)")
                }
                if sweep.badSpatialOrderFrames > 0 {
                    failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' had \(sweep.badSpatialOrderFrames) frames breaking chronological top-to-bottom spatial order (User Bubble -> Answer -> Bottom 追问…)")
                }
                if sweep.sawBoxedAnswerDuringFast {
                    failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' wrapped .k-agent-answer inside an inner card box/border during .fast stage")
                }
                if !sweep.sawPreTokenGrokLoader || sweep.grokNodeOpacityLevels < 3 {
                    failures.append("[\(contextName)] G-16.L Scenario[\(scIdx)] '\(sc.id)' must display animated 4-node Grok Bot '.k-grok-loader' wave (>= 3 opacity levels, got loader=\(sweep.sawPreTokenGrokLoader), levels=\(sweep.grokNodeOpacityLevels)) during pre-token beat")
                }
                if sweep.sawGrokLoaderWhenSettled {
                    failures.append("[\(contextName)] G-16.L Scenario[\(scIdx)] '\(sc.id)' .k-grok-loader must vanish once answer settles")
                }
                if dom.hasIdleTray && sweep.fastMorphHeightLevels < 4 {
                    failures.append("[\(contextName)] G-16.L Scenario[\(scIdx)] '\(sc.id)' 102px compose -> .fast stage must animate Liquid Glass height morph across >= 4 distinct heights (got \(sweep.fastMorphHeightLevels), jump cut forbidden)")
                }
                if !sweep.sawCaretHiddenWhenSettled {
                    failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' .k-stream-caret must disappear once answer settles")
                }
                if sweep.sawStreamingPhase {
                    sawStreamingOverall = true
                    if Set(sweep.streamCharCounts).count < 3 {
                        failures.append("[\(contextName)] G-16.I Scenario[\(scIdx)] streaming phase must progressively grow .k-agent-answer characters (\(sweep.streamCharCounts))")
                    }
                }
                if sc.expectsFollowUpTurn == true {
                    if sweep.maxVisibleUserBubbles >= 2 {
                        sawFollowUpOverall = true
                    } else {
                        failures.append("[\(contextName)] G-16.K Scenario[\(scIdx)] '\(sc.id)' expectsFollowUpTurn must append Turn 2 user bubble (>= 2 visible bubbles, got \(sweep.maxVisibleUserBubbles))")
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
                let procEarly = min(procPhase.endMs - 40, procPhase.startMs + 220)
                let procProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: procEarly)
                if !procProbe.hasActiveProcessView {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'process' phase must visibly show conversational fast stage")
                }
                // G-16.E: Post-↵ bottom composer clears -> "追问…" & top search input stays cleared & StageKeycapFooterBar stays visible
                if !procProbe.searchQueryText.isEmpty || !procProbe.queryText.isEmpty || procProbe.placeholderText != "追问…" || !procProbe.footerVisible {
                    failures.append("[\(contextName)] G-16.E Scenario[\(scIdx)] 'process' phase must clear submitted query -> placeholder '追问…' & keep footer visible (search='\(procProbe.searchQueryText)', followup='\(procProbe.queryText)', placeholder='\(procProbe.placeholderText)', footer=\(procProbe.footerVisible))")
                }

                let resMid = (resPhase.startMs + resPhase.endMs) * 0.5
                let resProbe = try await seekAndProbe(webView: webView, scIdx: scIdx, timeMs: resMid)
                if !resProbe.hasSettledResultView {
                    failures.append("[\(contextName)] Scenario[\(scIdx)] 'result' phase must settle into conversational answer view")
                }
                if !resProbe.searchQueryText.isEmpty || !resProbe.queryText.isEmpty || resProbe.placeholderText != "追问…" || !resProbe.footerVisible {
                    failures.append("[\(contextName)] G-16.E Scenario[\(scIdx)] 'result' phase must keep query cleared -> placeholder '追问…' & footer visible (search='\(resProbe.searchQueryText)', followup='\(resProbe.queryText)', placeholder='\(resProbe.placeholderText)', footer=\(resProbe.footerVisible))")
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
            failures.append("[\(contextName)] G-16.I Process stage must include progressive direct-on-glass token streaming (.k-agent-answer + .k-stream-caret)")
        }
        if dom.hasIdleTray && spec.scenarios.contains(where: { $0.expectsFollowUpTurn == true }) && !sawFollowUpOverall {
            failures.append("[\(contextName)] G-16.K Conversational agent prototype must demonstrate a multi-turn follow-up (>= 2 user bubbles)")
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
          const qSearch = document.querySelector(".kooro-search-input");
          const qFollow = document.querySelector(".k-followup-input");
          const ov = document.getElementById("keystrokeProOverlay");
          const curtain = document.getElementById("sceneCurtainBanner");
          const fast = document.querySelector(".k-fast-stage");
          const userBubble = document.querySelector(".k-user-bubble");
          const agentAnswer = document.querySelector(".k-agent-answer");
          const followup = document.querySelector(".k-followup-composer");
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
          const visSearch = isVis(qSearch) ? (qSearch.textContent || "") : "";
          const visFollow = isVis(qFollow) ? (qFollow.textContent || "") : "";
          const activeQueryText = isVis(fast) ? visFollow : visSearch;
          let activePh = "";
          document.querySelectorAll(".k-placeholder").forEach(ph => {
            if (!activePh && isVis(ph)) activePh = (ph.textContent || "").trim();
          });
          return JSON.stringify({
            queryText: activeQueryText,
            searchQueryText: qSearch ? (qSearch.textContent || "") : "",
            placeholderText: activePh,
            overlayOpacity: ov ? Number(getComputedStyle(ov).opacity) : -1,
            overlayKeycapCount: ov ? ov.querySelectorAll(".kp-keycap").length : 0,
            hasActiveProcessView: isVis(fast) && isVis(userBubble) && isVis(followup),
            hasSettledResultView: isVis(fast) && isVis(userBubble) && isVis(agentAnswer) && (agentAnswer.textContent || "").trim().length > 0,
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
