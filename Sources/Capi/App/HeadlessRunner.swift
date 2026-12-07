import AppKit
import CapiCore
import CoreGraphics
import CoreImage
import ImageIO
import os
import QuartzCore
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif
import SwiftUI
import UniformTypeIdentifiers

/// Headless CLI verification helpers (`--smoke-test` and `--render-snapshots <dir>`).
@MainActor
enum HeadlessRunner {
    // MARK: - `--smoke-test`

    static func runSmokeTest() -> Int32 {
        let scanner = AppScanner()
        let items = scanner.scan()
        guard !items.isEmpty else {
            fputs("SMOKE_TEST_FAIL: AppScanner returned 0 items\n", stderr)
            return 1
        }

        // Verify real installed apps & Pinyin queries ("wx", "yy", "dt" with English VM fallbacks) + v0.2 built-ins ("jh", "srzl")
        let yyMatches = SearchMatcher.rank(items: items, query: "yy")
        let enMusicMatches = SearchMatcher.rank(items: items, query: "music")
        let enSafariMatches = SearchMatcher.rank(items: items, query: "safari")
        let dtMatches = SearchMatcher.rank(items: items, query: "dt")
        let enMapsMatches = SearchMatcher.rank(items: items, query: "maps")
        let enFinderMatches = SearchMatcher.rank(items: items, query: "finder")
        let wxMatches = SearchMatcher.rank(items: items, query: "wx")
        let jhMatches = SearchMatcher.rank(items: items, query: "jh")
        let cockpitMatches = SearchMatcher.rank(items: items, query: "srzl")

        if yyMatches.isEmpty && enMusicMatches.isEmpty && enSafariMatches.isEmpty {
            fputs("SMOKE_TEST_FAIL: queries 'yy'/'music'/'safari' returned no matches\n", stderr)
            return 1
        }
        if dtMatches.isEmpty && enMapsMatches.isEmpty && enFinderMatches.isEmpty {
            fputs("SMOKE_TEST_FAIL: queries 'dt'/'maps'/'finder' returned no matches\n", stderr)
            return 1
        }
        if !jhMatches.contains(where: { $0.item.builtInCommand == .toggleMeeting }) {
            fputs("SMOKE_TEST_FAIL: query 'jh' did not match .toggleMeeting built-in command\n", stderr)
            return 1
        }
        if !cockpitMatches.contains(where: { $0.item.builtInCommand == .openCockpit }) {
            fputs("SMOKE_TEST_FAIL: query 'srzl' did not match .openCockpit built-in command\n", stderr)
            return 1
        }

        // Isolated temporary directory for v0.1 + v0.2 store checks
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. ClipboardStore
        let clipStore = ClipboardStore(storageDirectory: tempDir.appendingPathComponent("Clipboard"), maxItems: 50)
        guard clipStore.addText("https://github.com/gozelus/kooro", sourceAppName: "Safari") != nil,
              clipStore.addText("#DA702C", sourceAppName: "Cursor") != nil,
              clipStore.addText("secret", sourceBundleID: "com.1password.1password", pasteboardTypes: ["org.nspasteboard.ConcealedType"]) == nil
        else {
            fputs("SMOKE_TEST_FAIL: ClipboardStore assertions failed\n", stderr)
            return 1
        }

        // 2. PreferencesStore round-trip
        let suiteName = "com.capi.smoke.\(UUID().uuidString)"
        if let prefsStore = PreferencesStore(suiteName: suiteName) {
            var custom = CapiPreferences.default
            custom.themeMode = .darkInk
            custom.preferredHarness = .codex
            prefsStore.save(custom)
            let loaded = prefsStore.load()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            guard loaded == custom else {
                fputs("SMOKE_TEST_FAIL: PreferencesStore round-trip failed\n", stderr)
                return 1
            }
        }

        // 3. FileMemoryVault + SQLiteFTSIndex Chinese & English search
        let memoryDir = tempDir.appendingPathComponent("memory", isDirectory: true)
        let vault = FileMemoryVault(rootURL: memoryDir)
        do {
            _ = try vault.saveFact(
                id: "smoke-orbstack",
                title: "本地容器架构规范",
                body: "OrbStack 本地容器运行着核心 Redis 与 PostgreSQL 开发服务。",
                tags: ["orbstack", "redis"]
            )
        } catch {
            fputs("SMOKE_TEST_FAIL: FileMemoryVault.saveFact failed: \(error)\n", stderr)
            return 1
        }

        let enHits = vault.search(query: "OrbStack", limit: 5)
        let zhHits = vault.search(query: "容器", limit: 5)
        guard !enHits.isEmpty, !zhHits.isEmpty else {
            fputs("SMOKE_TEST_FAIL: SQLiteFTSIndex bilingual search failed (en: \(enHits.count), zh: \(zhHits.count))\n", stderr)
            return 1
        }

        // 4. MemoryAssimilator.assimilateQuickNote + HarnessRegistry async probes (off-MainActor)
        let asyncCheckResult = runBlockingAsyncChecks(vault: vault)
        guard asyncCheckResult.guardrailSaved, asyncCheckResult.factSaved else {
            fputs("SMOKE_TEST_FAIL: MemoryAssimilator.assimilateQuickNote assertions failed\n", stderr)
            return 1
        }
        guard vault.readGuardrails().contains("OrbStack") else {
            fputs("SMOKE_TEST_FAIL: GUARDRAILS.md did not persist quick-note guardrail\n", stderr)
            return 1
        }
        guard asyncCheckResult.harnessStatuses.count == HarnessKind.supportedAgentHarnesses.count else {
            fputs("SMOKE_TEST_FAIL: HarnessRegistry returned \(asyncCheckResult.harnessStatuses.count) statuses (expected \(HarnessKind.supportedAgentHarnesses.count))\n", stderr)
            return 1
        }

        // 5. TodoStore round-trip (JSON + Markdown mirror)
        let todoStore = TodoStore(directoryURL: memoryDir)
        let createdTodo = todoStore.add(
            title: "验证 v0.2 全链路自检",
            owner: .me,
            dueAt: Date().addingTimeInterval(3600),
            sourceMeetingID: "2026-12-03-smoke"
        )
        _ = todoStore.toggleComplete(id: createdTodo.id)
        guard todoStore.item(id: createdTodo.id)?.isCompleted == true,
              FileManager.default.fileExists(atPath: todoStore.jsonFileURL.path),
              FileManager.default.fileExists(atPath: todoStore.markdownFileURL.path)
        else {
            fputs("SMOKE_TEST_FAIL: TodoStore persistence assertions failed\n", stderr)
            return 1
        }

        // 6. PersonalTimelineStore (write + pruneExpired + cross-engine sliding context extraction)
        let timelineURL = memoryDir.appendingPathComponent("timeline.json", isDirectory: false)
        let timeline = PersonalTimelineStore(fileURL: timelineURL)
        let now = Date()
        timeline.appendAll([
            TimelineEntry(
                kind: .user,
                text: "45 天前的旧对话应被自动裁剪",
                viaLauncher: true,
                createdAt: now.addingTimeInterval(-45 * 86_400)
            ),
            TimelineEntry(
                kind: .user,
                text: "排查本地 CPU 占用过高原因",
                viaLauncher: true,
                createdAt: now.addingTimeInterval(-120)
            ),
            TimelineEntry(
                kind: .assistant,
                text: "已定位到 mds_stores 异常占用，已避开 OrbStack 容器。",
                viaLauncher: true,
                engineBadge: "Claude · Sonnet · Auto",
                createdAt: now.addingTimeInterval(-90)
            ),
            TimelineEntry(
                kind: .meetingBrief,
                text: "### 音频双轨技术同步\n- [李明] 负责系统声权限降级单轨回落",
                engineBadge: "双轨纪要 · 2 人",
                createdAt: now.addingTimeInterval(-30)
            )
        ])
        let prunedCount = timeline.pruneExpired(retentionDays: 30, maxEntries: 50, now: now)
        let reloadedTimeline = PersonalTimelineStore(fileURL: timelineURL)
        let slidingContext = reloadedTimeline.buildRecentConversationContext(limit: 8, maxChars: 2000)
        guard prunedCount == 1,
              reloadedTimeline.entries.count == 3,
              FileManager.default.fileExists(atPath: timelineURL.path),
              slidingContext.contains("mds_stores"),
              slidingContext.contains("[Meeting Brief")
        else {
            fputs("SMOKE_TEST_FAIL: PersonalTimelineStore assertions failed (pruned: \(prunedCount), count: \(reloadedTimeline.entries.count))\n", stderr)
            return 1
        }

        // 7. SpeakerClusterer (dual-frequency synthetic harmonic waves -> 2 distinct speakers)
        let clusterer = SpeakerClusterer(sampleRate: 16_000)
        let speakerA1 = makeSyntheticVoice(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [(120.0, 0.55), (240.0, 0.35), (360.0, 0.22), (480.0, 0.12)]
        )
        let speakerB1 = makeSyntheticVoice(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [(235.0, 0.20), (470.0, 0.25), (940.0, 0.40), (1645.0, 0.45), (2350.0, 0.30)]
        )
        let speakerA2 = makeSyntheticVoice(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [(125.0, 0.28), (250.0, 0.18), (375.0, 0.11), (500.0, 0.06)]
        )
        let labelA1 = clusterer.assignSpeaker(for: speakerA1)
        let labelB1 = clusterer.assignSpeaker(for: speakerB1)
        let labelA2 = clusterer.assignSpeaker(for: speakerA2)
        guard labelA1 == "参会人 A",
              labelB1 == "参会人 B",
              labelA2 == "参会人 A",
              clusterer.activeSpeakerCount == 2
        else {
            fputs("SMOKE_TEST_FAIL: SpeakerClusterer assertions failed (labels: \(labelA1), \(labelB1), \(labelA2), count: \(clusterer.activeSpeakerCount))\n", stderr)
            return 1
        }

        // 8. Mascot menu-bar rendering & progressive Launcher intent classification
        guard MascotRenderer.renderMenuBarImage() != nil else {
            fputs("SMOKE_TEST_FAIL: MascotRenderer.renderMenuBarImage returned nil\n", stderr)
            return 1
        }
        let smokeSuite = "com.capi.smoke.launcher.\(UUID().uuidString)"
        let smokePrefs = PreferencesStore(suiteName: smokeSuite) ?? PreferencesStore()
        defer { UserDefaults(suiteName: smokeSuite)?.removePersistentDomain(forName: smokeSuite) }
        let smokeModel = CapiAppModel(
            preferencesStore: smokePrefs,
            frecencyStore: FrecencyStore(fileURL: tempDir.appendingPathComponent("smoke-frecency.json")),
            clipboardStore: clipStore,
            memoryVault: vault,
            isSnapshotMode: true
        )
        smokeModel.allLauncherItems = [
            LauncherItem(
                kind: .application(bundleIdentifier: "com.tencent.xinWeChat", bundleURL: URL(fileURLWithPath: "/System/Applications/Messages.app")),
                displayName: "微信",
                alternateNames: ["WeChat"]
            )
        ] + LauncherItem.builtInItems

        smokeModel.launcherQuery = ""
        guard !smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: empty query triggered isAgentComposeIntent\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = "wx"
        guard !smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: high-confidence app query 'wx' triggered isAgentComposeIntent\n", stderr)
            return 1
        }
        // Short unmatched ASCII/digit typos must NOT jump into Agent compose mode (prevents delete/typing flicker)
        for typo in ["1", "123", "sss", "ww", "wjw"] {
            smokeModel.launcherQuery = typo
            guard !smokeModel.isAgentComposeIntent else {
                fputs("SMOKE_TEST_FAIL: short unmatched query '\(typo)' unexpectedly triggered isAgentComposeIntent\n", stderr)
                return 1
            }
        }
        smokeModel.launcherQuery = "? ww"
        guard smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: explicit '? ww' prefix failed to trigger isAgentComposeIntent\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = "why is my mac hot"
        guard smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: multi-word English query failed to trigger isAgentComposeIntent\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = "看看今天 Cursor 发版报告，给个摘要"
        guard smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: natural-language query failed to trigger isAgentComposeIntent\n", stderr)
            return 1
        }
        // PM-05: Hysteresis keeps active agent compose intent above 8 chars and exits cleanly below 8 chars
        smokeModel.launcherQuery = "troubleshooting"
        guard smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: long query 'troubleshooting' failed to trigger isAgentComposeIntent\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = "troubleshoo"
        guard smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: hysteresis exited prematurely at 11 chars ('troubleshoo')\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = "trouble"
        guard !smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: hysteresis failed to exit below 8 chars ('trouble')\n", stderr)
            return 1
        }

        // Verify UI Zoom clamping & grid-snapped step helpers (⌘+ / ⌘- / ⌘0, PM-09)
        smokeModel.setUIZoomScale(0.85, showToast: false)
        guard smokeModel.uiZoomPercentage == 85 else {
            fputs("SMOKE_TEST_FAIL: setUIZoomScale(0.85) expected 85%, got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }
        smokeModel.zoomInUI()
        guard smokeModel.uiZoomPercentage == 90 else {
            fputs("SMOKE_TEST_FAIL: zoomInUI from 85% expected 90% (grid snap), got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }
        smokeModel.zoomInUI()
        guard smokeModel.uiZoomPercentage == 100 else {
            fputs("SMOKE_TEST_FAIL: zoomInUI from 90% expected 100%, got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }
        smokeModel.resetUIZoom()
        guard smokeModel.uiZoomPercentage == 100 else {
            fputs("SMOKE_TEST_FAIL: resetUIZoom expected 100%, got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }
        smokeModel.zoomInUI()
        guard smokeModel.uiZoomPercentage == 110 else {
            fputs("SMOKE_TEST_FAIL: zoomInUI expected 110%, got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }
        smokeModel.zoomOutUI()
        guard smokeModel.uiZoomPercentage == 100 else {
            fputs("SMOKE_TEST_FAIL: zoomOutUI expected 100%, got \(smokeModel.uiZoomPercentage)%\n", stderr)
            return 1
        }

        // Verify PM-01 / PM-10 / PM-15: accessibility overrides, effective material resolution, and typed banner severity
        let genBefore = smokeModel.accessibilityGeneration
        smokeModel.accessibilityOverrides = CapiAccessibilityOverrides(
            reduceMotion: false,
            reduceTransparency: true,
            increaseContrast: true
        )
        guard !smokeModel.prefersReducedMotion,
              smokeModel.prefersReducedTransparency,
              smokeModel.prefersIncreasedContrast,
              smokeModel.accessibilityGeneration > genBefore,
              smokeModel.effectiveMaterialStyle == .solidInkPaper,
              !MaterialStyle.liquidGlass.displayName.isEmpty
        else {
            fputs("SMOKE_TEST_FAIL: accessibility overrides or effectiveMaterialStyle resolution failed\n", stderr)
            return 1
        }
        smokeModel.accessibilityOverrides = nil
        smokeModel.showCockpitBanner("测试警告", severity: .warning)
        guard smokeModel.cockpitState.statusBanner == "测试警告",
              smokeModel.cockpitState.statusBannerSeverity == .warning
        else {
            fputs("SMOKE_TEST_FAIL: typed CockpitBannerSeverity assertion failed\n", stderr)
            return 1
        }
        smokeModel.cockpitStatusBanner = nil

        // 9. Raycast Baseline Parity Checks (Calculator / Window Snap / Quicklinks + Importer / Snippets / Scripts / File Search)
        smokeModel.launcherQuery = "ww"
        guard !smokeModel.isAgentComposeIntent, smokeModel.visibleLauncherTrayItems.isEmpty else {
            fputs("SMOKE_TEST_FAIL: query 'ww' unexpectedly matched non-empty items or agent compose\n", stderr)
            return 1
        }

        smokeModel.launcherQuery = "20% of 350"
        guard !smokeModel.isAgentComposeIntent,
              smokeModel.currentCalculatorResult?.copyValue == "70",
              case .calculator = smokeModel.visibleLauncherTrayItems.first
        else {
            fputs("SMOKE_TEST_FAIL: calculator evaluation failed for '20% of 350'\n", stderr)
            return 1
        }

        smokeModel.launcherQuery = "1 gb to mb"
        guard !smokeModel.isAgentComposeIntent,
              smokeModel.currentCalculatorResult?.copyValue == "1024"
        else {
            fputs("SMOKE_TEST_FAIL: unit conversion failed for '1 gb to mb'\n", stderr)
            return 1
        }

        smokeModel.launcherQuery = "左半屏"
        guard !smokeModel.isAgentComposeIntent,
              smokeModel.visibleLauncherTrayItems.contains(where: {
                  if case .windowSnap(let w) = $0 { return w.action == .leftHalf }
                  return false
              })
        else {
            fputs("SMOKE_TEST_FAIL: window snap matching failed for '左半屏'\n", stderr)
            return 1
        }

        smokeModel.launcherQuery = "g swift 6"
        guard !smokeModel.isAgentComposeIntent,
              case .quicklink(let qlMatch) = smokeModel.visibleLauncherTrayItems.first,
              qlMatch.extractedArgument == "swift 6"
        else {
            fputs("SMOKE_TEST_FAIL: quicklink keyword argument extraction failed for 'g swift 6'\n", stderr)
            return 1
        }

        let raycastImportJSON = Data("""
        {
          "quicklinks": [
            { "name": "Kooro Docs", "link": "https://example.com/?q={query}", "keyword": "cdoc" }
          ],
          "snippets": [
            { "name": "工程签名", "text": "Sent via Kooro on {date}", "keyword": ";sig" }
          ]
        }
        """.utf8)
        do {
            let summary = try ProductivityImporter.importJSON(
                data: raycastImportJSON,
                intoQuicklinks: smokeModel.quicklinkStore,
                intoSnippets: smokeModel.snippetStore
            )
            guard summary.importedQuicklinks == 1, summary.importedSnippets == 1 else {
                fputs("SMOKE_TEST_FAIL: ProductivityImporter summary mismatch\n", stderr)
                return 1
            }
        } catch {
            fputs("SMOKE_TEST_FAIL: ProductivityImporter failed: \(error)\n", stderr)
            return 1
        }
        smokeModel.reloadProductivityData()
        smokeModel.launcherQuery = ";sig"
        guard !smokeModel.isAgentComposeIntent,
              smokeModel.visibleLauncherTrayItems.contains(where: {
                  if case .snippet(let s) = $0 { return s.item.keyword == ";sig" }
                  return false
              })
        else {
            fputs("SMOKE_TEST_FAIL: snippet matching failed for ';sig'\n", stderr)
            return 1
        }

        let sampleScript = """
        #!/bin/zsh
        # @raycast.schemaVersion 1
        # @raycast.title 环境速览
        # @raycast.mode compact
        echo "OK"
        """
        do {
            _ = try smokeModel.scriptCommandStore.saveGeneratedScript(
                fileName: "smoke-overview.sh",
                content: sampleScript
            )
        } catch {
            fputs("SMOKE_TEST_FAIL: saveGeneratedScript failed: \(error)\n", stderr)
            return 1
        }
        smokeModel.reloadProductivityData()
        smokeModel.launcherQuery = "环境速览"
        guard !smokeModel.isAgentComposeIntent,
              smokeModel.visibleLauncherTrayItems.contains(where: {
                  if case .scriptCommand(let sc) = $0 { return sc.command.title == "环境速览" }
                  return false
              })
        else {
            fputs("SMOKE_TEST_FAIL: script command matching failed for '环境速览'\n", stderr)
            return 1
        }

        smokeModel.launcherQuery = "'年度合同"
        guard smokeModel.isFileSearchMode, !smokeModel.isAgentComposeIntent else {
            fputs("SMOKE_TEST_FAIL: file search trigger failed for ''年度合同'\n", stderr)
            return 1
        }
        smokeModel.launcherQuery = ""

        // 10. FlippedZoomHostView re-entrancy & geometry stability across non-1.0 zoom scales (regression for macOS 26.6.2 stack overflow)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        guard verifyZoomReentrancyStability(model: smokeModel, label: "smoke-test") else {
            return 1
        }

        let readyHarnesses = asyncCheckResult.harnessStatuses.filter(\.isReady).map { $0.kind.rawValue }
        print("Scanned \(items.count) items (yy: \(yyMatches.count), dt: \(dtMatches.count), wx: \(wxMatches.count))")
        print("Memory FTS5 hits (en: \(enHits.count), zh: \(zhHits.count)), Timeline entries: \(reloadedTimeline.entries.count), Speakers: \(clusterer.activeSpeakerCount), Harnesses ready: \(readyHarnesses)")
        print("SMOKE_TEST_OK")
        return 0
    }

    private static func makeSyntheticVoice(
        sampleRate: Double,
        frameCount: Int,
        harmonics: [(frequency: Double, amplitude: Float)]
    ) -> [Float] {
        var samples = [Float](repeating: 0, count: frameCount)
        let twoPi = 2.0 * Double.pi
        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            var value: Float = 0
            for harmonic in harmonics {
                value += harmonic.amplitude * Float(sin(twoPi * harmonic.frequency * t))
            }
            samples[i] = value * 0.5
        }
        return samples
    }

    private struct AsyncSmokeResult: Sendable {
        let guardrailSaved: Bool
        let factSaved: Bool
        let harnessStatuses: [HarnessStatus]
    }

    private nonisolated static func runBlockingAsyncChecks(vault: FileMemoryVault) -> AsyncSmokeResult {
        final class ResultBox: @unchecked Sendable {
            var value = AsyncSmokeResult(guardrailSaved: false, factSaved: false, harnessStatuses: [])
        }
        let box = ResultBox()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            let guardrail = try? await MemoryAssimilator.assimilateQuickNote(
                "记住：千万别停止 OrbStack 里的数据库容器",
                into: vault
            )
            let fact = try? await MemoryAssimilator.assimilateQuickNote(
                "remember: Local Redis listens on port 6380",
                into: vault
            )
            let statuses = await HarnessRegistry().checkAllStatuses()
            box.value = AsyncSmokeResult(
                guardrailSaved: guardrail?.kind == .guardrail,
                factSaved: fact?.kind == .fact,
                harnessStatuses: statuses
            )
            semaphore.signal()
        }
        semaphore.wait()
        return box.value
    }

    // MARK: - `--verify-uiux-gates` (Continuous Telemetry, 120fps Scroll, Top-Pin & Rim Pixel Gates)

    static func runVerifyUIUXGates() -> Int32 {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.finishLaunching()

        let ok1 = verifyTypingTelemetryGate()
        let ok2 = verifyModeResizeTopPinGate()
        let ok3 = verifyScrollPerformanceGate()
        let ok4 = verifyShadowAndRimPixelGate()
        let ok5 = verifyZeroMouseOnlyAndMouseCoexistenceGate()
        let ok6 = verifySnapshotDeterminismGate()
        let ok7 = verifyMenuBarShortcutsAndPermissionToastGate()
        let ok8 = verifySingleLoadingAndInputVerticalAlignmentGate()

        guard ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7 && ok8 else {
            fputs("UIUX_GATES_FAILED: typing=\(ok1) modeResize=\(ok2) scroll=\(ok3) rim=\(ok4) zeroMouseOnly=\(ok5) snapDet=\(ok6) menuAndToast=\(ok7) singleLoadAndAlign=\(ok8)\n", stderr)
            return 1
        }

        print("UIUX_GATES_ALL_OK")
        return 0
    }

    private static func verifyMenuBarShortcutsAndPermissionToastGate() -> Bool {
        let delegate = AppDelegate()
        let menu = delegate.buildStatusBarContextMenu()

        guard let launcherItem = menu.items.first(where: { $0.title.contains("打开搜索") }),
              launcherItem.title.contains("(⌘⌘)")
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: 打开搜索 menu item must advertise (⌘⌘)\n", stderr)
            return false
        }

        guard let meetingItem = menu.items.first(where: { $0.title.contains("记会") }),
              meetingItem.keyEquivalent == "m",
              meetingItem.keyEquivalentModifierMask.intersection([.control, .command]) == [.control, .command]
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: 开始记会 menu item must declare ⌃⌘M\n", stderr)
            return false
        }

        guard let clipboardItem = menu.items.first(where: { $0.title.contains("剪贴板历史") }),
              clipboardItem.keyEquivalent == "v",
              clipboardItem.keyEquivalentModifierMask.intersection([.shift, .command]) == [.shift, .command]
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: 剪贴板历史 menu item must declare ⇧⌘V\n", stderr)
            return false
        }

        guard let snapMenu = menu.items.first(where: { $0.title == "窗口分屏" })?.submenu,
              snapMenu.items.count == 12
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: 窗口分屏 submenu must expose 12 preset items\n", stderr)
            return false
        }

        for snapItem in snapMenu.items {
            guard !snapItem.keyEquivalent.isEmpty,
                  snapItem.keyEquivalentModifierMask.isSuperset(of: [.control, .option])
            else {
                fputs("UIUX_MENU_SHORTCUT_FAIL: snap item '\(snapItem.title)' missing ⌃⌥ shortcut hint\n", stderr)
                return false
            }
        }

        guard let settingsItem = menu.items.first(where: { $0.title == "设置…" }),
              settingsItem.keyEquivalent == ",",
              let quitItem = menu.items.first(where: { $0.title == "退出 Kooro" }),
              quitItem.keyEquivalent == "q"
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: 设置/退出 menu items missing ','/'q' keyEquivalents\n", stderr)
            return false
        }

        guard delegate.model.effectiveWindowSnapBinding(for: .leftHalf).compactLabel == "⌃⌥←" else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: effectiveWindowSnapBinding(.leftHalf) expected ⌃⌥←\n", stderr)
            return false
        }

        delegate.model.showTransientStatus("请先在系统设置中开启 Kooro 辅助功能权限", style: .warning)
        guard delegate.model.statusToastStyle == .warning,
              delegate.model.statusMessage == "请先在系统设置中开启 Kooro 辅助功能权限"
        else {
            fputs("UIUX_MENU_SHORTCUT_FAIL: Accessibility warning toast style failed to set .warning\n", stderr)
            return false
        }
        delegate.model.statusMessage = nil
        delegate.model.statusToastStyle = .success

        print("UIUX_MENU_AND_TOAST_OK: menu bar shortcuts & warning toast verified")
        return true
    }

    private struct AuditedCALayerFrame {
        let rect: CGRect
        let cornerRadius: CGFloat
    }

    private static func findNSViews<T: NSView>(of type: T.Type, in root: NSView) -> [T] {
        var result: [T] = []
        if let typed = root as? T {
            result.append(typed)
        }
        for sub in root.subviews {
            result.append(contentsOf: findNSViews(of: type, in: sub))
        }
        return result
    }

    private static func collectDeduplicatedCALayerFrames(in rootLayer: CALayer) -> [AuditedCALayerFrame] {
        var seenKeys: Set<String> = []
        var items: [AuditedCALayerFrame] = []

        func walk(_ layer: CALayer) {
            if !layer.isHidden, layer.opacity > 0.05 {
                let rect = rootLayer.convert(layer.bounds, from: layer)
                if rect.width > 1 && rect.height > 1 {
                    let radius = layer.cornerRadius
                    let key = "\(Int(rect.minX.rounded()))|\(Int(rect.minY.rounded()))|\(Int(rect.width.rounded()))|\(Int(rect.height.rounded()))|\(Int((radius * 2).rounded()))"
                    if seenKeys.insert(key).inserted {
                        items.append(AuditedCALayerFrame(rect: rect, cornerRadius: radius))
                    }
                }
            }
            for sub in layer.sublayers ?? [] {
                walk(sub)
            }
        }

        walk(rootLayer)
        return items
    }

    private static func measureOpaqueGlyphVerticalSpan(in view: NSView) -> (minRow: Int, maxRow: Int, height: Int)? {
        let w = max(1, Int(ceil(view.bounds.width)))
        let h = max(1, Int(ceil(view.bounds.height)))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: w * 4,
            bitsPerPixel: 32
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = ctx
        view.displayIgnoringOpacity(view.bounds, in: ctx)
        NSGraphicsContext.restoreGraphicsState()

        guard let ptr = rep.bitmapData else { return nil }
        var minRow = h
        var maxRow = -1
        for y in 0..<h {
            for x in 0..<w {
                let alpha = ptr[(y * w + x) * 4 + 3]
                if alpha > 20 {
                    if y < minRow { minRow = y }
                    if y > maxRow { maxRow = y }
                }
            }
        }
        guard maxRow >= minRow else { return nil }
        return (minRow, maxRow, h)
    }

    private static func verifySingleLoadingAndInputVerticalAlignmentGate() -> Bool {
        let baseSample = MenuBarCockpitState.singleStreamSample
        let workerOne = CockpitActiveWorker(
            id: "w-1",
            title: "我的电脑这会是不是很卡？",
            harnessName: "Antigravity",
            elapsedSeconds: 46,
            livePreview: nil
        )
        let workerTwo = CockpitActiveWorker(
            id: "w-2",
            title: "整理今日邮件与日程变更",
            harnessName: "Claude",
            elapsedSeconds: 18,
            livePreview: nil
        )

        func auditCockpitLoadingState(
            label: String,
            workers: [CockpitActiveWorker],
            streamingID: String?,
            streamingMarkdown: String?,
            expectedProgressIndicators: Int,
            expectedCancelCapsules: Int,
            expectedTopStripCards: Int,
            expectedInlineStreamCards: Int
        ) -> Bool {
            let state = MenuBarCockpitState(
                agentConfig: baseSample.agentConfig,
                tasks: [],
                selectedTaskID: nil,
                todos: baseSample.todos,
                meeting: CockpitMeetingState(
                    isRecording: false,
                    isFinalizing: false,
                    elapsedSeconds: 0,
                    audioSourceLabel: "双轨",
                    activeTitle: nil,
                    liveTranscriptPreview: nil
                ),
                memoryFootprint: baseSample.memoryFootprint,
                launcherShortcutLabel: baseSample.launcherShortcutLabel,
                statusBanner: nil,
                streamItems: [
                    CockpitStreamItem(
                        id: "u-turn-1",
                        kind: .user,
                        timestampLabel: "15:55",
                        viaLauncher: false,
                        markdownBody: "我的电脑这会是不是很卡？"
                    )
                ],
                activeWorkers: workers,
                liveStreamingMarkdown: streamingMarkdown,
                liveStreamingEngineBadge: "Antigravity · Gemini",
                guardrailsPreview: baseSample.guardrailsPreview,
                statusBannerSeverity: .info,
                liveStreamingEntryID: streamingID
            )

            let cockpitZoom = PanelZoomState(effectiveScale: 1.0)
            var measuredH: CGFloat = 520
            var panelRef: LauncherPanel?
            let rootView = CockpitPanelRootView(
                state: state,
                palette: .dark,
                surface: .smokedDark,
                materialStyle: .liquidGlass,
                callbacks: MenuBarCockpitCallbacks(),
                isSnapshotMode: false,
                zoomState: cockpitZoom,
                onMeasuredHeight: { newH in
                    measuredH = newH
                    panelRef?.updateSizeKeepingTopCenter(width: 380, height: newH, zoomScale: 1.0)
                }
            )
            .preferredColorScheme(.dark)

            let hostingView = NSHostingView(rootView: rootView)
            hostingView.wantsLayer = true
            hostingView.layer?.backgroundColor = NSColor.clear.cgColor
            hostingView.appearance = NSAppearance(named: .darkAqua)

            let panel = LauncherPanel(contentView: hostingView, zoomState: cockpitZoom)
            panel.appearance = hostingView.appearance
            panelRef = panel
            defer {
                panel.orderOut(nil)
                panelRef = nil
            }

            panel.presentAnchoredBelowStatusItem(
                statusButton: nil,
                width: 380,
                height: measuredH,
                zoomScale: 1.0,
                reduceMotion: true
            )
            hostingView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.14))
            panel.updateSizeKeepingTopCenter(width: 380, height: measuredH, zoomScale: 1.0)
            hostingView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))

            let progressCount = findNSViews(of: NSProgressIndicator.self, in: hostingView)
                .filter { !$0.isHiddenOrHasHiddenAncestor }
                .count
            let expectedProgress = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : expectedProgressIndicators
            guard progressCount == expectedProgress else {
                fputs(
                    "UIUX_SINGLE_LOAD_FAIL (\(label)): expected \(expectedProgress) NSProgressIndicators, found \(progressCount)\n",
                    stderr
                )
                return false
            }

            guard let rootLayer = hostingView.layer else {
                fputs("UIUX_SINGLE_LOAD_FAIL (\(label)): hostingView.layer is nil\n", stderr)
                return false
            }
            let dedupedLayers = collectDeduplicatedCALayerFrames(in: rootLayer)
            let cancelCapsules = dedupedLayers.filter { item in
                let r = item.rect
                return abs(r.height - 20.0) <= 0.8
                    && r.width >= 30.0 && r.width <= 62.0
                    && item.cornerRadius >= 9.6
            }
            guard cancelCapsules.count == expectedCancelCapsules else {
                fputs(
                    "UIUX_SINGLE_LOAD_FAIL (\(label)): expected \(expectedCancelCapsules) cancel capsule(s), found \(cancelCapsules.count) (\(cancelCapsules.map { $0.rect }))\n",
                    stderr
                )
                return false
            }

            let fullWidthLoadingCards = dedupedLayers.filter { item in
                let r = item.rect
                return abs(item.cornerRadius - 14.0) <= 0.8 && r.width >= 340.0
            }
            guard fullWidthLoadingCards.count == expectedCancelCapsules else {
                fputs(
                    "UIUX_SINGLE_LOAD_FAIL (\(label)): expected \(expectedCancelCapsules) 14pt loading card(s), found \(fullWidthLoadingCards.count) (\(fullWidthLoadingCards.map { $0.rect }))\n",
                    stderr
                )
                return false
            }

            guard let streamScrollView = findNSScrollViews(in: hostingView).first else {
                fputs("UIUX_SINGLE_LOAD_FAIL (\(label)): missing timeline NSScrollView\n", stderr)
                return false
            }
            let scrollRect = hostingView.convert(streamScrollView.bounds, from: streamScrollView)
            let topStripCards = fullWidthLoadingCards.filter { $0.rect.maxY <= scrollRect.minY + 4.0 }
            let inlineStreamCards = fullWidthLoadingCards.filter { $0.rect.minY >= scrollRect.minY - 4.0 }
            guard topStripCards.count == expectedTopStripCards,
                  inlineStreamCards.count == expectedInlineStreamCards
            else {
                fputs(
                    "UIUX_SINGLE_LOAD_FAIL (\(label)): expected topStrip=\(expectedTopStripCards) inlineStream=\(expectedInlineStreamCards), got topStrip=\(topStripCards.count) inlineStream=\(inlineStreamCards.count) scrollRect=\(scrollRect) cards=\(fullWidthLoadingCards.map { $0.rect })\n",
                    stderr
                )
                return false
            }
            return true
        }

        // Case 1: Single active worker in thinking state -> ONLY inline streaming card (0 top strip, 1 inline card)
        guard auditCockpitLoadingState(
            label: "single-worker-thinking",
            workers: [workerOne],
            streamingID: "w-1",
            streamingMarkdown: "",
            expectedProgressIndicators: 0,
            expectedCancelCapsules: 1,
            expectedTopStripCards: 0,
            expectedInlineStreamCards: 1
        ) else { return false }

        // Case 2: Single active worker in active streaming state -> ONLY inline streaming card (0 top strip, 1 inline card)
        guard auditCockpitLoadingState(
            label: "single-worker-streaming",
            workers: [workerOne],
            streamingID: "w-1",
            streamingMarkdown: "正在检查 CPU 与内存压力…",
            expectedProgressIndicators: 0,
            expectedCancelCapsules: 1,
            expectedTopStripCards: 0,
            expectedInlineStreamCards: 1
        ) else { return false }

        // Case 3: Detached background worker (no inline turn) -> ONLY top strip (1 top strip, 0 inline card)
        guard auditCockpitLoadingState(
            label: "detached-worker-only",
            workers: [workerOne],
            streamingID: nil,
            streamingMarkdown: nil,
            expectedProgressIndicators: 1,
            expectedCancelCapsules: 1,
            expectedTopStripCards: 1,
            expectedInlineStreamCards: 0
        ) else { return false }

        // Case 4: Two concurrent workers (1 background + 1 inline) -> 1 top strip + 1 inline card = 2 total, never 3
        guard auditCockpitLoadingState(
            label: "two-workers-background-plus-inline",
            workers: [workerOne, workerTwo],
            streamingID: "w-2",
            streamingMarkdown: "",
            expectedProgressIndicators: 1,
            expectedCancelCapsules: 2,
            expectedTopStripCards: 1,
            expectedInlineStreamCards: 1
        ) else { return false }

        // Check B: Input & sibling button vertical alignment across Cockpit, Launcher & Clipboard at 1.0x and 1.4x zoom
        for scale in [CGFloat(1.0), CGFloat(1.4)] {
            // B1. Cockpit bottom composer alignment
            do {
                let cockpitZoom = PanelZoomState(effectiveScale: scale)
                var measuredH: CGFloat = 500
                var panelRef: LauncherPanel?
                let rootView = CockpitPanelRootView(
                    state: baseSample,
                    palette: .dark,
                    surface: .smokedDark,
                    materialStyle: .liquidGlass,
                    callbacks: MenuBarCockpitCallbacks(),
                    isSnapshotMode: false,
                    zoomState: cockpitZoom,
                    onMeasuredHeight: { newH in
                        measuredH = newH
                        panelRef?.updateSizeKeepingTopCenter(width: 380, height: newH, zoomScale: scale)
                    }
                )
                .preferredColorScheme(.dark)

                let hostingView = NSHostingView(rootView: rootView)
                hostingView.wantsLayer = true
                hostingView.layer?.backgroundColor = NSColor.clear.cgColor
                hostingView.appearance = NSAppearance(named: .darkAqua)

                let panel = LauncherPanel(contentView: hostingView, zoomState: cockpitZoom)
                panel.appearance = hostingView.appearance
                panelRef = panel
                defer {
                    panel.orderOut(nil)
                    panelRef = nil
                }

                panel.presentAnchoredBelowStatusItem(
                    statusButton: nil,
                    width: 380,
                    height: measuredH,
                    zoomScale: scale,
                    reduceMotion: true
                )
                RunLoop.current.run(until: Date().addingTimeInterval(0.14))
                panel.updateSizeKeepingTopCenter(width: 380, height: measuredH, zoomScale: scale)
                hostingView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))

                guard let inputField = findFocusableInputs(in: hostingView).first(where: { $0.inputFieldIdentifier == "cockpit" }),
                      let rootLayer = hostingView.layer
                else {
                    fputs("UIUX_ALIGN_FAIL (cockpit@\(scale)x): missing cockpit input field\n", stderr)
                    return false
                }
                let eff = panel.currentEffectiveScale
                let inputView = inputField.backingViewForLayerAudit
                let inputRect = hostingView.convert(inputView.bounds, from: inputView)
                let layers = collectDeduplicatedCALayerFrames(in: rootLayer)

                guard let composerCapsule = layers.first(where: { item in
                    let r = item.rect
                    return r.width >= 320 * eff
                        && r.height >= 28 * eff && r.height <= 46 * eff
                        && item.cornerRadius >= 14 * eff
                        && r.contains(CGPoint(x: inputRect.midX, y: inputRect.midY))
                }) else {
                    fputs("UIUX_ALIGN_FAIL (cockpit@\(eff)x): missing single-line composer capsule around \(inputRect)\n", stderr)
                    return false
                }

                guard let sendCircle = layers.first(where: { item in
                    let r = item.rect
                    return abs(r.width - 24 * eff) <= max(2.5, 2.5 * eff)
                        && abs(r.height - 24 * eff) <= max(2.5, 2.5 * eff)
                        && item.cornerRadius >= 11 * eff
                        && composerCapsule.rect.contains(CGPoint(x: r.midX, y: r.midY))
                }) else {
                    fputs("UIUX_ALIGN_FAIL (cockpit@\(eff)x): missing 24pt send circle inside composer capsule \(composerCapsule.rect)\n", stderr)
                    return false
                }

                let topGap = inputRect.minY - composerCapsule.rect.minY
                let bottomGap = composerCapsule.rect.maxY - inputRect.maxY
                let inputDelta = abs(inputRect.midY - composerCapsule.rect.midY)
                let buttonDelta = abs(sendCircle.rect.midY - composerCapsule.rect.midY)
                let pairDelta = abs(sendCircle.rect.midY - inputRect.midY)
                let gapAsymmetry = abs(topGap - bottomGap)
                guard inputDelta <= 1.5 * eff,
                      buttonDelta <= 1.5 * eff,
                      pairDelta <= 1.5 * eff,
                      gapAsymmetry <= 2.0 * eff
                else {
                    fputs(
                        "UIUX_ALIGN_FAIL (cockpit@\(eff)x): capsule=\(composerCapsule.rect) input=\(inputRect) send=\(sendCircle.rect) topGap=\(topGap) botGap=\(bottomGap) deltas=(\(inputDelta), \(buttonDelta), \(pairDelta))\n",
                        stderr
                    )
                    return false
                }
            }

            // B2. Launcher (idle + 1-line compose) & Clipboard search field vertical alignment
            do {
                let fm = FileManager.default
                let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-align-gate-\(UUID().uuidString)", isDirectory: true)
                defer { try? fm.removeItem(at: scratchDir) }
                try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

                let (model, seededIDs) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
                model.updatePreferences { $0.materialStyle = .liquidGlass }
                model.setUIZoomScale(Double(scale), showToast: false)

                let zoomState = PanelZoomState(effectiveScale: scale)
                let hostingView = NSHostingView(
                    rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
                )
                hostingView.wantsLayer = true
                hostingView.layer?.backgroundColor = NSColor.clear.cgColor
                hostingView.appearance = NSAppearance(named: .darkAqua)

                let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
                panel.appearance = hostingView.appearance
                wirePanelSizingCallbacks(panel: panel, model: model)
                defer {
                    panel.orderOut(nil)
                    model.onPanelSizeNeeded = nil
                    model.onPanelHeightNeeded = nil
                }

                // Launcher idle -> clipboard pill vs input
                model.prepareForSummon(mode: .launcher, previousApp: nil)
                panel.presentAtCursorScreen(
                    width: model.desiredPanelWidth,
                    height: model.desiredPanelHeight,
                    zoomScale: scale,
                    normalizedTopY: 0.90,
                    reduceMotion: true,
                    preferredFocusIdentifier: "launcher",
                    animated: false
                )
                hostingView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))

                guard let launcherInput = findFocusableInputs(in: hostingView).first(where: { $0.inputFieldIdentifier == "launcher" }),
                      let rootLayer = hostingView.layer
                else {
                    fputs("UIUX_ALIGN_FAIL (launcher-idle@\(scale)x): missing launcher input\n", stderr)
                    return false
                }
                let idleEff = panel.currentEffectiveScale
                let launcherInputRect = hostingView.convert(launcherInput.backingViewForLayerAudit.bounds, from: launcherInput.backingViewForLayerAudit)
                let idleLayers = collectDeduplicatedCALayerFrames(in: rootLayer)
                guard let clipPill = idleLayers.first(where: { item in
                    let r = item.rect
                    return abs(r.height - 26 * idleEff) <= max(2.5, 2.5 * idleEff)
                        && r.width >= 60 * idleEff
                        && r.minX > launcherInputRect.maxX - 4
                        && item.cornerRadius >= 12 * idleEff
                        && abs(r.midY - launcherInputRect.midY) <= 12 * idleEff
                }) else {
                    fputs("UIUX_ALIGN_FAIL (launcher-idle@\(idleEff)x): missing trailing clipboard capsule near \(launcherInputRect)\n", stderr)
                    return false
                }
                guard abs(clipPill.rect.midY - launcherInputRect.midY) <= 1.5 * idleEff else {
                    fputs("UIUX_ALIGN_FAIL (launcher-idle@\(idleEff)x): clipPill=\(clipPill.rect) vs input=\(launcherInputRect)\n", stderr)
                    return false
                }

                // Launcher stage 1-line compose -> Row 1 .send circle vs input
                model.launcherStageMode = .recall(entryID: seededIDs.approvalEntryID)
                model.launcherQuery = "补充说明"
                hostingView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.32))
                hostingView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                let composeEff = panel.currentEffectiveScale
                let composeInputRect = hostingView.convert(launcherInput.backingViewForLayerAudit.bounds, from: launcherInput.backingViewForLayerAudit)
                let composeLayers = collectDeduplicatedCALayerFrames(in: rootLayer)
                guard let launcherSendCircle = composeLayers.first(where: { item in
                    let r = item.rect
                    return abs(r.width - 24 * composeEff) <= max(2.5, 2.5 * composeEff)
                        && abs(r.height - 24 * composeEff) <= max(2.5, 2.5 * composeEff)
                        && r.minX > composeInputRect.maxX - 4
                        && item.cornerRadius >= 11 * composeEff
                        && abs(r.midY - composeInputRect.midY) <= 12 * composeEff
                }) else {
                    fputs("UIUX_ALIGN_FAIL (launcher-compose@\(composeEff)x): missing trailing send circle near \(composeInputRect)\n", stderr)
                    return false
                }
                guard abs(launcherSendCircle.rect.midY - composeInputRect.midY) <= 1.5 * composeEff else {
                    fputs("UIUX_ALIGN_FAIL (launcher-compose@\(composeEff)x): sendCircle=\(launcherSendCircle.rect) vs input=\(composeInputRect)\n", stderr)
                    return false
                }

                // Clipboard header -> count badge capsule vs search field
                model.launcherStageMode = .idle
                model.launcherQuery = ""
                model.enterClipboardHistory()
                hostingView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
                let clipEff = panel.currentEffectiveScale
                guard let clipboardInput = findFocusableInputs(in: hostingView).first(where: { $0.inputFieldIdentifier == "clipboard" }) else {
                    fputs("UIUX_ALIGN_FAIL (clipboard@\(clipEff)x): missing clipboard search field\n", stderr)
                    return false
                }
                let clipboardInputRect = hostingView.convert(clipboardInput.backingViewForLayerAudit.bounds, from: clipboardInput.backingViewForLayerAudit)
                let clipboardLayers = collectDeduplicatedCALayerFrames(in: rootLayer)
                guard let countBadge = clipboardLayers.first(where: { item in
                    let r = item.rect
                    return abs(r.height - 22 * clipEff) <= max(2.5, 2.5 * clipEff)
                        && r.minX > clipboardInputRect.maxX - 4
                        && item.cornerRadius >= 10 * clipEff
                        && abs(r.midY - clipboardInputRect.midY) <= 12 * clipEff
                }) else {
                    fputs("UIUX_ALIGN_FAIL (clipboard@\(clipEff)x): missing count capsule near \(clipboardInputRect)\n", stderr)
                    return false
                }
                guard abs(countBadge.rect.midY - clipboardInputRect.midY) <= 1.5 * clipEff else {
                    fputs("UIUX_ALIGN_FAIL (clipboard@\(clipEff)x): countBadge=\(countBadge.rect) vs input=\(clipboardInputRect)\n", stderr)
                    return false
                }
            }
        }

        // Check C: Pixel-level glyph optical centering in CapiComposerTextView (placeholder & typed text) and CapiNativeTextField
        for fontSize in [CGFloat(13.0), CGFloat(15.5)] {
            let lineH = (fontSize * 1.42).rounded()

            let placeholderView = CapiComposerTextView(frame: NSRect(x: 0, y: 0, width: 260, height: lineH))
            placeholderView.updateStyling(
                fontSize: fontSize,
                kern: -0.16,
                textColor: .white,
                placeholderColor: .white,
                caretColor: .white,
                placeholder: "跟 Kooro 说点什么，或直接接着追问…"
            )
            placeholderView.layoutManager?.ensureLayout(for: placeholderView.textContainer!)

            let typedView = CapiComposerTextView(frame: NSRect(x: 0, y: 0, width: 260, height: lineH))
            typedView.string = "跟 Kooro 说点什么"
            typedView.updateStyling(
                fontSize: fontSize,
                kern: -0.16,
                textColor: .white,
                placeholderColor: .white,
                caretColor: .white,
                placeholder: ""
            )
            typedView.layoutManager?.ensureLayout(for: typedView.textContainer!)

            guard let phSpan = measureOpaqueGlyphVerticalSpan(in: placeholderView),
                  let txSpan = measureOpaqueGlyphVerticalSpan(in: typedView)
            else {
                fputs("UIUX_PIXEL_ALIGN_FAIL (composer@\(fontSize)pt): unable to measure glyph bitmap span\n", stderr)
                return false
            }

            let phMid = Double(phSpan.minRow + phSpan.maxRow + 1) / 2.0
            let txMid = Double(txSpan.minRow + txSpan.maxRow + 1) / 2.0
            let targetMid = Double(phSpan.height) / 2.0
            guard abs(phMid - targetMid) <= 1.5,
                  abs(txMid - targetMid) <= 1.5,
                  abs(phMid - txMid) <= 1.0
            else {
                fputs(
                    "UIUX_PIXEL_ALIGN_FAIL (composer@\(fontSize)pt): phMid=\(phMid) txMid=\(txMid) target=\(targetMid)\n",
                    stderr
                )
                return false
            }
        }

        let searchField = CapiNativeTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.font = NSFont.systemFont(ofSize: 15.5, weight: .regular)
        searchField.textColor = .white
        searchField.stringValue = "筛选剪贴板历史…"
        guard let sfSpan = measureOpaqueGlyphVerticalSpan(in: searchField) else {
            fputs("UIUX_PIXEL_ALIGN_FAIL (searchField): unable to measure glyph bitmap span\n", stderr)
            return false
        }
        let sfMid = Double(sfSpan.minRow + sfSpan.maxRow + 1) / 2.0
        let sfTarget = Double(sfSpan.height) / 2.0
        guard abs(sfMid - sfTarget) <= 1.5 else {
            fputs("UIUX_PIXEL_ALIGN_FAIL (searchField): sfMid=\(sfMid) target=\(sfTarget) span=(\(sfSpan.minRow)..\(sfSpan.maxRow)/\(sfSpan.height))\n", stderr)
            return false
        }

        print("UIUX_SINGLE_LOAD_AND_ALIGN_OK: single loading strip/inline dedup + 1.0x/1.4x compositor symmetry + pixel glyph centering verified")
        return true
    }

    private static func wirePanelSizingCallbacks(panel: LauncherPanel, model: CapiAppModel) {
        model.onPanelSizeNeeded = { [weak panel, weak model] newW, newH in
            guard let model, let panel, panel.isVisible else { return }
            let targetFieldID = (model.surfaceMode == .clipboard) ? "clipboard" : "launcher"
            panel.syncPreferredFocusIdentifier(targetFieldID)
            panel.updateSizeKeepingTopCenter(
                width: newW,
                height: newH,
                zoomScale: model.uiZoomScale,
                reduceMotion: false
            )
        }
        model.onPanelHeightNeeded = { [weak panel, weak model] newH in
            guard let model, let panel, panel.isVisible else { return }
            panel.updateHeightKeepingTopEdge(
                newH,
                zoomScale: model.uiZoomScale,
                reduceMotion: false
            )
        }
    }

    private static func findNSScrollViews(in root: NSView) -> [NSScrollView] {
        var result: [NSScrollView] = []
        if let sv = root as? NSScrollView, !(sv is CapiMultilineScrollView) {
            result.append(sv)
        }
        for sub in root.subviews {
            result.append(contentsOf: findNSScrollViews(in: sub))
        }
        return result
    }

    private static func collectVisibleRowFrames(in root: NSView, minY: CGFloat, maxY: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        func walk(_ view: NSView) {
            if let btn = view as? NSButton, !btn.isHiddenOrHasHiddenAncestor, btn.alphaValue > 0.05 {
                let rectInWin = btn.convert(btn.bounds, to: nil)
                if rectInWin.height >= 30 && rectInWin.height <= 50 && rectInWin.width >= 300,
                   rectInWin.maxY > minY, rectInWin.minY < maxY
                {
                    frames.append(rectInWin)
                }
            }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(root)
        return frames
    }

    private static func countOverlappingRowFrames(in root: NSView, visibleMinY: CGFloat, visibleMaxY: CGFloat) -> Int {
        let frames = collectVisibleRowFrames(in: root, minY: visibleMinY, maxY: visibleMaxY)
        var overlaps = 0
        for i in frames.indices {
            for j in (i + 1)..<frames.count {
                let inter = frames[i].intersection(frames[j])
                if !inter.isNull && inter.height > 1.5 && inter.width > 50 {
                    overlaps += 1
                }
            }
        }
        return overlaps
    }

    private static func verifyTypingTelemetryGate() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-typing-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        guard !panel.hasShadow else {
            fputs("UIUX_TYPING_FAIL: LauncherPanel.hasShadow must be false to avoid macOS dark-mode black rim\n", stderr)
            return false
        }

        wirePanelSizingCallbacks(panel: panel, model: model)
        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
        }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: false,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))

        // Warm CoreText/SwiftUI glyph caches across all query classes before steady-state typing measurement
        for q in ["x", "w", "wx", "wxw", "clip", ""] {
            model.launcherQuery = q
            panel.zoomHostView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))

        let baselineCardTopY = panel.frame.maxY - LauncherPanel.shadowGutter
        let baselineHeight = panel.frame.height
        let baselineInputTopY: CGFloat? = findFocusableInputs(in: hostingView).first.map {
            $0.backingViewForLayerAudit.convert($0.backingViewForLayerAudit.bounds, to: nil).maxY + panel.frame.minY
        }

        let isCI = ProcessInfo.processInfo.environment["CI"] == "true"
            || ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
        let cpuP50Limit = isCI ? 25.0 : 14.0
        let cpuP95Limit = isCI ? 45.0 : 28.0
        let commitP95Limit = isCI ? 55.0 : 28.0
        let clock = ContinuousClock()
        let sequence = ["x", "w", "wx", "wxw", "wx", "w", "", "clip"]

        var maxCardTopDrift: CGFloat = 0
        var maxInputTopDrift: CGFloat = 0
        var maxHostTear: CGFloat = 0
        var overlappingRows = 0
        var typingHeightChanges = 0
        var totalSamples = 0
        var bestCpuP50 = Double.greatestFiniteMagnitude
        var bestCpuP95 = Double.greatestFiniteMagnitude
        var bestCommitP95 = Double.greatestFiniteMagnitude
        var bestBreakdown = ""
        var timingPassed = false

        for _ in 0..<2 {
            var cpuKeystrokeMs: [(String, Double)] = []
            var commitKeystrokeMs: [Double] = []
            maxCardTopDrift = 0
            maxInputTopDrift = 0
            maxHostTear = 0
            overlappingRows = 0
            typingHeightChanges = 0
            totalSamples = 0

            func sample(checkFixedHeight: Bool) {
                panel.zoomHostView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                totalSamples += 1

                let cardTopY = panel.frame.maxY - LauncherPanel.shadowGutter
                maxCardTopDrift = max(maxCardTopDrift, abs(cardTopY - baselineCardTopY))

                if let baseInput = baselineInputTopY,
                   let curInput = findFocusableInputs(in: hostingView).first.map({
                       $0.backingViewForLayerAudit.convert($0.backingViewForLayerAudit.bounds, to: nil).maxY + panel.frame.minY
                   })
                {
                    maxInputTopDrift = max(maxInputTopDrift, abs(curInput - baseInput))
                }

                let tear = abs(panel.frame.height - panel.zoomHostView.frame.height)
                maxHostTear = max(maxHostTear, tear)

                if checkFixedHeight && abs(panel.frame.height - baselineHeight) > 0.5 {
                    typingHeightChanges += 1
                }

                let overlaps = countOverlappingRowFrames(
                    in: hostingView,
                    visibleMinY: LauncherPanel.shadowGutter,
                    visibleMaxY: panel.frame.height - LauncherPanel.shadowGutter
                )
                overlappingRows += overlaps
            }

            for _ in 0..<3 {
                model.launcherQuery = ""
                panel.zoomHostView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                for query in sequence {
                    let cpuD = clock.measure {
                        model.launcherQuery = query
                        panel.zoomHostView.layoutSubtreeIfNeeded()
                    }
                    let commitD = clock.measure {
                        panel.displayIfNeeded()
                    }
                    let cpuMs = durationMilliseconds(cpuD)
                    let commitMs = durationMilliseconds(commitD)
                    cpuKeystrokeMs.append((query, cpuMs))
                    commitKeystrokeMs.append(commitMs)
                    for _ in 0..<4 {
                        sample(checkFixedHeight: true)
                        RunLoop.current.run(until: Date().addingTimeInterval(0.008))
                    }
                }
            }

            model.moveSelection(delta: 1)
            for _ in 0..<5 {
                sample(checkFixedHeight: true)
                RunLoop.current.run(until: Date().addingTimeInterval(0.008))
            }
            model.moveSelection(delta: 1)
            for _ in 0..<5 {
                sample(checkFixedHeight: true)
                RunLoop.current.run(until: Date().addingTimeInterval(0.008))
            }
            model.moveSelection(delta: -1)
            for _ in 0..<5 {
                sample(checkFixedHeight: true)
                RunLoop.current.run(until: Date().addingTimeInterval(0.008))
            }

            // Geometric and overlap invariants must pass on EVERY trial with 0 tolerance:
            guard totalSamples >= 100,
                  maxCardTopDrift <= 0.5,
                  maxInputTopDrift <= 0.5,
                  typingHeightChanges == 0,
                  maxHostTear <= 0.5,
                  overlappingRows == 0
            else {
                fputs(
                    String(
                        format: "UIUX_TYPING_FAIL: samples=%d cardTopDrift=%.2f inputTopDrift=%.2f heightChanges=%d hostTear=%.2f overlaps=%d\n",
                        totalSamples, maxCardTopDrift, maxInputTopDrift, typingHeightChanges, maxHostTear, overlappingRows
                    ),
                    stderr
                )
                return false
            }

            let sortedCpuMs = cpuKeystrokeMs.map(\.1).sorted()
            let sortedCommitMs = commitKeystrokeMs.sorted()
            let cpuP50 = sortedCpuMs[min(sortedCpuMs.count - 1, Int(Double(sortedCpuMs.count) * 0.50))]
            let cpuP95 = sortedCpuMs[min(sortedCpuMs.count - 1, Int(Double(sortedCpuMs.count) * 0.95))]
            let commitP95 = sortedCommitMs[min(sortedCommitMs.count - 1, Int(Double(sortedCommitMs.count) * 0.95))]
            let breakdown = cpuKeystrokeMs.prefix(8).map { "\($0.0):\(String(format: "%.1f", $0.1))" }.joined(separator: " ")

            if cpuP95 < bestCpuP95 || (cpuP95 <= cpuP95Limit && commitP95 < bestCommitP95) {
                bestCpuP50 = cpuP50
                bestCpuP95 = cpuP95
                bestCommitP95 = commitP95
                bestBreakdown = breakdown
            }
            if cpuP50 <= cpuP50Limit && cpuP95 <= cpuP95Limit && commitP95 <= commitP95Limit {
                timingPassed = true
                break
            }
        }

        guard timingPassed else {
            fputs(
                String(
                    format: "UIUX_TYPING_FAIL: samples=%d cardTopDrift=%.2f inputTopDrift=%.2f heightChanges=%d hostTear=%.2f overlaps=%d cpuP50Ms=%.2f cpuP95Ms=%.2f commitP95Ms=%.2f [sample1: %@]\n",
                    totalSamples, maxCardTopDrift, maxInputTopDrift, typingHeightChanges, maxHostTear, overlappingRows, bestCpuP50, bestCpuP95, bestCommitP95, bestBreakdown
                ),
                stderr
            )
            return false
        }

        print(
            String(
                format: "UIUX_TYPING_TELEMETRY_OK: samples=%d maxCardTopDrift=%.2f maxInputTopDrift=%.2f typingHeightChanges=%d overlaps=%d cpuP50Ms=%.2f cpuP95Ms=%.2f commitP95Ms=%.2f",
                totalSamples, maxCardTopDrift, maxInputTopDrift, typingHeightChanges, overlappingRows, bestCpuP50, bestCpuP95, bestCommitP95
            )
        )
        return true
    }

    private static func verifyModeResizeTopPinGate() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-resize-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        wirePanelSizingCallbacks(panel: panel, model: model)
        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
        }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: false,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))

        let baselineCardTopY = panel.frame.maxY - LauncherPanel.shadowGutter
        let baselineInputOffsetFromTop: CGFloat? = Self.measureFocusableInputTopOffsetPt(panel: panel, hostingView: hostingView)
        var maxCardTopDrift: CGFloat = 0
        var maxInputTopDrift: CGFloat = 0
        var maxPresInputDrift: CGFloat = 0
        var maxHostTear: CGFloat = 0
        var maxGeomCAAnims = 0
        var maxBitmapTopDriftPt: CGFloat = 0
        var totalSamples = 0

        func pumpAndSample(for duration: TimeInterval, allowInputCheck: Bool = true) {
            let steps = max(1, Int((duration / 0.008).rounded()))
            for _ in 0..<steps {
                panel.zoomHostView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
                totalSamples += 1
                let cardTopY = panel.frame.maxY - LauncherPanel.shadowGutter
                maxCardTopDrift = max(maxCardTopDrift, abs(cardTopY - baselineCardTopY))
                maxHostTear = max(maxHostTear, abs(panel.frame.height - panel.zoomHostView.frame.height))
                if allowInputCheck,
                   let baseIn = baselineInputOffsetFromTop,
                   let curIn = Self.measureFocusableInputTopOffsetPt(panel: panel, hostingView: hostingView)
                {
                    maxInputTopDrift = max(maxInputTopDrift, abs(curIn - baseIn))
                }
                if allowInputCheck,
                   let baseIn = baselineInputOffsetFromTop,
                   let presIn = Self.measureInputPresentationTopOffsetPt(panel: panel, hostingView: hostingView)
                {
                    maxPresInputDrift = max(maxPresInputDrift, abs(presIn - baseIn))
                }
                maxGeomCAAnims = max(maxGeomCAAnims, Self.countGeometryCALayerAnimations(in: panel.zoomHostView.layer))
                RunLoop.current.run(until: Date().addingTimeInterval(0.008))
            }
        }

        // 0. Gate G-19: CJK Compose -> Backspace Hysteresis -> Instant Delete-All (`""`) Zero-Flash Stress Cycle
        let baselineBitmapTopPt = Self.measureRenderedCardTopOffsetPt(
            captureView: panel.zoomHostView,
            shadowGutter: LauncherPanel.shadowGutter
        )
        let cjkSequence = ["j", "ji", "今", "今天", "今天天气怎么样", "今天", "今", "", "今天天气怎么样", ""]
        var sawCompose = false
        var hysteresisMaintained = false
        for step in cjkSequence {
            let prevAgentIntent = model.isAgentComposeIntent
            let preBitmapPt = prevAgentIntent
                ? Self.measureRenderedCardTopOffsetPt(captureView: panel.zoomHostView, shadowGutter: LauncherPanel.shadowGutter)
                : nil
            model.launcherQuery = step
            if step == "今天" {
                sawCompose = sawCompose || model.isAgentComposeIntent
            }
            if step == "今" && prevAgentIntent {
                hysteresisMaintained = hysteresisMaintained || model.isAgentComposeIntent
            }
            pumpAndSample(for: step.isEmpty ? 0.24 : 0.08, allowInputCheck: true)
            if step.isEmpty,
               let baseBm = baselineBitmapTopPt ?? preBitmapPt,
               let curBm = Self.measureRenderedCardTopOffsetPt(captureView: panel.zoomHostView, shadowGutter: LauncherPanel.shadowGutter)
            {
                maxBitmapTopDriftPt = max(maxBitmapTopDriftPt, abs(curBm - baseBm))
            }
        }

        // 1. Idle (368pt) -> Agent Compose (shrink)
        let xURL = "https://x.com/dotey/status/2129132435556241641?a=sABktF02Sp4KEto8Gq4&s=46"
        if let extraction = ComposerPastedChip.evaluatePaste(xURL) {
            model.appendLauncherPastedChips(extraction.chips)
        }
        model.launcherQuery = "帮我提炼核心结论"
        pumpAndSample(for: 0.36, allowInputCheck: false)
        let composeHeight = panel.frame.height

        // 2. Agent Compose -> 8-line multiline (grow)
        if let chip = model.launcherPastedChips.first {
            model.expandLauncherPastedChip(chip)
        }
        model.launcherQuery = (1...8).map { "Line \($0): top-pinned resize check" }.joined(separator: "\n")
        pumpAndSample(for: 0.36, allowInputCheck: false)
        let expandedHeight = panel.frame.height

        // 3. Esc -> back to Idle (grow)
        model.handleEscape()
        pumpAndSample(for: 0.36, allowInputCheck: true)

        // 4. Enter Clipboard (660x468, grow width & height)
        model.launcherQuery = "clip"
        model.handleReturn(commandModifier: false)
        pumpAndSample(for: 0.36, allowInputCheck: false)
        let clipboardWidth = panel.frame.width

        // 5. Esc -> back to Launcher (shrink width & height)
        model.handleEscape()
        pumpAndSample(for: 0.36, allowInputCheck: true)

        guard maxCardTopDrift <= 0.5,
              maxInputTopDrift <= 0.5,
              maxPresInputDrift <= 0.5,
              maxHostTear <= 0.5,
              maxGeomCAAnims == 0,
              maxBitmapTopDriftPt <= 1.5,
              sawCompose,
              hysteresisMaintained,
              composeHeight < expandedHeight,
              clipboardWidth >= 660.0 + LauncherPanel.shadowGutter * 2.0 - 1.0
        else {
            fputs(
                String(
                    format: "UIUX_MODE_RESIZE_FAIL: samples=%d cardTopDrift=%.2f inDrift=%.2f presDrift=%.2f geomAnims=%d bmDrift=%.2f compose=%d hyst=%d hostTear=%.2f composeH=%.1f expandedH=%.1f clipW=%.1f\n",
                    totalSamples, maxCardTopDrift, maxInputTopDrift, maxPresInputDrift, maxGeomCAAnims, maxBitmapTopDriftPt, sawCompose ? 1 : 0, hysteresisMaintained ? 1 : 0, maxHostTear, composeHeight, expandedHeight, clipboardWidth
                ),
                stderr
            )
            return false
        }

        print(
            String(
                format: "UIUX_MODE_RESIZE_TOP_PIN_OK: samples=%d maxCardTopDrift=%.2f maxInputDrift=%.2f maxPresDrift=%.2f geomAnims=%d bmTopDrift=%.2f maxHostTear=%.2f",
                totalSamples, maxCardTopDrift, maxInputTopDrift, maxPresInputDrift, maxGeomCAAnims, maxBitmapTopDriftPt, maxHostTear
            )
        )
        return true
    }

    private static func measureFocusableInputTopOffsetPt(panel: LauncherPanel, hostingView: NSView) -> CGFloat? {
        guard let backing = findFocusableInputs(in: hostingView).first?.backingViewForLayerAudit else { return nil }
        return panel.frame.height - backing.convert(backing.bounds, to: nil).maxY
    }

    private static func measureInputPresentationTopOffsetPt(panel: LauncherPanel, hostingView: NSView) -> CGFloat? {
        guard let backing = findFocusableInputs(in: hostingView).first?.backingViewForLayerAudit,
              let layer = backing.layer,
              let target = layer.presentation(),
              let rootLayer = panel.zoomHostView.layer,
              let hostTarget = rootLayer.presentation()
        else { return nil }
        let rectInHost = hostTarget.convert(target.bounds, from: target)
        return rectInHost.minY
    }

    private static func countGeometryCALayerAnimations(in layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        var hits = 0
        for key in layer.animationKeys() ?? [] {
            let lower = key.lowercased()
            if lower.contains("position") || lower.contains("bounds") || lower.contains("frame") || lower.contains("transform") {
                hits += 1
                continue
            }
            if let anim = layer.animation(forKey: key) as? CAPropertyAnimation,
               let kp = anim.keyPath?.lowercased(),
               kp.hasPrefix("position") || kp.hasPrefix("bounds") || kp.hasPrefix("transform")
            {
                hits += 1
            }
        }
        for sub in layer.sublayers ?? [] {
            hits += countGeometryCALayerAnimations(in: sub)
        }
        return hits
    }

    private static func measureRenderedCardTopOffsetPt(captureView: NSView, shadowGutter: CGFloat) -> CGFloat? {
        let bounds = captureView.bounds
        guard bounds.width > 10, bounds.height > 10,
              let rep = captureView.bitmapImageRepForCachingDisplay(in: bounds)
        else { return nil }
        captureView.cacheDisplay(in: bounds, to: rep)
        let scale = max(1.0, CGFloat(rep.pixelsHigh) / bounds.height)
        let pxX = rep.pixelsWide / 2
        let scanMaxY = min(rep.pixelsHigh - 1, Int(((shadowGutter + 80.0) * scale).rounded()))
        for py in 0..<scanMaxY {
            if let c = rep.colorAt(x: pxX, y: py)?.usingColorSpace(.sRGB), c.alphaComponent > 0.65 {
                return CGFloat(py) / scale
            }
        }
        return nil
    }

    private static func verifyScrollPerformanceGate() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-scroll-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        // Populate 180 realistic app items using real system bundles so AppIconCache & LazyVStack work identically to production
        let seedURLs = [
            existingAppURL("/System/Applications/Safari.app", fallback: "/Applications/Safari.app"),
            existingAppURL("/System/Applications/Utilities/Terminal.app", fallback: "/System/Applications/Calculator.app"),
            existingAppURL("/System/Applications/Notes.app", fallback: "/System/Applications/TextEdit.app"),
            existingAppURL("/System/Applications/Preview.app", fallback: "/System/Applications/Finder.app"),
            existingAppURL("/System/Applications/System Settings.app", fallback: "/System/Applications/Utilities/Activity Monitor.app")
        ]
        var expandedItems = model.allLauncherItems.filter(\.isBuiltIn)
        for i in 0..<180 {
            let url = seedURLs[i % seedURLs.count]
            let baseName = url.deletingPathExtension().lastPathComponent
            expandedItems.append(
                LauncherItem(
                    id: "perf.app.\(i)",
                    kind: .application(
                        bundleIdentifier: "com.kooro.perf.\(i)",
                        bundleURL: url
                    ),
                    displayName: "\(baseName) Workspace \(i)",
                    alternateNames: ["perf\(i)", baseName],
                    isRunning: (i % 4 == 0)
                )
            )
        }
        model.allLauncherItems = expandedItems
        AppIconCache.shared.prewarm(bundleURLs: seedURLs, synchronousCount: seedURLs.count)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        wirePanelSizingCallbacks(panel: panel, model: model)
        defer {
            LauncherScrollTelemetry.isRecording = false
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
        }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        LauncherScrollTelemetry.reset()
        LauncherScrollTelemetry.isRecording = true
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        LauncherScrollTelemetry.isRecording = false
        let initialRowEvals = LauncherScrollTelemetry.rowBodyEvaluations
        guard initialRowEvals > 0 && initialRowEvals <= 25 else {
            fputs("UIUX_SCROLL_FAIL: expected LazyVStack initial viewport evaluations in 1...25 for 180 items, got \(initialRowEvals)\n", stderr)
            return false
        }

        guard let launcherScroll = findNSScrollViews(in: hostingView).first,
              let docView = launcherScroll.documentView
        else {
            fputs("UIUX_SCROLL_FAIL: could not locate Launcher NSScrollView\n", stderr)
            return false
        }

        let clipView = launcherScroll.contentView
        let maxOffsetY = max(0, docView.frame.height - clipView.bounds.height)
        guard maxOffsetY > 100 else {
            fputs("UIUX_SCROLL_FAIL: expected scrollable 180-item Launcher list, maxOffsetY=\(maxOffsetY)\n", stderr)
            return false
        }

        let isCI = ProcessInfo.processInfo.environment["CI"] == "true"
            || ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
        let cpuP50Limit = isCI ? 20.0 : 5.0
        let cpuP95Limit = isCI ? 38.0 : 8.33
        let p50Limit = isCI ? 22.0 : 6.0
        let p95Limit = isCI ? 40.0 : 10.0
        let p99Limit = isCI ? 65.0 : 16.67

        func driveScrollSweep(
            scrollView: NSScrollView,
            steps: Int,
            injectStationaryHover: Bool
        ) -> (p50: Double, p95: Double, p99: Double, cpuP50: Double, cpuP95: Double, avgRows: Double, selMut: Int) {
            let cv = scrollView.contentView
            let maxY = max(1, (scrollView.documentView?.frame.height ?? 0) - cv.bounds.height)
            var frameTimes: [Double] = []
            var cpuFrameTimes: [Double] = []
            frameTimes.reserveCapacity(steps)
            cpuFrameTimes.reserveCapacity(steps)
            let clock = ContinuousClock()
            let stationaryPt = NSPoint(x: panel.frame.width * 0.5, y: panel.frame.height * 0.55)

            // Warmup sweep so caches & backing stores are resident
            for w in 0..<24 {
                let frac = Double(w) / 23.0
                cv.scroll(to: NSPoint(x: 0, y: CGFloat(frac) * maxY))
                scrollView.reflectScrolledClipView(cv)
                panel.zoomHostView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
            }
            cv.scroll(to: .zero)
            scrollView.reflectScrolledClipView(cv)
            panel.zoomHostView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))

            LauncherScrollTelemetry.reset()
            LauncherScrollTelemetry.isRecording = true
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: scrollView)

            for step in 0..<steps {
                let progress = Double(step) / Double(max(1, steps - 1))
                let targetFrac: Double = {
                    if progress < 0.45 {
                        return progress / 0.45
                    } else if progress < 0.90 {
                        return 1.0 - (progress - 0.45) / 0.45
                    } else {
                        return (progress - 0.90) / 0.20
                    }
                }()
                let nextY = CGFloat(targetFrac) * maxY

                if injectStationaryHover && step % 10 == 0,
                   let ev = NSEvent.mouseEvent(
                       with: .mouseMoved,
                       location: stationaryPt,
                       modifierFlags: [],
                       timestamp: ProcessInfo.processInfo.systemUptime,
                       windowNumber: panel.windowNumber,
                       context: nil,
                       eventNumber: 500 + step,
                       clickCount: 0,
                       pressure: 0
                   )
                {
                    for ta in hostingView.trackingAreas {
                        (ta.owner as? NSResponder)?.mouseMoved(with: ev)
                    }
                }

                let cpuDt = clock.measure {
                    cv.scroll(to: NSPoint(x: 0, y: nextY))
                    scrollView.reflectScrolledClipView(cv)
                    panel.zoomHostView.layoutSubtreeIfNeeded()
                }
                let commitDt = clock.measure {
                    panel.displayIfNeeded()
                }
                let cpuMs = durationMilliseconds(cpuDt)
                let totalMs = cpuMs + durationMilliseconds(commitDt)
                cpuFrameTimes.append(cpuMs)
                frameTimes.append(totalMs)
            }

            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scrollView)
            LauncherScrollTelemetry.isRecording = false

            let sorted = frameTimes.sorted()
            let sortedCpu = cpuFrameTimes.sorted()
            let p50 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.50))]
            let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
            let p99 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
            let cpuP50 = sortedCpu[min(sortedCpu.count - 1, Int(Double(sortedCpu.count) * 0.50))]
            let cpuP95 = sortedCpu[min(sortedCpu.count - 1, Int(Double(sortedCpu.count) * 0.95))]
            let avgRows = Double(LauncherScrollTelemetry.rowBodyEvaluations) / Double(max(1, steps))
            let selMut = LauncherScrollTelemetry.selectionMutations
            return (p50, p95, p99, cpuP50, cpuP95, avgRows, selMut)
        }

        var launcherBest: (p50: Double, p95: Double, p99: Double, cpuP50: Double, cpuP95: Double, avgRows: Double, selMut: Int)?
        var launcherPassed = false
        for _ in 0..<3 {
            let stats = driveScrollSweep(scrollView: launcherScroll, steps: 120, injectStationaryHover: true)
            // Complexity gates are 100% deterministic and must pass on EVERY trial:
            guard stats.selMut == 0 else {
                fputs("UIUX_SCROLL_FAIL: stationary cursor scroll triggered \(stats.selMut) selection mutations\n", stderr)
                return false
            }
            guard stats.avgRows <= 25.0 else {
                fputs("UIUX_SCROLL_FAIL: expected LazyVStack <= 25 rows/frame over 180 items, got \(String(format: "%.1f", stats.avgRows))\n", stderr)
                return false
            }
            launcherBest = stats
            if stats.cpuP50 <= cpuP50Limit
                && stats.cpuP95 <= cpuP95Limit
                && stats.p50 <= p50Limit
                && stats.p95 <= p95Limit
                && stats.p99 <= p99Limit
            {
                launcherPassed = true
                break
            }
        }
        guard launcherPassed, let lb = launcherBest else {
            let msg = launcherBest.map {
                String(
                    format: "cpuP50=%.2f cpuP95=%.2f p50=%.2f p95=%.2f p99=%.2f avgRows=%.1f",
                    $0.cpuP50, $0.cpuP95, $0.p50, $0.p95, $0.p99, $0.avgRows
                )
            } ?? "no data"
            fputs("UIUX_SCROLL_FAIL (Launcher): \(msg) exceeded limits\n", stderr)
            return false
        }

        // Clipboard 100-item scroll gate
        for i in 0..<100 {
            _ = model.clipboardStore.addText("Clipboard scroll benchmark item #\(i) — swift test performance", sourceAppName: "Cursor")
        }
        model.enterClipboardHistory()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        guard let clipScroll = findNSScrollViews(in: hostingView).first else {
            fputs("UIUX_SCROLL_FAIL: could not locate Clipboard NSScrollView\n", stderr)
            return false
        }

        var clipBest: (p50: Double, p95: Double, p99: Double, cpuP50: Double, cpuP95: Double)?
        var clipPassed = false
        for _ in 0..<3 {
            let stats = driveScrollSweep(scrollView: clipScroll, steps: 60, injectStationaryHover: false)
            clipBest = (stats.p50, stats.p95, stats.p99, stats.cpuP50, stats.cpuP95)
            if stats.cpuP50 <= cpuP50Limit
                && stats.cpuP95 <= cpuP95Limit
                && stats.p50 <= p50Limit
                && stats.p95 <= p95Limit
            {
                clipPassed = true
                break
            }
        }
        guard clipPassed, let cb = clipBest else {
            let msg = clipBest.map {
                String(
                    format: "cpuP50=%.2f cpuP95=%.2f p50=%.2f p95=%.2f p99=%.2f",
                    $0.cpuP50, $0.cpuP95, $0.p50, $0.p95, $0.p99
                )
            } ?? "no data"
            fputs("UIUX_SCROLL_FAIL (Clipboard): \(msg) exceeded limits\n", stderr)
            return false
        }

        print(
            String(
                format: "UIUX_SCROLL_PERFORMANCE_OK: launcher(cpuP50=%.2fms cpuP95=%.2fms p50=%.2fms p95=%.2fms p99=%.2fms avgRows=%.1f selMut=%d) clipboard(cpuP50=%.2fms p50=%.2fms p95=%.2fms)",
                lb.cpuP50, lb.cpuP95, lb.p50, lb.p95, lb.p99, lb.avgRows, lb.selMut, cb.cpuP50, cb.p50, cb.p95
            )
        )
        return true
    }

    private static func verifyShadowAndRimPixelGate() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-rim-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        guard !panel.hasShadow else {
            fputs("UIUX_SHADOW_RIM_FAIL: LauncherPanel.hasShadow must be false\n", stderr)
            return false
        }
        defer { panel.orderOut(nil) }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))

        let captureView = panel.zoomHostView
        let bounds = captureView.bounds
        guard let viewRep = captureView.bitmapImageRepForCachingDisplay(in: bounds) else {
            fputs("UIUX_SHADOW_RIM_FAIL: unable to allocate capture bitmap\n", stderr)
            return false
        }
        captureView.cacheDisplay(in: bounds, to: viewRep)

        let w = Int(bounds.width.rounded())
        let h = Int(bounds.height.rounded())
        guard let canvas = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return false }
        canvas.size = bounds.size

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: canvas) else {
            NSGraphicsContext.restoreGraphicsState()
            return false
        }
        NSGraphicsContext.current = ctx
        NSColor(red: 72.0 / 255.0, green: 76.0 / 255.0, blue: 84.0 / 255.0, alpha: 1.0).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: bounds.size)).fill()
        let img = NSImage(size: bounds.size)
        img.addRepresentation(viewRep)
        img.draw(in: NSRect(origin: .zero, size: bounds.size), from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        func luma(x: Int, y: Int) -> Double {
            guard x >= 0, x < w, y >= 0, y < h, let color = canvas.colorAt(x: x, y: y) else { return 0.3 }
            return 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
        }

        let gutter = Int(LauncherPanel.shadowGutter)
        let midY = h / 2
        let midX = w / 2

        // Inspect outer shadow rays 4pt..40pt away from the card edges: reject any non-monotonic dark ring (RGB 7,7,7 black rim)
        func checkRay(_ samples: [Double], label: String) -> Bool {
            // Moving outward away from the card edge: luminance should smoothly trend upward (never dip abruptly by >= 0.08 into a dark rim line)
            for i in 1..<(samples.count - 1) {
                let prev = samples[i - 1]
                let cur = samples[i]
                let next = samples[i + 1]
                if prev - cur >= 0.08 && next - cur >= 0.08 {
                    fputs("UIUX_SHADOW_RIM_FAIL: detected isolated dark rim line on \(label) (luma dip \(cur) vs neighbors \(prev)/\(next))\n", stderr)
                    return false
                }
            }
            return true
        }

        let leftRay = (4...40).map { luma(x: gutter - $0, y: midY) }
        let rightRay = (4...40).map { luma(x: (w - gutter) + $0, y: midY) }
        let topRay = (4...40).map { luma(x: midX, y: gutter - $0) }
        let bottomRay = (4...40).map { luma(x: midX, y: (h - gutter) + $0) }

        guard checkRay(leftRay, label: "left"),
              checkRay(rightRay, label: "right"),
              checkRay(topRay, label: "top"),
              checkRay(bottomRay, label: "bottom")
        else { return false }

        print("UIUX_SHADOW_RIM_OK: hasShadow=false, 0 dark rim rings across 4 gutter rays")
        return true
    }

    private static func verifySnapshotDeterminismGate() -> Bool {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("kooro-snap-det-\(UUID().uuidString)", isDirectory: true)
        let dir1 = base.appendingPathComponent("run1", isDirectory: true)
        let dir2 = base.appendingPathComponent("run2", isDirectory: true)
        defer { try? fm.removeItem(at: base) }

        guard runRenderSnapshots(outputDirectory: dir1.path) == 0,
              runRenderSnapshots(outputDirectory: dir2.path) == 0
        else {
            fputs("UIUX_SNAPSHOT_DETERMINISM_FAIL: renderSnapshots failed\n", stderr)
            return false
        }

        let files1 = (try? fm.contentsOfDirectory(atPath: dir1.path).sorted()) ?? []
        let files2 = (try? fm.contentsOfDirectory(atPath: dir2.path).sorted()) ?? []
        guard !files1.isEmpty, files1 == files2 else {
            fputs("UIUX_SNAPSHOT_DETERMINISM_FAIL: file lists differ (\(files1.count) vs \(files2.count))\n", stderr)
            return false
        }

        for file in files1 {
            guard let d1 = try? Data(contentsOf: dir1.appendingPathComponent(file)),
                  let d2 = try? Data(contentsOf: dir2.appendingPathComponent(file)),
                  d1 == d2
            else {
                fputs("UIUX_SNAPSHOT_DETERMINISM_FAIL: \(file) differed between consecutive renders\n", stderr)
                return false
            }
        }

        print("UIUX_SNAPSHOT_DETERMINISM_OK: \(files1.count) golden PNGs byte-identical")
        return true
    }

    private static func verifyZeroMouseOnlyAndMouseCoexistenceGate() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("kooro-zero-mouse-gate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        _ = model.clipboardStore.addText("Keyboard-first zero-mouse clipboard check", sourceAppName: "Notes")
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        var cockpitOpenCount = 0
        var settingsOpenCount = 0
        var openedFileURLs: [URL] = []
        var openedExternalURLs: [URL] = []

        model.onOpenCockpit = { cockpitOpenCount += 1 }
        model.onOpenSettings = { settingsOpenCount += 1 }
        model.onOpenFileOverride = { url in openedFileURLs.append(url) }
        model.onOpenURLOverride = { url in openedExternalURLs.append(url) }

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        wirePanelSizingCallbacks(panel: panel, model: model)
        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
            model.onOpenCockpit = nil
            model.onOpenSettings = nil
            model.onOpenFileOverride = nil
            model.onOpenURLOverride = nil
        }

        // MARK: Part A - 100% Keyboard-Only Feature Execution (0 Mouse Events)
        model.prepareForSummon(mode: .launcher, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        // 1. Pasted Chip: ⌘E expands chip; backspace removes chip
        let longURL = "https://x.com/dotey/status/2129132435556241641?a=sABktF02Sp4KEto8Gq4&s=46"
        guard let extraction = ComposerPastedChip.evaluatePaste(longURL), !extraction.chips.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: expected long URL to produce SmartPastedChip\n", stderr)
            return false
        }
        model.appendLauncherPastedChips(extraction.chips)
        guard model.launcherPastedChips.count == 1 else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: pasted chip was not appended\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: .command, isEditingText: true),
              model.launcherPastedChips.isEmpty,
              model.launcherQuery.contains("2129132435556241641")
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘E did not expand pasted chip\n", stderr)
            return false
        }
        model.clearLauncherComposer()
        model.appendLauncherPastedChips(extraction.chips)
        guard model.removeLastLauncherPastedChip(), model.launcherPastedChips.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: backspace chip removal failed\n", stderr)
            return false
        }

        // 2. Agent Compose (`? 帮我排查进程`): Tab, ⇧⌘E, ⇧⌘T, and ⌘K action popover
        model.launcherQuery = "? 帮我排查进程"
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        guard model.isAgentComposeIntent, !model.currentContextualActions.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Agent Compose ⌘K contextual actions empty\n", stderr)
            return false
        }
        let initialRoute = model.launcherAgentRoute
        model.handleTab(shiftPressed: false)
        let toggledRoute = model.launcherAgentRoute
        model.handleTab(shiftPressed: true)
        guard toggledRoute != initialRoute, model.launcherAgentRoute == initialRoute else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Tab did not toggle Agent Compose route\n", stderr)
            return false
        }
        let initialHarness = model.preferences.preferredHarness
        guard model.handlePanelKeyCommand(keyCode: 14, charactersIgnoringModifiers: "e", modifiers: [.command, .shift], isEditingText: true),
              model.preferences.preferredHarness != initialHarness
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⇧⌘E did not cycle preferred harness\n", stderr)
            return false
        }
        let initialEffort = model.preferences.reasoningEffort
        guard model.handlePanelKeyCommand(keyCode: 17, charactersIgnoringModifiers: "t", modifiers: [.command, .shift], isEditingText: true),
              model.preferences.reasoningEffort != initialEffort
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⇧⌘T did not cycle reasoning effort\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 40, charactersIgnoringModifiers: "k", modifiers: .command, isEditingText: true),
              model.isActionsPopoverOpen
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘K did not open contextual actions in Agent Compose\n", stderr)
            return false
        }
        model.handleReturn(commandModifier: false)
        guard !model.isActionsPopoverOpen, model.launcherAgentRoute != initialRoute else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ↵ in Agent Compose ⌘K did not execute first action\n", stderr)
            return false
        }
        model.handleEscape()
        guard model.launcherQuery.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Esc did not clear Agent Compose query\n", stderr)
            return false
        }

        // 3. Running Stage: enter via arrow + Return -> ⌘O opens Cockpit, ⌘. stops worker, Esc returns idle
        var enteredRunning = false
        for _ in 0..<model.visibleLauncherTrayItems.count {
            if case .runningWorker = model.selectedLauncherTrayItem {
                model.handleReturn(commandModifier: false)
                enteredRunning = true
                break
            }
            model.moveSelection(delta: 1)
        }
        guard enteredRunning,
              case .running(let runningWorkerID) = model.launcherStageMode,
              !model.currentContextualActions.isEmpty
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: failed to enter .running stage via keyboard\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 31, charactersIgnoringModifiers: "o", modifiers: .command, isEditingText: true),
              cockpitOpenCount == 1
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘O in .running stage did not trigger onOpenCockpit\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 47, charactersIgnoringModifiers: ".", modifiers: .command, isEditingText: true),
              model.cancelledWorkersInStage[runningWorkerID] != nil
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘. in .running stage did not stop active worker\n", stderr)
            return false
        }
        model.handleEscape()
        guard model.launcherStageMode == .idle else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Esc from .running did not return to .idle\n", stderr)
            return false
        }

        // 4. Fast Stage: ⌘S saves permanent memory fact, ⌘1 opens first citation
        let citationPath = scratchDir.appendingPathComponent("note-citation.md").path
        try? "# 测试引用笔记\n- 关键内容".write(toFile: citationPath, atomically: true, encoding: .utf8)
        model.launcherStageMode = .fast
        model.assistantInlineMode = .answered
        model.lastFastQuery = "零鼠标测试速答"
        model.assistantAnswerMarkdown = "这是通过纯键盘触发保存到长期记忆的速答结论。"
        model.assistantSourceCitations = [
            CockpitNoteCitation(id: "cite-1", title: "引用笔记", dateLabel: "12-06", filePath: citationPath)
        ]
        guard !model.currentContextualActions.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: .fast stage ⌘K contextual actions empty\n", stderr)
            return false
        }
        let initialFactCount = ((try? fm.contentsOfDirectory(atPath: model.memoryVault.factsDirectoryURL.path)) ?? []).count
        guard model.handlePanelKeyCommand(keyCode: 1, charactersIgnoringModifiers: "s", modifiers: .command, isEditingText: true) else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘S in .fast stage rejected\n", stderr)
            return false
        }
        for _ in 0..<20 {
            let count = ((try? fm.contentsOfDirectory(atPath: model.memoryVault.factsDirectoryURL.path)) ?? []).count
            if count > initialFactCount { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.025))
        }
        let updatedFactCount = ((try? fm.contentsOfDirectory(atPath: model.memoryVault.factsDirectoryURL.path)) ?? []).count
        guard updatedFactCount > initialFactCount else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘S in .fast stage did not write memory fact\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 18, charactersIgnoringModifiers: "1", modifiers: .command, isEditingText: true),
              openedFileURLs.last?.path == citationPath
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘1 in .fast stage did not open first citation\n", stderr)
            return false
        }
        model.handleEscape()

        // 5. Recall & Action Approval Stage: ⌘↵ approves act1, ⌘I ignores act2, ⌘G guardrails act3, ⌘D marks read
        let act1 = ProposedAction(title: "安全回显", command: "echo kooro_approved_ok", targetEntity: "echo-test", isDestructive: false)
        let act2 = ProposedAction(title: "跳过动作", command: "echo skip", targetEntity: "skip-test", isDestructive: false)
        let act3 = ProposedAction(title: "禁止触碰库", command: "rm -rf /tmp/fake", targetEntity: "prod-db", isDestructive: true)
        let seededApprovalEntry = TimelineEntry(
            kind: .assistant,
            text: "### 键盘审批门禁测试\n验证允许/跳过/别碰此项均可纯键盘完成。",
            viaLauncher: true,
            engineBadge: "Claude",
            proposedActions: [act1, act2, act3]
        )
        model.timelineStore.append(seededApprovalEntry)
        model.timelineEntries = model.timelineStore.entries
        model.launcherStageMode = .recall(entryID: seededApprovalEntry.id)
        guard !model.currentContextualActions.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: .recall stage ⌘K contextual actions empty\n", stderr)
            return false
        }
        // ⌘↵ approves first pending action
        model.handleReturn(commandModifier: true)
        for _ in 0..<40 {
            if model.timelineEntries.first(where: { $0.id == seededApprovalEntry.id })?.actionResolutions[act1.id] == .approved {
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.025))
        }
        guard model.timelineEntries.first(where: { $0.id == seededApprovalEntry.id })?.actionResolutions[act1.id] == .approved else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘↵ did not approve first pending action\n", stderr)
            return false
        }
        // ⌘I ignores next pending action
        guard model.handlePanelKeyCommand(keyCode: 34, charactersIgnoringModifiers: "i", modifiers: .command, isEditingText: true),
              model.timelineEntries.first(where: { $0.id == seededApprovalEntry.id })?.actionResolutions[act2.id] == .ignored
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘I did not ignore second pending action\n", stderr)
            return false
        }
        // ⌘G guardrails third pending action into GUARDRAILS.md
        guard model.handlePanelKeyCommand(keyCode: 5, charactersIgnoringModifiers: "g", modifiers: .command, isEditingText: true),
              model.timelineEntries.first(where: { $0.id == seededApprovalEntry.id })?.actionResolutions[act3.id] == .guardrailed,
              model.memoryVault.readGuardrails().contains("prod-db")
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘G did not guardrail third pending action into GUARDRAILS.md\n", stderr)
            return false
        }
        // ⌘D marks entry read and returns to idle
        guard model.handlePanelKeyCommand(keyCode: 2, charactersIgnoringModifiers: "d", modifiers: .command, isEditingText: true),
              model.dismissedLauncherTrayEntryIDs.contains(seededApprovalEntry.id),
              model.launcherStageMode == .idle
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘D did not archive recall entry\n", stderr)
            return false
        }

        // 6. Meeting Stage: ⌘O opens Cockpit, ⇧⌘P opens privacy settings
        model.launcherStageMode = .meeting
        model.meetingErrorMessage = "麦克风未授权"
        guard !model.currentContextualActions.isEmpty else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: .meeting stage ⌘K contextual actions empty\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 31, charactersIgnoringModifiers: "o", modifiers: .command, isEditingText: true),
              cockpitOpenCount == 2
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘O in .meeting stage did not trigger onOpenCockpit\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 35, charactersIgnoringModifiers: "p", modifiers: [.command, .shift], isEditingText: true),
              openedExternalURLs.last?.absoluteString.contains("Privacy_Microphone") == true
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⇧⌘P in .meeting stage did not trigger openMeetingPrivacySettings\n", stderr)
            return false
        }
        model.meetingErrorMessage = nil
        model.handleEscape()

        // 7. Clipboard Stage via ⇧⌘V: Tab cycles filter, ⌘P toggles pin, Esc returns to Launcher; ⌘, opens Settings
        guard model.handlePanelKeyCommand(keyCode: 9, charactersIgnoringModifiers: "v", modifiers: [.command, .shift], isEditingText: true),
              model.surfaceMode == .clipboard
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⇧⌘V did not enter Clipboard stage\n", stderr)
            return false
        }
        let initialFilter = model.clipboardFilter
        model.handleTab(shiftPressed: false)
        guard model.clipboardFilter != initialFilter else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Tab did not cycle Clipboard filter\n", stderr)
            return false
        }
        model.clipboardFilter = .all
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        let pinnedBefore = model.selectedClipboardEntry?.isPinned ?? false
        guard model.handlePanelKeyCommand(keyCode: 35, charactersIgnoringModifiers: "p", modifiers: .command, isEditingText: true),
              (model.selectedClipboardEntry?.isPinned ?? pinnedBefore) != pinnedBefore
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘P did not toggle pin in Clipboard stage\n", stderr)
            return false
        }
        guard model.handlePanelKeyCommand(keyCode: 43, charactersIgnoringModifiers: ",", modifiers: .command, isEditingText: true),
              settingsOpenCount == 1
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: ⌘, did not trigger onOpenSettings\n", stderr)
            return false
        }
        model.handleEscape()
        guard model.surfaceMode == .launcher else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Esc did not return from Clipboard to Launcher\n", stderr)
            return false
        }

        // 8. Running App ⌘K Window Management Actions: every ContextualAction must carry a non-empty shortcut
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        if let firstAppIdx = model.allLauncherItems.firstIndex(where: { !$0.isBuiltIn && $0.bundleIdentifier != nil }) {
            model.allLauncherItems[firstAppIdx].isRunning = true
            model.recomputeLauncherResults()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        var foundRunningApp = false
        for idx in model.visibleLauncherTrayItems.indices {
            if case .app(let ranked) = model.visibleLauncherTrayItems[idx],
               !ranked.item.isBuiltIn,
               ranked.item.isRunning,
               ranked.item.bundleIdentifier != nil
            {
                model.selectedLauncherIndex = idx
                foundRunningApp = true
                break
            }
        }
        guard foundRunningApp,
              model.selectedRunningAppBundleIdentifierForWindowSnap != nil
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: failed to select a running app item for window snap ⌘K verification\n", stderr)
            return false
        }
        let appActions = model.currentContextualActions
        guard appActions.contains(where: { $0.id == "winApp:leftHalf" }),
              appActions.allSatisfy({ !$0.shortcut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: running app ⌘K window snap actions missing or have blank shortcuts\n", stderr)
            return false
        }

        // MARK: Part B - Mouse Coexistence, Focus Preservation & 48pt Shadow Gutter Check at 1.35x Zoom
        model.setUIZoomScale(1.35, showToast: false)
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.selectedLauncherIndex = 0
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.35,
            normalizedTopY: 0.90,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))

        func scaledWinPoint(cardX: CGFloat, cardY: CGFloat) -> NSPoint {
            let gutter = LauncherPanel.shadowGutter
            return NSPoint(
                x: (gutter + cardX) * panel.currentEffectiveScale,
                y: panel.frame.height - (gutter + cardY) * panel.currentEffectiveScale
            )
        }

        // Stationary cursor over Row 3 must NOT steal keyboard selection (index 0)
        let stationaryPt = scaledWinPoint(cardX: 200, cardY: 8 + 51 + 6 + (46 * 3) + 18)
        if let stationaryEv = NSEvent.mouseEvent(
            with: .mouseMoved,
            location: stationaryPt,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 901,
            clickCount: 0,
            pressure: 0
        ) {
            for ta in hostingView.trackingAreas {
                (ta.owner as? NSResponder)?.mouseMoved(with: stationaryEv)
            }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        guard model.selectedLauncherIndex == 0 else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: stationary cursor stole selection (\(model.selectedLauncherIndex))\n", stderr)
            return false
        }

        // Verify 48pt outer shadowGutter does not intercept pointer clicks with buttons or text fields
        let gutterPt = NSPoint(x: 12, y: 12)
        if let gutterHit = panel.contentView?.hitTest(gutterPt),
           gutterHit is NSButton || gutterHit is NSTextView
        {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: outer 48pt shadowGutter captured hitTest (\(gutterHit))\n", stderr)
            return false
        }

        panel.orderOut(nil)
        model.onPanelSizeNeeded = nil
        model.onPanelHeightNeeded = nil

        // Verify zoom hover/tap routing + post-click keyboard focus/navigation on fresh showcase state
        let coexistenceDir = scratchDir.appendingPathComponent("coexistence", isDirectory: true)
        try? fm.createDirectory(at: coexistenceDir, withIntermediateDirectories: true)
        let (coexistenceModel, _) = makeShowcaseModel(scratchDir: coexistenceDir, isSnapshotMode: false)
        coexistenceModel.updatePreferences { $0.materialStyle = .liquidGlass }
        guard verifyZoomedMouseSelectionAlignment(model: coexistenceModel) else {
            return false
        }
        // After mouse hover & click tests, keyboard navigation & Esc still function without mouse re-focus
        coexistenceModel.moveSelection(delta: 1)
        guard coexistenceModel.selectedLauncherIndex == 1 else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: arrow navigation failed after mouse coexistence\n", stderr)
            return false
        }
        coexistenceModel.handleEscape()
        guard coexistenceModel.launcherStageMode == .idle else {
            fputs("UIUX_ZERO_MOUSE_ONLY_FAIL: Esc did not restore idle stage after mouse coexistence\n", stderr)
            return false
        }

        print("UIUX_ZERO_MOUSE_ONLY_OK: verified 7 stages via keyboard-only chords + ⌘K + focus preservation")
        return true
    }

    // MARK: - `--render-snapshots <dir>`

    static func runRenderSnapshots(outputDirectory: String) -> Int32 {
        // Initialize AppKit headless context so NSWorkspace icons & fonts render crisply
        _ = NSApplication.shared
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.prohibited)
        }

        let outURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        let scratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-snapshots-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: scratchDir) }

        do {
            try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
        } catch {
            fputs("SNAPSHOT_FAIL: could not create \(outputDirectory): \(error)\n", stderr)
            return 1
        }

        let (model, seededIDs) = makeShowcaseModel(scratchDir: scratchDir)

        // 0a. launcher-idle-dark.png (Deterministic layout/color golden via ImageRenderer; no live glass backdrop)
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.selectedLauncherIndex = 0
        model.isActionsPopoverOpen = false
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-idle-dark.png")
        ) else { return 1 }

        // 0b. launcher-idle-light.png (Light deterministic layout/color golden; no live glass backdrop)
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .light),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-idle-light.png")
        ) else { return 1 }

        // 1. launcher-dark-wx.png
        model.launcherStageMode = .idle
        model.launcherQuery = "wx"
        model.selectedLauncherIndex = 0
        model.isActionsPopoverOpen = false
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-dark-wx.png")
        ) else { return 1 }

        // 2. launcher-light-wx.png
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .light),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-light-wx.png")
        ) else { return 1 }

        // 3. launcher-dark-actions.png (`⌘K` contextual menu on selected app row)
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.recomputeLauncherResults()
        model.selectedLauncherIndex = min(3, max(0, model.visibleLauncherTrayItems.count - 1))
        model.isActionsPopoverOpen = true
        model.selectedActionIndex = 1
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-dark-actions.png")
        ) else { return 1 }

        // 4. clipboard-dark.png
        model.isActionsPopoverOpen = false
        model.surfaceMode = .clipboard
        model.clipboardQuery = ""
        model.clipboardFilter = .all
        model.recomputeClipboardEntries()
        model.selectedClipboardID = model.filteredClipboardEntries.first?.id
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: 468),
            to: outURL.appendingPathComponent("clipboard-dark.png")
        ) else { return 1 }

        // 5. clipboard-light.png (showing the Burnt Orange color swatch preview!)
        if let colorEntry = model.filteredClipboardEntries.first(where: {
            if case .color = $0.content { return true }
            return false
        }) {
            model.selectedClipboardID = colorEntry.id
        }
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .light),
            size: CGSize(width: model.desiredPanelWidth, height: 468),
            to: outURL.appendingPathComponent("clipboard-light.png")
        ) else { return 1 }

        // 6. settings-dark.png
        guard render(
            SettingsView(model: model, forcedColorScheme: .dark, initialTab: .generalAndHotkeys)
                .frame(width: 620, height: 620),
            size: CGSize(width: 620, height: 620),
            to: outURL.appendingPathComponent("settings-dark.png")
        ) else { return 1 }

        // Remove retired pre-single-stream snapshot if present
        try? FileManager.default.removeItem(at: outURL.appendingPathComponent("cockpit-session-dark.png"))

        // 7. cockpit-dark.png (Deterministic layout/color golden for Menu Bar Cockpit - Dark; ImageRenderer, no live glass)
        guard renderAutoHeight(
            MenuBarCockpitView(
                state: .singleStreamSample,
                palette: .dark,
                surface: .smokedDark,
                materialStyle: .liquidGlass,
                appliesRootSurface: true,
                isSnapshotMode: true
            )
            .environment(\.colorScheme, .dark)
            .preferredColorScheme(.dark),
            width: 380,
            to: outURL.appendingPathComponent("cockpit-dark.png")
        ) else { return 1 }

        // 8. cockpit-light.png (Deterministic layout/color golden for Menu Bar Cockpit - Light; ImageRenderer, no live glass)
        guard renderAutoHeight(
            MenuBarCockpitView(
                state: .singleStreamSample,
                palette: .light,
                surface: .frostedLight,
                materialStyle: .liquidGlass,
                appliesRootSurface: true,
                isSnapshotMode: true
            )
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light),
            width: 380,
            to: outURL.appendingPathComponent("cockpit-light.png")
        ) else { return 1 }

        // 9. launcher-assistant-dark.png (Natural-language compose intent expanding Row 2 controls & collapsing tray)
        model.isActionsPopoverOpen = false
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = "看看今天 Cursor 发版报告，给个摘要"
        model.syncMascotContext()
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-assistant-dark.png")
        ) else { return 1 }

        // 9b. launcher-running-dark.png (Stage 2 Running Worker detail view)
        model.launcherQuery = ""
        model.launcherStageMode = .running(workerID: seededIDs.activeWorkerID)
        model.syncMascotContext()
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-running-dark.png")
        ) else { return 1 }

        // 9c. launcher-recall-dark.png (Stage 4 Completed Recall + Action Approval receipt view)
        model.launcherQuery = ""
        model.launcherStageMode = .recall(entryID: seededIDs.approvalEntryID)
        model.syncMascotContext()
        guard render(
            CapiPanelRootView(model: model, forcedColorScheme: .dark),
            size: CGSize(width: model.desiredPanelWidth, height: model.desiredPanelHeight),
            to: outURL.appendingPathComponent("launcher-recall-dark.png")
        ) else { return 1 }

        // 10. settings-assistant-dark.png (Settings 4th tab: 助理与记忆 — Capi Agent single-engine configurator)
        guard render(
            SettingsView(
                model: model,
                forcedColorScheme: .dark,
                initialTab: .assistant,
                assistantStateOverride: .sample
            )
            .frame(width: 620, height: 820),
            size: CGSize(width: 620, height: 820),
            to: outURL.appendingPathComponent("settings-assistant-dark.png")
        ) else { return 1 }

        print("SNAPSHOTS_OK: wrote 14 deterministic layout/color golden PNGs (ImageRenderer, no live glass) to \(outURL.path)")
        return 0
    }

    // MARK: - `--verify-live-panel <dir>`

    static func runVerifyLivePanel(outputDirectory: String) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        let fm = FileManager.default
        let outURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        do {
            try fm.createDirectory(at: outURL, withIntermediateDirectories: true)
        } catch {
            fputs("LIVE_PANEL_FAIL: cannot create output dir \(outputDirectory): \(error)\n", stderr)
            return 1
        }

        let scratchDir = fm.temporaryDirectory.appendingPathComponent("capi-live-panel-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (liveModel, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        liveModel.updatePreferences { $0.materialStyle = .liquidGlass }
        let now = Date()
        let orcaPrompt = TimelineEntry(
            kind: .user,
            text: "看看 Orca 最近发版频繁吗",
            viaLauncher: true,
            createdAt: now.addingTimeInterval(-8)
        )
        let orcaReply = TimelineEntry(
            kind: .assistant,
            text: """
            有，发得很频繁。

            最近 48 小时内连发了 **6 个版本**（v1.2.15 → v1.2.20），再往前两天还有 v1.2.12–v1.2.14：

            - **04-12**：v1.2.19、v1.2.20
            - **04-11**：v1.2.15、v1.2.16、v1.2.17、v1.2.18
            - **04-09 ~ 04-10**：v1.2.12–v1.2.14

            节奏基本是一天多更的小步快跑（修终端/编辑器细节、快捷键、自动更新等）。
            """,
            viaLauncher: true,
            engineBadge: "Codex · Auto",
            memoryFootprints: ["v1.2.20", "一天多更"],
            createdAt: now.addingTimeInterval(-4)
        )
        liveModel.timelineEntries.append(contentsOf: [orcaPrompt, orcaReply])
        liveModel.tickerNow = now
        liveModel.syncMascotContext()

        // 1. live-idle-dark.png
        liveModel.surfaceMode = .launcher
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = ""
        liveModel.selectedLauncherIndex = 0
        liveModel.isActionsPopoverOpen = false
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-idle-dark.png"),
            label: "live-idle-dark"
        ) else { return 1 }

        // 2. live-idle-light.png
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .light,
            to: outURL.appendingPathComponent("live-idle-light.png"),
            label: "live-idle-light"
        ) else { return 1 }

        // 3. live-ask-dark.png
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = "看看今天 Cursor 发版报告"
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-ask-dark.png"),
            label: "live-ask-dark"
        ) else { return 1 }

        // 4. live-recall-dark.png
        liveModel.launcherQuery = ""
        liveModel.launcherStageMode = .recall(entryID: orcaReply.id)
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-recall-dark.png"),
            label: "live-recall-dark"
        ) else { return 1 }

        // 5. live-zoomed-160-dark.png & crisp 1:1 header crop (160% UI Zoom matching Retina screens)
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = ""
        liveModel.setUIZoomScale(1.60, showToast: false)
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-zoomed-160-dark.png"),
            label: "live-zoomed-160-dark",
            saveHeaderCropTo: outURL.appendingPathComponent("live-zoomed-160-crop.png")
        ) else { return 1 }

        // 6. live-nomatch-dark.png (Calm empty-match row without Agent composer jump on "ww")
        liveModel.setUIZoomScale(1.0, showToast: false)
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = "ww"
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-nomatch-dark.png"),
            label: "live-nomatch-dark"
        ) else { return 1 }

        // 7. live-cockpit-dark.png (Menu Bar Cockpit redesigned Smoked Glass Panel with Meeting Brief card)
        let cockpitMeeting = TimelineEntry(
            kind: .meetingBrief,
            text: """
            ### 会议记录 22:08 (22:08 – 23:11)
            **参会人与角色**
            - **我**：当前用户本人。转写内容为空，无法获知具体角色。
            - **其他参会人**：转写中没有任何发言，无法识别，也不推断姓名。

            **核心结论**
            本次会议没有转写内容，无法得出任何结论。
            """,
            engineBadge: "双轨纪要",
            memoryFootprints: ["已归档会议纪要至本地记忆库"],
            sourceFilePath: "/tmp/summary.md",
            createdAt: now
        )
        liveModel.timelineEntries.append(cockpitMeeting)
        guard captureLiveCockpitPanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-cockpit-dark.png"),
            label: "live-cockpit-dark"
        ) else { return 1 }

        // 8. live-notification-dark.png (Titanium Smoked Glass Notification HUD - Dark)
        let sampleNotification = CapiBannerNotification(
            id: "preview-notif-dark",
            title: "Claude 排查完成",
            body: "已整理 Cursor 0.49 发版摘要并更新本地记忆，点击查看详情。",
            kind: .agentDone,
            categoryIdentifier: "CAPI_AGENT_DONE",
            primaryActionTitle: "查看",
            secondaryActionTitle: nil,
            userInfo: [:]
        )
        guard captureLiveBannerPanel(
            notification: sampleNotification,
            themeMode: .darkInk,
            to: outURL.appendingPathComponent("live-notification-dark.png"),
            label: "live-notification-dark"
        ) else { return 1 }

        // 9. live-notification-light.png (Titanium Frosted Glass Notification HUD - Light Todo Reminder)
        let lightTodoNotification = CapiBannerNotification(
            id: "preview-notif-light",
            title: "待办提醒 · 我",
            body: "同步周五产品评审与音频双轨优化结论",
            kind: .todoReminder,
            categoryIdentifier: ReminderScheduler.categoryIdentifier,
            primaryActionTitle: "完成",
            secondaryActionTitle: "+30m",
            userInfo: [:]
        )
        guard captureLiveBannerPanel(
            notification: lightTodoNotification,
            themeMode: .lightPaper,
            to: outURL.appendingPathComponent("live-notification-light.png"),
            label: "live-notification-light"
        ) else { return 1 }

        // 10. Foreground FlippedZoomHostView stress test, native zoom & glass layer-tree checks, mouse drag, & focus
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = ""
        guard verifyZoomReentrancyStability(model: liveModel, label: "verify-live-panel") else {
            return 1
        }
        guard verifyNativeVectorZoomAndGlassIntegrity(model: liveModel) else {
            return 1
        }
        guard verifyZoomedMouseSelectionAlignment(model: liveModel) else {
            return 1
        }
        guard verifyLauncherMouseDragAndPositionPersistence(model: liveModel) else {
            return 1
        }
        guard verifySummonKeyAndTextFieldFocus(model: liveModel) else {
            return 1
        }
        guard verifyClipboardTransitionSmoothness() else {
            return 1
        }
        guard verifyLongTextComposerAndSmartChips() else {
            return 1
        }
        guard verifyNormalMotionPresentAndDismiss(model: liveModel) else {
            return 1
        }

        // 11. Live Meeting Recording tray & Search Well indicator (idle)
        liveModel.setUIZoomScale(1.0, showToast: false)
        liveModel.isMeetingRecording = true
        liveModel.isMeetingSystemAudioCaptured = true
        liveModel.activeMeetingTitle = "周五产品同步"
        liveModel.meetingStartedAt = now.addingTimeInterval(-68)
        liveModel.tickerNow = now
        liveModel.meetingLiveTranscriptPreview = "[参会人 A] 我们把启动器双击和缩放体验统一收敛掉"
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = ""
        liveModel.selectedLauncherIndex = 0
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-meeting-recording-dark.png"),
            label: "live-meeting-recording-dark"
        ) else { return 1 }

        // 12. Live Meeting Stage detail view
        liveModel.launcherStageMode = .meeting
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-meeting-stage-dark.png"),
            label: "live-meeting-stage-dark"
        ) else { return 1 }

        // 13. Long URL + multiline composer showcase (Option A: Smart Chip + wrapped Chinese prompt)
        liveModel.isMeetingRecording = false
        liveModel.isMeetingSystemAudioCaptured = false
        liveModel.activeMeetingTitle = nil
        liveModel.meetingLiveTranscriptPreview = nil
        liveModel.launcherStageMode = .idle
        liveModel.setUIZoomScale(1.0, showToast: false)
        liveModel.clearLauncherComposer()
        if let extraction = ComposerPastedChip.evaluatePaste("https://x.com/dotey/status/2129132435556241641?a=sABktF02Sp4KEto8Gq4&s=46") {
            liveModel.appendLauncherPastedChips(extraction.chips)
        }
        liveModel.launcherQuery = "帮我提炼这条推文里的核心结论，并结合我们产品经理关键节点判断思路记入今日笔记"
        liveModel.syncMascotContext()
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-long-input-dark.png"),
            label: "live-long-input-dark"
        ) else { return 1 }
        liveModel.clearLauncherComposer()

        // 14. PM-20 Accessibility & Motion verification matrix (`rm: false`, Reduce Transparency `-rt`, Increase Contrast `-hc`)
        liveModel.surfaceMode = .launcher
        liveModel.launcherStageMode = .idle
        liveModel.launcherQuery = ""
        liveModel.setUIZoomScale(1.0, showToast: false)
        liveModel.accessibilityOverrides = CapiAccessibilityOverrides(
            reduceMotion: false,
            reduceTransparency: false,
            increaseContrast: false
        )
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-idle-dark-motion.png"),
            label: "live-idle-dark-motion",
            reduceMotion: false
        ) else { return 1 }

        liveModel.accessibilityOverrides = CapiAccessibilityOverrides(
            reduceMotion: true,
            reduceTransparency: true,
            increaseContrast: false
        )
        guard liveModel.effectiveMaterialStyle == .solidInkPaper else {
            fputs("LIVE_PANEL_FAIL: Reduce Transparency override did not resolve effectiveMaterialStyle to .solidInkPaper\n", stderr)
            return 1
        }
        let savedMaterialStyle = liveModel.preferences.materialStyle
        liveModel.updatePreferences { $0.materialStyle = liveModel.effectiveMaterialStyle }
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-idle-dark-rt.png"),
            label: "live-idle-dark-rt"
        ) else { return 1 }
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .light,
            to: outURL.appendingPathComponent("live-idle-light-rt.png"),
            label: "live-idle-light-rt"
        ) else { return 1 }
        liveModel.updatePreferences { $0.materialStyle = savedMaterialStyle }

        liveModel.accessibilityOverrides = CapiAccessibilityOverrides(
            reduceMotion: true,
            reduceTransparency: false,
            increaseContrast: true
        )
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("live-idle-dark-hc.png"),
            label: "live-idle-dark-hc"
        ) else { return 1 }
        guard captureLivePanel(
            model: liveModel,
            colorScheme: .light,
            to: outURL.appendingPathComponent("live-idle-light-hc.png"),
            label: "live-idle-light-hc"
        ) else { return 1 }
        liveModel.accessibilityOverrides = nil

        let backdropMode = CGPreflightScreenCaptureAccess() && ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1"
            ? "ScreenCaptureKit live backdrop (with cacheDisplay alpha audit)"
            : "no-backdrop synthetic composite (Screen Recording permission not granted)"
        print("LIVE_PANEL_OK: wrote 18 PNGs [\(backdropMode)] & verified drag/glass/motion/a11y/zoom at \(outURL.path)")
        return 0
    }

    private static func verifyNativeVectorZoomAndGlassIntegrity(model: CapiAppModel) -> Bool {
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.60, showToast: false)
        defer { model.setUIZoomScale(1.0, showToast: false) }

        let zoomState = PanelZoomState(effectiveScale: 1.60)
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        defer { panel.orderOut(nil) }

        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.60,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher",
            animated: false
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.22))

        guard let rootView = panel.contentView else {
            fputs("GLASS_AUDIT_FAIL: panel.contentView is nil\n", stderr)
            return false
        }
        let hosts = Self.findGlassHosts(in: rootView)
        guard let host = hosts.first else {
            fputs("GLASS_AUDIT_FAIL: no Liquid Glass (NSGlassEffectView / SwiftUI glass layer) or NSVisualEffectView host found in liquidGlass launcher panel\n", stderr)
            return false
        }
        switch host.kind {
        case .nativeGlassView(let cornerRadius, let hasContentView, let hasNonZeroBounds):
            let isValid = (cornerRadius > 0 && hasContentView) || hasNonZeroBounds
            guard isValid else {
                fputs(
                    "GLASS_AUDIT_FAIL: invalid NSGlassEffectView config cornerRadius=\(cornerRadius) hasContentView=\(hasContentView) hasNonZeroBounds=\(hasNonZeroBounds)\n",
                    stderr
                )
                return false
            }
        case .visualEffectView(let blendingMode, let state, let hasMask):
            guard blendingMode == .behindWindow, state == .active, hasMask else {
                fputs(
                    "GLASS_AUDIT_FAIL: invalid NSVisualEffectView config blending=\(blendingMode.rawValue) state=\(state.rawValue) hasMask=\(hasMask)\n",
                    stderr
                )
                return false
            }
        case .swiftUIGlassLayer:
            break
        }

        // Verify zero ancestor CALayer above the glass/vibrancy host isolates CABackdropLayer via mask/rasterization/shadow/transform
        let rootLayer = rootView.layer
        var ancestor = host.backingLayer?.superlayer
        while let layer = ancestor {
            if layer.mask != nil || layer.shouldRasterize || layer.shadowOpacity > 0.001 || !CATransform3DIsIdentity(layer.transform) {
                fputs(
                    "GLASS_AUDIT_FAIL: ancestor layer \(type(of: layer)) isolates CABackdropLayer above \(host.summary) (mask=\(layer.mask != nil), raster=\(layer.shouldRasterize), shadow=\(layer.shadowOpacity), identity=\(CATransform3DIsIdentity(layer.transform)))\n",
                    stderr
                )
                return false
            }
            if layer === rootLayer {
                break
            }
            ancestor = layer.superlayer
        }

        guard let field = Self.findFocusableInputs(in: rootView).first else {
            fputs("ZOOM_VECTOR_FAIL: CapiFocusableInputView not found\n", stderr)
            return false
        }
        let expectedMinFont = 23.0 * (panel.currentEffectiveScale / 1.60)
        if field.activeFontPointSize < expectedMinFont {
            fputs(
                "ZOOM_VECTOR_FAIL: expected native scaled font >= \(expectedMinFont) at \(panel.currentEffectiveScale)x, got \(field.activeFontPointSize)\n",
                stderr
            )
            return false
        }
        var fieldAncestor = field.backingViewForLayerAudit.layer
        while let layer = fieldAncestor {
            if !CATransform3DIsIdentity(layer.transform) {
                let delegateName = layer.delegate.map { String(describing: type(of: $0)) } ?? "nil"
                let t = layer.transform
                fputs(
                    String(
                        format: "ZOOM_VECTOR_FAIL: non-identity CALayer transform found on text field ancestor %@ (delegate=%@, m11=%.3f m22=%.3f m41=%.1f m42=%.1f)\n",
                        String(describing: type(of: layer)),
                        delegateName,
                        Double(t.m11),
                        Double(t.m22),
                        Double(t.m41),
                        Double(t.m42)
                    ),
                    stderr
                )
                return false
            }
            if layer === rootLayer {
                break
            }
            fieldAncestor = layer.superlayer
        }
        return true
    }

    private static func verifyLauncherMouseDragAndPositionPersistence(model: CapiAppModel) -> Bool {
        model.resetLauncherWindowPosition()
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.isActionsPopoverOpen = false

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        panel.onUserDraggedCardAnchor = { [weak model] midX, topY in
            model?.saveLauncherNormalizedPosition(midX: midX, topY: topY)
        }
        defer {
            panel.orderOut(nil)
            model.resetLauncherWindowPosition()
            model.setUIZoomScale(1.0, showToast: false)
        }

        let scale: CGFloat = 1.20
        model.setUIZoomScale(Double(scale), showToast: false)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: scale,
            normalizedMidX: nil,
            normalizedTopY: nil,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))

        let defaultOrigin = panel.frame.origin
        let scaledGutter = (LauncherPanel.shadowGutter * panel.currentEffectiveScale).rounded()
        let startWinPt = NSPoint(
            x: scaledGutter + 240.0 * panel.currentEffectiveScale,
            y: panel.frame.height - (scaledGutter + 24.0 * panel.currentEffectiveScale)
        )
        let dx: CGFloat = 96
        let dy: CGFloat = -48
        let movedWinPt = NSPoint(x: startWinPt.x + dx, y: startWinPt.y + dy)
        let ts = ProcessInfo.processInfo.systemUptime

        guard let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: startWinPt,
            modifierFlags: [],
            timestamp: ts,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 200,
            clickCount: 1,
            pressure: 1
        ),
            let drag = NSEvent.mouseEvent(
                with: .leftMouseDragged,
                location: movedWinPt,
                modifierFlags: [],
                timestamp: ts + 0.02,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 201,
                clickCount: 0,
                pressure: 1
            ),
            let up = NSEvent.mouseEvent(
                with: .leftMouseUp,
                location: movedWinPt,
                modifierFlags: [],
                timestamp: ts + 0.04,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 202,
                clickCount: 1,
                pressure: 0
            )
        else {
            fputs("DRAG_VERIFY_FAIL: unable to synthesize mouse events\n", stderr)
            return false
        }

        panel.sendEvent(down)
        panel.sendEvent(drag)
        panel.sendEvent(up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))

        let draggedOrigin = panel.frame.origin
        if abs(draggedOrigin.x - (defaultOrigin.x + dx)) > 2.0 || abs(draggedOrigin.y - (defaultOrigin.y + dy)) > 2.0 {
            fputs(
                "DRAG_VERIFY_FAIL: expected origin (\(defaultOrigin.x + dx), \(defaultOrigin.y + dy)), got \(draggedOrigin)\n",
                stderr
            )
            return false
        }
        guard model.launcherStageMode == .idle, model.hasCustomLauncherPosition else {
            fputs(
                "DRAG_VERIFY_FAIL: accidental activation or anchor not persisted (stage=\(model.launcherStageMode), hasCustom=\(model.hasCustomLauncherPosition))\n",
                stderr
            )
            return false
        }
        guard panel.firstResponder is CapiFieldEditor else {
            fputs("DRAG_VERIFY_FAIL: search field focus lost after window drag\n", stderr)
            return false
        }

        // Re-summon and verify custom position persists
        panel.dismiss()
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: scale,
            normalizedMidX: model.preferences.launcherNormalizedMidX,
            normalizedTopY: model.preferences.launcherNormalizedTopY,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        if abs(panel.frame.origin.x - draggedOrigin.x) > 3.0 || abs(panel.frame.origin.y - draggedOrigin.y) > 3.0 {
            fputs(
                "DRAG_VERIFY_FAIL: re-summoned origin \(panel.frame.origin) did not match dragged origin \(draggedOrigin)\n",
                stderr
            )
            return false
        }

        // Verify reset restores centered position
        model.resetLauncherWindowPosition()
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: scale,
            normalizedMidX: model.preferences.launcherNormalizedMidX,
            normalizedTopY: model.preferences.launcherNormalizedTopY,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        if abs(panel.frame.origin.x - defaultOrigin.x) > 2.0 || abs(panel.frame.origin.y - defaultOrigin.y) > 2.0 {
            fputs(
                "DRAG_VERIFY_FAIL: reset origin \(panel.frame.origin) did not match default \(defaultOrigin)\n",
                stderr
            )
            return false
        }
        return true
    }

    private struct GlassHostInfo {
        enum Kind {
            case nativeGlassView(cornerRadius: CGFloat, hasContentView: Bool, hasNonZeroBounds: Bool)
            case visualEffectView(blendingMode: NSVisualEffectView.BlendingMode, state: NSVisualEffectView.State, hasMask: Bool)
            case swiftUIGlassLayer(layerClassName: String)
        }

        let kind: Kind
        let identity: ObjectIdentifier
        let backingLayer: CALayer?

        var summary: String {
            switch kind {
            case .nativeGlassView(let r, let hasContent, let nonZero):
                return "NSGlassEffectView(cornerRadius=\(r), hasContentView=\(hasContent), nonZeroBounds=\(nonZero))"
            case .visualEffectView(let blending, let state, let hasMask):
                return "NSVisualEffectView(blending=\(blending.rawValue), state=\(state.rawValue), hasMask=\(hasMask))"
            case .swiftUIGlassLayer(let name):
                return "SwiftUIGlassLayer(\(name))"
            }
        }
    }

    private static func findGlassHosts(in root: NSView) -> [GlassHostInfo] {
        var result: [GlassHostInfo] = []
        collectGlassHostViews(in: root, into: &result)
        if result.isEmpty {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *),
               let rootLayer = root.layer,
               let glassLayer = findSwiftUIGlassBackdropLayer(in: rootLayer)
            {
                result.append(
                    GlassHostInfo(
                        kind: .swiftUIGlassLayer(layerClassName: String(describing: type(of: glassLayer))),
                        identity: ObjectIdentifier(glassLayer),
                        backingLayer: glassLayer
                    )
                )
            }
            #endif
        }
        return result
    }

    private static func collectGlassHostViews(in view: NSView, into result: inout [GlassHostInfo]) {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glassView = view as? NSGlassEffectView {
            let effectiveRadius = max(glassView.cornerRadius, glassView.layer?.cornerRadius ?? 0)
            let hasContent = (glassView.contentView != nil) || !glassView.subviews.isEmpty
            let hasNonZeroBounds = glassView.bounds.width > 10 && glassView.bounds.height > 10
            result.append(
                GlassHostInfo(
                    kind: .nativeGlassView(
                        cornerRadius: effectiveRadius,
                        hasContentView: hasContent,
                        hasNonZeroBounds: hasNonZeroBounds
                    ),
                    identity: ObjectIdentifier(glassView),
                    backingLayer: glassView.layer
                )
            )
        }
        #endif
        if let vev = view as? NSVisualEffectView {
            result.append(
                GlassHostInfo(
                    kind: .visualEffectView(
                        blendingMode: vev.blendingMode,
                        state: vev.state,
                        hasMask: vev.maskImage != nil
                    ),
                    identity: ObjectIdentifier(vev),
                    backingLayer: vev.layer
                )
            )
        }
        for sub in view.subviews {
            collectGlassHostViews(in: sub, into: &result)
        }
    }

    private static func findSwiftUIGlassBackdropLayer(in layer: CALayer) -> CALayer? {
        let name = String(describing: type(of: layer)).lowercased()
        if name.contains("backdrop") || name.contains("glass") || name.contains("material") || name.contains("vibrancy") {
            return layer
        }
        if let sublayers = layer.sublayers {
            for sub in sublayers {
                if let match = findSwiftUIGlassBackdropLayer(in: sub) {
                    return match
                }
            }
        }
        return nil
    }

    private static func verifyNormalMotionPresentAndDismiss(model: CapiAppModel) -> Bool {
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.setUIZoomScale(1.0, showToast: false)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        defer { panel.orderOut(nil) }

        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            reduceMotion: false,
            preferredFocusIdentifier: "launcher"
        )
        let presentDeadline = Date().addingTimeInterval(1.20)
        RunLoop.current.run(until: Date().addingTimeInterval(0.32))
        while (!panel.isVisible || panel.alphaValue < 0.99) && Date() < presentDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        }
        guard panel.isVisible, panel.alphaValue >= 0.99 else {
            fputs("MOTION_VERIFY_FAIL: panel did not settle visible/opaque under rm:false (visible=\(panel.isVisible), alpha=\(panel.alphaValue))\n", stderr)
            return false
        }

        panel.dismiss()
        let dismissDeadline = Date().addingTimeInterval(0.80)
        RunLoop.current.run(until: Date().addingTimeInterval(0.24))
        while panel.isVisible && Date() < dismissDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        }
        guard !panel.isVisible else {
            fputs("MOTION_VERIFY_FAIL: panel remained visible after animated dismiss settle\n", stderr)
            return false
        }
        return true
    }

    private static func findFocusableInputs(in root: NSView) -> [CapiFocusableInputView] {
        var result: [CapiFocusableInputView] = []
        if let inputView = root as? CapiFocusableInputView {
            result.append(inputView)
        }
        for sub in root.subviews {
            result.append(contentsOf: findFocusableInputs(in: sub))
        }
        return result
    }

    private static func findMultilineScrollViews(in root: NSView) -> [CapiMultilineScrollView] {
        var result: [CapiMultilineScrollView] = []
        if let scrollView = root as? CapiMultilineScrollView {
            result.append(scrollView)
        }
        for sub in root.subviews {
            result.append(contentsOf: findMultilineScrollViews(in: sub))
        }
        return result
    }

    private static func verifyLongTextComposerAndSmartChips() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("capi-long-composer-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.0, showToast: false)

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance

        model.onPanelSizeNeeded = { [weak panel, weak model] newW, newH in
            guard let model, let panel, panel.isVisible else { return }
            let targetFieldID = (model.surfaceMode == .clipboard) ? "clipboard" : "launcher"
            panel.syncPreferredFocusIdentifier(targetFieldID)
            panel.updateSizeKeepingTopCenter(width: newW, height: newH, zoomScale: model.uiZoomScale)
        }
        model.onPanelHeightNeeded = { [weak panel, weak model] newH in
            guard let model, let panel, panel.isVisible else { return }
            panel.updateHeightKeepingTopEdge(newH, zoomScale: model.uiZoomScale)
        }
        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
        }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        let initialIdleHeight = model.desiredPanelHeight
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: initialIdleHeight,
            zoomScale: 1.0,
            normalizedTopY: 0.90,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))

        let xURL = "https://x.com/dotey/status/2129132435556241641?a=sABktF02Sp4KEto8Gq4&s=46"
        guard let extraction = ComposerPastedChip.evaluatePaste(xURL) else {
            fputs("LONG_COMPOSER_FAIL: evaluatePaste returned nil for long X URL\n", stderr)
            return false
        }
        model.appendLauncherPastedChips(extraction.chips)
        model.launcherQuery = "帮我提炼核心结论"
        RunLoop.current.run(until: Date().addingTimeInterval(0.36))

        guard model.isAgentComposeIntent else {
            fputs("LONG_COMPOSER_FAIL: expected isAgentComposeIntent == true when chip is attached\n", stderr)
            return false
        }
        let expectedComposed = "帮我提炼核心结论\n\n\(xURL)"
        guard model.composedLauncherText() == expectedComposed else {
            fputs("LONG_COMPOSER_FAIL: composed mismatch: \(model.composedLauncherText())\n", stderr)
            return false
        }
        let oneLinePanelHeight = panel.frame.height

        // Expand chip -> full raw URL moves inline & composer height grows dynamically
        model.expandLauncherPastedChip(extraction.chips[0])
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        guard model.launcherPastedChips.isEmpty,
              model.launcherQuery.contains(xURL),
              model.launcherComposerHeight > 22
        else {
            fputs(
                "LONG_COMPOSER_FAIL: expand failed (chips=\(model.launcherPastedChips.count), height=\(model.launcherComposerHeight))\n",
                stderr
            )
            return false
        }

        // 8-line input caps growth at 5 lines and activates internal vertical scrolling
        model.launcherQuery = (1...8).map { "Line \($0): verifying 5-line auto-growth cap" }.joined(separator: "\n")
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        guard model.launcherComposerHeight <= 22.0 * 5.0 + 1.0,
              model.launcherComposerHeight >= 22.0 * 4.5,
              panel.frame.height > oneLinePanelHeight
        else {
            fputs(
                "LONG_COMPOSER_FAIL: 8-line height out of expected 5-line cap (\(model.launcherComposerHeight), panelH=\(panel.frame.height) vs \(oneLinePanelHeight))\n",
                stderr
            )
            return false
        }
        guard let rootView = panel.contentView,
              let scrollView = findMultilineScrollViews(in: rootView).first,
              scrollView.hasVerticalScroller
        else {
            fputs("LONG_COMPOSER_FAIL: expected hasVerticalScroller == true for 8-line input\n", stderr)
            return false
        }
        let eightLineComposerH = model.launcherComposerHeight
        let eightLinePanelH = panel.frame.height

        // Re-attach chip & press Esc -> clears chips + text cleanly back to compact idle height
        model.appendLauncherPastedChips(extraction.chips)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        model.handleEscape()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        guard model.launcherPastedChips.isEmpty,
              model.launcherQuery.isEmpty,
              abs(model.desiredPanelHeight - initialIdleHeight) < 0.5
        else {
            fputs(
                "LONG_COMPOSER_FAIL: Esc did not restore idle state (chips=\(model.launcherPastedChips.count), h=\(model.desiredPanelHeight) vs \(initialIdleHeight))\n",
                stderr
            )
            return false
        }

        print(
            String(
                format: "LONG_COMPOSER_OK: eightLineComposerH=%.1f, panelH=%.1f, scrollActive=true",
                eightLineComposerH,
                eightLinePanelH
            )
        )
        return true
    }

    private static func durationMilliseconds(_ duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) * 1000.0 + Double(components.attoseconds) / 1e15
    }

    private static func verifyClipboardTransitionSmoothness() -> Bool {
        let fm = FileManager.default
        let scratchDir = fm.temporaryDirectory.appendingPathComponent("capi-clip-bench-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: scratchDir) }
        try? fm.createDirectory(at: scratchDir, withIntermediateDirectories: true)

        let (model, _) = makeShowcaseModel(scratchDir: scratchDir, isSnapshotMode: false)
        model.updatePreferences { $0.materialStyle = .liquidGlass }
        model.setUIZoomScale(1.60, showToast: false)

        let now = Date()
        for i in 1...24 {
            if let pngData = makeShowcaseImagePNG(width: 1600, height: 1200, seedByte: i) {
                _ = model.clipboardStore.addImageData(
                    pngData,
                    sourceAppName: "Preview",
                    sourceBundleID: "com.apple.Preview",
                    copiedAt: now.addingTimeInterval(TimeInterval(-i * 30))
                )
            }
        }
        for i in 1...36 {
            let text: String
            switch i % 3 {
            case 0:
                text = String(repeating: "Log line \(i): SwiftUI LazyVStack + ImageIO downsampling keeps transition smooth.\n", count: 8)
            case 1:
                text = "https://example.com/capi/clipboard/\(i)"
            default:
                text = String(format: "#%02X%02X%02X", (i * 19) % 255, (i * 47) % 255, (i * 83) % 255)
            }
            _ = model.clipboardStore.addText(
                text,
                sourceAppName: "Tool \(i)",
                sourceBundleID: "com.capi.unknown.bundle.\(i)",
                copiedAt: now.addingTimeInterval(TimeInterval(-(i + 24) * 30))
            )
        }
        model.recomputeClipboardEntries()
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))

        guard model.clipboardStore.entries.count >= 60 else {
            fputs("CLIPBOARD_TRANSITION_FAIL: expected >= 60 entries, got \(model.clipboardStore.entries.count)\n", stderr)
            return false
        }

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance

        model.onPanelSizeNeeded = { [weak panel, weak model] newW, newH in
            guard let model, let panel, panel.isVisible else { return }
            let targetFieldID = (model.surfaceMode == .clipboard) ? "clipboard" : "launcher"
            panel.syncPreferredFocusIdentifier(targetFieldID)
            panel.updateSizeKeepingTopCenter(width: newW, height: newH, zoomScale: model.uiZoomScale)
        }
        model.onPanelHeightNeeded = { [weak panel, weak model] newH in
            guard let model, let panel, panel.isVisible else { return }
            panel.updateHeightKeepingTopEdge(newH, zoomScale: model.uiZoomScale)
        }
        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
            model.setUIZoomScale(1.0, showToast: false)
        }

        model.prepareForSummon(mode: .launcher, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: model.uiZoomScale,
            reduceMotion: true,
            preferredFocusIdentifier: "launcher"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))

        guard let rootView = panel.contentView,
              let initialGlassHost = Self.findGlassHosts(in: rootView).first
        else {
            fputs("CLIPBOARD_TRANSITION_FAIL: missing Liquid Glass / vibrancy host before switch\n", stderr)
            return false
        }
        let glassHostID = initialGlassHost.identity

        model.launcherQuery = "clip"
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        guard case .app(let ranked) = model.selectedLauncherTrayItem,
              ranked.item.builtInCommand == .clipboardHistory
        else {
            fputs("CLIPBOARD_TRANSITION_FAIL: 'clip' did not select clipboardHistory\n", stderr)
            return false
        }

        let clock = ContinuousClock()
        let enterSync = clock.measure {
            model.handleReturn(commandModifier: false)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.015))
        let enterDisplay = clock.measure {
            panel.zoomHostView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        }
        let enterMs = durationMilliseconds(enterSync + enterDisplay)
        // Drain main-queue focus handoff scheduled when SwiftUI mounts Clipboard's SearchTextField
        _ = CFRunLoopRunInMode(.defaultMode, 0.01, true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.005))

        guard model.surfaceMode == .clipboard else {
            fputs("CLIPBOARD_TRANSITION_FAIL: expected surfaceMode == .clipboard, got \(model.surfaceMode)\n", stderr)
            return false
        }
        guard panel.firstResponder is CapiFieldEditor else {
            fputs("CLIPBOARD_TRANSITION_FAIL: expected firstResponder CapiFieldEditor in clipboard mode, got \(String(describing: panel.firstResponder))\n", stderr)
            return false
        }
        guard let glassHostAfterEnter = Self.findGlassHosts(in: rootView).first,
              glassHostAfterEnter.identity == glassHostID
        else {
            fputs("CLIPBOARD_TRANSITION_FAIL: Liquid Glass / vibrancy host was recreated on launcher -> clipboard switch\n", stderr)
            return false
        }
        guard enterMs < 45.0 else {
            fputs("CLIPBOARD_TRANSITION_FAIL: enter transition took \(String(format: "%.2f", enterMs)) ms (>= 45ms budget)\n", stderr)
            return false
        }

        var navTotal: Duration = .zero
        for _ in 0..<8 {
            navTotal += clock.measure {
                model.moveSelection(delta: 1)
                panel.zoomHostView.layoutSubtreeIfNeeded()
                panel.displayIfNeeded()
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.004))
        }
        let navAvgMs = durationMilliseconds(navTotal) / 8.0

        let escSync = clock.measure {
            model.handleEscape()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.015))
        let escDisplay = clock.measure {
            panel.zoomHostView.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        }
        let escMs = durationMilliseconds(escSync + escDisplay)

        guard model.surfaceMode == .launcher else {
            fputs("CLIPBOARD_TRANSITION_FAIL: expected Esc to return to .launcher, got \(model.surfaceMode)\n", stderr)
            return false
        }
        guard let glassHostAfterEsc = Self.findGlassHosts(in: rootView).first,
              glassHostAfterEsc.identity == glassHostID
        else {
            fputs("CLIPBOARD_TRANSITION_FAIL: Liquid Glass / vibrancy host was recreated on clipboard -> launcher switch\n", stderr)
            return false
        }

        print(
            String(
                format: "CLIPBOARD_TRANSITION_OK: enterMs=%.2f, navAvgMs=%.2f, escMs=%.2f",
                enterMs,
                navAvgMs,
                escMs
            )
        )
        return true
    }

    private static func verifySummonKeyAndTextFieldFocus(model: CapiAppModel) -> Bool {
        NSApplication.shared.finishLaunching()

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        defer {
            panel.orderOut(nil)
            model.surfaceMode = .launcher
            model.launcherStageMode = .idle
            model.launcherQuery = ""
            model.clipboardQuery = ""
        }

        func sendChars(_ text: String) {
            var offset: TimeInterval = 0
            for ch in text {
                let s = String(ch)
                if let ev = NSEvent.keyEvent(
                    with: .keyDown,
                    location: .zero,
                    modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime + offset,
                    windowNumber: panel.windowNumber,
                    context: nil,
                    characters: s,
                    charactersIgnoringModifiers: s,
                    isARepeat: false,
                    keyCode: 0
                ) {
                    panel.sendEvent(ev)
                }
                offset += 0.01
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }

        for cycle in 1...3 {
            model.prepareForSummon(mode: .launcher, previousApp: nil)
            panel.presentAtCursorScreen(
                width: model.desiredPanelWidth,
                height: model.desiredPanelHeight,
                zoomScale: 1.1,
                reduceMotion: true,
                preferredFocusIdentifier: "launcher"
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.08))

            guard panel.isKeyWindow else {
                fputs("SUMMON_FOCUS_FAIL (cycle \(cycle)): panel.isKeyWindow is false\n", stderr)
                return false
            }
            guard panel.firstResponder is CapiFieldEditor else {
                fputs(
                    "SUMMON_FOCUS_FAIL (cycle \(cycle)): expected firstResponder CapiFieldEditor, got \(String(describing: panel.firstResponder))\n",
                    stderr
                )
                return false
            }

            sendChars("wx")
            guard model.launcherQuery == "wx" else {
                fputs(
                    "SUMMON_FOCUS_FAIL (cycle \(cycle)): expected launcherQuery == 'wx', got '\(model.launcherQuery)'\n",
                    stderr
                )
                return false
            }

            panel.dismiss()
            RunLoop.current.run(until: Date().addingTimeInterval(0.04))
        }

        // Verify Clipboard History search field also receives immediate keystroke focus
        model.prepareForSummon(mode: .clipboard, previousApp: nil)
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: 1.0,
            reduceMotion: true,
            preferredFocusIdentifier: "clipboard"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        guard panel.isKeyWindow, panel.firstResponder is CapiFieldEditor else {
            fputs(
                "SUMMON_FOCUS_FAIL (clipboard): isKey=\(panel.isKeyWindow) firstResp=\(String(describing: panel.firstResponder))\n",
                stderr
            )
            return false
        }
        sendChars("hex")
        guard model.clipboardQuery == "hex" else {
            fputs("SUMMON_FOCUS_FAIL (clipboard): expected clipboardQuery == 'hex', got '\(model.clipboardQuery)'\n", stderr)
            return false
        }

        return true
    }

    private static func verifyZoomedMouseSelectionAlignment(model: CapiAppModel) -> Bool {
        model.surfaceMode = .launcher
        model.launcherStageMode = .idle
        model.launcherQuery = ""
        model.isActionsPopoverOpen = false
        model.selectedLauncherIndex = 0

        let scale: CGFloat = 1.35
        model.setUIZoomScale(Double(scale), showToast: false)
        defer { model.setUIZoomScale(1.0, showToast: false) }

        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        defer { panel.orderOut(nil) }

        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: scale,
            normalizedTopY: 0.90,
            reduceMotion: true
        )
        let hardwareMouseLocation = NSEvent.mouseLocation
        if panel.frame.insetBy(dx: -24, dy: -24).contains(hardwareMouseLocation),
           let screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame
        {
            var shiftedOrigin = panel.frame.origin
            let margin: CGFloat = 48
            if screenFrame.maxX - (hardwareMouseLocation.x + margin) >= panel.frame.width {
                shiftedOrigin.x = hardwareMouseLocation.x + margin
            } else if (hardwareMouseLocation.x - margin) - screenFrame.minX >= panel.frame.width {
                shiftedOrigin.x = hardwareMouseLocation.x - margin - panel.frame.width
            } else if (hardwareMouseLocation.y - margin) - screenFrame.minY >= panel.frame.height {
                shiftedOrigin.y = hardwareMouseLocation.y - margin - panel.frame.height
            } else if screenFrame.maxY - (hardwareMouseLocation.y + margin) >= panel.frame.height {
                shiftedOrigin.y = hardwareMouseLocation.y + margin
            } else {
                shiftedOrigin.x = hardwareMouseLocation.x < screenFrame.midX
                    ? screenFrame.maxX - panel.frame.width - 24
                    : screenFrame.minX + 24
            }
            panel.setFrameOrigin(shiftedOrigin)
        }
        panel.zoomHostView.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.16))

        // Helper converting card-local coordinates (x from card left, y from card top) into NSWindow points.
        func windowPoint(cardX: CGFloat, cardY: CGFloat) -> NSPoint {
            let gutter = LauncherPanel.shadowGutter
            let winX = (gutter + cardX) * panel.currentEffectiveScale
            let winY = panel.frame.height - (gutter + cardY) * panel.currentEffectiveScale
            return NSPoint(x: winX, y: winY)
        }

        // Compute exact vertical center of each tray row in `model.visibleLauncherTrayItems`
        let items = model.visibleLauncherTrayItems
        guard items.count >= 6 else {
            fputs("ZOOM_HOVER_FAIL: expected at least 6 tray items, got \(items.count)\n", stderr)
            return false
        }
        var rowCenterY: [CGFloat] = []
        var cursorY: CGFloat = 8 + 51 + 6 // outer vertical padding (8) + Spotlight header (51) + idleTray padding.top (6)
        let firstAppIdx = items.firstIndex(where: { !$0.isAgentGroup })
        let hasAgentGroup = items.contains(where: \.isAgentGroup)
        for idx in items.indices {
            if hasAgentGroup && idx == firstAppIdx {
                cursorY += 9 // 1pt hairline + 4pt vertical padding x 2
            }
            let rowHeight: CGFloat = items[idx].isAgentGroup ? 46 : 36
            rowCenterY.append(cursorY + rowHeight / 2.0)
            cursorY += rowHeight
        }

        func sendMove(_ pt: NSPoint) {
            let ts = ProcessInfo.processInfo.systemUptime
            guard let ev = NSEvent.mouseEvent(
                with: .mouseMoved,
                location: pt,
                modifierFlags: [],
                timestamp: ts,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 100,
                clickCount: 0,
                pressure: 0
            ) else { return }
            for ta in hostingView.trackingAreas {
                (ta.owner as? NSResponder)?.mouseEntered(with: ev)
                (ta.owner as? NSResponder)?.mouseMoved(with: ev)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        }

        // Prime pointer location inside Row 0, then move onto Row 4 -> selection must move exactly to index 4 (not offset downward!)
        sendMove(windowPoint(cardX: 200, cardY: rowCenterY[0]))
        sendMove(windowPoint(cardX: 204, cardY: rowCenterY[4]))
        if model.selectedLauncherIndex != 4 {
            fputs("ZOOM_HOVER_FAIL: expected hovered selection index 4 at 1.35x, got \(model.selectedLauncherIndex)\n", stderr)
            return false
        }

        // Move pointer onto Row 5 (app row) -> selection must move exactly to index 5
        sendMove(windowPoint(cardX: 206, cardY: rowCenterY[5]))
        if model.selectedLauncherIndex != 5 {
            fputs("ZOOM_HOVER_FAIL: expected hovered selection index 5 at 1.35x, got \(model.selectedLauncherIndex)\n", stderr)
            return false
        }

        // Verify AppKit hitTest + SwiftUI tap activation on Row 1 at 1.35x (transitions purely in-memory to `.running`)
        let originalStage = model.launcherStageMode
        let row1Pt = windowPoint(cardX: 208, cardY: rowCenterY[1])
        sendMove(row1Pt)
        guard let hitView = panel.contentView?.hitTest(row1Pt) else {
            fputs("ZOOM_TAP_FAIL: panel.contentView?.hitTest(\(row1Pt)) returned nil at 1.35x\n", stderr)
            return false
        }
        let tapTs = ProcessInfo.processInfo.systemUptime
        if let down = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: row1Pt,
            modifierFlags: [],
            timestamp: tapTs,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 101,
            clickCount: 1,
            pressure: 1
        ),
           let up = NSEvent.mouseEvent(
               with: .leftMouseUp,
               location: row1Pt,
               modifierFlags: [],
               timestamp: tapTs + 0.01,
               windowNumber: panel.windowNumber,
               context: nil,
               eventNumber: 102,
               clickCount: 1,
               pressure: 0
           )
        {
            if panel.isKeyWindow {
                panel.sendEvent(down)
                panel.sendEvent(up)
            } else {
                // Headless `.accessory` process runs without stealing focus (`NSApp.activate()`),
                // so dispatch directly to the AppKit-resolved hit view to verify scaled click routing.
                hitView.mouseDown(with: down)
                hitView.mouseUp(with: up)
            }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        guard case .running = model.launcherStageMode, model.selectedLauncherIndex == 1 else {
            fputs(
                "ZOOM_TAP_FAIL: expected clicked Row 1 (.running, idx 1) at 1.35x, got idx=\(model.selectedLauncherIndex) stage=\(model.launcherStageMode)\n",
                stderr
            )
            return false
        }
        model.launcherStageMode = originalStage
        model.selectedLauncherIndex = 0
        return true
    }

    private static func verifyZoomReentrancyStability(model: CapiAppModel, label: String) -> Bool {
        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: .dark, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: .darkAqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance
        defer { panel.orderOut(nil) }

        let scales: [CGFloat] = [0.85, 1.0, 1.10, 1.20, 1.30, 1.60, 1.10]
        for scale in scales {
            model.setUIZoomScale(Double(scale), showToast: false)
            panel.presentAtCursorScreen(
                width: model.desiredPanelWidth,
                height: model.desiredPanelHeight,
                zoomScale: scale,
                reduceMotion: true
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
            panel.updateSizeKeepingTopCenter(
                width: model.desiredPanelWidth,
                height: model.desiredPanelHeight + 28,
                zoomScale: scale
            )
            panel.zoomHostView.viewDidChangeBackingProperties()
            panel.zoomHostView.needsLayout = true
            panel.zoomHostView.layoutSubtreeIfNeeded()

            let boundsSize = panel.zoomHostView.bounds.size
            let frameSize = panel.zoomHostView.frame.size
            if abs(boundsSize.width - frameSize.width) > 0.05
                || abs(boundsSize.height - frameSize.height) > 0.05
                || abs(zoomState.effectiveScale - panel.currentEffectiveScale) > 0.001
            {
                fputs(
                    "ZOOM_STABILITY_FAIL (\(label)): scale=\(scale) bounds=\(boundsSize) frame=\(frameSize) effective=\(zoomState.effectiveScale)\n",
                    stderr
                )
                return false
            }
        }
        model.setUIZoomScale(1.0, showToast: false)
        return true
    }

    private static func captureLiveCockpitPanel(
        model: CapiAppModel,
        colorScheme: ColorScheme,
        to url: URL,
        label: String
    ) -> Bool {
        var measuredHeight: CGFloat = 468
        let palette: FlexokiPalette = colorScheme == .dark ? .dark : .light
        let surface: LauncherSurfacePalette = colorScheme == .dark ? .smokedDark : .frostedLight
        let cockpitZoomState = PanelZoomState()

        var panelRef: LauncherPanel?
        let rootView = CockpitPanelRootView(
            state: model.cockpitState,
            palette: palette,
            surface: surface,
            materialStyle: model.preferences.materialStyle,
            callbacks: model.cockpitCallbacks,
            isSnapshotMode: false,
            zoomState: cockpitZoomState,
            onMeasuredHeight: { newH in
                measuredHeight = newH
                panelRef?.updateSizeKeepingTopCenter(width: 380, height: newH, zoomScale: 1.0)
            }
        )
        .preferredColorScheme(colorScheme)

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: cockpitZoomState)
        panel.appearance = hostingView.appearance
        panelRef = panel

        panel.presentAnchoredBelowStatusItem(
            statusButton: nil,
            width: 380,
            height: measuredHeight,
            zoomScale: 1.0,
            reduceMotion: true
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.20))
        panel.updateSizeKeepingTopCenter(width: 380, height: measuredHeight, zoomScale: 1.0)
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))

        let captureView = panel.zoomHostView
        captureView.applyLayout(
            logicalSize: captureView.logicalSize,
            effectiveScale: panel.currentEffectiveScale
        )
        panel.displayIfNeeded()

        defer {
            panel.orderOut(nil)
            panelRef = nil
        }

        return compositeAndSave(captureView: captureView, panel: panel, to: url, label: label)
    }

    private static func captureLiveBannerPanel(
        notification: CapiBannerNotification,
        themeMode: ThemeMode,
        to url: URL,
        label: String
    ) -> Bool {
        let controller = CapiNotificationBannerController()
        controller.present(
            notification: notification,
            themeMode: themeMode,
            materialStyle: .liquidGlass,
            zoomScale: 1.0,
            isSnapshotMode: false,
            onAction: { _, _, _ in }
        )
        defer { controller.dismissImmediately() }

        // Allow live banner present animation (up to 0.32s) to settle to full alpha before capture
        RunLoop.current.run(until: Date().addingTimeInterval(0.38))
        guard let panel = controller.activePanel else {
            fputs("LIVE_PANEL_FAIL: active banner panel nil for \(label)\n", stderr)
            return false
        }
        let captureView = panel.zoomHostView
        captureView.applyLayout(logicalSize: captureView.logicalSize, effectiveScale: 1.0)
        panel.displayIfNeeded()

        return compositeAndSave(captureView: captureView, panel: panel, to: url, label: label)
    }

    private static func captureLivePanel(
        model: CapiAppModel,
        colorScheme: ColorScheme,
        to url: URL,
        label: String,
        saveHeaderCropTo cropURL: URL? = nil,
        reduceMotion: Bool = true
    ) -> Bool {
        let zoomState = PanelZoomState()
        let hostingView = NSHostingView(
            rootView: CapiPanelRootView(model: model, forcedColorScheme: colorScheme, zoomState: zoomState)
        )
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)

        let panel = LauncherPanel(contentView: hostingView, zoomState: zoomState)
        panel.appearance = hostingView.appearance

        model.onPanelSizeNeeded = { [weak panel, weak model] w, h in
            guard let model else { return }
            panel?.updateSizeKeepingTopCenter(width: w, height: h, zoomScale: model.uiZoomScale)
        }
        model.onPanelHeightNeeded = { [weak panel, weak model] h in
            guard let model else { return }
            panel?.updateHeightKeepingTopEdge(h, zoomScale: model.uiZoomScale)
        }

        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: model.uiZoomScale,
            reduceMotion: reduceMotion
        )
        RunLoop.current.run(until: Date().addingTimeInterval(reduceMotion ? 0.18 : 0.32))
        panel.updateSizeKeepingTopCenter(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: model.uiZoomScale
        )
        let settleDeadline = Date().addingTimeInterval(reduceMotion ? 0.25 : 1.20)
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        while panel.alphaValue < 0.99 && Date() < settleDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        }
        if !reduceMotion, panel.alphaValue < 0.99 {
            fputs("LIVE_PANEL_FAIL: panel did not finish present fade under rm:false for \(label) (alpha=\(panel.alphaValue))\n", stderr)
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
            return false
        }
        let captureView = panel.zoomHostView
        captureView.applyLayout(
            logicalSize: captureView.logicalSize,
            effectiveScale: panel.currentEffectiveScale
        )
        panel.displayIfNeeded()

        defer {
            panel.orderOut(nil)
            model.onPanelSizeNeeded = nil
            model.onPanelHeightNeeded = nil
        }

        return compositeAndSave(
            captureView: captureView,
            panel: panel,
            to: url,
            label: label,
            gutterScale: panel.currentEffectiveScale,
            saveHeaderCropTo: cropURL
        )
    }

    private final class SendableCaptureBox: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock()
        private var finished = false
        private var image: CGImage?

        func complete(with cgImage: CGImage?) {
            lock.withLock {
                image = cgImage
                finished = true
            }
        }

        func poll() -> (finished: Bool, image: CGImage?) {
            lock.withLock { (finished, image) }
        }
    }

    /// Attempts a true desktop-composited live backdrop capture via `SCScreenshotManager` (PM-17)
    /// when macOS Screen Recording permission is already granted (never triggers a permission prompt).
    private static func captureLiveBackdropImage(for panel: NSWindow) -> CGImage? {
        #if canImport(ScreenCaptureKit)
        guard #available(macOS 14.0, *),
              panel.windowNumber > 0,
              CGPreflightScreenCaptureAccess(),
              ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1"
        else {
            return nil
        }

        let targetWindowID = CGWindowID(panel.windowNumber)
        let backingScale = max(1.0, panel.backingScaleFactor)
        let padPt: CGFloat = 24
        let box = SendableCaptureBox()

        Task.detached(priority: .userInitiated) {
            do {
                let shareable = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard let scWindow = shareable.windows.first(where: { $0.windowID == targetWindowID }),
                      let display = shareable.displays.first(where: { $0.frame.intersects(scWindow.frame) })
                          ?? shareable.displays.first
                else {
                    box.complete(with: nil)
                    return
                }

                let localOriginX = scWindow.frame.origin.x - display.frame.origin.x - padPt
                let localOriginY = scWindow.frame.origin.y - display.frame.origin.y - padPt
                let rawCrop = CGRect(
                    x: localOriginX,
                    y: localOriginY,
                    width: scWindow.frame.width + padPt * 2,
                    height: scWindow.frame.height + padPt * 2
                )
                let displayLocalBounds = CGRect(origin: .zero, size: display.frame.size)
                let clampedCrop = rawCrop.intersection(displayLocalBounds)
                guard !clampedCrop.isNull, clampedCrop.width > 1, clampedCrop.height > 1 else {
                    box.complete(with: nil)
                    return
                }

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = clampedCrop
                config.width = max(1, Int((clampedCrop.width * backingScale).rounded()))
                config.height = max(1, Int((clampedCrop.height * backingScale).rounded()))
                config.showsCursor = false

                let captured = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                box.complete(with: captured)
            } catch {
                box.complete(with: nil)
            }
        }

        let deadline = Date().addingTimeInterval(2.0)
        while Date() < deadline {
            let status = box.poll()
            if status.finished {
                return status.image
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return nil
        #else
        return nil
        #endif
    }

    /// Audits transparent gutter corners via `cacheDisplay`, then saves either a real desktop-composited
    /// `SCScreenshotManager` capture (when Screen Recording is granted) or a clearly labeled
    /// `[no-backdrop synthetic]` fallback composite (since `cacheDisplay` drops `CABackdropLayer`).
    private static func compositeAndSave(
        captureView: NSView,
        panel: NSWindow? = nil,
        to url: URL,
        label: String,
        gutterScale: CGFloat = 1.0,
        saveHeaderCropTo cropURL: URL? = nil
    ) -> Bool {
        let bounds = captureView.bounds
        let frameSize = captureView.frame.size
        guard bounds.width > 0, bounds.height > 0,
              frameSize.width > 0, frameSize.height > 0,
              let rep = captureView.bitmapImageRepForCachingDisplay(in: bounds)
        else {
            fputs("LIVE_PANEL_FAIL: unable to allocate bitmap rep for \(label)\n", stderr)
            return false
        }
        captureView.cacheDisplay(in: bounds, to: rep)

        // Verify outer shadow gutter corners have transparent alpha (zero rectangular border bleed)
        let cornerPoints: [(Int, Int)] = [
            (1, 1),
            (max(1, rep.pixelsWide - 2), 1),
            (1, max(1, rep.pixelsHigh - 2)),
            (max(1, rep.pixelsWide - 2), max(1, rep.pixelsHigh - 2))
        ]
        for (px, py) in cornerPoints {
            let alpha = rep.colorAt(x: px, y: py)?.alphaComponent ?? 0
            if alpha > 0.02 {
                fputs("LIVE_PANEL_FAIL: opaque outer corner pixel at (\(px), \(py)) alpha=\(alpha) in \(label)\n", stderr)
                return false
            }
        }

        let padPt: CGFloat = 24
        let scale = max(1.0, CGFloat(rep.pixelsWide) / max(1.0, frameSize.width))

        // PM-17: Prefer real ScreenCaptureKit desktop-composited capture when Screen Recording is granted
        if let panel, let realBackdropCG = captureLiveBackdropImage(for: panel) {
            let realBitmap = NSBitmapImageRep(cgImage: realBackdropCG)
            if let realPNG = realBitmap.representation(using: .png, properties: [:]) {
                do {
                    try realPNG.write(to: url)
                    if let cropURL {
                        let scaledGutter = (LauncherPanel.shadowGutter * gutterScale).rounded()
                        let cropX = max(0, Int(((padPt + scaledGutter) * scale).rounded()) - 12)
                        let cropY = max(0, Int(((padPt + scaledGutter) * scale).rounded()) - 12)
                        let cropW = min(realBackdropCG.width - cropX, Int((360.0 * gutterScale * scale).rounded()))
                        let cropH = min(realBackdropCG.height - cropY, Int((116.0 * gutterScale * scale).rounded()))
                        if cropW > 0, cropH > 0,
                           let cropped = realBackdropCG.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH)),
                           let cropPNG = NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:])
                        {
                            try? cropPNG.write(to: cropURL)
                        }
                    }
                    return true
                } catch {
                    fputs("LIVE_PANEL_FAIL: write failed for \(label): \(error)\n", stderr)
                    return false
                }
            }
        }

        // Fallback (no-backdrop synthetic): `cacheDisplay(in:to:)` omits WindowServer `CABackdropLayer` refraction,
        // so composite over a synthetic split backdrop for layout/contrast inspection only (not material fidelity).
        let logicalW = frameSize.width + padPt * 2
        let logicalH = frameSize.height + padPt * 2
        let canvasPixelsW = Int((logicalW * scale).rounded())
        let canvasPixelsH = Int((logicalH * scale).rounded())

        guard let canvasRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasPixelsW,
            pixelsHigh: canvasPixelsH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fputs("LIVE_PANEL_FAIL: unable to create backdrop canvas for \(label)\n", stderr)
            return false
        }
        canvasRep.size = NSSize(width: logicalW, height: logicalH)

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: canvasRep) else {
            NSGraphicsContext.restoreGraphicsState()
            fputs("LIVE_PANEL_FAIL: unable to create graphics context for \(label)\n", stderr)
            return false
        }
        NSGraphicsContext.current = ctx
        let backdropRect = NSRect(x: 0, y: 0, width: logicalW, height: logicalH)
        let gradient = NSGradient(colors: [
            NSColor(hex: 0x0E2B38),
            NSColor(hex: 0x163946),
            NSColor(hex: 0x1E2624)
        ])
        gradient?.draw(in: backdropRect, angle: -24)

        // Bright chartreuse accent shape behind top-left + bright white paper window behind right half
        NSColor(hex: 0xA8E01B).setFill()
        NSBezierPath(roundedRect: NSRect(x: 92, y: logicalH - 132, width: 68, height: 68), xRadius: 16, yRadius: 16).fill()
        NSColor(hex: 0xF7F8FA).setFill()
        NSBezierPath(roundedRect: NSRect(x: logicalW * 0.64, y: 36, width: logicalW * 0.33, height: logicalH - 72), xRadius: 14, yRadius: 14).fill()

        let capturedImage = NSImage(size: frameSize)
        capturedImage.addRepresentation(rep)
        capturedImage.draw(
            in: NSRect(x: padPt, y: padPt, width: frameSize.width, height: frameSize.height),
            from: NSRect(origin: .zero, size: frameSize),
            operation: .sourceOver,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = canvasRep.representation(using: .png, properties: [:]) else {
            fputs("LIVE_PANEL_FAIL: PNG encoding failed for \(label)\n", stderr)
            return false
        }
        do {
            try pngData.write(to: url)
        } catch {
            fputs("LIVE_PANEL_FAIL: write failed for \(label): \(error)\n", stderr)
            return false
        }

        if let cropURL,
           let fullCG = canvasRep.cgImage
        {
            let scaledGutter = (LauncherPanel.shadowGutter * gutterScale).rounded()
            let cropX = max(0, Int(((padPt + scaledGutter) * scale).rounded()) - 12)
            let cropY = max(0, Int(((padPt + scaledGutter) * scale).rounded()) - 12)
            let cropW = min(fullCG.width - cropX, Int((360.0 * gutterScale * scale).rounded()))
            let cropH = min(fullCG.height - cropY, Int((116.0 * gutterScale * scale).rounded()))
            if cropW > 0, cropH > 0,
               let cropped = fullCG.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH))
            {
                let cropBitmap = NSBitmapImageRep(cgImage: cropped)
                if let cropPNG = cropBitmap.representation(using: .png, properties: [:]) {
                    try? cropPNG.write(to: cropURL)
                }
            }
        }
        return true
    }

    private struct SeededShowcaseIDs {
        let activeWorkerID: UUID
        let recallEntryID: UUID
        let approvalEntryID: UUID
    }

    private static func makeShowcaseModel(
        scratchDir: URL,
        isSnapshotMode: Bool = true
    ) -> (CapiAppModel, SeededShowcaseIDs) {
        let suiteName = "com.capi.snapshot.\(UUID().uuidString)"
        let prefsStore = PreferencesStore(suiteName: suiteName) ?? PreferencesStore()
        let frecencyStore = FrecencyStore(fileURL: scratchDir.appendingPathComponent("frecency.json"))
        let clipboardStore = ClipboardStore(storageDirectory: scratchDir.appendingPathComponent("Clipboard"))
        let memoryVault = FileMemoryVault(rootURL: scratchDir.appendingPathComponent("memory", isDirectory: true))

        let model = CapiAppModel(
            preferencesStore: prefsStore,
            frecencyStore: frecencyStore,
            clipboardStore: clipboardStore,
            memoryVault: memoryVault,
            isSnapshotMode: isSnapshotMode
        )

        // Seed deterministic harness statuses for layout/color golden snapshots
        model.hasProbedHarnesses = true
        model.harnessStatuses = [
            HarnessStatus(
                kind: .claude,
                isInstalled: true,
                isConfigured: true,
                binaryURL: URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
                version: "1.0.24",
                detail: "已就绪"
            ),
            HarnessStatus(
                kind: .codex,
                isInstalled: true,
                isConfigured: true,
                binaryURL: URL(fileURLWithPath: "/opt/homebrew/bin/codex"),
                version: "0.9.1",
                detail: "已就绪"
            ),
            HarnessStatus(
                kind: .agy,
                isInstalled: true,
                isConfigured: true,
                binaryURL: URL(fileURLWithPath: "/usr/local/bin/agy"),
                version: "2.0.0",
                detail: "已就绪"
            )
        ]

        // Deterministic showcase apps (using real macOS system app URLs where available for authentic icons)
        let showcaseApps: [LauncherItem] = [
            LauncherItem(
                kind: .application(bundleIdentifier: "com.tencent.xinWeChat", bundleURL: existingAppURL("/Applications/WeChat.app", fallback: "/System/Applications/Messages.app")),
                displayName: "微信",
                alternateNames: ["WeChat"],
                isRunning: true
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.tencent.WeWorkMac", bundleURL: existingAppURL("/Applications/企业微信.app", fallback: "/System/Applications/Mail.app")),
                displayName: "企业微信",
                alternateNames: ["WeCom"],
                isRunning: false
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.electron.lark", bundleURL: existingAppURL("/Applications/Lark.app", fallback: "/System/Applications/Notes.app")),
                displayName: "飞书",
                alternateNames: ["Lark", "Feishu"],
                isRunning: true
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.microsoft.VSCode", bundleURL: existingAppURL("/Applications/Visual Studio Code.app", fallback: "/System/Applications/Utilities/Terminal.app")),
                displayName: "Visual Studio Code",
                alternateNames: ["VS Code"],
                isRunning: true
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.apple.Music", bundleURL: existingAppURL("/System/Applications/Music.app", fallback: "/System/Applications/Music.app")),
                displayName: "音乐",
                alternateNames: ["Music"],
                isRunning: false
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.apple.Maps", bundleURL: existingAppURL("/System/Applications/Maps.app", fallback: "/System/Applications/Maps.app")),
                displayName: "地图",
                alternateNames: ["Maps"],
                isRunning: false
            ),
            LauncherItem(
                kind: .application(bundleIdentifier: "com.apple.Safari", bundleURL: existingAppURL("/Applications/Safari.app", fallback: "/System/Applications/Safari.app")),
                displayName: "Safari 浏览器",
                alternateNames: ["Safari"],
                isRunning: true
            )
        ] + LauncherItem.builtInItems

        model.allLauncherItems = showcaseApps
        if !isSnapshotMode {
            AppIconCache.shared.prewarm(
                bundleURLs: showcaseApps.compactMap(\.bundleURL),
                synchronousCount: showcaseApps.count
            )
        }
        let now = isSnapshotMode ? Date(timeIntervalSince1970: 1_765_008_000) : Date()
        frecencyStore.recordUsage(for: "com.tencent.xinWeChat", at: now.addingTimeInterval(-30))
        frecencyStore.recordUsage(for: "com.tencent.xinWeChat", at: now.addingTimeInterval(-10))
        frecencyStore.recordUsage(for: "com.microsoft.VSCode", at: now.addingTimeInterval(-60))
        frecencyStore.recordUsage(for: "com.electron.lark", at: now.addingTimeInterval(-120))

        // Seed diverse Clipboard History entries
        let codeSnippet = """
        struct SearchMatchResult: Equatable, Sendable {
            let score: Double
            let matchedCharacterOffsets: IndexSet
            let pinyinProof: String?
        }
        """
        if let e1 = clipboardStore.addText(
            codeSnippet,
            sourceAppName: "Xcode",
            sourceBundleID: "com.apple.dt.Xcode",
            copiedAt: now.addingTimeInterval(-20)
        ) {
            clipboardStore.togglePin(id: e1.id)
        }
        _ = clipboardStore.addText(
            "#DA702C",
            sourceAppName: "Figma",
            sourceBundleID: "com.figma.Desktop",
            copiedAt: now.addingTimeInterval(-180)
        )
        _ = clipboardStore.addText(
            "https://stephango.com/flexoki",
            sourceAppName: "Safari",
            sourceBundleID: "com.apple.Safari",
            copiedAt: now.addingTimeInterval(-540)
        )
        if let samplePNG = makeShowcaseImagePNG() {
            _ = clipboardStore.addImageData(
                samplePNG,
                sourceAppName: "Preview",
                sourceBundleID: "com.apple.Preview",
                copiedAt: now.addingTimeInterval(-1200)
            )
        }
        _ = clipboardStore.addFilePaths(
            ["/Users/demo/Projects/kooro/DESIGN.md"],
            sourceAppName: "Finder",
            sourceBundleID: "com.apple.finder",
            copiedAt: now.addingTimeInterval(-3600)
        )

        model.recomputeLauncherResults()
        model.recomputeClipboardEntries()

        // Seed deterministic agent states (1 completed recall, 1 active worker, 1 pending approval)
        let activeWorkerID = isSnapshotMode
            ? UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
            : UUID()
        let recallEntryID = isSnapshotMode
            ? UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
            : UUID()
        let approvalEntryID = isSnapshotMode
            ? UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
            : UUID()
        let proposedActionID = isSnapshotMode
            ? UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
            : UUID()
        let recallEntry = TimelineEntry(
            id: recallEntryID,
            kind: .assistant,
            text: """
            ### Cursor 0.49 发版摘要
            - **MCP Streamable HTTP**：原生支持远程工具直连配置
            - **Rules 分目录生效**：支持按子目录加载 `.cursor/rules`
            - **后台增量索引**：内存峰值下降约 35%
            """,
            viaLauncher: true,
            engineBadge: "Claude",
            memoryFootprints: ["MCP 支持", "子目录 Rules", "增量索引优化"],
            createdAt: now.addingTimeInterval(-35)
        )
        let approvalEntry = TimelineEntry(
            id: approvalEntryID,
            kind: .assistant,
            text: """
            ### 清理 Docker 构建缓存
            检测到本地 Docker Buildx 缓存目录占用 **14.2 GB**，均为历史无引用镜像层，可安全清理释放空间。
            """,
            viaLauncher: true,
            engineBadge: "Claude",
            proposedActions: [
                ProposedAction(
                    id: proposedActionID,
                    title: "清理 Docker 构建缓存（14.2 GB）",
                    command: "docker builder prune -f",
                    targetEntity: "docker builder cache",
                    isDestructive: true
                )
            ],
            createdAt: now.addingTimeInterval(-12)
        )
        model.timelineEntries = [recallEntry, approvalEntry]
        model.activeWorkers = [
            ActiveWorkerInfo(
                id: activeWorkerID,
                title: "排查电脑发热与高占用进程",
                harness: .claude,
                modelID: "sonnet",
                startedAt: now.addingTimeInterval(-24),
                liveOutput: "sampling node (PID 48210) · CPU 186%"
            )
        ]
        model.tickerNow = now
        model.syncMascotContext()

        return (
            model,
            SeededShowcaseIDs(
                activeWorkerID: activeWorkerID,
                recallEntryID: recallEntry.id,
                approvalEntryID: approvalEntry.id
            )
        )
    }

    private static func existingAppURL(_ primary: String, fallback: String) -> URL {
        if FileManager.default.fileExists(atPath: primary) {
            return URL(fileURLWithPath: primary)
        }
        return URL(fileURLWithPath: fallback)
    }

    /// Deterministic CPU CoreGraphics rasterizer avoiding Metal float16 offscreen dithering
    /// so repeated `isSnapshotMode` runs remain byte-identical (Gate G-10).
    private static func rasterizeDeterministicCGImage<V: View>(_ view: V, scale: CGFloat = 2.0) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        var result: CGImage?
        renderer.render(rasterizationScale: scale) { size, renderInContext in
            let pixelWidth = max(1, Int((size.width * scale).rounded()))
            let pixelHeight = max(1, Int((size.height * scale).rounded()))
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: nil,
                      width: pixelWidth,
                      height: pixelHeight,
                      bitsPerComponent: 8,
                      bytesPerRow: pixelWidth * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return }
            ctx.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            ctx.scaleBy(x: scale, y: scale)
            renderInContext(ctx)
            result = ctx.makeImage()
        }
        return result
    }

    /// Renders a deterministic layout/color golden PNG via `ImageRenderer` (`isSnapshotMode: true`,
    /// animations disabled; does not render AppKit `NSGlassEffectView` / `NSVisualEffectView` translucency).
    private static func render<V: View>(_ view: V, size: CGSize, to url: URL) -> Bool {
        let content = view
            .frame(width: size.width, height: size.height)
            .transaction { $0.disablesAnimations = true }
        guard let cgImage = rasterizeDeterministicCGImage(content, scale: 2.0) else {
            fputs("SNAPSHOT_FAIL: ImageRenderer returned nil for \(url.lastPathComponent)\n", stderr)
            return false
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        return CGImageDestinationFinalize(dest)
    }

    /// Renders a deterministic auto-height layout/color golden PNG via `ImageRenderer` (`isSnapshotMode: true`,
    /// animations disabled; does not render live glass translucency).
    private static func renderAutoHeight<V: View>(_ view: V, width: CGFloat, to url: URL) -> Bool {
        let content = view
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .transaction { $0.disablesAnimations = true }
        guard let cgImage = rasterizeDeterministicCGImage(content, scale: 2.0) else {
            fputs("SNAPSHOT_FAIL: ImageRenderer returned nil for \(url.lastPathComponent)\n", stderr)
            return false
        }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        return CGImageDestinationFinalize(dest)
    }

    private static func makeShowcaseImagePNG(
        width: Int = 320,
        height: Int = 180,
        seedByte: Int = 0
    ) -> Data? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else { return nil }

        // Flexoki warm ink graphic specimen
        ctx.setFillColor(red: 0x1C / 255.0, green: 0x1B / 255.0, blue: 0x1A / 255.0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let swatches: [(CGFloat, CGFloat, CGFloat)] = [
            (0xDA / 255.0, 0x70 / 255.0, 0x2C / 255.0),
            (0x87 / 255.0, 0x9A / 255.0, 0x39 / 255.0),
            (0x3A / 255.0, 0xA9 / 255.0, 0x9F / 255.0),
            (0x43 / 255.0, 0x85 / 255.0, 0xBE / 255.0),
            (0xD0 / 255.0, 0xA2 / 255.0, 0x15 / 255.0)
        ]
        let sx = CGFloat(width) / 320.0
        let sy = CGFloat(height) / 180.0
        for (idx, swatch) in swatches.enumerated() {
            ctx.setFillColor(red: swatch.0, green: swatch.1, blue: swatch.2, alpha: 1)
            let rect = CGRect(x: CGFloat(24 + idx * 56) * sx, y: 50 * sy, width: 44 * sx, height: 80 * sy)
            let path = CGPath(roundedRect: rect, cornerWidth: 8 * sx, cornerHeight: 8 * sy, transform: nil)
            ctx.addPath(path)
            ctx.fillPath()
        }

        if seedByte > 0 {
            let r = CGFloat((seedByte * 37) % 255) / 255.0
            let g = CGFloat((seedByte * 73) % 255) / 255.0
            let b = CGFloat((seedByte * 113) % 255) / 255.0
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
            ctx.fill(CGRect(x: CGFloat(8 + (seedByte % 16) * 12), y: 8, width: 10, height: 10))
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}
