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
          .k-followup-composer { display: flex; flex-direction: column; border-top: 1px solid rgba(255,255,255,0.12); }
          .kooro-stage-footer { border-top: 1px solid rgba(255,255,255,0.12); }
          #keystrokeProOverlay { opacity: \(keystrokeAlwaysOpaque ? "1" : "0"); }
          #sceneCurtainBanner { opacity: 0; }
        </style></head>
        <body>
          <canvas class="kooro-liquid-glass-canvas" width="760" height="492"></canvas>
          <div>
            <button id="loopModeBtn" type="button">连播</button>
            <button class="k-speed-btn" data-rate="0.5" type="button">0.5×</button>
            <button class="k-speed-btn active" data-rate="1" type="button">1×</button>
          </div>
          <div class="kooro-launcher" id="launcherEl">
            <div class="kooro-search-well" id="searchWellEl">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" data-asset="mascot_resting.png" src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=" alt="Kooro"><canvas class="kooro-mascot-canvas" id="mascotCanvas" width="72" height="72"></canvas></div>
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
            <div class="k-idle-tray" id="idleTrayEl">剪贴板历史 ⇧⌘V · 窗口管理 · 开始会议录音 · 私人助理驾驶舱</div>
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
        let hasWebGLGlassCanvas: Bool
        let brokenImageURLs: [String]
        let idleTrayText: String
        let appDotBg: String
        let followupBorderTopWidth: String
        let stageFooterBorderTopWidth: String
        let hasFollowupComposer: Bool
        let hasStageFooter: Bool
        let stageFooterText: String
        let kbDeckCount: Int
        let forbiddenStandinIcons: [String]
        let missingVectorControls: [String]
        let hasSceneCurtainBanner: Bool
        let speedButtonCount: Int
        let hasLoopModeControl: Bool
        let launcherBoxShadow: String
        let hasControlsBeforeStage: Bool
        let outerWrapperBgAlpha: Double
        let outerWrapperBorderWidth: String
    }

    private struct WebGLGlassDiag: Decodable {
        let webglActive: Bool
        let shaderCompiled: Bool
        let hasSnellRefraction: Bool
        let hasChromaticDispersion: Bool
        let hasFrostedBlur: Bool
        let hasFresnelRim: Bool
        let bevelWidthPx: Double
        let frameCount: Int
    }

    private struct GlassProbeRects: Decodable {
        let launcherLeft: Double
        let launcherTop: Double
        let launcherWidth: Double
        let launcherHeight: Double
        let emptyPatchLeft: Double
        let emptyPatchTop: Double
        let emptyPatchWidth: Double
        let emptyPatchHeight: Double
        let stageLeft: Double
        let stageTop: Double
        let stageWidth: Double
        let stageHeight: Double
    }

    private struct MascotPixelPayload: Decodable {
        let w: Int
        let h: Int
        let b64: String
    }

    private struct AnatomyProbeSnapshot: Decodable {
        let badHairlineWidths: [Double]
        let visibleAppDotCount: Int
        let badAppDotOffsets: [String]
        let hasUnstyledRangeInput: Bool
        let hasRouteTrack: Bool
        let routeTrackRadius: Double
        let routeTrackAlpha: Double
        let activeRouteBlueDiff: Double
        let activeRouteAlpha: Double
        let prominentBlueControlCount: Int
        let sendCircleIsSoleBlue: Bool
        let loadingGrokNodeCount: Int
        let grokNode3BlueDiff: Double
        let grokNode0NeutralDiff: Double
        let loadingFooterKbdTexts: [String]
        let loadingFooterText: String
        let loadingFooterHasWrongOptionReturn: Bool
        let settledFooterKbdTexts: [String]
        let badFooterKbdStyles: [String]
        let settledFooterHasWrongOptionReturn: Bool
        let settledFooterWidth: Double
        let followupWidth: Double
        let visibleTurnCount: Int
        let turn1HasVisibleSparkle: Bool
        let turn1VisibleMascotCount: Int
        let turn2VisibleMascotCount: Int
        let visibleCitationCount: Int
        let badCitationShapes: [String]
        let hairlineTopOffset: Double
        let agentRowHeights: [Double]
        let appRowHeights: [Double]
        let rowTitleLeftOffsets: [Double]
        let leadingIconWidths: [Double]
        let lastTrayRowBottomOffset: Double
        let hasSplitClipboardShortcut: Bool
        let emptyStateHairlineTopOffset: Double
        let hasEmptyCard: Bool
        let emptyCardTopOffset: Double
        let emptyCardHeight: Double
        let emptyCardWidth: Double
        let emptyCardRadius: Double
        let emptyCardBgAlpha: Double
        let emptyCardHasTile: Bool
        let emptyCardHasAskPill: Bool
        let emptyCardAskPillHeight: Double
        let composeTopMargin: Double
        let composeBottomMargin: Double
        let composeMenuPillHeights: [Double]
        let composeRouteTrackHeight: Double
        let composeSendCircleSize: Double
        let composeRow2CenterSpread: Double
        let settledBubbleTopOffset: Double
        let settledBubbleRightOffset: Double
        let settledFooterBottomOffset: Double
        let followupInputFontSize: String
        let followupPlaceholderFontSize: String
        let followupHasSendWhileTyping: Bool
        let followupSendHiddenWhenEmpty: Bool
    }

    private struct ResponsiveAuditSnapshot: Decodable {
        let stageWidth: Double
        let stageHeight: Double
        let canvasAttrWidth: Double
        let canvasAttrHeight: Double
        let launcherWidth: Double
        let launcherLeft: Double
        let scrollOverflowX: Double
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
        let mascotDarkEyePixels: Int
        let maxVisibleMascots: Int
        let sawPreTokenGrokLoader: Bool
        let grokNodeOpacityLevels: Int
        let grokNodeYOffsetLevels: Int
        let sawGrokLoaderWhenSettled: Bool
        let fastMorphHeightLevels: Int
        let sawStreamingPhase: Bool
        let streamCharCounts: [Int]
        let sawCaretHiddenWhenSettled: Bool
        let badSpatialOrderFrames: Int
        let inconsistentCitationKeycapFrames: Int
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
        // G-22 Static Optical Shader, Purple Wash & 1:1 MascotRenderer Guardrails
        if html.contains("<feTurbulence") {
            failures.append("[\(contextName)] G-22.A1 Forbidden procedural <feTurbulence> noise filter; use real WebGL GLSL Snell lens + Gaussian scatter ('liquidglassdesign.com')")
        }
        if html.contains("backdrop-filter: url(#") || html.contains("backdrop-filter:url(#") {
            failures.append("[\(contextName)] G-22.A1 Forbidden CSS backdrop-filter: url(#...); WebKit drops the entire blur causing unblurred text bleed-through")
        }
        for badPurple in ["#7B61FF", "#8B68FF", "#9D70FF", "rgba(164, 114, 248", "rgba(144, 112, 255"] where html.contains(badPurple) {
            failures.append("[\(contextName)] G-22.A2 Forbidden neon purple/indigo backdrop '\(badPurple)' causing non-neutral glass tint")
        }
        if html.contains("k-mascot-halo") {
            failures.append("[\(contextName)] G-22.C Forbidden '.k-mascot-halo' blue circle behind 3D Titanium Mascot")
        }
        if html.contains("const fov =") {
            failures.append("[\(contextName)] G-22.C Forbidden perspective 'fov' projection on Mascot canvas; port orthographic dual support mapping from MascotRenderer.swift")
        }
        if html.contains("rgba(255, 255, 255, 0.46)") {
            failures.append("[\(contextName)] G-22.C Forbidden white Mascot construction seams; use dark graphite rgba(28, 30, 28, 0.22) matching MascotRenderer.swift")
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
            launcherBoxShadow: lst ? lst.boxShadow : "none",
            hasControlsBeforeStage: (() => {
              const ctrl = document.querySelector(".proto-controls");
              const stg = document.querySelector(".proto-stage");
              if (!ctrl || !stg) return false;
              return ctrl.getBoundingClientRect().top < stg.getBoundingClientRect().top;
            })(),
            outerWrapperBgAlpha: (() => {
              const sh = document.querySelector(".proto-shell");
              if (!sh) return 0;
              const m = (getComputedStyle(sh).backgroundColor || "").match(/rgba?\\(([^)]+)\\)/);
              if (!m) return 0;
              const p = m[1].split(",").map(s => Number(s.trim()));
              return p.length >= 4 ? p[3] : 1;
            })(),
            outerWrapperBorderWidth: (() => {
              const sh = document.querySelector(".proto-shell");
              return sh ? getComputedStyle(sh).borderTopWidth : "0px";
            })(),
            hasSearchInput: !!input,
            searchInputFontSize: input ? getComputedStyle(input).fontSize : "",
            mascotSrc: mascotImg ? (mascotImg.getAttribute("data-asset") || mascotImg.getAttribute("src") || "") : "",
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
            hasWebGLGlassCanvas: !!document.querySelector(".kooro-liquid-glass-canvas"),
            brokenImageURLs: Array.from(document.querySelectorAll("img"))
              .filter(img => !img.complete || img.naturalWidth <= 0)
              .map(img => img.getAttribute("src") || img.getAttribute("alt") || "img"),
            idleTrayText: idleTray ? (idleTray.textContent || "") : "",
            appDotBg: (() => {
              const dot = document.querySelector(".k-app-dot");
              return dot ? getComputedStyle(dot).backgroundColor : "";
            })(),
            followupBorderTopWidth: followup ? getComputedStyle(followup).borderTopWidth : "0px",
            stageFooterBorderTopWidth: footer ? getComputedStyle(footer).borderTopWidth : "0px",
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

        // G-16.A / G-25.A1: Single-sheet L1 glass (when WebGL canvas owns glass, DOM shell must stay transparent & borderless; legacy CSS fallback uses smoked slate 0.42..0.84 + 1px rim)
        if dom.hasLauncher {
            if dom.hasWebGLGlassCanvas {
                let bgAlpha = parseCSSRGBA(dom.launcherBg)?.a ?? 0
                let borderPx = Double(dom.launcherBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
                if bgAlpha > 0.04 {
                    failures.append("[\(contextName)] G-25.A1 .kooro-launcher stacks opaque/translucent CSS background '\(dom.launcherBg)' on top of WebGL glass causing dead charcoal interior; must use transparent DOM shell over single-sheet L1 WebGL glass")
                }
                if borderPx > 0.25 {
                    failures.append("[\(contextName)] G-25.A1 .kooro-launcher stacks CSS border '\(dom.launcherBorderTopWidth)' on top of WebGL Fresnel rim causing double-rim milky halo")
                }
                if dom.launcherBoxShadow != "none" && !dom.launcherBoxShadow.isEmpty {
                    failures.append("[\(contextName)] G-25.A1 .kooro-launcher stacks CSS box-shadow ('\(dom.launcherBoxShadow)') over WebGL exterior shadow")
                }
            } else {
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
                if dom.hasIdleTray {
                    failures.append("[\(contextName)] G-16.A / G-22.A1 Liquid Glass prototype must render optical GLSL glass via '.kooro-liquid-glass-canvas'")
                }
                let borderPx = Double(dom.launcherBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
                let borderAlpha = parseCSSRGBA(dom.launcherBorderTopColor)?.a ?? 0
                if borderPx < 0.9 || borderPx > 1.6 || borderAlpha < 0.12 {
                    failures.append("[\(contextName)] G-16.A .kooro-launcher must render 1px specular glass rim (got width='\(dom.launcherBorderTopWidth)' color='\(dom.launcherBorderTopColor)')")
                }
            }
            if !dom.brokenImageURLs.isEmpty {
                failures.append("[\(contextName)] G-22.B Broken <img> icons found (naturalWidth == 0, produces blue [?] boxes): \(dom.brokenImageURLs)")
            }
            if dom.hasIdleTray {
                for reqRow in ["剪贴板历史", "窗口管理", "开始会议录音", "私人助理驾驶舱"] where !dom.idleTrayText.contains(reqRow) {
                    failures.append("[\(contextName)] G-22.B Idle tray missing authentic Kooro row '\(reqRow)' matching RootLauncherView")
                }
                if !dom.appDotBg.isEmpty, let dotRGBA = parseCSSRGBA(dom.appDotBg) {
                    if dotRGBA.g <= dotRGBA.r + 40 || dotRGBA.g <= dotRGBA.b + 20 {
                        failures.append("[\(contextName)] G-22.B Running app indicator .k-app-dot must be green (#32D74B), got '\(dom.appDotBg)'")
                    }
                }
                let fBorder = Double(dom.stageFooterBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
                if fBorder < 0.8 {
                    failures.append("[\(contextName)] G-22.B .kooro-stage-footer must render 1px top hairline matching StageKeycapFooterBar (got '\(dom.stageFooterBorderTopWidth)')")
                }
            }
            let cBorder = Double(dom.followupBorderTopWidth.replacingOccurrences(of: "px", with: "")) ?? 0
            if dom.hasFollowupComposer && cBorder < 0.8 {
                failures.append("[\(contextName)] G-22.B .k-followup-composer must render 1px top hairline (got '\(dom.followupBorderTopWidth)')")
            }
            if dom.hasControlsBeforeStage {
                failures.append("[\(contextName)] G-25.C .proto-controls deck must sit cleanly below hero .proto-stage instead of crowding top")
            }
            let shBorderPx = Double(dom.outerWrapperBorderWidth.replacingOccurrences(of: "px", with: "")) ?? 0
            if dom.outerWrapperBgAlpha > 0.02 || shBorderPx > 0.25 {
                failures.append("[\(contextName)] G-25.C Outer .proto-shell must stay transparent & borderless for Acky html_render (bgAlpha=\(dom.outerWrapperBgAlpha), border=\(dom.outerWrapperBorderWidth))")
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

        // Check G-22 & G-23: WebGL Optical Liquid Glass Shader + Real WKWebView.takeSnapshot Pixel Audit + Mascot Reference Parity
        if dom.hasIdleTray && dom.hasWebGLGlassCanvas {
            _ = try await evalString(webView: webView, script: "window.__KOORO_FLOW__.seek(0, 560); 'ok'")
            try? await Task.sleep(for: .milliseconds(45))
            let diagJSON = try await evalString(webView: webView, script: "JSON.stringify(window.__KOORO_GLASS_DIAG__ || null)")
            if diagJSON == "null" || diagJSON.isEmpty {
                failures.append("[\(contextName)] G-22.A1 Missing runtime WebGL shader diagnostics window.__KOORO_GLASS_DIAG__")
            } else if let diag = try? JSONDecoder().decode(WebGLGlassDiag.self, from: Data(diagJSON.utf8)) {
                if !diag.webglActive || !diag.shaderCompiled {
                    failures.append("[\(contextName)] G-22.A1 WebGL Liquid Glass shader failed to initialize/compile in WKWebView")
                }
                if !diag.hasSnellRefraction || !diag.hasChromaticDispersion || !diag.hasFrostedBlur || !diag.hasFresnelRim {
                    failures.append("[\(contextName)] G-22.A1 WebGL shader missing physical optical pass (snell=\(diag.hasSnellRefraction), disp=\(diag.hasChromaticDispersion), blur=\(diag.hasFrostedBlur), fresnel=\(diag.hasFresnelRim))")
                }
                if diag.bevelWidthPx < 4.0 || diag.bevelWidthPx > 8.5 {
                    failures.append("[\(contextName)] G-25.A2 Liquid Glass precision meniscus bevelWidthPx \(diag.bevelWidthPx) outside 4..8.5px (wide 10..18px rim produces milky fog vs macOS 26 .glassEffect(.regular))")
                }
            } else {
                failures.append("[\(contextName)] G-22.A1 Malformed window.__KOORO_GLASS_DIAG__ payload: \(diagJSON)")
            }

            let pixelFailures = try await auditLiveRenderedPixels(
                webView: webView,
                contextName: contextName,
                enforceGate23ExteriorAndMascotRef: true
            )
            failures.append(contentsOf: pixelFailures)
        } else if dom.hasIdleTray && (html.contains("backdrop-filter: url(#") || html.contains("<feTurbulence")) {
            let pixelFailures = try await auditLiveRenderedPixels(
                webView: webView,
                contextName: contextName,
                enforceGate23ExteriorAndMascotRef: false
            )
            failures.append(contentsOf: pixelFailures)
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
              let mascotDarkEyePixels = 0;
              let maxVisibleMascots = 0;
              let sawPreTokenGrokLoader = false;
              const grokOpacities = new Set();
              const grokYOffsets = new Set();
              let sawGrokLoaderWhenSettled = false;
              const morphHeights = new Set();
              let sawStreamingPhase = false;
              const streamLens = [];
              let sawCaretHiddenWhenSettled = false;
              let badSpatialOrderFrames = 0;
              let inconsistentCitationKeycapFrames = 0;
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

              for (let t = 0, stepIdx = 0; t <= duration; t += dt, stepIdx++) {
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
                  const sampleMascotPixels = (stepIdx % 6 === 0) || (qTxt.length >= 1 && qTxt.length <= 3 && maxNonTransparent === 0);
                  launcher.querySelectorAll(".kooro-mascot-canvas").forEach(cvs => {
                    if (vis(cvs)) {
                      visibleMascotCount++;
                      if (sampleMascotPixels) {
                        const ctx = cvs.getContext("2d");
                        if (ctx) {
                          const d = ctx.getImageData(0, 0, cvs.width, cvs.height).data;
                          let cnt = 0;
                          let eyes = 0;
                          for (let i = 0; i < d.length; i += 4) {
                            if (d[i + 3] > 180) {
                              cnt++;
                              if (d[i] < 54 && d[i + 1] < 54 && d[i + 2] < 54) eyes++;
                            }
                          }
                          maxNonTransparent = Math.max(maxNonTransparent, cnt);
                          if (eyes > 0) mascotDarkEyePixels = Math.max(mascotDarkEyePixels, eyes);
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
                          const loaderRect = visibleLoaders[0].getBoundingClientRect();
                          const n0Rect = firstNodes[0].getBoundingClientRect();
                          const trStr = getComputedStyle(firstNodes[0]).transform || "";
                          const mTr = trStr.match(/matrix\\(([^)]+)\\)/);
                          const ty = mTr ? Number(mTr[1].split(",")[5] || 0) : 0;
                          const relY = n0Rect.top - loaderRect.top;
                          grokYOffsets.add(Math.round((Math.abs(ty) > 0.05 ? ty : relY) * 10));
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

                    // Gate G-22.B: Uniform citation keycaps (never hide ⌘1 while showing ⌘2 in the same citation row)
                    fastEl.querySelectorAll(".k-citations").forEach(row => {
                      if (!vis(row)) return;
                      const pills = Array.from(row.querySelectorAll(".k-cite-pill")).filter(vis);
                      if (pills.length >= 2) {
                        const states = pills.map(p => {
                          const k = p.querySelector(".k-keycap-badge");
                          return Boolean(k && vis(k));
                        });
                        if (new Set(states).size > 1) {
                          inconsistentCitationKeycapFrames++;
                        }
                      }
                    });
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
                mascotDarkEyePixels,
                maxVisibleMascots,
                sawPreTokenGrokLoader,
                grokNodeOpacityLevels: grokOpacities.size,
                grokNodeYOffsetLevels: grokYOffsets.size,
                sawGrokLoaderWhenSettled,
                fastMorphHeightLevels: morphHeights.size,
                sawStreamingPhase,
                streamCharCounts: streamLens,
                sawCaretHiddenWhenSettled,
                badSpatialOrderFrames,
                inconsistentCitationKeycapFrames,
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
            if dom.hasMascotCanvas && dom.hasIdleTray && sc.expectsTypedQuery == true && sweep.mascotDarkEyePixels < 24 {
                failures.append("[\(contextName)] G-22.C Scenario[\(scIdx)] .kooro-mascot-canvas dark eye pixel mass \(sweep.mascotDarkEyePixels) < 24; capsule eyes crushed or missing")
            }
            if sweep.inconsistentCitationKeycapFrames > 0 {
                failures.append("[\(contextName)] G-22.B Scenario[\(scIdx)] '\(sc.id)' showed inconsistent per-row citation keycaps across \(sweep.inconsistentCitationKeycapFrames) frames (never orphan ⌘2 without ⌘1)")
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
                if dom.hasIdleTray && dom.hasWebGLGlassCanvas && sweep.grokNodeYOffsetLevels < 3 {
                    failures.append("[\(contextName)] G-23.C Scenario[\(scIdx)] '\(sc.id)' 4-node Grok loader must animate vertical sine wave motion (>= 3 distinct Y offsets, got \(sweep.grokNodeYOffsetLevels); static aligned dots forbidden)")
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

        if dom.hasIdleTray && dom.hasWebGLGlassCanvas {
            let anatomyFailures = try await auditNativeComponentAnatomy(webView: webView, spec: spec, contextName: contextName)
            failures.append(contentsOf: anatomyFailures)
            let responsiveFailures = try await auditResponsiveViewportAndLayout(webView: webView, contextName: contextName)
            failures.append(contentsOf: responsiveFailures)
        }

        if let dumpDir = ProcessInfo.processInfo.environment["KOORO_DUMP_PROTO_FRAMES"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !dumpDir.isEmpty
        {
            try await dumpPrototypeFrames(webView: webView, spec: spec, outputDir: dumpDir)
        }

        return failures
    }

    private static func resolveMascotRestingReferenceURL(filePath: String = #filePath) -> URL {
        let repoRoot = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let privateRef = repoRoot.appendingPathComponent(".private/mascot_resting.png")
        if FileManager.default.fileExists(atPath: privateRef.path) {
            return privateRef
        }
        return repoRoot.appendingPathComponent("Assets/mascot_resting.png")
    }

    private static func loadRGBA72x72Pixels(from fileURL: URL) -> [UInt8]? {
        guard let image = NSImage(contentsOf: fileURL),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let cs = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let width = 72
        let height = 72
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Unpremultiply RGB for exact Canvas 2D getImageData parity
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let a = Int(pixels[idx + 3])
            if a > 0 && a < 255 {
                pixels[idx] = UInt8(min(255, (Int(pixels[idx]) * 255) / a))
                pixels[idx + 1] = UInt8(min(255, (Int(pixels[idx + 1]) * 255) / a))
                pixels[idx + 2] = UInt8(min(255, (Int(pixels[idx + 2]) * 255) / a))
            }
        }
        return pixels
    }

    private static func auditLiveRenderedPixels(
        webView: WKWebView,
        contextName: String,
        enforceGate23ExteriorAndMascotRef: Bool
    ) async throws -> [String] {
        var failures: [String] = []
        let rectsJSON = try await evalString(webView: webView, script: """
        (() => {
          window.__KOORO_FLOW__.seek(0, 560);
          const l = document.querySelector(".kooro-launcher");
          const r1 = document.querySelector(".k-well-row1");
          const ph = document.getElementById("kPlaceholder");
          const clip = document.querySelector(".kooro-clipboard-pill");
          const glCanvas = document.querySelector(".kooro-liquid-glass-canvas");
          if (!l || !r1) return "null";
          const lr = l.getBoundingClientRect();
          const r1r = r1.getBoundingClientRect();
          const phr = ph ? ph.getBoundingClientRect() : null;
          const clipr = clip ? clip.getBoundingClientRect() : null;
          const stR = glCanvas ? glCanvas.getBoundingClientRect() : { left: 0, top: 0, width: window.innerWidth, height: window.innerHeight };
          const leftBound = Math.max(lr.left + 128, phr ? phr.right + 16 : lr.left + 128);
          const rightBound = Math.min(lr.right - 20, (clipr && clipr.width > 0) ? clipr.left - 14 : lr.right - 20);
          const w = Math.max(24, rightBound - leftBound);
          return JSON.stringify({
            launcherLeft: lr.left,
            launcherTop: lr.top,
            launcherWidth: lr.width,
            launcherHeight: lr.height,
            emptyPatchLeft: leftBound,
            emptyPatchTop: r1r.top + 3,
            emptyPatchWidth: w,
            emptyPatchHeight: Math.max(12, r1r.height - 6),
            stageLeft: stR.left,
            stageTop: stR.top,
            stageWidth: stR.width,
            stageHeight: stR.height
          });
        })()
        """)
        guard rectsJSON != "null",
              let rects = try? JSONDecoder().decode(GlassProbeRects.self, from: Data(rectsJSON.utf8)),
              rects.launcherWidth > 100
        else {
            return ["[\(contextName)] G-22.A2 Failed to resolve .kooro-launcher bounds for live WKWebView pixel audit"]
        }

        try? await Task.sleep(for: .milliseconds(45))
        let image: NSImage = try await withCheckedThrowingContinuation { cont in
            webView.takeSnapshot(with: nil) { img, err in
                if let img {
                    cont.resume(returning: img)
                } else {
                    cont.resume(throwing: err ?? NSError(domain: "PrototypeFidelityValidator", code: 2))
                }
            }
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              webView.bounds.width > 0,
              webView.bounds.height > 0
        else {
            return ["[\(contextName)] G-22.A2 Failed to capture NSBitmapImageRep from WKWebView.takeSnapshot"]
        }

        let scaleX = Double(rep.pixelsWide) / Double(webView.bounds.width)
        let scaleY = Double(rep.pixelsHigh) / Double(webView.bounds.height)

        func srgbAt(cssX: Double, cssY: Double) -> (r: Double, g: Double, b: Double, luma: Double)? {
            let px = max(0, min(rep.pixelsWide - 1, Int(floor(cssX * scaleX))))
            let py = max(0, min(rep.pixelsHigh - 1, Int(floor(cssY * scaleY))))
            guard let color = rep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { return nil }
            let r = Double(color.redComponent) * 255.0
            let g = Double(color.greenComponent) * 255.0
            let b = Double(color.blueComponent) * 255.0
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            return (r, g, b, luma)
        }

        // Sample empty unobstructed glass interior strip across Search Well Row 1
        let sampleY = rects.emptyPatchTop + rects.emptyPatchHeight * 0.5
        let stepCount = 16
        var samples: [(r: Double, g: Double, b: Double, luma: Double)] = []
        for idx in 0..<stepCount {
            let frac = Double(idx) / Double(max(1, stepCount - 1))
            let sx = rects.emptyPatchLeft + frac * min(120.0, rects.emptyPatchWidth)
            if let px = srgbAt(cssX: sx, cssY: sampleY) {
                samples.append(px)
            }
        }
        if !samples.isEmpty {
            let avgR = samples.map(\.r).reduce(0, +) / Double(samples.count)
            let avgG = samples.map(\.g).reduce(0, +) / Double(samples.count)
            let avgB = samples.map(\.b).reduce(0, +) / Double(samples.count)
            let avgLuma = samples.map(\.luma).reduce(0, +) / Double(samples.count)
            let chromaSkew = max(abs(avgB - avgR), abs(avgG - avgR))
            var maxDelta: Double = 0
            for pair in zip(samples, samples.dropFirst()) {
                maxDelta = max(maxDelta, abs(pair.0.luma - pair.1.luma))
            }

            if chromaSkew > 20.0 || abs(avgB - avgR) > 18.0 {
                failures.append(String(format: "[\(contextName)] G-22.A2 Rendered WKWebView glass interior shows non-neutral purple/chroma wash RGB=(%.0f,%.0f,%.0f)", avgR, avgG, avgB))
            }
            if avgLuma < 10.0 || avgLuma > 62.0 {
                failures.append(String(format: "[\(contextName)] G-22.A2 Rendered WKWebView glass interior luma %.1f outside neutral dark smoked glass range 10..62", avgLuma))
            }
            if maxDelta > 18.0 {
                failures.append(String(format: "[\(contextName)] G-22.A2 Rendered WKWebView glass shows sharp background text bleed-through (maxNeighborLumaDelta=%.1f > 18)", maxDelta))
            }

            // G-25.A2 + G-26.A1: Precision macOS 26 .glassEffect(.regular) optical rim & inner decay check
            // Matches measured real Kooro app in steps/9664/media_0.png Left:
            // Top rim ~95 luma (+63.7 over core), crisp 1..2px jewel hairline with zero 5.5..14px milky fog halo
            let midX = rects.emptyPatchLeft + min(60.0, rects.emptyPatchWidth * 0.5)
            var rimPeak: Double = 0
            var topCoreVals: [Double] = []
            var topInnerVals: [Double] = []
            for dy in stride(from: 1.0, through: 19.0, by: 0.5) {
                if let c = srgbAt(cssX: midX, cssY: rects.launcherTop + dy) {
                    if dy <= 3.5 { rimPeak = max(rimPeak, c.luma) }
                    if dy >= 5.5 && dy <= 14.0 { topInnerVals.append(c.luma) }
                    if dy >= 15.0 { topCoreVals.append(c.luma) }
                }
            }
            let coreLuma = topCoreVals.isEmpty ? (samples.map(\.luma).reduce(0, +) / Double(max(1, samples.count))) : (topCoreVals.reduce(0, +) / Double(topCoreVals.count))
            if (rimPeak - coreLuma) < 24.0 {
                failures.append(String(format: "[\(contextName)] G-22.A2 / G-26.A1 Rendered WKWebView top bevel lacks crisp jewel Fresnel specular rim (rimPeak=%.1f, core=%.1f, delta=%.1f < 24.0)", rimPeak, coreLuma, rimPeak - coreLuma))
            }
            if rimPeak > 106.0 || (rimPeak - coreLuma) > 72.0 {
                failures.append(String(format: "[\(contextName)] G-25.A2 Top specular rim is over-blown thick bright border (rimPeak=%.1f, core=%.1f); macOS 26 .glassEffect(.regular) rim must stay delicate <= 106 luma", rimPeak, coreLuma))
            }
            let topHaloElev = (topInnerVals.max() ?? coreLuma) - coreLuma
            if topHaloElev > 9.5 {
                failures.append(String(format: "[\(contextName)] G-25.A2 Top edge has milky/foggy inner halo band at 5.5..14px (elev=%.1f > 9.5); specular catch must settle within <= 4px", topHaloElev))
            }
        }

        if enforceGate23ExteriorAndMascotRef {
            // G-23.A1: Exterior desktop backdrop MUST have visible structured light/menu bar contrast (rejects pitch-black void gaming!)
            var extSamples: [Double] = []
            if rects.launcherTop > rects.stageTop + 18.0 {
                let topY = rects.stageTop + 10.0
                for x in stride(from: rects.stageLeft + 24.0, through: rects.stageLeft + rects.stageWidth - 24.0, by: 22.0) {
                    if let c = srgbAt(cssX: x, cssY: topY) { extSamples.append(c.luma) }
                }
            }
            let leftMargin = rects.launcherLeft - rects.stageLeft
            if leftMargin >= 18.0 {
                let lx = rects.stageLeft + leftMargin * 0.5
                for y in stride(from: rects.launcherTop + 16.0, through: min(rects.stageTop + rects.stageHeight - 12.0, rects.launcherTop + 340.0), by: 22.0) {
                    if let c = srgbAt(cssX: lx, cssY: y) { extSamples.append(c.luma) }
                }
            }
            let rightEdge = rects.launcherLeft + rects.launcherWidth
            let rightMargin = (rects.stageLeft + rects.stageWidth) - rightEdge
            if rightMargin >= 18.0 {
                let rx = rightEdge + rightMargin * 0.5
                for y in stride(from: rects.launcherTop + 16.0, through: min(rects.stageTop + rects.stageHeight - 12.0, rects.launcherTop + 340.0), by: 22.0) {
                    if let c = srgbAt(cssX: rx, cssY: y) { extSamples.append(c.luma) }
                }
            }
            if extSamples.count < 10 {
                failures.append("[\(contextName)] G-23.A1 Insufficient exterior desktop pixels around .kooro-launcher (\(extSamples.count) samples) to verify Liquid Glass refraction")
            } else {
                let extMin = extSamples.min() ?? 0
                let extMax = extSamples.max() ?? 0
                let extRange = extMax - extMin
                if extRange < 24.0 || extMax < 34.0 {
                    failures.append(String(format: "[\(contextName)] G-23.A1 Exterior desktop behind Liquid Glass is pitch-black/flat (extLuma=%.1f..%.1f, range=%.1f); visible macOS wallpaper/menu bar/window edges required", extMin, extMax, extRange))
                }
            }

            // G-23.A2 + G-25.A2: Side bevel Fresnel rim peak & crisp decay (no 14px milky fog band)
            let bevelY = rects.launcherTop + 88.0
            var leftBevelLumas: [Double] = []
            var rightBevelLumas: [Double] = []
            for dx in stride(from: 1.0, through: 15.0, by: 1.5) {
                if let cL = srgbAt(cssX: rects.launcherLeft + dx, cssY: bevelY) { leftBevelLumas.append(cL.luma) }
                if let cR = srgbAt(cssX: rects.launcherLeft + rects.launcherWidth - dx, cssY: bevelY) { rightBevelLumas.append(cR.luma) }
            }
            let leftSpan = (leftBevelLumas.max() ?? 0) - (leftBevelLumas.min() ?? 0)
            let rightSpan = (rightBevelLumas.max() ?? 0) - (rightBevelLumas.min() ?? 0)
            if max(leftSpan, rightSpan) < 6.0 {
                failures.append(String(format: "[\(contextName)] G-23.A2 Side meniscus bevel lacks optical Fresnel/refraction curve (leftSpan=%.1f, rightSpan=%.1f)", leftSpan, rightSpan))
            }

            // G-25.A2 Unobstructed 1-char emptyMatch glass field audit (y = launcherTop + 210 across full width, plus bottom/side rims & deep blur transmittance)
            let oneCharMsStr = try await evalString(webView: webView, script: """
            (() => {
              const spec = window.__KOORO_FLOW__.getSpec();
              const sc0 = spec.scenarios[0];
              const inPh = sc0.phases.find(p => p.name === "input");
              const qEl = document.querySelector(".kooro-search-input");
              if (!inPh || !qEl) return "-1";
              for (let t = inPh.startMs; t <= inPh.endMs; t += 45) {
                window.__KOORO_FLOW__.seek(0, t);
                if ((qEl.textContent || "").length === 1) return String(t);
              }
              return "-1";
            })()
            """)
            if let oneCharMs = Double(oneCharMsStr), oneCharMs >= 0 {
                _ = try await evalString(webView: webView, script: "window.__KOORO_FLOW__.seek(0, \(oneCharMs)); 'ok'")
                try? await Task.sleep(for: .milliseconds(45))
                let emptyImg: NSImage = try await withCheckedThrowingContinuation { cont in
                    webView.takeSnapshot(with: nil) { img, err in
                        if let img { cont.resume(returning: img) } else { cont.resume(throwing: err ?? NSError(domain: "PrototypeFidelityValidator", code: 2)) }
                    }
                }
                if let eTiff = emptyImg.tiffRepresentation, let eRep = NSBitmapImageRep(data: eTiff) {
                    let eScaleX = Double(eRep.pixelsWide) / Double(webView.bounds.width)
                    let eScaleY = Double(eRep.pixelsHigh) / Double(webView.bounds.height)
                    func eSrgbAt(cssX: Double, cssY: Double) -> (r: Double, g: Double, b: Double, luma: Double)? {
                        let px = max(0, min(eRep.pixelsWide - 1, Int(floor(cssX * eScaleX))))
                        let py = max(0, min(eRep.pixelsHigh - 1, Int(floor(cssY * eScaleY))))
                        guard let color = eRep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) else { return nil }
                        let r = Double(color.redComponent) * 255.0
                        let g = Double(color.greenComponent) * 255.0
                        let b = Double(color.blueComponent) * 255.0
                        return (r, g, b, 0.2126 * r + 0.7152 * g + 0.0722 * b)
                    }

                    // Bottom rim peak & decay at unobstructed center X (strictly inside d < 0: dy in -3.5...-1.0)
                    let botX = rects.launcherLeft + rects.launcherWidth * 0.5
                    let botY = rects.launcherTop + rects.launcherHeight
                    var botPeak: Double = 0
                    var botCore: [Double] = []
                    var botInner: [Double] = []
                    for dy in stride(from: -19.0, through: -1.0, by: 0.5) {
                        if let c = eSrgbAt(cssX: botX, cssY: botY + dy) {
                            if dy >= -3.5 { botPeak = max(botPeak, c.luma) }
                            if dy >= -14.0 && dy <= -5.5 { botInner.append(c.luma) }
                            if dy <= -15.0 { botCore.append(c.luma) }
                        }
                    }
                    let botCoreAvg = botCore.isEmpty ? 30.0 : botCore.reduce(0, +) / Double(botCore.count)
                    let botHaloElev = (botInner.max() ?? botCoreAvg) - botCoreAvg
                    if botPeak < 48.0 || (botPeak - botCoreAvg) < 18.0 {
                        failures.append(String(format: "[\(contextName)] G-26.A1 Bottom specular rim is dull/invisible (botPeak=%.1f, core=%.1f, delta=%.1f); real Kooro.app has crisp ~75..84 luma (+45) bottom catchlight", botPeak, botCoreAvg, botPeak - botCoreAvg))
                    }
                    if botPeak > 96.0 {
                        failures.append(String(format: "[\(contextName)] G-25.A2 Bottom specular rim is over-blown bright white (botPeak=%.1f > 96.0); real Kooro bottom rim stays subtle (~50..84 luma)", botPeak))
                    }
                    if botHaloElev > 9.5 {
                        failures.append(String(format: "[\(contextName)] G-25.A2 Bottom edge shows milky inner halo band at 5.5..14px (elev=%.1f > 9.5)", botHaloElev))
                    }

                    // Left/Right side unobstructed rim peak & inner halo decay at y = launcherTop + 210 (strictly inside dx in 1.0...3.5)
                    let clearY = rects.launcherTop + 210.0
                    var lPeak: Double = 0, rPeak: Double = 0
                    var lCore: [Double] = [], rCore: [Double] = []
                    var lInner: [Double] = [], rInner: [Double] = []
                    for dx in stride(from: 1.0, through: 19.0, by: 0.5) {
                        if let cL = eSrgbAt(cssX: rects.launcherLeft + dx, cssY: clearY) {
                            if dx <= 3.5 { lPeak = max(lPeak, cL.luma) }
                            if dx >= 5.5 && dx <= 14.0 { lInner.append(cL.luma) }
                            if dx >= 15.0 { lCore.append(cL.luma) }
                        }
                        if let cR = eSrgbAt(cssX: rects.launcherLeft + rects.launcherWidth - dx, cssY: clearY) {
                            if dx <= 3.5 { rPeak = max(rPeak, cR.luma) }
                            if dx >= 5.5 && dx <= 14.0 { rInner.append(cR.luma) }
                            if dx >= 15.0 { rCore.append(cR.luma) }
                        }
                    }
                    let lCoreAvg = lCore.isEmpty ? 30.0 : lCore.reduce(0, +) / Double(lCore.count)
                    let rCoreAvg = rCore.isEmpty ? 30.0 : rCore.reduce(0, +) / Double(rCore.count)
                    let sideHaloMax = max((lInner.max() ?? lCoreAvg) - lCoreAvg, (rInner.max() ?? rCoreAvg) - rCoreAvg)
                    if (lPeak - lCoreAvg) < 14.0 || (rPeak - rCoreAvg) < 14.0 {
                        failures.append(String(format: "[\(contextName)] G-26.A1 Left/right side specular rim too dull (leftDelta=%.1f, rightDelta=%.1f; require >= 14.0)", lPeak - lCoreAvg, rPeak - rCoreAvg))
                    }
                    if max(lPeak, rPeak) > 98.0 {
                        failures.append(String(format: "[\(contextName)] G-25.A2 Left/right side rim is over-blown bright outline (leftPeak=%.1f, rightPeak=%.1f > 98.0)", lPeak, rPeak))
                    }
                    if sideHaloMax > 9.5 {
                        failures.append(String(format: "[\(contextName)] G-25.A2 Left/right edge shows 14px milky inner halo band (elev=%.1f > 9.5)", sideHaloMax))
                    }

                    // G-26.A2 Full-width unobstructed sigma~=14px frosted glass audit at 2px resolution:
                    // Bans both unblurred sharp text edges (2px step > 4.5) AND sigma=85px opaque flat soup (lSpan < 11, rbSpan < 14, local36Span < 4.5)
                    var fineSamples: [(r: Double, g: Double, b: Double, luma: Double)] = []
                    for sx in stride(from: rects.launcherLeft + 20.0, through: rects.launcherLeft + rects.launcherWidth - 20.0, by: 2.0) {
                        if let c = eSrgbAt(cssX: sx, cssY: clearY) { fineSamples.append(c) }
                    }
                    if fineSamples.count >= 40 {
                        var max2pxStep: Double = 0
                        for (a, b) in zip(fineSamples, fineSamples.dropFirst()) {
                            max2pxStep = max(max2pxStep, abs(a.luma - b.luma))
                        }
                        let avgFieldLuma = fineSamples.map(\.luma).reduce(0, +) / Double(fineSamples.count)
                        let lSpan = (fineSamples.map(\.luma).max() ?? 0) - (fineSamples.map(\.luma).min() ?? 0)
                        let rbDiffs = fineSamples.map { $0.r - $0.b }
                        let hueShiftSpan = (rbDiffs.max() ?? 0) - (rbDiffs.min() ?? 0)
                        var maxLocal36pxSpan: Double = 0
                        let winLen = 18
                        if fineSamples.count >= winLen {
                            for startIdx in 0...(fineSamples.count - winLen) {
                                let window = fineSamples[startIdx..<(startIdx + winLen)].map(\.luma)
                                maxLocal36pxSpan = max(maxLocal36pxSpan, (window.max() ?? 0) - (window.min() ?? 0))
                            }
                        }
                        if max2pxStep > 4.5 {
                            failures.append(String(format: "[\(contextName)] G-25.A2 / G-26.A2 Unobstructed glass interior shows unblurred background edges (max2pxStep=%.1f > 4.5); strengthen Gaussian blur", max2pxStep))
                        }
                        if avgFieldLuma < 16.0 || avgFieldLuma > 52.0 {
                            failures.append(String(format: "[\(contextName)] G-25.A2 Unobstructed glass interior luma %.1f outside 16..52 smoked dark glass target", avgFieldLuma))
                        }
                        if lSpan < 11.0 || hueShiftSpan < 14.0 || maxLocal36pxSpan < 4.5 {
                            failures.append(String(format: "[\(contextName)] G-26.A2 Glass interior is flat/opaque over-blurred soup (lumaSpan=%.1f < 11, rbHueSpan=%.1f < 14, local36pxSpan=%.1f < 4.5); calibrate sigma~=14px & chroma preservation to match real Kooro.app", lSpan, hueShiftSpan, maxLocal36pxSpan))
                        }
                    }

                    // Top-left unobstructed glass check at 2px resolution below hairline (y = launcherTop + 148)
                    var tlSamples: [Double] = []
                    for sx in stride(from: rects.launcherLeft + 18.0, through: rects.launcherLeft + 130.0, by: 2.0) {
                        if let c = eSrgbAt(cssX: sx, cssY: rects.launcherTop + 148.0) { tlSamples.append(c.luma) }
                    }
                    let tlMax2pxStep = zip(tlSamples, tlSamples.dropFirst()).map { abs($0.0 - $0.1) }.max() ?? 0
                    if tlMax2pxStep > 4.5 {
                        failures.append(String(format: "[\(contextName)] G-25.A2 Top-left glass corner shows unblurred background window text bleed (max2pxStep=%.1f > 4.5)", tlMax2pxStep))
                    }
                }
            }

            // G-23.B: Direct pixel parity check of .kooro-mascot-canvas against canonical .private/mascot_resting.png
            let refURL = resolveMascotRestingReferenceURL()
            if FileManager.default.fileExists(atPath: refURL.path), let refPixels = loadRGBA72x72Pixels(from: refURL) {
                let mascotJSON = try await evalString(webView: webView, script: """
                (() => {
                  window.__KOORO_FLOW__.seek(0, 560);
                  const cvs = document.querySelector(".kooro-search-well .kooro-mascot-canvas");
                  if (!cvs) return "";
                  const ctx = cvs.getContext("2d");
                  if (!ctx || cvs.width <= 0 || cvs.height <= 0) return "";
                  const u8 = ctx.getImageData(0, 0, cvs.width, cvs.height).data;
                  let bin = "";
                  for (let i = 0; i < u8.length; i++) bin += String.fromCharCode(u8[i]);
                  return JSON.stringify({ w: cvs.width, h: cvs.height, b64: btoa(bin) });
                })()
                """)
                if let payload = try? JSONDecoder().decode(MascotPixelPayload.self, from: Data(mascotJSON.utf8)),
                   let actData = Data(base64Encoded: payload.b64),
                   payload.w == 72,
                   payload.h == 72,
                   actData.count == 72 * 72 * 4
                {
                    let actPixels = [UInt8](actData)
                    var intersection = 0
                    var union = 0
                    var rgbDiffSum = 0.0
                    var rgbCount = 0
                    var bottomRowOpaque = 0
                    for y in 0..<72 {
                        for x in 0..<72 {
                            let idx = (y * 72 + x) * 4
                            let refOpaque = refPixels[idx + 3] >= 140
                            let actOpaque = actPixels[idx + 3] >= 140
                            if refOpaque && actOpaque { intersection += 1 }
                            if refOpaque || actOpaque { union += 1 }
                            if y == 71 && actOpaque { bottomRowOpaque += 1 }
                            if refPixels[idx + 3] >= 180 && actPixels[idx + 3] >= 180 {
                                let dr = abs(Int(refPixels[idx]) - Int(actPixels[idx]))
                                let dg = abs(Int(refPixels[idx + 1]) - Int(actPixels[idx + 1]))
                                let db = abs(Int(refPixels[idx + 2]) - Int(actPixels[idx + 2]))
                                rgbDiffSum += Double(dr + dg + db)
                                rgbCount += 1
                            }
                        }
                    }
                    let iou = Double(intersection) / Double(max(1, union))
                    let mae = rgbCount > 0 ? (rgbDiffSum / Double(rgbCount) / 3.0) : 255.0
                    if bottomRowOpaque > 0 {
                        failures.append("[\(contextName)] G-23.B Mascot canvas clips against bottom boundary (bottomRowOpaque=\(bottomRowOpaque)); calibrate radius=25.6 inside 72x72")
                    }
                    if iou < 0.86 {
                        failures.append(String(format: "[\(contextName)] G-23.B Mascot canvas silhouette drifted from canonical mascot_resting.png (IoU=%.3f < 0.86; 2D round egg/wrong radius forbidden)", iou))
                    }
                    if mae > 24.0 {
                        failures.append(String(format: "[\(contextName)] G-23.B Mascot canvas RGB MAE %.1f > 24.0 vs mascot_resting.png (check Titanium gradient, dashed seams, & #161817 eyes)", mae))
                    }
                } else {
                    failures.append("[\(contextName)] G-23.B Failed to read 72x72 RGBA pixel buffer from .kooro-search-well .kooro-mascot-canvas")
                }
            }
        }

        return failures
    }

    private static func auditNativeComponentAnatomy(
        webView: WKWebView,
        spec: FlowSpec,
        contextName: String
    ) async throws -> [String] {
        var failures: [String] = []
        guard let sc0 = spec.scenarios.first,
              let inputPhase = sc0.phases.first(where: { $0.name == "input" }),
              let procPhase = sc0.phases.first(where: { $0.name == "process" }),
              let resPhase = sc0.phases.first(where: { $0.name == "result" })
        else { return failures }

        let composeMidT = max(inputPhase.startMs + 100.0, inputPhase.endMs - 450.0)
        let procLoadingT = min(procPhase.endMs - 40.0, procPhase.startMs + 160.0)
        let finalSettledT = max(resPhase.startMs + 300.0, sc0.durationMs - 1100.0)

        let probeJSON = try await evalString(webView: webView, script: """
        (() => {
          const parseRGBA = (s) => {
            const m = (s || "").match(/rgba?\\(([^)]+)\\)/);
            if (!m) return { r: 0, g: 0, b: 0, a: 0 };
            const p = m[1].split(",").map(v => Number(v.trim()));
            return { r: p[0] || 0, g: p[1] || 0, b: p[2] || 0, a: p.length >= 4 ? p[3] : 1 };
          };
          const vis = (el) => {
            if (!el) return false;
            let cur = el;
            while (cur && cur.nodeType === 1) {
              const st = getComputedStyle(cur);
              if (st.display === "none" || Number(st.opacity) <= 0.1) return false;
              cur = cur.parentElement;
            }
            return true;
          };

          // 1. Idle (560ms): inset hairlines, icon-anchored .k-app-dot, styled scrubber
          window.__KOORO_FLOW__.seek(0, 560);
          const launcher = document.querySelector(".kooro-launcher");
          const badHairlineWidths = [];
          if (launcher) {
            launcher.querySelectorAll(".k-divider, .k-hairline").forEach(el => {
              if (vis(el)) {
                const w = el.getBoundingClientRect().width;
                if (w > 544.5) badHairlineWidths.push(Math.round(w));
              }
            });
          }
          const appDots = Array.from(document.querySelectorAll(".k-idle-tray .k-app-dot")).filter(vis);
          const badAppDotOffsets = [];
          appDots.forEach(dot => {
            const row = dot.closest(".k-row, .k-tray-row") || dot.parentElement;
            const icon = row ? row.querySelector(".k-squircle-icon, .k-row-icon") : null;
            if (!icon) {
              badAppDotOffsets.push("missing-icon-sibling");
              return;
            }
            const dr = dot.getBoundingClientRect();
            const ir = icon.getBoundingClientRect();
            if (dr.left > ir.right + 5 || Math.abs(dr.right - ir.right) > 7 || Math.abs(dr.bottom - ir.bottom) > 7) {
              badAppDotOffsets.push("dot(" + Math.round(dr.left) + "," + Math.round(dr.bottom) + ")vsIcon(" + Math.round(ir.right) + "," + Math.round(ir.bottom) + ")");
            }
          });
          let hasUnstyledRangeInput = false;
          document.querySelectorAll('input[type="range"]').forEach(el => {
            const st = getComputedStyle(el);
            const wa = (st.webkitAppearance || "").toLowerCase();
            const ap = (st.appearance || "").toLowerCase();
            if (wa !== "none" && ap !== "none") hasUnstyledRangeInput = true;
          });

          // 2. Compose (composeMidT): single .k-route-track, neutral active pill, sole prominent blue CTA (.k-send-circle)
          window.__KOORO_FLOW__.seek(0, \(composeMidT));
          const track = document.querySelector(".k-route-track");
          const hasRouteTrack = !!(track && vis(track) && track.querySelectorAll(".k-route-opt").length >= 2);
          const trackSt = track ? getComputedStyle(track) : null;
          const routeTrackRadius = trackSt ? (parseFloat(trackSt.borderTopLeftRadius) || 0) : 0;
          const routeTrackAlpha = trackSt ? parseRGBA(trackSt.backgroundColor).a : 0;
          const activeRoute = document.querySelector(".k-route-track .k-route-slider") || document.querySelector(".k-route-opt.active");
          const activeRouteRGBA = activeRoute ? parseRGBA(getComputedStyle(activeRoute).backgroundColor) : { r: 0, g: 0, b: 0, a: 0 };
          const activeRouteBlueDiff = Math.max(Math.abs(activeRouteRGBA.b - activeRouteRGBA.r), Math.abs(activeRouteRGBA.g - activeRouteRGBA.r));

          let prominentBlueControlCount = 0;
          let sendCircleIsSoleBlue = true;
          if (launcher) {
            const seen = new Set();
            launcher.querySelectorAll(".k-route-track, .k-route-opt, .k-route-slider, .k-menu-pill, .k-send-circle, .k-clipboard-pill, button").forEach(el => {
              if (seen.has(el) || !vis(el)) return;
              seen.add(el);
              const c = parseRGBA(getComputedStyle(el).backgroundColor);
              if (c.b - c.r > 55 && c.a > 0.45) {
                prominentBlueControlCount++;
                if (!el.classList.contains("k-send-circle")) sendCircleIsSoleBlue = false;
              }
            });
          }

          // 3. Loading (procLoadingT): exact 4 nodes, node 3 accentSky, footer <kbd> [⌘.] 停止
          window.__KOORO_FLOW__.seek(0, \(procLoadingT));
          const loader = Array.from(document.querySelectorAll(".k-grok-loader")).find(vis) || null;
          const gNodes = loader ? Array.from(loader.querySelectorAll(".k-grok-node")) : [];
          const loadingGrokNodeCount = gNodes.length;
          const n3c = gNodes[3] ? parseRGBA(getComputedStyle(gNodes[3]).backgroundColor) : { r: 0, g: 0, b: 0, a: 0 };
          const n0c = gNodes[0] ? parseRGBA(getComputedStyle(gNodes[0]).backgroundColor) : { r: 0, g: 0, b: 0, a: 0 };
          const footerEl = document.querySelector(".kooro-stage-footer");
          const loadingKbdEls = (footerEl && vis(footerEl)) ? Array.from(footerEl.querySelectorAll("kbd")).filter(vis) : [];
          const loadingFooterKbdTexts = loadingKbdEls.map(k => (k.textContent || "").trim());
          const loadingFooterText = (footerEl && vis(footerEl)) ? (footerEl.textContent || "").trim() : "";

          // 4. Settled (finalSettledT): multi-turn sparkle vs single mascot, capsule citations left keycap, <kbd> footer, inset composer/footer widths
          window.__KOORO_FLOW__.seek(0, \(finalSettledT));
          const settledKbdEls = (footerEl && vis(footerEl)) ? Array.from(footerEl.querySelectorAll("kbd")).filter(vis) : [];
          const settledFooterKbdTexts = settledKbdEls.map(k => (k.textContent || "").trim());
          const settledFooterText = (footerEl && vis(footerEl)) ? (footerEl.textContent || "").trim() : "";
          const badFooterKbdStyles = [];
          settledKbdEls.forEach(k => {
            const st = getComputedStyle(k);
            const r = parseFloat(st.borderTopLeftRadius) || 0;
            const a = parseRGBA(st.backgroundColor).a;
            if (r < 3.5 || r > 7.5 || a < 0.05) {
              badFooterKbdStyles.push((k.textContent || "") + "(r=" + r + ",a=" + a.toFixed(2) + ")");
            }
          });
          const settledFooterWidth = (footerEl && vis(footerEl)) ? footerEl.getBoundingClientRect().width : 0;
          const followEl = document.querySelector(".k-followup-composer");
          const followupWidth = (followEl && vis(followEl)) ? followEl.getBoundingClientRect().width : 0;

          const turns = Array.from(document.querySelectorAll(".k-fast-stage .k-turn")).filter(vis);
          const turn1Sparkle = turns[0] ? turns[0].querySelector(".k-turn-sparkle svg") : null;
          const turn1HasVisibleSparkle = !!(turn1Sparkle && vis(turn1Sparkle));
          const turn1Mascots = turns[0] ? Array.from(turns[0].querySelectorAll(".kooro-mascot-canvas")).filter(vis).length : 0;
          const turn2Mascots = turns[1] ? Array.from(turns[1].querySelectorAll(".kooro-mascot-canvas")).filter(vis).length : 0;

          const cites = Array.from(document.querySelectorAll(".k-fast-stage .k-cite-pill")).filter(vis);
          const badCitationShapes = [];
          cites.forEach((pill, i) => {
            const pst = getComputedStyle(pill);
            const pr = parseFloat(pst.borderTopLeftRadius) || 0;
            if (pr < 11.0) badCitationShapes.push("pill[" + i + "]r=" + pr);
            const kbd = pill.querySelector(".k-keycap-badge");
            const title = pill.querySelector(".k-cite-title, .k-cite-text") || pill.querySelector("span:not(.k-keycap-badge)");
            if (!kbd || !title) {
              badCitationShapes.push("pill[" + i + "]missingKeycapOrTitle");
            } else {
              const kr = kbd.getBoundingClientRect();
              const tr = title.getBoundingClientRect();
              if (kr.right > tr.left + 2.0) badCitationShapes.push("pill[" + i + "]keycapNotLeft");
            }
          });

          const settledBubble = document.querySelector(".k-fast-stage .k-user-bubble");
          const settledBubbleRect = (settledBubble && vis(settledBubble)) ? settledBubble.getBoundingClientRect() : null;
          const settledFooterRect = (footerEl && vis(footerEl)) ? footerEl.getBoundingClientRect() : null;
          const lrSettled = launcher ? launcher.getBoundingClientRect() : null;
          const settledBubbleTopOffset = (settledBubbleRect && lrSettled) ? (settledBubbleRect.top - lrSettled.top) : -1;
          const settledBubbleRightOffset = (settledBubbleRect && lrSettled) ? (lrSettled.right - settledBubbleRect.right) : -1;
          const settledFooterBottomOffset = (settledFooterRect && lrSettled) ? (lrSettled.bottom - settledFooterRect.bottom) : -1;

          const fInput = document.querySelector(".k-followup-input");
          const fPh = followEl ? followEl.querySelector(".k-placeholder") : null;
          const followupInputFontSize = fInput ? getComputedStyle(fInput).fontSize : "";
          const followupPlaceholderFontSize = fPh ? getComputedStyle(fPh).fontSize : "";
          const fSendSel = ".k-followup-send, .k-followup-composer .k-send-circle";
          const fSendSettled = document.querySelector(fSendSel);
          const followupSendHiddenWhenEmpty = !fSendSettled || !vis(fSendSettled);

          // 5. Idle geometry metrics (top hairline at 58px, 46px agent vs 36px app rows, unified left text spine)
          window.__KOORO_FLOW__.seek(0, 560);
          const lrIdle = launcher ? launcher.getBoundingClientRect() : null;
          const topHair = launcher ? Array.from(launcher.querySelectorAll(".k-divider, .k-hairline")).find(el => vis(el) && !el.classList.contains("k-tray-sep")) : null;
          const hairlineTopOffset = (topHair && lrIdle) ? (topHair.getBoundingClientRect().top - lrIdle.top) : -1;
          const visIdleRows = Array.from(document.querySelectorAll(".k-idle-tray .k-row")).filter(vis);
          const agentRowHeights = [];
          const appRowHeights = [];
          const rowTitleLeftOffsets = [];
          const leadingIconWidths = [];
          let lastTrayRowBottomOffset = 0;
          if (lrIdle) {
            visIdleRows.forEach(row => {
              const rr = row.getBoundingClientRect();
              lastTrayRowBottomOffset = Math.max(lastTrayRowBottomOffset, rr.bottom - lrIdle.top);
              const isAgent = !!row.querySelector(".k-row-sub");
              if (isAgent) agentRowHeights.push(Math.round(rr.height * 10) / 10);
              else appRowHeights.push(Math.round(rr.height * 10) / 10);
              const titleEl = row.querySelector(".k-row-title");
              if (titleEl) rowTitleLeftOffsets.push(Math.round((titleEl.getBoundingClientRect().left - lrIdle.left) * 10) / 10);
              const iconEl = row.querySelector(".k-status-icon, .k-squircle-icon, .k-row-icon");
              if (iconEl) leadingIconWidths.push(Math.round(iconEl.getBoundingClientRect().width * 10) / 10);
            });
          }
          const clipPill = document.querySelector(".kooro-clipboard-pill");
          const hasSplitClipboardShortcut = !!(clipPill && clipPill.querySelectorAll("span").length >= 2);

          // 6. 1-Char Empty Match card anatomy (same 58px hairline + 46px top-aligned concentric card + magnifyingglass tile + ask pill)
          let oneCharSeekMs = -1;
          const specRef = window.__KOORO_FLOW__.getSpec();
          const inPh0 = specRef.scenarios[0].phases.find(p => p.name === "input");
          const qInput = document.querySelector(".kooro-search-input");
          if (inPh0 && qInput) {
            for (let tm = inPh0.startMs; tm <= inPh0.endMs; tm += 45) {
              window.__KOORO_FLOW__.seek(0, tm);
              if ((qInput.textContent || "").length === 1) { oneCharSeekMs = tm; break; }
            }
          }
          let emptyStateHairlineTopOffset = -1;
          let hasEmptyCard = false;
          let emptyCardTopOffset = -1;
          let emptyCardHeight = 0;
          let emptyCardWidth = 0;
          let emptyCardRadius = 0;
          let emptyCardBgAlpha = 0;
          let emptyCardHasTile = false;
          let emptyCardHasAskPill = false;
          let emptyCardAskPillHeight = 0;
          if (oneCharSeekMs >= 0 && launcher) {
            window.__KOORO_FLOW__.seek(0, oneCharSeekMs);
            const lrEmp = launcher.getBoundingClientRect();
            const empHair = Array.from(launcher.querySelectorAll(".k-divider, .k-hairline")).find(el => vis(el) && !el.classList.contains("k-tray-sep"));
            emptyStateHairlineTopOffset = empHair ? (empHair.getBoundingClientRect().top - lrEmp.top) : -1;
            const eCard = document.querySelector(".k-empty-card");
            if (eCard && vis(eCard)) {
              hasEmptyCard = true;
              const ecr = eCard.getBoundingClientRect();
              const ecst = getComputedStyle(eCard);
              emptyCardTopOffset = ecr.top - lrEmp.top;
              emptyCardHeight = ecr.height;
              emptyCardWidth = ecr.width;
              emptyCardRadius = parseFloat(ecst.borderTopLeftRadius) || 0;
              emptyCardBgAlpha = parseRGBA(ecst.backgroundColor).a;
              const tile = eCard.querySelector(".k-empty-tile, .k-squircle-icon, .k-row-icon");
              emptyCardHasTile = !!(tile && vis(tile) && tile.getBoundingClientRect().width >= 22);
              const askPill = Array.from(eCard.querySelectorAll(".k-action-pill, .k-empty-ask")).find(el => vis(el) && (el.textContent || "").includes("提问"));
              if (askPill) {
                emptyCardHasAskPill = true;
                emptyCardAskPillHeight = askPill.getBoundingClientRect().height;
              }
            }
          }

          // 7. 2-Row Compose symmetry & Row 2 native control height/alignment (composeMidT)
          window.__KOORO_FLOW__.seek(0, \(composeMidT));
          const lrComp = launcher ? launcher.getBoundingClientRect() : null;
          const r1El = document.querySelector(".k-well-row1");
          const r2El = document.querySelector(".kooro-agent-row2");
          const composeTopMargin = (r1El && lrComp) ? (r1El.getBoundingClientRect().top - lrComp.top) : -1;
          const composeBottomMargin = (r2El && lrComp) ? (lrComp.bottom - r2El.getBoundingClientRect().bottom) : -1;
          const composeMenuPillHeights = Array.from(document.querySelectorAll(".kooro-agent-row2 .k-menu-pill")).filter(vis).map(el => el.getBoundingClientRect().height);
          const composeRouteTrackHeight = (track && vis(track)) ? track.getBoundingClientRect().height : 0;
          const sendCompEl = document.querySelector(".kooro-agent-row2 .k-send-circle");
          const composeSendCircleSize = (sendCompEl && vis(sendCompEl)) ? sendCompEl.getBoundingClientRect().height : 0;
          const row2CenterYs = [];
          [track, ...Array.from(document.querySelectorAll(".kooro-agent-row2 .k-menu-pill")), sendCompEl].forEach(el => {
            if (el && vis(el)) {
              const r = el.getBoundingClientRect();
              row2CenterYs.push(r.top + r.height * 0.5);
            }
          });
          const composeRow2CenterSpread = row2CenterYs.length >= 2 ? (Math.max(...row2CenterYs) - Math.min(...row2CenterYs)) : 99;

          // 8. Follow-up typing send CTA check inside Turn 2 typing window
          let followupHasSendWhileTyping = false;
          const resPh0 = specRef.scenarios[0].phases.find(p => p.name === "result");
          if (resPh0 && fInput) {
            for (let tm = resPh0.startMs + 200; tm <= specRef.scenarios[0].durationMs - 600; tm += 140) {
              window.__KOORO_FLOW__.seek(0, tm);
              if ((fInput.textContent || "").trim().length >= 2) {
                const fsEl = document.querySelector(fSendSel);
                if (fsEl && vis(fsEl) && fsEl.getBoundingClientRect().width >= 20) {
                  const fc = parseRGBA(getComputedStyle(fsEl).backgroundColor);
                  if (fc.b - fc.r > 55 && fc.a > 0.45) followupHasSendWhileTyping = true;
                }
                break;
              }
            }
          }

          return JSON.stringify({
            badHairlineWidths,
            visibleAppDotCount: appDots.length,
            badAppDotOffsets,
            hasUnstyledRangeInput,
            hasRouteTrack,
            routeTrackRadius,
            routeTrackAlpha,
            activeRouteBlueDiff,
            activeRouteAlpha: activeRouteRGBA.a,
            prominentBlueControlCount,
            sendCircleIsSoleBlue,
            loadingGrokNodeCount,
            grokNode3BlueDiff: n3c.b - n3c.r,
            grokNode0NeutralDiff: Math.abs(n0c.b - n0c.r),
            loadingFooterKbdTexts,
            loadingFooterText,
            loadingFooterHasWrongOptionReturn: loadingFooterText.includes("⌥↵"),
            settledFooterKbdTexts,
            badFooterKbdStyles,
            settledFooterHasWrongOptionReturn: settledFooterText.includes("⌥↵"),
            settledFooterWidth,
            followupWidth,
            visibleTurnCount: turns.length,
            turn1HasVisibleSparkle,
            turn1VisibleMascotCount: turn1Mascots,
            turn2VisibleMascotCount: turn2Mascots,
            visibleCitationCount: cites.length,
            badCitationShapes,
            hairlineTopOffset,
            agentRowHeights,
            appRowHeights,
            rowTitleLeftOffsets,
            leadingIconWidths,
            lastTrayRowBottomOffset,
            hasSplitClipboardShortcut,
            emptyStateHairlineTopOffset,
            hasEmptyCard,
            emptyCardTopOffset,
            emptyCardHeight,
            emptyCardWidth,
            emptyCardRadius,
            emptyCardBgAlpha,
            emptyCardHasTile,
            emptyCardHasAskPill,
            emptyCardAskPillHeight,
            composeTopMargin,
            composeBottomMargin,
            composeMenuPillHeights,
            composeRouteTrackHeight,
            composeSendCircleSize,
            composeRow2CenterSpread,
            settledBubbleTopOffset,
            settledBubbleRightOffset,
            settledFooterBottomOffset,
            followupInputFontSize,
            followupPlaceholderFontSize,
            followupHasSendWhileTyping,
            followupSendHiddenWhenEmpty
          });
        })()
        """)
        let probe = try JSONDecoder().decode(AnatomyProbeSnapshot.self, from: Data(probeJSON.utf8))

        if !probe.badHairlineWidths.isEmpty {
            failures.append("[\(contextName)] G-23.C Hairlines inside .kooro-launcher must be 14px inset (width <= 544px, got \(probe.badHairlineWidths))")
        }
        if probe.settledFooterWidth > 544.5 || probe.followupWidth > 544.5 {
            failures.append(String(format: "[\(contextName)] G-23.C .k-followup-composer (%.1fpx) and .kooro-stage-footer (%.1fpx) must inset horizontal border-top <= 544px away from curved shell walls", probe.followupWidth, probe.settledFooterWidth))
        }
        if probe.visibleAppDotCount < 1 {
            failures.append("[\(contextName)] G-23.C Idle tray missing running green .k-app-dot badge anchored to app tile")
        }
        if !probe.badAppDotOffsets.isEmpty {
            failures.append("[\(contextName)] G-23.C .k-app-dot must anchor bottom-right on .k-squircle-icon (not floating in row): \(probe.badAppDotOffsets)")
        }
        if probe.hasUnstyledRangeInput {
            failures.append("[\(contextName)] G-23.C Timeline <input type='range'> uses unstyled browser chrome; set appearance: none custom dark track/thumb")
        }
        if !probe.hasRouteTrack || probe.routeTrackRadius < 10.0 || probe.routeTrackAlpha < 0.04 {
            failures.append("[\(contextName)] G-23.C Row 2 route pills must wrap inside one outer .k-route-track capsule (radius >= 10px, alpha >= 0.04)")
        }
        if probe.activeRouteAlpha < 0.08 || probe.activeRouteBlueDiff > 18.0 {
            failures.append(String(format: "[\(contextName)] G-23.C Active route pill must use neutral translucent pillActiveBg (alpha=%.2f, blueDiff=%.1f), never #007AFF blue", probe.activeRouteAlpha, probe.activeRouteBlueDiff))
        }
        if probe.prominentBlueControlCount != 1 || !probe.sendCircleIsSoleBlue {
            failures.append("[\(contextName)] G-23.C .kooro-launcher allows strictly 1 prominent blue CTA (.k-send-circle), found \(probe.prominentBlueControlCount) (soleSend=\(probe.sendCircleIsSoleBlue))")
        }
        if probe.loadingGrokNodeCount != 4 {
            failures.append("[\(contextName)] G-23.C FastGrokLoadingPulseView must contain exact 4 .k-grok-node dots (got \(probe.loadingGrokNodeCount))")
        }
        if probe.grokNode3BlueDiff < 35.0 || probe.grokNode0NeutralDiff > 24.0 {
            failures.append(String(format: "[\(contextName)] G-23.C Grok loader 4th node must use accentSky blue-cyan tint (b-r=%.1f >= 35) while nodes 0..2 stay neutral (diff=%.1f <= 24)", probe.grokNode3BlueDiff, probe.grokNode0NeutralDiff))
        }
        if probe.loadingFooterKbdTexts.count < 3 || !probe.loadingFooterKbdTexts.contains("⌘.") || !probe.loadingFooterText.contains("停止") || probe.loadingFooterHasWrongOptionReturn {
            failures.append("[\(contextName)] G-23.C Loading footer must render <kbd> [⌘.] 停止, [Esc] 返回, [⌘K] 更多 (got \(probe.loadingFooterKbdTexts) / '\(probe.loadingFooterText)')")
        }
        if probe.settledFooterKbdTexts.count < 4 || !probe.settledFooterKbdTexts.contains("⌘S") || !probe.settledFooterKbdTexts.contains("⌘↵") || probe.settledFooterHasWrongOptionReturn || !probe.badFooterKbdStyles.isEmpty {
            failures.append("[\(contextName)] G-23.C Settled StageKeycapFooterBar must render <kbd> badges (⌘S, ⇧⌘C, ⌘↵, Esc, ⌘K; zero ⌥↵), got kbds=\(probe.settledFooterKbdTexts) badStyles=\(probe.badFooterKbdStyles)")
        }
        if sc0.expectsFollowUpTurn == true {
            if probe.visibleTurnCount < 2 || !probe.turn1HasVisibleSparkle || probe.turn1VisibleMascotCount != 0 || probe.turn2VisibleMascotCount != 1 {
                failures.append("[\(contextName)] G-23.C Multi-turn follow-up must swap Turn 1 avatar to .k-turn-sparkle SVG and show sole live Mascot on Turn 2 (turns=\(probe.visibleTurnCount), t1Sparkle=\(probe.turn1HasVisibleSparkle), t1Mascots=\(probe.turn1VisibleMascotCount), t2Mascots=\(probe.turn2VisibleMascotCount))")
            }
        }
        if probe.visibleCitationCount > 0 && !probe.badCitationShapes.isEmpty {
            failures.append("[\(contextName)] G-23.C Citation pills must be full Capsule (r >= 11px) with left <span class='k-keycap-badge'>: \(probe.badCitationShapes)")
        }

        // G-25.B: Canonical SwiftUI Subview Coordinate & Multi-Turn Follow-Up Parity
        if probe.hairlineTopOffset < 54.0 || probe.hairlineTopOffset > 62.5 {
            failures.append(String(format: "[\(contextName)] G-25.B Idle top hairline Y offset %.1fpx outside canonical SwiftUI 58.0px (54..62.5px)", probe.hairlineTopOffset))
        }
        if probe.agentRowHeights.count < 2 || probe.agentRowHeights.contains(where: { $0 < 43.0 || $0 > 49.0 }) {
            failures.append("[\(contextName)] G-25.B Two-line agent tray rows must match canonical 46pt height (43..49px, got \(probe.agentRowHeights))")
        }
        if probe.appRowHeights.count < 3 || probe.appRowHeights.contains(where: { $0 < 33.5 || $0 > 39.0 }) {
            failures.append("[\(contextName)] G-25.B App/command tray rows must match canonical 36pt height (33.5..39px, got \(probe.appRowHeights))")
        }
        if let minSpine = probe.rowTitleLeftOffsets.min(), let maxSpine = probe.rowTitleLeftOffsets.max() {
            if (maxSpine - minSpine) > 2.0 || minSpine < 50.0 || maxSpine > 58.5 {
                failures.append("[\(contextName)] G-25.B Idle row titles must share one unified 54pt left spine across agent + app rows (offsets=\(probe.rowTitleLeftOffsets))")
            }
        }
        if probe.leadingIconWidths.contains(where: { $0 < 22.5 || $0 > 25.5 }) {
            failures.append("[\(contextName)] G-25.B Idle leading status/app icon containers must stay unified at 24px (got \(probe.leadingIconWidths))")
        }
        if probe.lastTrayRowBottomOffset < 332.0 {
            failures.append(String(format: "[\(contextName)] G-25.B Idle 368px tray bottom-most row ends at %.1fpx leaving blank void (< 332px)", probe.lastTrayRowBottomOffset))
        }
        if !probe.hasSplitClipboardShortcut {
            failures.append("[\(contextName)] G-25.B .kooro-clipboard-pill must separate label ('剪贴板') and monospaced hotkey ('⇧⌘V') spans")
        }

        if probe.emptyStateHairlineTopOffset < 54.0 || probe.emptyStateHairlineTopOffset > 62.5 {
            failures.append(String(format: "[\(contextName)] G-25.B 1-char emptyAppMatchView must keep top hairline visible at ~58px (got %.1fpx)", probe.emptyStateHairlineTopOffset))
        }
        if !probe.hasEmptyCard
            || probe.emptyCardTopOffset < 61.0 || probe.emptyCardTopOffset > 71.0
            || probe.emptyCardHeight < 43.0 || probe.emptyCardHeight > 49.0
            || probe.emptyCardWidth < 538.0 || probe.emptyCardWidth > 548.0
            || probe.emptyCardRadius < 12.5 || probe.emptyCardRadius > 15.5
            || probe.emptyCardBgAlpha < 0.04 || probe.emptyCardBgAlpha > 0.16
            || !probe.emptyCardHasTile || !probe.emptyCardHasAskPill
            || probe.emptyCardAskPillHeight < 20.0 || probe.emptyCardAskPillHeight > 24.5
        {
            failures.append(String(format: "[\(contextName)] G-25.B 1-char emptyAppMatchView must render top-aligned 46x544px R=14 concentric .k-empty-card (top=%.1f, size=%.0fx%.0f, r=%.1f, alpha=%.2f, tile=%@, askPill=%@/h=%.1f)", probe.emptyCardTopOffset, probe.emptyCardWidth, probe.emptyCardHeight, probe.emptyCardRadius, probe.emptyCardBgAlpha, "\(probe.emptyCardHasTile)", "\(probe.emptyCardHasAskPill)", probe.emptyCardAskPillHeight))
        }

        if probe.composeTopMargin < 15.0 || probe.composeTopMargin > 21.0
            || probe.composeBottomMargin < 15.0 || probe.composeBottomMargin > 21.5
            || abs(probe.composeTopMargin - probe.composeBottomMargin) > 3.5
        {
            failures.append(String(format: "[\(contextName)] G-25.B 102px compose must have symmetric ~18pt top/bottom margins (top=%.1fpx, bottom=%.1fpx)", probe.composeTopMargin, probe.composeBottomMargin))
        }
        if probe.composeRouteTrackHeight < 24.5 || probe.composeRouteTrackHeight > 27.5
            || probe.composeMenuPillHeights.contains(where: { $0 < 24.5 || $0 > 27.5 })
            || probe.composeSendCircleSize < 23.0 || probe.composeSendCircleSize > 26.5
            || probe.composeRow2CenterSpread > 1.8
        {
            failures.append(String(format: "[\(contextName)] G-25.B Compose Row 2 pills must match canonical 26pt height & vertical centering (track=%.1f, menus=%@, send=%.1f, spread=%.1f)", probe.composeRouteTrackHeight, "\(probe.composeMenuPillHeights)", probe.composeSendCircleSize, probe.composeRow2CenterSpread))
        }

        if probe.settledBubbleTopOffset < 12.0 || probe.settledBubbleTopOffset > 18.0
            || probe.settledBubbleRightOffset < 12.0 || probe.settledBubbleRightOffset > 18.0
            || probe.settledFooterBottomOffset < 6.0 || probe.settledFooterBottomOffset > 14.0
        {
            failures.append(String(format: "[\(contextName)] G-25.B Fast stage outer spacing must stay concentric (bubbleTop=%.1f, bubbleRight=%.1f, footerBottom=%.1f)", probe.settledBubbleTopOffset, probe.settledBubbleRightOffset, probe.settledFooterBottomOffset))
        }
        if probe.followupInputFontSize != "15.5px" || probe.followupPlaceholderFontSize != "15.5px" {
            failures.append("[\(contextName)] G-25.B .k-followup-input ('\(probe.followupInputFontSize)') and placeholder ('\(probe.followupPlaceholderFontSize)') must both equal 15.5px matching LauncherSearchWellView")
        }
        if sc0.expectsFollowUpTurn == true && (!probe.followupHasSendWhileTyping || !probe.followupSendHiddenWhenEmpty) {
            failures.append("[\(contextName)] G-25.B Follow-up composer must show sole #0A84FF circular send button during active typing (whileTyping=\(probe.followupHasSendWhileTyping)) and hide when empty (hiddenEmpty=\(probe.followupSendHiddenWhenEmpty))")
        }

        return failures
    }

    private static func auditResponsiveViewportAndLayout(
        webView: WKWebView,
        contextName: String
    ) async throws -> [String] {
        var failures: [String] = []
        let origFrame = webView.frame
        defer { webView.frame = origFrame }

        webView.frame = NSRect(x: 0, y: 0, width: 620, height: 640)
        _ = try await evalString(webView: webView, script: "window.dispatchEvent(new Event('resize')); window.__KOORO_FLOW__.seek(0, 560); 'ok'")
        try? await Task.sleep(for: .milliseconds(50))

        let json = try await evalString(webView: webView, script: """
        (() => {
          const stg = document.querySelector(".proto-stage");
          const cvs = document.querySelector(".kooro-liquid-glass-canvas");
          const l = document.querySelector(".kooro-launcher");
          const stR = stg ? stg.getBoundingClientRect() : { width: 0, height: 0 };
          const lR = l ? l.getBoundingClientRect() : { width: 0, left: 0 };
          return JSON.stringify({
            stageWidth: stR.width,
            stageHeight: stR.height,
            canvasAttrWidth: cvs ? cvs.width : 0,
            canvasAttrHeight: cvs ? cvs.height : 0,
            launcherWidth: lR.width,
            launcherLeft: lR.left,
            scrollOverflowX: document.documentElement.scrollWidth - window.innerWidth
          });
        })()
        """)
        if let snap = try? JSONDecoder().decode(ResponsiveAuditSnapshot.self, from: Data(json.utf8)),
           snap.stageWidth > 0, snap.stageHeight > 0
        {
            let ratioX = snap.canvasAttrWidth / snap.stageWidth
            let ratioY = snap.canvasAttrHeight / snap.stageHeight
            if abs(ratioX - ratioY) > 0.04 {
                failures.append(String(format: "[\(contextName)] G-25.C WebGL canvas backing resolution must stay isotropic across responsive widths (ratioX=%.2f vs ratioY=%.2f at 620px; hardcoded canvas dims cause warping)", ratioX, ratioY))
            }
            if snap.launcherWidth < 558.5 || snap.launcherWidth > 561.5 {
                failures.append("[\(contextName)] G-25.C .kooro-launcher width must remain 560px at 620px viewport (got \(snap.launcherWidth)px)")
            }
            if snap.scrollOverflowX > 2.0 {
                failures.append("[\(contextName)] G-25.C Prototype overflows horizontally at 620px width (overflow=\(snap.scrollOverflowX)px)")
            }
        }

        webView.frame = origFrame
        _ = try await evalString(webView: webView, script: "window.dispatchEvent(new Event('resize')); window.__KOORO_FLOW__.seek(0, 560); 'ok'")
        try? await Task.sleep(for: .milliseconds(35))
        return failures
    }

    private static func dumpPrototypeFrames(
        webView: WKWebView,
        spec: FlowSpec,
        outputDir: String
    ) async throws {
        guard let sc0 = spec.scenarios.first,
              let inputPhase = sc0.phases.first(where: { $0.name == "input" }),
              let procPhase = sc0.phases.first(where: { $0.name == "process" }),
              let resPhase = sc0.phases.first(where: { $0.name == "result" })
        else { return }

        let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

        let oneCharStr = try await evalString(webView: webView, script: """
        (() => {
          const q = document.querySelector(".kooro-search-input");
          for (let tm = \(inputPhase.startMs); tm <= \(inputPhase.endMs); tm += 45) {
            window.__KOORO_FLOW__.seek(0, tm);
            if (q && (q.textContent || "").length === 1) return String(tm);
          }
          return String(\(inputPhase.startMs + 250));
        })()
        """)
        let oneCharMs = Double(oneCharStr) ?? (inputPhase.startMs + 250.0)

        let followTypingStr = try await evalString(webView: webView, script: """
        (() => {
          const fi = document.querySelector(".k-followup-input");
          for (let tm = \(resPhase.startMs + 200); tm <= \(sc0.durationMs - 600); tm += 140) {
            window.__KOORO_FLOW__.seek(0, tm);
            if (fi && (fi.textContent || "").trim().length >= 5) return String(tm);
          }
          return String(\(resPhase.startMs + 1400));
        })()
        """)
        let followTypingMs = Double(followTypingStr) ?? (resPhase.startMs + 1400.0)

        let frames: [(name: String, scIdx: Int, tMs: Double, width: Double?)] = [
            ("01-idle-368.png", 0, 560.0, nil),
            ("02-onechar-empty-368.png", 0, oneCharMs, nil),
            ("03-compose-102.png", 0, max(inputPhase.startMs + 100.0, inputPhase.endMs - 450.0), nil),
            ("04-grok-pretoken-wave.png", 0, min(procPhase.endMs - 40.0, procPhase.startMs + 220.0), nil),
            ("05-streaming-caret.png", 0, min(procPhase.endMs - 220.0, procPhase.startMs + 1450.0), nil),
            ("06-turn1-settled.png", 0, min(resPhase.endMs - 100.0, resPhase.startMs + 300.0), nil),
            ("07-followup-typing-send.png", 0, followTypingMs, nil),
            ("08-turn2-multiturn-settled.png", 0, max(resPhase.startMs + 350.0, sc0.durationMs - 1100.0), nil),
            ("09-responsive-620w.png", 0, 560.0, 620.0)
        ]
        let origFrame = webView.frame
        for frame in frames {
            if let customW = frame.width {
                webView.frame = NSRect(x: 0, y: 0, width: customW, height: origFrame.height)
                _ = try await evalString(webView: webView, script: "window.dispatchEvent(new Event('resize')); 'ok'")
            } else if abs(webView.frame.width - origFrame.width) > 1.0 {
                webView.frame = origFrame
                _ = try await evalString(webView: webView, script: "window.dispatchEvent(new Event('resize')); 'ok'")
            }
            _ = try await evalString(webView: webView, script: "window.__KOORO_FLOW__.seek(\(frame.scIdx), \(frame.tMs)); 'ok'")
            try? await Task.sleep(for: .milliseconds(55))
            let img: NSImage = try await withCheckedThrowingContinuation { cont in
                webView.takeSnapshot(with: nil) { image, err in
                    if let image {
                        cont.resume(returning: image)
                    } else {
                        cont.resume(throwing: err ?? NSError(domain: "PrototypeFidelityValidator", code: 3))
                    }
                }
            }
            if let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:])
            {
                try png.write(to: outURL.appendingPathComponent(frame.name))
            }
        }
        webView.frame = origFrame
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
