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
          * { box-sizing: border-box; }
          .kooro-launcher {
            width: var(--capi-launcher-width);
            border-radius: var(--capi-radius-shell);
            background: rgba(19, 22, 25, 0.90);
            border: 1px solid rgba(255, 255, 255, 0.18);
            color: var(--capi-ink);
            padding: 8px 0;
          }
          .kooro-search-well { padding: 10px 18px; }
          .k-well-row1 { height: 30px; display: flex; align-items: center; }
          .kooro-mascot-wrap { width: 30px; height: 30px; display: inline-flex; align-items: center; justify-content: center; overflow: visible; }
          .kooro-mascot-img { width: 36px; height: 36px; display: block; }
          .kooro-search-input { font-size: var(--capi-search-font-size); }
          .k-placeholder { font-size: var(--capi-search-font-size); }
          .kooro-clipboard-pill { height: 26px; display: inline-flex; align-items: center; gap: 4px; }
          .kooro-agent-row2 { margin-top: 8px; height: 26px; display: none; align-items: center; justify-content: space-between; }
          .k-route-opt, .k-menu-pill { display: inline-flex; align-items: center; gap: 4px; }
          .k-send-circle { width: 24px; height: 24px; display: inline-flex; align-items: center; justify-content: center; }
          .k-idle-tray { height: 300px; display: block; }
          .kooro-fast-card { border-radius: var(--capi-radius-inner); }
          #keystrokeProOverlay { opacity: \(keystrokeAlwaysOpaque ? "1" : "0"); }
        </style></head>
        <body>
          <div class="kooro-launcher">
            <div class="kooro-search-well">
              <div class="k-well-row1">
                <div class="kooro-mascot-wrap"><img class="kooro-mascot-img" src="mascot_resting.png" alt="Kooro"></div>
                <div class="kooro-search-input" id="queryEl"></div>
                <span class="k-placeholder" id="placeholderEl">搜索…</span>
                <div class="kooro-clipboard-pill" id="clipboardPill"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="2" y="2" width="8" height="8"/></svg><span>剪贴板 ⇧⌘V</span></div>
              </div>
              <div class="kooro-agent-row2" id="agentRow2">
                <div>
                  <span class="k-route-opt"><svg width="10" height="10" viewBox="0 0 12 12"><rect x="1" y="2" width="10" height="7"/></svg><span>后台</span></span>
                  <span class="k-route-opt"><svg width="10" height="10" viewBox="0 0 12 12"><path d="M7 1L3 7h3l-1 4 4-6H6z"/></svg><span>快答</span></span>
                </div>
                <div>
                  <span class="k-menu-pill"><span>Claude</span><svg width="8" height="10" viewBox="0 0 10 12"><path d="M2 4l3-2 3 2M2 8l3 2 3-2"/></svg></span>
                  <span class="k-menu-pill"><span>Auto</span><svg width="8" height="10" viewBox="0 0 10 12"><path d="M2 4l3-2 3 2M2 8l3 2 3-2"/></svg></span>
                  <span class="k-send-circle"><svg width="10" height="10" viewBox="0 0 12 12"><path d="M6 10V2M3 5l3-3 3 3"/></svg></span>
                </div>
              </div>
            </div>
            <div class="k-idle-tray" id="idleTrayEl"></div>
            <div class="kooro-process-active" id="processEl" style="display:none;"></div>
            <div class="kooro-fast-card" id="resultEl" style="display:none;"></div>
            <div class="kooro-stage-footer" id="footerEl" style="display:none;">⌘⌘ 唤起 · Esc 返回 · ⌘K 更多</div>
          </div>
          <div id="keystrokeProOverlay"><span class="kp-keycap">⌘</span><span class="kp-keycap">⌘</span></div>
          \(kbDeckBlock)
          <script>
            const overlay = document.getElementById("keystrokeProOverlay");
            const queryEl = document.getElementById("queryEl");
            const placeholderEl = document.getElementById("placeholderEl");
            const clipboardPill = document.getElementById("clipboardPill");
            const agentRow2 = document.getElementById("agentRow2");
            const idleTrayEl = document.getElementById("idleTrayEl");
            const processEl = document.getElementById("processEl");
            const resultEl = document.getElementById("resultEl");
            const footerEl = document.getElementById("footerEl");
            const sampleText = "刚才看的云服务报价是多少";
            const includeTyped = \(includeInputTypingSamples ? "true" : "false");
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
                const isIdle = t < 400;
                const isInput = t >= 400 && t < 1400;
                const isProc = t >= 1400 && t < 2200;
                const isRes = t >= 2200;
                if (includeTyped && isInput) {
                  const frac = Math.min(1, Math.max(0, (t - 400) / 900));
                  const count = Math.max(1, Math.round(frac * sampleText.length));
                  queryEl.textContent = sampleText.slice(0, count);
                } else {
                  queryEl.textContent = (!includeTyped && t >= 1400) ? sampleText : "";
                }
                placeholderEl.textContent = (isProc || isRes) ? "追问…" : "搜索…";
                placeholderEl.style.display = queryEl.textContent.length > 0 ? "none" : "inline";
                clipboardPill.style.display = isIdle ? "inline-flex" : "none";
                agentRow2.style.display = isInput ? "flex" : "none";
                idleTrayEl.style.display = isIdle ? "block" : "none";
                processEl.style.display = isProc ? "block" : "none";
                resultEl.style.display = isRes ? "block" : "none";
                footerEl.style.display = (isProc || isRes) ? "flex" : "none";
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
        let hasFastCard: Bool
        let fastCardRadiusTL: String
        let hasStageFooter: Bool
        let stageFooterText: String
        let kbDeckCount: Int
        let forbiddenStandinIcons: [String]
        let missingVectorControls: [String]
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
        let placeholderText: String
        let overlayOpacity: Double
        let overlayKeycapCount: Int
        let hasActiveProcessView: Bool
        let hasSettledResultView: Bool
        let footerVisible: Bool
        let launcherHeight: Double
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
          const fastCard = document.querySelector(".kooro-fast-card");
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
            hasFastCard: !!fastCard,
            fastCardRadiusTL: fastCard ? getComputedStyle(fastCard).borderTopLeftRadius : "",
            hasStageFooter: !!footer,
            stageFooterText: footer ? footer.textContent : "",
            kbDeckCount: document.querySelectorAll(".kb-deck").length,
            forbiddenStandinIcons: standins,
            missingVectorControls: missingVectors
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

        // Check C + G-16.D/E: Runtime window.__KOORO_FLOW__ 4-phase animation, heights, composer clear, & Keystroke-Pro fade audit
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
          const launcher = document.querySelector(".kooro-launcher");
          const q = document.querySelector(".kooro-search-input");
          const ph = document.querySelector(".k-placeholder");
          const ov = document.getElementById("keystrokeProOverlay");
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
