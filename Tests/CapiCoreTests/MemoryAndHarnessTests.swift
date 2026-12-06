import CapiCore
import Foundation
import XCTest

final class MemoryAndHarnessTests: XCTestCase {
    private func makeTempDirectory(name: String = UUID().uuidString) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-engine-tests-\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. GUARDRAILS.md Read / Dedup Add / Write

    func testGuardrailsReadDedupAddAndWrite() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let vault = FileMemoryVault(rootURL: root)
        XCTAssertEqual(vault.readGuardrails(), "")

        let rule1 = "- [禁区] 严禁停止或重启 Docker / OrbStack 容器"
        XCTAssertTrue(vault.addGuardrail(rule1))
        // Identical rule (with or without leading bullet & trailing spaces) must deduplicate
        XCTAssertFalse(vault.addGuardrail(rule1))
        XCTAssertFalse(vault.addGuardrail("[禁区] 严禁停止或重启 Docker / OrbStack 容器  "))
        XCTAssertFalse(vault.addGuardrail("* [禁区] 严禁停止或重启 Docker / OrbStack 容器"))

        let rule2 = "[习惯] 诊断结果优先使用中文 Markdown 表格输出"
        XCTAssertTrue(vault.addGuardrail(rule2))

        let rules = vault.guardrailRules()
        XCTAssertEqual(rules.count, 2)
        XCTAssertTrue(vault.readGuardrails().contains("Docker / OrbStack"))
        XCTAssertTrue(vault.readGuardrails().contains("Markdown 表格"))

        // Guardrails should also be searchable in FTS5
        let hits = vault.search(query: "OrbStack", limit: 5)
        XCTAssertTrue(hits.contains(where: { $0.tier == .guardrails }))

        // Explicit overwrite
        let customMarkdown = "# Custom Guardrails\n\n- [禁区] 禁止删除生产备份目录\n"
        vault.writeGuardrails(customMarkdown)
        XCTAssertEqual(vault.readGuardrails(), customMarkdown)
        XCTAssertEqual(vault.guardrailRules(), ["[禁区] 禁止删除生产备份目录"])
    }

    // MARK: - 2. SQLiteFTSIndex Chinese & English BM25 Search

    func testSQLiteFTSIndexChineseAndEnglishBM25Search() throws {
        let index = try SQLiteFTSIndex(databaseURL: nil)

        try index.indexDocument(
            MemoryDocument(
                id: "doc-docker",
                tier: .fact,
                title: "Docker OrbStack 开发环境配置",
                body: "本地容器运行在 OrbStack 上，API 服务监听 port 8080，严禁随意停止容器。"
            )
        )
        try index.indexDocument(
            MemoryDocument(
                id: "doc-db-lag",
                tier: .meetingSummary,
                title: "数据库慢查询与系统卡顿复盘",
                body: "本周三晚间由于数据库索引缺失导致接口卡顿，后续排期优先优化慢查询。"
            )
        )
        try index.indexDocument(
            MemoryDocument(
                id: "doc-schedule",
                tier: .episode,
                title: "Q4 版本排期同步",
                body: "核心功能排期锁定在下周五，前端和客户端对齐接口联调时间。"
            )
        )
        try index.indexDocument(
            MemoryDocument(
                id: "doc-db-title-boost",
                tier: .fact,
                title: "数据库架构规范",
                body: "数据库读写分离规范：所有分析型查询必须走只读副本，避免影响主库。"
            )
        )

        // English queries
        let dockerHits = try index.search(query: "docker", limit: 5)
        XCTAssertEqual(dockerHits.first?.id, "doc-docker")

        let orbHits = try index.search(query: "orbstack", limit: 5)
        XCTAssertEqual(orbHits.first?.id, "doc-docker")

        let portHits = try index.search(query: "port 8080", limit: 5)
        XCTAssertEqual(portHits.first?.id, "doc-docker")

        // Chinese queries
        let dbHits = try index.search(query: "数据库", limit: 5)
        XCTAssertEqual(dbHits.count, 2)
        XCTAssertTrue(Set(dbHits.map(\.id)) == Set(["doc-db-lag", "doc-db-title-boost"]))
        // BM25 scores must be positive and sorted descending
        XCTAssertGreaterThan(dbHits[0].score, 0)
        XCTAssertGreaterThanOrEqual(dbHits[0].score, dbHits[1].score)

        let scheduleHits = try index.search(query: "排期", limit: 5)
        XCTAssertEqual(scheduleHits.count, 2)
        // Title match ("Q4 版本排期同步") should rank above body-only match via 3x title weight
        XCTAssertEqual(scheduleHits.first?.id, "doc-schedule")

        let lagHits = try index.search(query: "卡顿", limit: 5)
        XCTAssertEqual(lagHits.map(\.id), ["doc-db-lag"])

        // Mixed Chinese + English query
        let mixedHits = try index.search(query: "OrbStack 8080 容器", limit: 5)
        XCTAssertEqual(mixedHits.first?.id, "doc-docker")

        // Latency sanity check (< 20ms in debug CI, typically < 1ms)
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<20 {
            _ = try index.search(query: "数据库", limit: 5)
        }
        let avgMs = ((CFAbsoluteTimeGetCurrent() - start) / 20.0) * 1000.0
        XCTAssertLessThan(avgMs, 20.0, "Expected sub-2ms average FTS5 query, got \(avgMs)ms")

        // Removal works cleanly
        try index.removeDocument(id: "doc-db-lag")
        XCTAssertTrue(try index.search(query: "卡顿", limit: 5).isEmpty)
    }

    // MARK: - 3. RetentionPolicy TTL Reaper & Storage Footprint

    func testRetentionPolicyTTLReaperAndStorageFootprint() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let vault = FileMemoryVault(rootURL: root)
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let daysAgo: (Double) -> Date = { days in
            now.addingTimeInterval(-days * 86_400)
        }

        // Permanent files (NEVER reaped)
        vault.addGuardrail("[禁区] 永不删除核心数据")
        let factDoc = try vault.saveFact(
            id: "fact-core",
            title: "核心事实",
            body: "这是一个超过60天的长期事实记录。",
            createdAt: daysAgo(60),
            pinned: false
        )
        let todosURL = root.appendingPathComponent("todos.md", isDirectory: false)
        try "- [ ] 发布 v0.2.0\n".write(to: todosURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: daysAgo(60)], ofItemAtPath: todosURL.path)

        // Episodes: old unpinned (reaped), old pinned (preserved), recent unpinned (preserved)
        let oldEpisode = try vault.saveEpisode(
            id: "ep-old-unpinned",
            title: "旧事件",
            body: "过期临时调试日志 unique_expired_episode_token",
            createdAt: daysAgo(35),
            pinned: false
        )
        let pinnedEpisode = try vault.saveEpisode(
            id: "ep-old-pinned",
            title: "重要里程碑",
            body: "已置顶的旧事件 unique_pinned_episode_token",
            createdAt: daysAgo(45),
            pinned: true
        )
        let recentEpisode = try vault.saveEpisode(
            id: "ep-recent",
            title: "近期事件",
            body: "5天前的事件",
            createdAt: daysAgo(5),
            pinned: false
        )

        // Meetings:
        // (a) 10 days old unpinned -> audio (>7d) reaped, transcript (<30d) preserved, summary preserved
        let audioPayload = Data(repeating: 0xAA, count: 4096)
        let meeting10d = try vault.saveMeeting(
            id: "mtg-10d",
            title: "十天前周会",
            summary: "十天前周会结论",
            transcript: "十天前周会完整逐字稿",
            audioData: audioPayload,
            createdAt: daysAgo(10),
            pinned: false
        )

        // (b) 40 days old unpinned -> audio (>7d) reaped, transcript (>30d) reaped, summary preserved!
        let meeting40d = try vault.saveMeeting(
            id: "mtg-40d",
            title: "四十天前评审",
            summary: "四十天前评审核心结论",
            transcript: "四十天前详细逐字稿 unique_expired_transcript_token",
            audioData: audioPayload,
            createdAt: daysAgo(40),
            pinned: false
        )

        // (c) 45 days old PINNED -> audio, transcript, and summary ALL preserved!
        let meetingPinned = try vault.saveMeeting(
            id: "mtg-pinned",
            title: "年度架构定稿会",
            summary: "年度架构核心决策",
            transcript: "年度架构会议完整逐字稿 unique_pinned_transcript_token",
            audioData: audioPayload,
            createdAt: daysAgo(45),
            pinned: true
        )

        // (d) 3 days old unpinned -> audio (<7d) preserved, transcript preserved
        let meetingRecent = try vault.saveMeeting(
            id: "mtg-recent",
            title: "三天前站会",
            summary: "三天前站会纪要",
            transcript: "三天前站会逐字稿",
            audioData: audioPayload,
            createdAt: daysAgo(3),
            pinned: false
        )

        let policy = RetentionPolicy(audioRetentionDays: 7, transcriptRetentionDays: 30)

        // Verify storage footprint before reaping
        let footprintBefore = vault.storageFootprint(policy: policy, now: now)
        XCTAssertEqual(footprintBefore.audioBytes, Int64(4 * 4096))
        XCTAssertGreaterThan(footprintBefore.markdownBytes, 0)
        XCTAssertGreaterThanOrEqual(footprintBefore.totalBytes, footprintBefore.audioBytes + footprintBefore.markdownBytes)
        XCTAssertGreaterThan(footprintBefore.reapableBytes, Int64(2 * 4096))

        // Verify expired tokens are searchable BEFORE reap
        XCTAssertFalse(vault.search(query: "unique_expired_episode_token").isEmpty)
        XCTAssertFalse(vault.search(query: "unique_expired_transcript_token").isEmpty)

        // Run TTL reaper
        let report = vault.reapExpiredFiles(policy: policy, now: now)
        XCTAssertEqual(report.deletedAudioCount, 2) // mtg-10d + mtg-40d
        XCTAssertEqual(report.deletedTranscriptCount, 1) // mtg-40d
        XCTAssertEqual(report.deletedEpisodeCount, 1) // ep-old-unpinned
        XCTAssertEqual(report.totalDeletedCount, 4)
        XCTAssertEqual(report.reclaimedBytes, footprintBefore.reapableBytes)
        XCTAssertGreaterThanOrEqual(report.skippedPinnedCount, 3)

        let fm = FileManager.default
        // Deleted files
        XCTAssertFalse(fm.fileExists(atPath: meeting10d.recordingURL!.path))
        XCTAssertFalse(fm.fileExists(atPath: meeting40d.recordingURL!.path))
        XCTAssertFalse(fm.fileExists(atPath: meeting40d.transcriptURL!.path))
        XCTAssertFalse(fm.fileExists(atPath: oldEpisode.fileURL!.path))

        // Preserved files
        XCTAssertTrue(fm.fileExists(atPath: vault.guardrailsURL.path))
        XCTAssertTrue(fm.fileExists(atPath: factDoc.fileURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: todosURL.path))
        XCTAssertTrue(fm.fileExists(atPath: pinnedEpisode.fileURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: recentEpisode.fileURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: meeting10d.summaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: meeting10d.transcriptURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: meeting40d.summaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: meetingPinned.summaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: meetingPinned.transcriptURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: meetingPinned.recordingURL!.path))
        XCTAssertTrue(fm.fileExists(atPath: meetingRecent.recordingURL!.path))

        // SQLite FTS5 index must be synced (reaped docs gone, pinned docs still searchable)
        XCTAssertTrue(vault.search(query: "unique_expired_episode_token").isEmpty)
        XCTAssertTrue(vault.search(query: "unique_expired_transcript_token").isEmpty)
        XCTAssertFalse(vault.search(query: "unique_pinned_episode_token").isEmpty)
        XCTAssertFalse(vault.search(query: "unique_pinned_transcript_token").isEmpty)

        // Footprint after reap shows 0 reapable bytes and halved audio bytes
        let footprintAfter = vault.storageFootprint(policy: policy, now: now)
        XCTAssertEqual(footprintAfter.reapableBytes, 0)
        XCTAssertEqual(footprintAfter.audioBytes, Int64(2 * 4096))
    }

    // MARK: - 4. Harness PATH Discovery, Action Extraction, Execution, Cancellation & Reject-to-Guardrail

    func testHarnessBinaryDiscoveryAndBuiltInInvocations() throws {
        let fakeHome = try makeTempDirectory(name: "fake-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let localBin = fakeHome.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)

        for name in ["claude", "codex", "agy", "gemini"] {
            let scriptURL = localBin.appendingPathComponent(name)
            try "#!/bin/sh\necho '\(name) 1.0.0'\n".write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        }

        // Simulate stripped macOS GUI $PATH ("/usr/bin:/bin")
        let guiEnv = ["PATH": "/usr/bin:/bin", "HOME": fakeHome.path]
        let claude = ClaudeHarnessAdapter(homeDirectory: fakeHome, environment: guiEnv)
        let codex = CodexHarnessAdapter(homeDirectory: fakeHome, environment: guiEnv)
        let agy = AgyHarnessAdapter(homeDirectory: fakeHome, environment: guiEnv)
        let gemini = GeminiHarnessAdapter(homeDirectory: fakeHome, environment: guiEnv)

        XCTAssertEqual(claude.discoverBinary()?.lastPathComponent, "claude")
        XCTAssertEqual(codex.discoverBinary()?.lastPathComponent, "codex")
        XCTAssertEqual(agy.discoverBinary()?.lastPathComponent, "agy")
        XCTAssertEqual(gemini.discoverBinary()?.lastPathComponent, "gemini")

        let claudeInv = try claude.buildInvocation(prompt: "检查 CPU", workingDirectory: nil, readOnly: true)
        XCTAssertEqual(
            claudeInv.arguments,
            ["-p", "检查 CPU", "--permission-mode", "auto", "--output-format", "text", "--effort", "medium"]
        )
        XCTAssertFalse(claudeInv.arguments.contains("--disallowedTools"))
        XCTAssertFalse(claudeInv.arguments.contains("--model"))

        let sessionID = UUID()
        let claudeCustomInv = try claude.buildInvocation(
            prompt: "汇率查询",
            workingDirectory: nil,
            readOnly: true,
            config: HarnessExecutionConfig(
                modelID: "sonnet",
                effort: .high,
                sessionID: sessionID,
                resumeSession: false
            )
        )
        XCTAssertEqual(
            claudeCustomInv.arguments,
            [
                "-p", "汇率查询",
                "--permission-mode", "auto",
                "--output-format", "text",
                "--effort", "high",
                "--model", "sonnet",
                "--session-id", sessionID.uuidString.lowercased()
            ]
        )

        let claudeResumeInv = try claude.buildInvocation(
            prompt: "再换算成欧元",
            workingDirectory: nil,
            readOnly: true,
            config: HarnessExecutionConfig(
                modelID: "opus",
                effort: .low,
                sessionID: sessionID,
                resumeSession: true
            )
        )
        XCTAssertEqual(
            claudeResumeInv.arguments,
            [
                "-p", "再换算成欧元",
                "--permission-mode", "auto",
                "--output-format", "text",
                "--effort", "low",
                "--model", "opus",
                "--resume", sessionID.uuidString.lowercased()
            ]
        )

        let codexInv = try codex.buildInvocation(
            prompt: "检查端口",
            workingDirectory: nil,
            readOnly: true,
            config: HarnessExecutionConfig(modelID: "gpt-6.1-sol", effort: .xhigh)
        )
        XCTAssertEqual(
            codexInv.arguments,
            [
                "exec",
                "--skip-git-repo-check",
                "--approve-for-me",
                "-c", "model_reasoning_effort=\"xhigh\"",
                "-m", "gpt-6.1-sol",
                "检查端口"
            ]
        )
        XCTAssertFalse(codexInv.arguments.contains("--sandbox"))
        XCTAssertFalse(codexInv.arguments.contains("read-only"))

        let codexDefaultModelInv = try codex.buildInvocation(
            prompt: "默认模型测试",
            workingDirectory: nil,
            readOnly: true,
            config: HarnessExecutionConfig(modelID: "default", effort: .medium)
        )
        XCTAssertFalse(codexDefaultModelInv.arguments.contains("-m"))

        let agyInv = try agy.buildInvocation(
            prompt: "分析日志",
            workingDirectory: nil,
            readOnly: true,
            config: HarnessExecutionConfig(modelID: "gemini-4-neon", effort: .low)
        )
        XCTAssertEqual(
            agyInv.arguments,
            ["-p", "分析日志", "--mode", "auto", "--effort", "low", "--model", "gemini-4-neon"]
        )

        let geminiInv = try gemini.buildInvocation(prompt: "总结变更", workingDirectory: nil, readOnly: true)
        XCTAssertEqual(geminiInv.arguments, ["-p", "总结变更"])

        // Default registry only registers officially supported agent harnesses (no Gemini in UI)
        XCTAssertEqual(HarnessRegistry().allAdapters.map(\.kind), HarnessKind.supportedAgentHarnesses)
    }

    func testCapiActionsExtractionAndRejectToGuardrail() throws {
        let rawStdout = """
        ### 诊断结论
        发现 `Google Chrome Helper (Renderer)` 占用 185% CPU，而 `OrbStack` 容器运行正常。

        <capi_actions>
        ```json
        [
          {
            "title": "重启异常的 Chrome Helper 进程",
            "command": "killall 'Google Chrome Helper (Renderer)'",
            "targetEntity": "Chrome Helper",
            "isDestructive": true
          },
          {
            "title": "停止 OrbStack 虚拟机",
            "command": "orb stop",
            "target_entity": "OrbStack / Docker",
            "is_destructive": true
          }
        ]
        ```
        </capi_actions>
        """

        let parsed = HarnessTaskRunner.parseOutput(rawStdout)
        XCTAssertFalse(parsed.summaryMarkdown.contains("<capi_actions>"))
        XCTAssertTrue(parsed.summaryMarkdown.contains("Google Chrome Helper"))
        XCTAssertEqual(parsed.proposedActions.count, 2)
        XCTAssertEqual(parsed.proposedActions[0].targetEntity, "Chrome Helper")
        XCTAssertTrue(parsed.proposedActions[0].isDestructive)
        XCTAssertEqual(parsed.proposedActions[1].targetEntity, "OrbStack / Docker")
        XCTAssertEqual(parsed.proposedActions[1].command, "orb stop")

        // Rejecting the OrbStack action records a permanent guardrail in GUARDRAILS.md
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)
        let runner = HarnessTaskRunner(vault: vault)

        let rule = runner.rejectAndRememberGuardrail(for: parsed.proposedActions[1], vault: vault)
        XCTAssertTrue(rule.contains("OrbStack / Docker"))
        XCTAssertTrue(vault.readGuardrails().contains("OrbStack / Docker"))

        // Rejecting again deduplicates cleanly
        runner.rejectAndRememberGuardrail(for: parsed.proposedActions[1], vault: vault)
        XCTAssertEqual(vault.guardrailRules().count, 1)

        // Future wrapped prompt automatically injects the newly learned guardrail!
        let wrapped = HarnessTaskRunner.buildWrappedPrompt(
            userPrompt: "电脑好卡帮我看看",
            guardrails: vault.readGuardrails(),
            memoryHits: []
        )
        XCTAssertTrue(wrapped.contains("<capi_guardrails>"))
        XCTAssertTrue(wrapped.contains("OrbStack / Docker"))
        XCTAssertTrue(wrapped.contains("READ-ONLY"))
        XCTAssertTrue(wrapped.contains("<capi_actions>"))
        XCTAssertTrue(wrapped.contains("<capi_memories>"))
    }

    func testHarnessTaskRunnerMockExecutionApproveAndCancel() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let vault = FileMemoryVault(rootURL: root)
        vault.addGuardrail("[禁区] 严禁重启 OrbStack")

        // 1. Mock adapter emitting summary + <capi_actions>
        let mockScript = root.appendingPathComponent("mock-claude.sh")
        let scriptBody = """
        #!/bin/sh
        cat <<'EOF'
        检查完成：发现可清理的临时缓存。
        <capi_actions>
        [{"title":"输出诊断确认","command":"echo approved-ok","targetEntity":"TempCache","isDestructive":false}]
        </capi_actions>
        EOF
        """
        try scriptBody.write(to: mockScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockScript.path)

        struct ScriptMockAdapter: HarnessAdapter {
            let kind: HarnessKind
            let scriptURL: URL

            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                HarnessInvocation(executableURL: scriptURL, arguments: [prompt], workingDirectory: workingDirectory)
            }
        }

        let registry = HarnessRegistry(adapters: [ScriptMockAdapter(kind: .claude, scriptURL: mockScript)])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)

        let record = await runner.runTask(prompt: "检查缓存", harness: .claude)
        XCTAssertEqual(record.status, .awaitingApproval)
        XCTAssertTrue(record.summaryMarkdown.contains("检查完成"))
        XCTAssertEqual(record.proposedActions.count, 1)
        XCTAssertEqual(record.proposedActions.first?.targetEntity, "TempCache")

        // Approve & execute the proposed action
        let execResult = try await runner.approveAndExecute(action: try XCTUnwrap(record.proposedActions.first))
        XCTAssertTrue(execResult.succeeded)
        XCTAssertEqual(execResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "approved-ok")

        // 2. Test cancellation via `cancel(taskID:)`
        let slowScript = root.appendingPathComponent("mock-slow.sh")
        try "#!/bin/sh\nsleep 30\necho never\n".write(to: slowScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slowScript.path)

        let cancelRegistry = HarnessRegistry(adapters: [ScriptMockAdapter(kind: .codex, scriptURL: slowScript)])
        let cancelRunner = HarnessTaskRunner(registry: cancelRegistry, vault: vault)
        let cancelTaskID = UUID()

        let runningTask = Task {
            await cancelRunner.runTask(prompt: "长时间任务", harness: .codex, taskID: cancelTaskID)
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        cancelRunner.cancel(taskID: cancelTaskID)
        let cancelledRecord = await runningTask.value
        XCTAssertEqual(cancelledRecord.status, .cancelled)
    }

    // MARK: - 5. v0.1.0 -> v0.2.0 CapiPreferences JSON Migration

    func testCapiPreferencesV010ToV020MigrationPreservesHotkeys() throws {
        // Exact v0.1.0 JSON shape (lacking the 5 new v0.2.0 fields)
        struct V010Preferences: Encodable {
            let launcherHotkey: HotkeyBinding
            let clipboardHotkey: HotkeyBinding
            let themeMode: ThemeMode
            let materialStyle: MaterialStyle
            let autoPasteOnReturn: Bool
            let ignoreConcealedAndPasswordApps: Bool
            let excludedBundleIDs: [String]
            let maxClipboardItems: Int
        }

        let legacy = V010Preferences(
            launcherHotkey: .keyChord(keyCode: 49, modifiers: [.option]),
            clipboardHotkey: .doubleModifier(.shift),
            themeMode: .darkInk,
            materialStyle: .liquidGlass,
            autoPasteOnReturn: false,
            ignoreConcealedAndPasswordApps: true,
            excludedBundleIDs: ["com.1password.1password", "com.bitwarden.desktop"],
            maxClipboardItems: 350
        )

        let legacyJSON = try JSONEncoder().encode(legacy)
        let migrated = try JSONDecoder().decode(CapiPreferences.self, from: legacyJSON)

        // All v0.1.0 user settings preserved verbatim
        XCTAssertEqual(migrated.launcherHotkey, .keyChord(keyCode: 49, modifiers: [.option]))
        XCTAssertEqual(migrated.clipboardHotkey, .doubleModifier(.shift))
        XCTAssertEqual(migrated.themeMode, .darkInk)
        XCTAssertEqual(migrated.materialStyle, .liquidGlass)
        XCTAssertFalse(migrated.autoPasteOnReturn)
        XCTAssertTrue(migrated.ignoreConcealedAndPasswordApps)
        XCTAssertEqual(migrated.excludedBundleIDs, ["com.1password.1password", "com.bitwarden.desktop"])
        XCTAssertEqual(migrated.maxClipboardItems, 350)

        // All new v0.2.0+ fields receive clean defaults
        XCTAssertEqual(migrated.preferredHarness, .claude)
        XCTAssertEqual(migrated.preferredModelsByHarness, [:])
        XCTAssertEqual(migrated.reasoningEffort, .medium)
        XCTAssertEqual(migrated.selectedModelID(for: .claude), "default")
        XCTAssertEqual(migrated.audioRetentionDays, 7)
        XCTAssertEqual(migrated.transcriptRetentionDays, 30)
        XCTAssertFalse(migrated.syncTodosToAppleReminders)
        XCTAssertTrue(migrated.enableSmartAssistantFallback)
        XCTAssertEqual(migrated.retentionPolicy, RetentionPolicy(audioRetentionDays: 7, transcriptRetentionDays: 30))

        // Legacy `.gemini` preferredHarness migrates cleanly back to `.claude`
        let legacyGeminiJSON = Data(#"{"preferredHarness":"gemini","reasoningEffort":"high"}"#.utf8)
        let migratedGemini = try JSONDecoder().decode(CapiPreferences.self, from: legacyGeminiJSON)
        XCTAssertEqual(migratedGemini.preferredHarness, .claude)
        XCTAssertEqual(migratedGemini.reasoningEffort, .high)

        // Full v0.2.0+ round-trip with per-harness models and reasoning effort
        var updated = migrated
        updated.preferredHarness = .codex
        updated.setSelectedModelID("gpt-6.1-sol", for: .codex)
        updated.setSelectedModelID("sonnet", for: .claude)
        updated.reasoningEffort = .low
        updated.audioRetentionDays = 14
        updated.transcriptRetentionDays = 60
        updated.syncTodosToAppleReminders = true
        updated.enableSmartAssistantFallback = false

        let encodedV2 = try JSONEncoder().encode(updated)
        let decodedV2 = try JSONDecoder().decode(CapiPreferences.self, from: encodedV2)
        XCTAssertEqual(decodedV2, updated)
        XCTAssertEqual(decodedV2.selectedModelID(for: .codex), "gpt-6.1-sol")
        XCTAssertEqual(decodedV2.selectedModelID(for: .claude), "sonnet")
        XCTAssertEqual(decodedV2.selectedModelID(for: .agy), "default")
    }

    // MARK: - 6. Proactive Memory Assimilation (<capi_memories>, QuickNote, Pinned Clipboard, Meeting, Harness)

    func testExtractMemoryBlockAndAssimilateWithGuardrailDedup() async throws {
        let rawOutput = """
        已完成本地服务端口排查：PostgreSQL 运行在 5432 端口，Redis 在 OrbStack 内运行。

        <capi_memories>
        ```json
        [
          {
            "kind": "guardrail",
            "title": "OrbStack Redis 红线",
            "content": "严禁关闭 OrbStack 的 redis 容器",
            "tags": ["orbstack", "redis"]
          },
          {
            "kind": "fact",
            "title": "本地 PostgreSQL 端口",
            "content": "本地开发 PostgreSQL 固定监听 5432 端口，用于 Capi 联调。",
            "tags": ["postgres", "port"]
          },
          {
            "kind": "episode",
            "title": "端口排查过程",
            "content": "今天使用 lsof 检查了 5432 与 6379 端口占用。"
          }
        ]
        ```
        </capi_memories>

        <capi_memories>{invalid json should never crash}</capi_memories>
        """

        let extracted = MemoryAssimilator.extractMemoryBlock(from: rawOutput)
        XCTAssertFalse(extracted.cleanText.contains("<capi_memories>"))
        XCTAssertFalse(extracted.cleanText.contains("</capi_memories>"))
        XCTAssertTrue(extracted.cleanText.contains("已完成本地服务端口排查"))
        XCTAssertEqual(extracted.candidates.count, 3)
        XCTAssertEqual(extracted.candidates[0].kind, .guardrail)
        XCTAssertTrue(extracted.candidates[0].durable)
        XCTAssertEqual(extracted.candidates[1].kind, .fact)
        XCTAssertTrue(extracted.candidates[1].durable)
        XCTAssertEqual(extracted.candidates[2].kind, .episode)
        XCTAssertFalse(extracted.candidates[2].durable)

        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        let firstResult = try await MemoryAssimilator.assimilate(candidates: extracted.candidates, into: vault)
        XCTAssertEqual(firstResult.savedGuardrails, 1)
        XCTAssertEqual(firstResult.savedFacts, 1)
        XCTAssertEqual(firstResult.savedEpisodes, 1)
        XCTAssertEqual(firstResult.deduplicated, 0)

        // Verify YAML frontmatter on persisted fact (`durable: true`, `ttl_days: null`, `tags`, `source`)
        let savedFact = try XCTUnwrap(vault.listDocuments(tier: .fact).first)
        let factRaw = try String(contentsOf: try XCTUnwrap(savedFact.fileURL), encoding: .utf8)
        XCTAssertTrue(factRaw.contains("durable: true"))
        XCTAssertTrue(factRaw.contains("ttl_days: null"))
        XCTAssertTrue(factRaw.contains("tags:"))
        XCTAssertTrue(factRaw.contains("source:"))

        // Verify YAML frontmatter on persisted episode (`ttl_days: 30`)
        let savedEpisode = try XCTUnwrap(vault.listDocuments(tier: .episode).first)
        let episodeRaw = try String(contentsOf: try XCTUnwrap(savedEpisode.fileURL), encoding: .utf8)
        XCTAssertTrue(episodeRaw.contains("durable: false"))
        XCTAssertTrue(episodeRaw.contains("ttl_days: 30"))

        // Re-assimilating an overlapping/duplicate guardrail must deduplicate and not duplicate in GUARDRAILS.md
        let duplicateGuardrail = MemoryCandidate(
            kind: .guardrail,
            title: "不要动 Redis",
            content: "严禁关闭 OrbStack 的 redis 容器"
        )
        let secondResult = try await MemoryAssimilator.assimilate(
            candidates: [duplicateGuardrail, extracted.candidates[1]],
            into: vault
        )
        XCTAssertEqual(secondResult.savedGuardrails, 0)
        XCTAssertEqual(secondResult.savedFacts, 0)
        XCTAssertEqual(secondResult.deduplicated, 2)
        XCTAssertEqual(vault.guardrailRules().count, 1)
    }

    func testAssimilateQuickNoteGuardrailAndCrossQueryHarnessRecall() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        // Non-command query returns nil
        let nonCommand = try await MemoryAssimilator.assimilateQuickNote("帮我看看 CPU 占用", into: vault)
        XCTAssertNil(nonCommand)

        // Guardrail quick-note command
        let guardrailNote = try await MemoryAssimilator.assimilateQuickNote(
            "记住：OrbStack 的 redis 容器千万别关",
            into: vault
        )
        let unwrappedGuardrail = try XCTUnwrap(guardrailNote)
        XCTAssertEqual(unwrappedGuardrail.kind, .guardrail)
        XCTAssertTrue(unwrappedGuardrail.durable)
        XCTAssertTrue(vault.readGuardrails().contains("OrbStack 的 redis 容器千万别关"))

        // Unrelated-keyword Harness query STILL recalls this guardrail via always-injected <capi_guardrails>!
        let unrelatedQuery = "为什么我的磁盘空间突然暴涨？"
        let wrappedPrompt = HarnessTaskRunner.buildWrappedPrompt(
            userPrompt: unrelatedQuery,
            guardrails: vault.readGuardrails(),
            memoryHits: vault.search(query: unrelatedQuery)
        )
        XCTAssertTrue(wrappedPrompt.contains("<capi_guardrails>"))
        XCTAssertTrue(wrappedPrompt.contains("OrbStack 的 redis 容器千万别关"))

        // Also verify fact quick-note with English prefix
        let factNote = try await MemoryAssimilator.assimilateQuickNote(
            "remember: 生产日志目录位于 /var/log/capi-service",
            into: vault
        )
        XCTAssertEqual(factNote?.kind, .fact)
        XCTAssertFalse(vault.search(query: "生产日志").isEmpty)
    }

    func testSyncPinnedClipboardItemDurableAndSurvivesPurgeExpired() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        let clipID = "clip/2026:prod-dsn"
        let clipText = "ssh -i ~/.ssh/id_ed25519 deploy@10.20.30.40 # 主构建机跳板命令"

        try await MemoryAssimilator.syncPinnedClipboardItem(id: clipID, text: clipText, into: vault)
        // Idempotent second call succeeds cleanly
        try await MemoryAssimilator.syncPinnedClipboardItem(id: clipID, text: clipText, into: vault)

        let expectedURL = vault.factsDirectoryURL.appendingPathComponent("pinned-clip-2026-prod-dsn.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedURL.path))

        let rawMarkdown = try String(contentsOf: expectedURL, encoding: .utf8)
        XCTAssertTrue(rawMarkdown.contains("durable: true"))
        XCTAssertTrue(rawMarkdown.contains("ttl_days: null"))
        XCTAssertTrue(rawMarkdown.contains("clipboard"))
        XCTAssertTrue(rawMarkdown.contains("pinned"))
        XCTAssertFalse(vault.search(query: "跳板命令").isEmpty)

        // RetentionPolicy.purgeExpired 120 days in the future MUST NOT delete pinned fact
        let policy = RetentionPolicy(audioRetentionDays: 7, transcriptRetentionDays: 30)
        let futureDate = Date().addingTimeInterval(120 * 86_400)
        _ = policy.purgeExpired(in: vault, now: futureDate)
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedURL.path))
        XCTAssertFalse(vault.search(query: "跳板命令").isEmpty)

        // Unpin removes the file and search index entry cleanly; calling again ignores missing file
        try await MemoryAssimilator.removePinnedClipboardItem(id: clipID, from: vault)
        XCTAssertFalse(FileManager.default.fileExists(atPath: expectedURL.path))
        XCTAssertTrue(vault.search(query: "跳板命令").isEmpty)
        try await MemoryAssimilator.removePinnedClipboardItem(id: clipID, from: vault)
    }

    func testIndexMeetingArtifactsEpisodesAndDurableFactsGuardrails() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        let candidates = [
            MemoryCandidate(
                kind: .fact,
                title: "Capi v0.2 发布代号",
                content: "Capi v0.2 内部代号为 PaperInk，采用本地零依赖 SQLite FTS5。",
                tags: ["release", "architecture"]
            ),
            MemoryCandidate(
                kind: .guardrail,
                title: "禁止自动删除会议摘要",
                content: "严禁自动删除任何已归档的会议核心结论",
                tags: ["meeting"]
            )
        ]

        let result = try await MemoryAssimilator.indexMeetingArtifacts(
            meetingId: "weekly-2026-12-03",
            title: "Capi 架构周会",
            summaryMarkdown: "- 确定全渠道记忆吸纳方案\n- 会议全文转写 30 天自动清理",
            transcriptText: "Alice: 我们把会议逐字稿放到 episodes 目录里并设置 ttl_days 防止磁盘膨胀。token_meeting_verbatim_xyz",
            candidates: candidates,
            into: vault
        )

        XCTAssertEqual(result.savedEpisodes, 1)
        XCTAssertEqual(result.savedFacts, 1)
        XCTAssertEqual(result.savedGuardrails, 1)

        // Episode file exists in episodes/ with ttl_days and is searchable via FTS5
        let episodeURL = vault.episodesDirectoryURL.appendingPathComponent("meeting-weekly-2026-12-03.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: episodeURL.path))
        let episodeRaw = try String(contentsOf: episodeURL, encoding: .utf8)
        XCTAssertTrue(episodeRaw.contains("ttl_days: 30"))
        XCTAssertFalse(vault.search(query: "token_meeting_verbatim_xyz").isEmpty)

        // High-value fact and guardrail are persisted permanently
        XCTAssertFalse(vault.search(query: "PaperInk").isEmpty)
        XCTAssertTrue(vault.readGuardrails().contains("严禁自动删除任何已归档的会议核心结论"))

        // 45 days later, purgeExpired reaps the episode transcript while preserving fact & GUARDRAILS.md
        let policy = RetentionPolicy(audioRetentionDays: 7, transcriptRetentionDays: 30)
        let report = policy.purgeExpired(in: vault, now: Date().addingTimeInterval(45 * 86_400))
        XCTAssertEqual(report.deletedEpisodeCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: episodeURL.path))
        XCTAssertTrue(vault.search(query: "token_meeting_verbatim_xyz").isEmpty)
        XCTAssertFalse(vault.search(query: "PaperInk").isEmpty)
        XCTAssertTrue(vault.readGuardrails().contains("严禁自动删除任何已归档的会议核心结论"))
    }

    func testHarnessTaskRunnerAssimilatesCapiMemoriesAlongsideActionCards() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        let mockScript = root.appendingPathComponent("mock-claude-memories.sh")
        let scriptBody = """
        #!/bin/sh
        cat <<'EOF'
        ### 诊断结论
        发现端口 6379 由 OrbStack 内的本地 Redis 占用，另外 Chrome Helper 存在异常内存泄漏。

        <capi_actions>
        [{"title":"重启 Chrome Helper","command":"echo restart-chrome","targetEntity":"Chrome Helper","isDestructive":true}]
        </capi_actions>

        <capi_memories>
        [
          {"kind":"fact","title":"6379 端口归属","content":"本地 6379 端口归属 OrbStack 中的 Redis 开发实例。","tags":["port","redis"]},
          {"kind":"guardrail","title":"Redis 容器保护","content":"不要随意停止 OrbStack 的本地 Redis 容器","tags":["orbstack"]}
        ]
        </capi_memories>
        EOF
        """
        try scriptBody.write(to: mockScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockScript.path)

        struct MemoryMockAdapter: HarnessAdapter {
            let kind: HarnessKind
            let scriptURL: URL

            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                HarnessInvocation(executableURL: scriptURL, arguments: [prompt], workingDirectory: workingDirectory)
            }
        }

        let registry = HarnessRegistry(adapters: [MemoryMockAdapter(kind: .claude, scriptURL: mockScript)])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)

        let record = await runner.runTask(prompt: "帮我排查 6379 端口和内存占用", harness: .claude)

        // Summary must have BOTH XML tags stripped cleanly
        XCTAssertEqual(record.status, .awaitingApproval)
        XCTAssertTrue(record.summaryMarkdown.contains("发现端口 6379"))
        XCTAssertFalse(record.summaryMarkdown.contains("<capi_memories>"))
        XCTAssertFalse(record.summaryMarkdown.contains("<capi_actions>"))

        // Action card decoded cleanly
        XCTAssertEqual(record.proposedActions.count, 1)
        XCTAssertEqual(record.proposedActions.first?.targetEntity, "Chrome Helper")

        // Extracted memories tracked & persisted into vault automatically
        XCTAssertEqual(record.assimilatedMemories.count, 2)
        XCTAssertTrue(vault.readGuardrails().contains("不要随意停止 OrbStack 的本地 Redis 容器"))
        XCTAssertFalse(vault.search(query: "6379 端口归属").isEmpty)

        // Q&A interaction itself is also recorded as an expirable episode for cross-harness recall
        let episodes = vault.listDocuments(tier: .episode)
        XCTAssertEqual(episodes.count, 1)
        XCTAssertTrue(episodes.first?.body.contains("Chrome Helper") == true)
        XCTAssertNotNil(record.episodeFileURL)
        XCTAssertEqual(record.messages.count, 2)
        XCTAssertEqual(record.messages[0].role, .user)
        XCTAssertEqual(record.messages[1].role, .assistant)
    }

    // MARK: - 7. Multi-Turn Follow-up, Live Streaming Output, Resume Fallback & Episode File Updates

    func testHarnessTaskRunnerStreamingMultiTurnContinueAndEpisodeUpdate() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)

        // Mock script that streams stdout in two chunks and echoes turn-specific replies;
        // if invoked with "--resume" it fails so we also verify Claude's automatic <conversation_history> fallback!
        let mockScript = root.appendingPathComponent("mock-stream-claude.sh")
        let scriptBody = """
        #!/bin/sh
        for arg in "$@"; do
          if [ "$arg" = "--resume" ]; then
            echo "session not found" >&2
            exit 1
          fi
        done
        PROMPT="$2"
        if echo "$PROMPT" | grep -q "<conversation_history>"; then
          printf "正在结合上一轮对话进行二次核算…\\n"
          sleep 0.2
          cat <<'EOF'
        第二轮回复：**100 USD ≈ 724.10 CNY**，折合欧元约 **92.30 EUR**。
        <capi_memories>
        [{"kind":"fact","title":"常用结算货币","content":"用户日常需要同步关注美元、人民币与欧元三币种汇率。","tags":["fx","currency"]}]
        </capi_memories>
        EOF
        else
          printf "正在联网获取实时汇率…\\n"
          sleep 0.2
          printf "第一轮回复：当前 **1 USD ≈ 7.24 CNY**。\\n"
        fi
        """
        try scriptBody.write(to: mockScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockScript.path)

        struct StreamingResumeMockAdapter: HarnessAdapter {
            let kind: HarnessKind = .claude
            var supportsNativeSessionResume: Bool { true }
            let scriptURL: URL

            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                try buildInvocation(prompt: prompt, workingDirectory: workingDirectory, readOnly: readOnly, config: .default)
            }
            func buildInvocation(
                prompt: String,
                workingDirectory: URL?,
                readOnly: Bool,
                config: HarnessExecutionConfig
            ) throws -> HarnessInvocation {
                var args = ["-p", prompt]
                if let sid = config.sessionID {
                    args.append(contentsOf: config.resumeSession ? ["--resume", sid.uuidString.lowercased()] : ["--session-id", sid.uuidString.lowercased()])
                }
                return HarnessInvocation(executableURL: scriptURL, arguments: args, workingDirectory: workingDirectory)
            }
        }

        final class UpdateCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [AgentTaskRecord] = []
            func append(_ record: AgentTaskRecord) {
                lock.lock()
                items.append(record)
                lock.unlock()
            }
            var snapshot: [AgentTaskRecord] {
                lock.lock()
                defer { lock.unlock() }
                return items
            }
        }

        let collector = UpdateCollector()
        let registry = HarnessRegistry(adapters: [StreamingResumeMockAdapter(scriptURL: mockScript)])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)

        // Verify wrapped prompt declares auto permission mode and forbids read-only commands in <capi_actions>
        let promptPreview = HarnessTaskRunner.buildWrappedPrompt(
            userPrompt: "排查 CPU",
            guardrails: "",
            memoryHits: []
        )
        XCTAssertTrue(promptPreview.contains("auto"))
        XCTAssertTrue(promptPreview.contains("STRICTLY FORBIDDEN"))

        let taskID = UUID()
        let turn1 = await runner.runTask(
            prompt: "美金对人民币汇率",
            harness: .claude,
            config: HarnessExecutionConfig(modelID: "sonnet", effort: .low),
            taskID: taskID,
            onRecordUpdate: { collector.append($0) }
        )

        XCTAssertEqual(turn1.status, .completed)
        XCTAssertEqual(turn1.messages.count, 2)
        XCTAssertEqual(turn1.messages[0].role, .user)
        XCTAssertEqual(turn1.messages[1].role, .assistant)
        XCTAssertTrue(turn1.summaryMarkdown.contains("7.24 CNY"))
        let episodeURL1 = try XCTUnwrap(turn1.episodeFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: episodeURL1.path))

        // Verify streaming liveOutput callback fired during `.running`
        let turn1Updates = collector.snapshot
        XCTAssertTrue(
            turn1Updates.contains(where: { $0.status == .running && $0.liveOutput.contains("正在联网获取实时汇率") }),
            "Expected throttled streaming liveOutput callback while running"
        )

        // Turn 2: continueTask triggers --resume -> fails -> falls back to <conversation_history> cleanly
        let collector2 = UpdateCollector()
        let rawTurn2 = await runner.continueTask(
            taskID: taskID,
            followUpPrompt: "顺便换算成 100 美元和欧元",
            config: HarnessExecutionConfig(modelID: "sonnet", effort: .medium),
            onRecordUpdate: { collector2.append($0) }
        )
        let turn2 = try XCTUnwrap(rawTurn2)

        XCTAssertEqual(turn2.status, .completed)
        XCTAssertEqual(turn2.messages.count, 4)
        XCTAssertEqual(turn2.messages[2].role, .user)
        XCTAssertEqual(turn2.messages[3].role, .assistant)
        XCTAssertTrue(turn2.summaryMarkdown.contains("92.30 EUR"))

        // Same physical episode Markdown file updated with both turns
        let episodeURL2 = try XCTUnwrap(turn2.episodeFileURL)
        XCTAssertEqual(episodeURL2.standardizedFileURL, episodeURL1.standardizedFileURL)
        let episodeMarkdown = try String(contentsOf: episodeURL2, encoding: .utf8)
        XCTAssertTrue(episodeMarkdown.contains("第 1 轮"))
        XCTAssertTrue(episodeMarkdown.contains("第 2 轮"))
        XCTAssertTrue(episodeMarkdown.contains("7.24 CNY"))
        XCTAssertTrue(episodeMarkdown.contains("92.30 EUR"))

        // Newly assimilated memory from turn 2 is searchable in FTS5
        XCTAssertFalse(vault.search(query: "常用结算货币").isEmpty)
        XCTAssertTrue(
            collector2.snapshot.contains(where: { $0.status == .running && $0.liveOutput.contains("正在结合上一轮对话") }),
            "Expected liveOutput streaming during continueTask"
        )
    }

    // MARK: - 8. PersonalTimelineStore Persistence, Prune & Sliding Context

    func testPersonalTimelineStorePersistencePruneAndSlidingContext() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let timelineURL = root.appendingPathComponent("memory/timeline.json", isDirectory: false)
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let daysAgo: (Double) -> Date = { days in
            now.addingTimeInterval(-days * 86_400)
        }

        let store = PersonalTimelineStore(fileURL: timelineURL)
        XCTAssertTrue(store.entries.isEmpty)

        let action = ProposedAction(
            title: "清理临时缓存",
            command: "echo clean-cache",
            targetEntity: "CacheDir",
            isDestructive: false
        )

        let expiredEntry = TimelineEntry(
            kind: .user,
            text: "40 天前的过期提问",
            viaLauncher: true,
            createdAt: daysAgo(40)
        )
        let oldUserEntry = TimelineEntry(
            kind: .user,
            text: "帮我检查一下 6379 端口占用",
            viaLauncher: true,
            createdAt: daysAgo(5)
        )
        let oldAssistantEntry = TimelineEntry(
            kind: .assistant,
            text: "6379 端口由 OrbStack 内的本地 Redis 容器占用，运行稳定。",
            viaLauncher: true,
            engineBadge: "Claude · Sonnet · Auto",
            proposedActions: [action],
            memoryFootprints: ["永久事实：6379 端口归属"],
            sourceFilePath: "/tmp/episodes/turn-demo.md",
            createdAt: daysAgo(4)
        )
        let meetingBrief = TimelineEntry(
            kind: .meetingBrief,
            text: "架构评审结论：Personal Agent 采用单一连续时间线，所有引擎共享滑动上下文。",
            viaLauncher: false,
            engineBadge: "双轨纪要",
            createdAt: daysAgo(2)
        )
        let systemNotice = TimelineEntry(
            kind: .systemNotice,
            text: "已切换至 Codex 引擎",
            viaLauncher: false,
            createdAt: daysAgo(1.5)
        )
        let longAssistantEntry = TimelineEntry(
            kind: .assistant,
            text: String(repeating: "超长诊断段落内容-", count: 220),
            viaLauncher: false,
            engineBadge: "Codex · gpt-6-astra · Auto",
            createdAt: daysAgo(1)
        )
        let latestUserEntry = TimelineEntry(
            kind: .user,
            text: "当前正在发送的新问题，不应重复出现在滑动上下文中",
            viaLauncher: false,
            createdAt: now
        )

        // Append intentionally out of chronological order to verify ascending sorting
        store.appendAll([
            latestUserEntry,
            oldAssistantEntry,
            expiredEntry,
            meetingBrief,
            systemNotice,
            oldUserEntry,
            longAssistantEntry
        ])

        // Update entry & resolve action card
        store.updateEntry(id: meetingBrief.id) { entry in
            entry.sourceFilePath = "/tmp/meetings/mtg-001/summary.md"
        }
        store.resolveAction(
            entryID: oldAssistantEntry.id,
            actionID: action.id,
            resolution: .approved,
            note: "exit=0"
        )

        // Verify ascending order by createdAt
        let sortedTimestamps = store.entries.map(\.createdAt)
        XCTAssertEqual(sortedTimestamps, sortedTimestamps.sorted())

        // Reload from disk into a fresh store instance
        let reloaded = PersonalTimelineStore(fileURL: timelineURL)
        XCTAssertEqual(reloaded.entries.count, 7)
        let reloadedAssistant = try XCTUnwrap(reloaded.entries.first(where: { $0.id == oldAssistantEntry.id }))
        XCTAssertEqual(reloadedAssistant.engineBadge, "Claude · Sonnet · Auto")
        XCTAssertEqual(reloadedAssistant.actionResolutions[action.id], .approved)
        XCTAssertEqual(reloadedAssistant.actionNotes[action.id], "exit=0")
        XCTAssertEqual(reloadedAssistant.memoryFootprints, ["永久事实：6379 端口归属"])
        XCTAssertEqual(reloadedAssistant.sourceFilePath, "/tmp/episodes/turn-demo.md")

        let reloadedMeeting = try XCTUnwrap(reloaded.entries.first(where: { $0.id == meetingBrief.id }))
        XCTAssertEqual(reloadedMeeting.sourceFilePath, "/tmp/meetings/mtg-001/summary.md")

        // Sliding context excludes `latestUserEntry`, excludes `.systemNotice`, includes user + assistant + meetingBrief,
        // and enforces `maxChars` with automatic truncation of overly long paragraphs.
        let context = reloaded.buildRecentConversationContext(
            excludingEntryID: latestUserEntry.id,
            limit: 8,
            maxChars: 1400
        )
        XCTAssertLessThanOrEqual(context.count, 1400)
        XCTAssertFalse(context.contains("不应重复出现在滑动上下文中"))
        XCTAssertFalse(context.contains("已切换至 Codex 引擎"))
        XCTAssertTrue(context.contains("[Meeting Brief · 双轨纪要]"))
        XCTAssertTrue(context.contains("单一连续时间线"))
        XCTAssertTrue(context.contains("[Capi · Codex · gpt-6-astra · Auto]"))
        XCTAssertTrue(context.contains("…"))

        // Prune expired (>30 days) and enforce maxEntries cap
        let removedCount = reloaded.pruneExpired(retentionDays: 30, maxEntries: 4, now: now)
        // 1 expired (40d) + 2 oldest remaining dropped to satisfy maxEntries == 4 -> 3 removed
        XCTAssertEqual(removedCount, 3)
        XCTAssertEqual(reloaded.entries.count, 4)
        XCTAssertFalse(reloaded.entries.contains(where: { $0.id == expiredEntry.id }))
        XCTAssertEqual(reloaded.entries.last?.id, latestUserEntry.id)

        // Persisted JSON reflects pruned state on reload
        let afterPruneReload = PersonalTimelineStore(fileURL: timelineURL)
        XCTAssertEqual(afterPruneReload.entries.count, 4)
        XCTAssertFalse(afterPruneReload.entries.contains(where: { $0.id == expiredEntry.id }))
    }

    // MARK: - 9. Concurrent Multi-Worker Dispatch & Individual Cancellation

    func testDispatchAgentTurnConcurrentWorkersAndSelectiveCancellation() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let vault = FileMemoryVault(rootURL: root.appendingPathComponent("vault", isDirectory: true))
        let timeline = PersonalTimelineStore(
            fileURL: root.appendingPathComponent("vault/timeline.json", isDirectory: false)
        )

        // Mock script that streams an initial line, pauses briefly so two workers overlap, then prints final reply
        let workerScript = root.appendingPathComponent("mock-concurrent-worker.sh")
        let scriptBody = """
        #!/bin/sh
        PROMPT="$1"
        REQ=$(printf "%s" "$PROMPT" | awk '/<user_request>/{flag=1;next}/<\\/user_request>/{flag=0}flag')
        if printf "%s" "$REQ" | grep -q "TASK_ALPHA"; then
          printf "Alpha 正在扫描端口…\\n"
          sleep 0.35
          printf "Alpha 诊断完成：端口 8080 正常。\\n"
        elif printf "%s" "$REQ" | grep -q "TASK_BETA"; then
          printf "Beta 正在检查磁盘…\\n"
          sleep 0.35
          printf "Beta 诊断完成：磁盘剩余 120GB。\\n"
        else
          printf "Slow worker started…\\n"
          sleep 30
          printf "Should never complete\\n"
        fi
        """
        try scriptBody.write(to: workerScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: workerScript.path)

        struct ConcurrentMockAdapter: HarnessAdapter {
            let kind: HarnessKind
            let scriptURL: URL

            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                HarnessInvocation(executableURL: scriptURL, arguments: [prompt], workingDirectory: workingDirectory)
            }
        }

        final class WorkerObserver: @unchecked Sendable {
            private let lock = NSLock()
            private var maxConcurrent = 0
            private var sawLiveStream = false

            func record(_ workers: [ActiveWorkerInfo]) {
                lock.lock()
                if workers.count > maxConcurrent {
                    maxConcurrent = workers.count
                }
                if workers.contains(where: { !$0.liveOutput.isEmpty }) {
                    sawLiveStream = true
                }
                lock.unlock()
            }

            var stats: (maxConcurrent: Int, sawLiveStream: Bool) {
                lock.lock()
                defer { lock.unlock() }
                return (maxConcurrent, sawLiveStream)
            }
        }

        let registry = HarnessRegistry(adapters: [
            ConcurrentMockAdapter(kind: .claude, scriptURL: workerScript),
            ConcurrentMockAdapter(kind: .codex, scriptURL: workerScript)
        ])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)
        let observer = WorkerObserver()

        async let alphaTurn = runner.dispatchAgentTurn(
            prompt: "请执行 TASK_ALPHA 端口体检",
            viaLauncher: true,
            harness: .claude,
            config: HarnessExecutionConfig(modelID: "sonnet", effort: .low),
            timeline: timeline,
            onWorkerUpdate: { observer.record($0) }
        )
        async let betaTurn = runner.dispatchAgentTurn(
            prompt: "请执行 TASK_BETA 磁盘体检",
            viaLauncher: false,
            harness: .codex,
            config: HarnessExecutionConfig(modelID: "gpt-6-astra", effort: .low),
            timeline: timeline,
            onWorkerUpdate: { observer.record($0) }
        )

        let (alphaEntry, betaEntry) = await (alphaTurn, betaTurn)

        // Both workers were active concurrently, streamed liveOutput, and drained cleanly upon completion
        let observed = observer.stats
        XCTAssertGreaterThanOrEqual(observed.maxConcurrent, 2)
        XCTAssertTrue(observed.sawLiveStream)
        XCTAssertTrue(runner.activeWorkersSnapshot().isEmpty)

        XCTAssertEqual(alphaEntry.kind, .assistant)
        XCTAssertTrue(alphaEntry.text.contains("Alpha 诊断完成"))
        XCTAssertEqual(alphaEntry.engineBadge, "Claude · Sonnet · Auto")
        XCTAssertNotNil(alphaEntry.sourceFilePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(alphaEntry.sourceFilePath)))

        XCTAssertEqual(betaEntry.kind, .assistant)
        XCTAssertTrue(betaEntry.text.contains("Beta 诊断完成"))
        XCTAssertEqual(betaEntry.engineBadge, "Codex · gpt-6-astra · Auto")
        XCTAssertNotNil(betaEntry.sourceFilePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(betaEntry.sourceFilePath)))

        // Both user turns + both assistant reports landed on the exact same continuous timeline
        XCTAssertEqual(timeline.entries.filter { $0.kind == .user }.count, 2)
        XCTAssertEqual(timeline.entries.filter { $0.kind == .assistant }.count, 2)

        // Verify per-worker cancellation via `cancelWorker(id:)` without affecting finished history
        let slowTask = Task {
            await runner.dispatchAgentTurn(
                prompt: "TASK_SLOW 长时间阻塞任务",
                viaLauncher: false,
                harness: .claude,
                timeline: timeline
            )
        }
        var targetWorkerID: UUID?
        for _ in 0..<40 {
            if let active = runner.activeWorkersSnapshot().first {
                targetWorkerID = active.id
                break
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        let cancelID = try XCTUnwrap(targetWorkerID)
        runner.cancelWorker(id: cancelID)
        let cancelledEntry = await slowTask.value
        XCTAssertEqual(cancelledEntry.kind, .systemNotice)
        XCTAssertTrue(runner.activeWorkersSnapshot().isEmpty)
    }

    // MARK: - 10. Cross-Engine Brain-Swap Handoff (Claude -> Codex)

    func testDispatchAgentTurnCrossEngineHandoffPreservesContextAndGuardrails() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let vault = FileMemoryVault(rootURL: root.appendingPathComponent("vault", isDirectory: true))
        vault.addGuardrail("[禁区] 严禁停止 OrbStack 内的生产镜像容器")
        let timeline = PersonalTimelineStore(
            fileURL: root.appendingPathComponent("vault/timeline.json", isDirectory: false)
        )

        let claudePromptLog = root.appendingPathComponent("claude-received-prompt.txt")
        let claudeArgsLog = root.appendingPathComponent("claude-received-args.txt")
        let codexPromptLog = root.appendingPathComponent("codex-received-prompt.txt")
        let codexArgsLog = root.appendingPathComponent("codex-received-args.txt")

        let mockClaude = root.appendingPathComponent("mock-handoff-claude.sh")
        let claudeScript = """
        #!/bin/sh
        printf "%s\\n" "$@" > "\(claudeArgsLog.path)"
        printf "%s" "$1" > "\(claudePromptLog.path)"
        cat <<'EOF'
        第一轮排查完成：本地 Redis 运行在 OrbStack 的 `6379` 端口，内存占用 412MB。

        <capi_actions>
        [{"title":"清理过期日志","command":"echo trimmed-logs","targetEntity":"RedisLogs","isDestructive":false}]
        </capi_actions>

        <capi_memories>
        [
          {"kind":"guardrail","title":"保护本地 Redis 实例","content":"严禁强制 kill 6379 端口对应的 Redis 容器","tags":["redis"]},
          {"kind":"fact","title":"Redis 运行端口","content":"本地开发 Redis 固定部署在 OrbStack 的 6379 端口。","tags":["redis","port"]}
        ]
        </capi_memories>
        EOF
        """
        try claudeScript.write(to: mockClaude, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockClaude.path)

        let mockCodex = root.appendingPathComponent("mock-handoff-codex.sh")
        let codexScript = """
        #!/bin/sh
        printf "%s\\n" "$@" > "\(codexArgsLog.path)"
        cat > "\(codexPromptLog.path)"
        printf "接力排查完成：已承接上一轮 6379 端口结论，建议改用 `redis-cli -p 6379 INFO memory` 观察键空间。\\n"
        """
        try codexScript.write(to: mockCodex, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockCodex.path)

        struct RecordingHarnessAdapter: HarnessAdapter {
            let kind: HarnessKind
            let scriptURL: URL
            let passPromptViaStdin: Bool

            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                try buildInvocation(prompt: prompt, workingDirectory: workingDirectory, readOnly: readOnly, config: .default)
            }
            func buildInvocation(
                prompt: String,
                workingDirectory: URL?,
                readOnly: Bool,
                config: HarnessExecutionConfig
            ) throws -> HarnessInvocation {
                var args: [String] = []
                if let sid = config.sessionID {
                    args.append(contentsOf: config.resumeSession ? ["--resume", sid.uuidString] : ["--session-id", sid.uuidString])
                }
                if passPromptViaStdin {
                    return HarnessInvocation(
                        executableURL: scriptURL,
                        arguments: args,
                        workingDirectory: workingDirectory,
                        stdinData: Data(prompt.utf8)
                    )
                } else {
                    return HarnessInvocation(
                        executableURL: scriptURL,
                        arguments: [prompt] + args,
                        workingDirectory: workingDirectory
                    )
                }
            }
        }

        let registry = HarnessRegistry(adapters: [
            RecordingHarnessAdapter(kind: .claude, scriptURL: mockClaude, passPromptViaStdin: false),
            RecordingHarnessAdapter(kind: .codex, scriptURL: mockCodex, passPromptViaStdin: true)
        ])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)

        // Turn 1: Claude investigates port 6379
        let turn1 = await runner.dispatchAgentTurn(
            prompt: "帮我查一下本地 6379 端口是什么服务在占用",
            viaLauncher: true,
            harness: .claude,
            config: HarnessExecutionConfig(
                modelID: "sonnet",
                effort: .medium,
                sessionID: UUID(),
                resumeSession: true
            ),
            timeline: timeline
        )

        XCTAssertEqual(turn1.kind, .assistant)
        XCTAssertEqual(turn1.engineBadge, "Claude · Sonnet · Auto")
        XCTAssertTrue(turn1.text.contains("第一轮排查完成"))
        XCTAssertFalse(turn1.text.contains("<capi_actions>"))
        XCTAssertFalse(turn1.text.contains("<capi_memories>"))
        XCTAssertEqual(turn1.proposedActions.count, 1)
        XCTAssertEqual(turn1.memoryFootprints.count, 2)
        XCTAssertTrue(turn1.memoryFootprints.contains(where: { $0.hasPrefix("常驻红线：") }))
        XCTAssertTrue(turn1.memoryFootprints.contains(where: { $0.hasPrefix("永久事实：") }))
        let turn1EpisodePath = try XCTUnwrap(turn1.sourceFilePath)
        XCTAssertTrue(URL(fileURLWithPath: turn1EpisodePath).lastPathComponent.hasPrefix("turn-"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: turn1EpisodePath))

        // Stateless cross-engine dispatch must NEVER forward `--session-id` or `--resume`
        let claudeArgs = try String(contentsOf: claudeArgsLog, encoding: .utf8)
        XCTAssertFalse(claudeArgs.contains("--session-id"))
        XCTAssertFalse(claudeArgs.contains("--resume"))

        // Turn 2: Seamlessly switch engine to Codex on the exact same timeline!
        let turn2 = await runner.dispatchAgentTurn(
            prompt: "那在不重启它的前提下，我怎么进一步看里面的键空间占用？",
            viaLauncher: false,
            harness: .codex,
            config: HarnessExecutionConfig(modelID: "gpt-6-astra", effort: .high),
            timeline: timeline
        )

        XCTAssertEqual(turn2.kind, .assistant)
        XCTAssertEqual(turn2.engineBadge, "Codex · gpt-6-astra · Auto")
        XCTAssertTrue(turn2.text.contains("接力排查完成"))

        // Verify Codex received the sliding <recent_conversation> containing Turn 1's user prompt & Claude's reply,
        // plus <capi_guardrails> containing both the pre-existing and newly assimilated guardrails!
        let codexReceivedPrompt = try String(contentsOf: codexPromptLog, encoding: .utf8)
        XCTAssertTrue(codexReceivedPrompt.contains("<recent_conversation>"))
        XCTAssertTrue(codexReceivedPrompt.contains("</recent_conversation>"))
        XCTAssertTrue(codexReceivedPrompt.contains("帮我查一下本地 6379 端口是什么服务在占用"))
        XCTAssertTrue(codexReceivedPrompt.contains("本地 Redis 运行在 OrbStack 的 `6379` 端口"))
        XCTAssertTrue(codexReceivedPrompt.contains("<capi_guardrails>"))
        XCTAssertTrue(codexReceivedPrompt.contains("严禁停止 OrbStack 内的生产镜像容器"))
        XCTAssertTrue(codexReceivedPrompt.contains("严禁强制 kill 6379 端口对应的 Redis 容器"))

        // Turn 2's own user prompt appears in <user_request> and is NOT duplicated inside <recent_conversation>
        let recentRangeStart = try XCTUnwrap(codexReceivedPrompt.range(of: "<recent_conversation>"))
        let recentRangeEnd = try XCTUnwrap(codexReceivedPrompt.range(of: "</recent_conversation>"))
        let recentBlock = String(codexReceivedPrompt[recentRangeStart.upperBound..<recentRangeEnd.lowerBound])
        XCTAssertFalse(recentBlock.contains("怎么进一步看里面的键空间占用"))

        let codexArgs = try String(contentsOf: codexArgsLog, encoding: .utf8)
        XCTAssertFalse(codexArgs.contains("--session-id"))
        XCTAssertFalse(codexArgs.contains("--resume"))

        // All 4 chronological entries (U1 -> A1(Claude) -> U2 -> A2(Codex)) live in one continuous timeline
        XCTAssertEqual(timeline.entries.count, 4)
        XCTAssertEqual(timeline.entries.map(\.kind), [.user, .assistant, .user, .assistant])
    }

    func testDispatchAgentTurnNonZeroExitWithStdoutErrorBecomesSystemNoticeWithoutEpisode() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let vault = FileMemoryVault(rootURL: root)
        let timeline = PersonalTimelineStore(fileURL: root.appendingPathComponent("timeline.json"))

        let scriptURL = root.appendingPathComponent("mock-auth-fail.sh")
        let script = """
        #!/bin/sh
        echo "Failed to authenticate: this login reached its time limit and cannot be renewed."
        exit 1
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        struct AuthFailMockAdapter: HarnessAdapter {
            let kind: HarnessKind = .claude
            var supportsNativeSessionResume: Bool { false }
            let scriptURL: URL
            func discoverBinary() -> URL? { scriptURL }
            func checkStatus() async -> HarnessStatus {
                HarnessStatus(kind: kind, isInstalled: true, isConfigured: true, binaryURL: scriptURL)
            }
            func buildInvocation(prompt: String, workingDirectory: URL?, readOnly: Bool) throws -> HarnessInvocation {
                HarnessInvocation(executableURL: scriptURL, arguments: ["-p", prompt], workingDirectory: workingDirectory)
            }
        }

        let registry = HarnessRegistry(adapters: [AuthFailMockAdapter(scriptURL: scriptURL)])
        let runner = HarnessTaskRunner(registry: registry, vault: vault)

        let entry = await runner.dispatchAgentTurn(
            prompt: "今天天气怎么样",
            viaLauncher: true,
            harness: .claude,
            config: HarnessExecutionConfig(modelID: "sonnet", effort: .medium),
            timeline: timeline
        )

        XCTAssertEqual(entry.kind, .systemNotice)
        XCTAssertTrue(entry.text.contains("Failed to authenticate"))
        XCTAssertNil(entry.sourceFilePath)
        let episodeFiles = (try? FileManager.default.contentsOfDirectory(atPath: vault.episodesDirectoryURL.path)) ?? []
        XCTAssertTrue(episodeFiles.isEmpty)
    }

    func testCleanStreamingPreviewStripsCompleteAndPartialProtocolBlocks() {
        let partialMem = "这是实时流式结论，we use capi。\n\n<capi_memories>[{\"title\":\"未闭合"
        XCTAssertEqual(
            HarnessTaskRunner.cleanStreamingPreview(partialMem),
            "这是实时流式结论，we use capi。"
        )

        let partialAction = """
        已完成第一段分析。

        <capi_memories>[{"kind":"fact","title":"a","content":"b"}]</capi_memories>

        <capi_actions>[{"title":"Kill
        """
        XCTAssertEqual(
            HarnessTaskRunner.cleanStreamingPreview(partialAction),
            "已完成第一段分析。"
        )

        let halfTag = "正在检查节点状态\n<capi_mem"
        XCTAssertEqual(
            HarnessTaskRunner.cleanStreamingPreview(halfTag),
            "正在检查节点状态"
        )
    }
}
