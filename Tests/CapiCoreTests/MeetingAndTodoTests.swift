import Accelerate
@preconcurrency import AVFoundation
import CapiCore
import Foundation
import XCTest

final class MeetingAndTodoTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-meeting-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - TodoStore Tests

    func testTodoStoreCRUDPersistenceAndMarkdownMirror() throws {
        let tempDir = try makeTempDirectory()
        let store = TodoStore(directoryURL: tempDir)

        let baseNow = ISO8601DateFormatter().date(from: "2026-12-03T10:00:00Z")!
        let due1 = baseNow.addingTimeInterval(3600)

        let first = store.add(
            title: "整理 Q4 架构评审文档",
            owner: .me,
            dueAt: due1,
            sourceMeetingID: "2026-12-03-1000-arch-review",
            sourceQuote: "我下午把架构图补齐发群里",
            createdAt: baseNow
        )
        let second = store.add(
            title: "确认生产环境 API 配额",
            owner: .counterpart,
            dueAt: nil,
            sourceMeetingID: "2026-12-03-1000-arch-review",
            createdAt: baseNow.addingTimeInterval(5)
        )

        XCTAssertEqual(store.items.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.jsonFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.markdownFileURL.path))

        // Verify Markdown mirror contents.
        let initialMD = try String(contentsOf: store.markdownFileURL, encoding: .utf8)
        XCTAssertTrue(initialMD.contains("# 待办事项 (Todos)"))
        XCTAssertTrue(initialMD.contains("- [ ] [我] 整理 Q4 架构评审文档"))
        XCTAssertTrue(initialMD.contains("> \"我下午把架构图补齐发群里\""))
        XCTAssertTrue(initialMD.contains("- [ ] [对方] 确认生产环境 API 配额"))
        XCTAssertTrue(initialMD.contains("`#2026-12-03-1000-arch-review`"))

        // Reload from JSON in a fresh store instance.
        let reloaded = TodoStore(directoryURL: tempDir)
        XCTAssertEqual(reloaded.items, store.items)

        // Toggle complete and verify Markdown mirror updates to `- [x]`.
        let toggled = store.toggleComplete(id: first.id)
        XCTAssertEqual(toggled?.isCompleted, true)
        let afterToggleMD = try String(contentsOf: store.markdownFileURL, encoding: .utf8)
        XCTAssertTrue(afterToggleMD.contains("- [x] [我] 整理 Q4 架构评审文档"))

        // Clear completed removes only completed entries.
        let removedCount = store.clearCompleted()
        XCTAssertEqual(removedCount, 1)
        XCTAssertEqual(store.items.map(\.id), [second.id])

        // Delete remaining item.
        let deleted = store.delete(id: second.id)
        XCTAssertEqual(deleted?.id, second.id)
        XCTAssertTrue(store.items.isEmpty)

        let emptyMD = try String(contentsOf: store.markdownFileURL, encoding: .utf8)
        XCTAssertTrue(emptyMD.contains("_暂无待办事项_"))
    }

    func testTodoStoreDueWindowQueriesAndSnooze() throws {
        let tempDir = try makeTempDirectory()
        let store = TodoStore(directoryURL: tempDir)

        let now = ISO8601DateFormatter().date(from: "2026-12-03T15:00:00+08:00")!

        let overdue = store.add(
            title: "逾期未处理",
            owner: .me,
            dueAt: now.addingTimeInterval(-5 * 60),
            createdAt: now.addingTimeInterval(-3600)
        )
        let dueSoon = store.add(
            title: "10 分钟后截止",
            owner: .me,
            dueAt: now.addingTimeInterval(10 * 60),
            createdAt: now.addingTimeInterval(-1800)
        )
        let dueLater = store.add(
            title: "2 小时后截止",
            owner: .counterpart,
            dueAt: now.addingTimeInterval(120 * 60),
            createdAt: now.addingTimeInterval(-900)
        )
        let noDue = store.add(
            title: "无截止日期",
            owner: .me,
            dueAt: nil,
            createdAt: now
        )
        let completedOverdue = store.add(
            TodoItem(
                title: "已完成逾期",
                owner: .me,
                dueAt: now.addingTimeInterval(-10 * 60),
                isCompleted: true,
                createdAt: now.addingTimeInterval(-7200)
            )
        )

        // Query within 15 minutes should return overdue + dueSoon sorted earliest-first.
        let due15m = store.dueItems(within: 15 * 60, now: now)
        XCTAssertEqual(due15m.map(\.id), [overdue.id, dueSoon.id])
        XCTAssertFalse(due15m.contains(where: { $0.id == dueLater.id || $0.id == noDue.id || $0.id == completedOverdue.id }))

        // Marking reminded excludes item from subsequent default due queries.
        _ = store.markReminded(id: dueSoon.id, at: now)
        let afterRemind = store.dueItems(within: 15 * 60, now: now)
        XCTAssertEqual(afterRemind.map(\.id), [overdue.id])

        // Snoozing by 30 minutes shifts dueAt forward and clears remindedAt.
        let snoozed = try XCTUnwrap(store.snooze(id: dueSoon.id, by: 30 * 60))
        XCTAssertNil(snoozed.remindedAt)
        XCTAssertEqual(snoozed.dueAt, now.addingTimeInterval(40 * 60))

        // Not due yet at `now`, but becomes due at `now + 30m` (10 min before new deadline).
        XCTAssertFalse(store.dueItems(within: 15 * 60, now: now).contains(where: { $0.id == dueSoon.id }))
        XCTAssertTrue(
            store.dueItems(within: 15 * 60, now: now.addingTimeInterval(30 * 60))
                .contains(where: { $0.id == dueSoon.id })
        )
    }

    // MARK: - MeetingModels & Incremental Transcript Flushing Tests

    func testDualSpeakerTranscriptSerializationAndFrontmatter() throws {
        let iso = ISO8601DateFormatter()
        let startedAt = try XCTUnwrap(iso.date(from: "2026-12-03T07:30:00Z"))
        let audioExpiresAt = startedAt.addingTimeInterval(7 * 86_400)
        let transcriptExpiresAt = startedAt.addingTimeInterval(90 * 86_400)

        let id = MeetingRecord.makeID(
            title: "Q4 Release Sync",
            startedAt: startedAt,
            timeZone: TimeZone(secondsFromGMT: 8 * 3600)!
        )
        XCTAssertEqual(id, "2026-12-03-1530-q4-release-sync")

        let record = MeetingRecord(
            id: id,
            title: "Q4 Release Sync",
            startedAt: startedAt,
            durationSeconds: 1845,
            hasAudioFile: true,
            isPinned: false,
            audioExpiresAt: audioExpiresAt,
            transcriptExpiresAt: transcriptExpiresAt,
            summaryPreview: "确认周五前完成灰度发布",
            extractedTodoCount: 2
        )

        let segments = [
            TranscriptSegment(speaker: .counterpart, offsetSeconds: 75, text: "灰度比例先控制在 10%，我来配开关。"),
            TranscriptSegment(speaker: .me, offsetSeconds: 5, text: "今天主要对齐一下 Q4 发布节奏。"),
            TranscriptSegment(speaker: .me, offsetSeconds: 3665, text: "好，那我周四前把回滚脚本验证完。")
        ]

        let markdown = MeetingTranscriptSerializer.renderMarkdown(record: record, segments: segments)

        XCTAssertTrue(markdown.contains("---"))
        XCTAssertTrue(markdown.contains("id: 2026-12-03-1530-q4-release-sync"))
        XCTAssertTrue(markdown.contains("audio_expires_at: 2026-12-10T07:30:00Z"))
        XCTAssertTrue(markdown.contains("transcript_expires_at: 2027-03-03T07:30:00Z"))
        XCTAssertTrue(markdown.contains("expires_at: 2027-03-03T07:30:00Z"))
        XCTAssertTrue(markdown.contains("pinned: false"))

        // Verify sorted chronological ordering and dual-speaker tags.
        let line1 = "- **[00:05] [我]**: 今天主要对齐一下 Q4 发布节奏。"
        let line2 = "- **[01:15] [对方]**: 灰度比例先控制在 10%，我来配开关。"
        let line3 = "- **[1:01:05] [我]**: 好，那我周四前把回滚脚本验证完。"

        let idx1 = try XCTUnwrap(markdown.range(of: line1)?.lowerBound)
        let idx2 = try XCTUnwrap(markdown.range(of: line2)?.lowerBound)
        let idx3 = try XCTUnwrap(markdown.range(of: line3)?.lowerBound)
        XCTAssertTrue(idx1 < idx2 && idx2 < idx3)
    }

    @MainActor
    func testMeetingRecorderIncrementalFlushingAndMetadata() throws {
        let tempDir = try makeTempDirectory()
        let recorder = MeetingRecorder(meetingsBaseDirectory: tempDir)

        let startedAt = ISO8601DateFormatter().date(from: "2026-12-03T08:00:00Z")!
        let (record, layout) = try recorder.prepareSession(
            title: "设计评审",
            startedAt: startedAt,
            meetingID: "2026-12-03-1600-design-review"
        )
        XCTAssertEqual(record.id, "2026-12-03-1600-design-review")
        XCTAssertTrue(FileManager.default.fileExists(atPath: layout.transcriptFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: layout.metadataFileURL.path))

        recorder.appendFinalizedSegment(
            TranscriptSegment(speaker: .me, offsetSeconds: 12, text: "先看下搜索栏交互稿。"),
            now: startedAt.addingTimeInterval(15)
        )
        recorder.appendFinalizedSegment(
            TranscriptSegment(speaker: .counterpart, offsetSeconds: 42, text: "暗色模式对比度需要再提高一点。"),
            now: startedAt.addingTimeInterval(45)
        )

        let finalized = try XCTUnwrap(recorder.finalizeSession(endedAt: startedAt.addingTimeInterval(120)))
        XCTAssertEqual(finalized.durationSeconds, 120, accuracy: 0.01)
        XCTAssertFalse(finalized.hasAudioFile)

        let transcriptText = try String(contentsOf: layout.transcriptFileURL, encoding: .utf8)
        XCTAssertTrue(transcriptText.contains("expires_at:"))
        XCTAssertTrue(transcriptText.contains("pinned: false"))
        XCTAssertTrue(transcriptText.contains("- **[00:12] [我]**: 先看下搜索栏交互稿。"))
        XCTAssertTrue(transcriptText.contains("- **[00:42] [对方]**: 暗色模式对比度需要再提高一点。"))

        let metaData = try Data(contentsOf: layout.metadataFileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedRecord = try decoder.decode(MeetingRecord.self, from: metaData)
        XCTAssertEqual(decodedRecord.id, "2026-12-03-1600-design-review")
        XCTAssertEqual(decodedRecord.durationSeconds, 120, accuracy: 0.01)
    }

    // MARK: - MeetingSummarizerPrompt Tests

    func testMeetingSummarizerPromptBuildAndParseResponse() throws {
        let baseNow = ISO8601DateFormatter().date(from: "2026-12-03T15:30:00+08:00")!
        let segments = [
            TranscriptSegment(speaker: .me, offsetSeconds: 10, text: "我明天下午三点前把 OpenAPI 文档发给你。"),
            TranscriptSegment(speaker: .counterpart, offsetSeconds: 35, text: "好的，我周五前完成客户端联调。")
        ]

        let prompt = MeetingSummarizerPrompt.buildPrompt(
            segments: segments,
            meetingTitle: "联调对齐",
            startedAt: baseNow,
            userContext: "项目代号 Capi",
            guardrails: ["不要输出无关寒暄", "截止时间优先使用东八区"]
        )
        XCTAssertTrue(prompt.contains("[我]"))
        XCTAssertTrue(prompt.contains("[对方]"))
        XCTAssertTrue(prompt.contains("## 核心结论"))
        XCTAssertTrue(prompt.contains("## 关键讨论"))
        XCTAssertTrue(prompt.contains("## 待办与跟进"))
        XCTAssertTrue(prompt.contains("<capi_todos>"))
        XCTAssertTrue(prompt.contains("<capi_memories>"))
        XCTAssertTrue(prompt.contains("项目代号 Capi"))
        XCTAssertTrue(prompt.contains("不要输出无关寒暄"))

        // Response with JSON code fence inside <capi_todos> AND outer markdown fence.
        let fencedResponse = """
        ```markdown
        ## 核心结论
        双方确认了本周联调交付节点。

        ## 关键讨论
        - [我] 负责输出 OpenAPI 文档
        - [对方] 负责客户端联调验证

        ## 待办与跟进
        - [我] 发送 OpenAPI 文档
        - [对方] 完成客户端联调
        ```

        ```xml
        <capi_todos>
        ```json
        [
          {
            "title": "发送 OpenAPI 文档",
            "owner": "me",
            "dueISO8601": "2026-12-04T15:00:00+08:00",
            "sourceQuote": "我明天下午三点前把 OpenAPI 文档发给你。"
          },
          {
            "title": "完成客户端联调",
            "owner": "counterpart",
            "dueISO8601": "2026-12-05T18:00:00+08:00",
            "sourceQuote": "好的，我周五前完成客户端联调。"
          }
        ]
        ```
        </capi_todos>
        ```
        """

        let parsed = MeetingSummarizerPrompt.parseResponse(
            fencedResponse,
            defaultNow: baseNow,
            meetingID: "2026-12-03-1530-sync"
        )

        XCTAssertTrue(parsed.summaryMarkdown.contains("## 核心结论"))
        XCTAssertTrue(parsed.summaryMarkdown.contains("## 关键讨论"))
        XCTAssertTrue(parsed.summaryMarkdown.contains("## 待办与跟进"))
        XCTAssertFalse(parsed.summaryMarkdown.contains("<capi_todos>"))
        XCTAssertFalse(parsed.summaryMarkdown.contains("```"))

        XCTAssertEqual(parsed.todos.count, 2)

        let todoMe = parsed.todos[0]
        XCTAssertEqual(todoMe.title, "发送 OpenAPI 文档")
        XCTAssertEqual(todoMe.owner, .me)
        XCTAssertEqual(todoMe.sourceMeetingID, "2026-12-03-1530-sync")
        XCTAssertEqual(todoMe.sourceQuote, "我明天下午三点前把 OpenAPI 文档发给你。")
        XCTAssertEqual(todoMe.createdAt, baseNow)
        XCTAssertEqual(
            todoMe.dueAt,
            ISO8601DateFormatter().date(from: "2026-12-04T15:00:00+08:00")
        )

        let todoCounterpart = parsed.todos[1]
        XCTAssertEqual(todoCounterpart.title, "完成客户端联调")
        XCTAssertEqual(todoCounterpart.owner, .counterpart)
        XCTAssertEqual(
            todoCounterpart.dueAt,
            ISO8601DateFormatter().date(from: "2026-12-05T18:00:00+08:00")
        )
    }

    func testMeetingSummarizerPromptMalformedAndMissingTodos() {
        let noTag = "## 核心结论\n仅同步进展，无待办。"
        let parsedNoTag = MeetingSummarizerPrompt.parseResponse(noTag)
        XCTAssertEqual(parsedNoTag.summaryMarkdown, noTag)
        XCTAssertTrue(parsedNoTag.todos.isEmpty)

        let brokenJSON = "## 核心结论\n结论如下。\n\n<capi_todos>{not valid json</capi_todos>"
        let parsedBroken = MeetingSummarizerPrompt.parseResponse(brokenJSON)
        XCTAssertEqual(parsedBroken.summaryMarkdown, "## 核心结论\n结论如下。")
        XCTAssertTrue(parsedBroken.todos.isEmpty)
    }

    func testMeetingSummaryOutputParsesTodosAndMemoriesAndStripsBothTags() throws {
        let baseNow = ISO8601DateFormatter().date(from: "2026-12-03T15:30:00+08:00")!
        let output = """
        ## 核心结论
        决定采用本地 SQLite + Markdown 双写存储会议记忆，且生产发布必须走灰度开关。

        ## 关键讨论
        - [我] 确认记忆模块和会议模块通过值类型解耦
        - [对方] 提醒禁止在主线程执行大文件同步 IO

        ## 待办与跟进
        - [我] 完成会议总结解析器适配

        <capi_todos>
        [
          {
            "title": "完成会议总结解析器适配",
            "owner": "me",
            "dueISO8601": "2026-12-04T18:00:00+08:00",
            "sourceQuote": "我明天把总结解析器补齐"
          }
        ]
        </capi_todos>

        ```xml
        <capi_memories>
        ```json
        [
          {
            "id": "mem-arch-decouple",
            "kind": "fact",
            "title": "会议与记忆模块解耦约定",
            "content": "Meeting 模块仅产出 MeetingMemoryNote 值类型，不直接依赖 MemoryBackend，由上层 MemoryAssimilator 消费。",
            "tags": ["architecture", "memory", "architecture"]
          },
          {
            "kind": "guardrail",
            "title": "禁止主线程同步大文件 IO",
            "content": "所有大音频写入与索引刷新均须在后台队列或隔离通道执行，不得阻塞主线程交互。",
            "tags": ["performance", "guardrail"]
          }
        ]
        ```
        </capi_memories>
        ```
        """

        let result = MeetingSummarizerPrompt.parseSummaryOutput(
            output,
            defaultNow: baseNow,
            meetingID: "2026-12-03-1530-memory-sync"
        )

        // Summary must be clean and free of both XML blocks and residual fences.
        XCTAssertTrue(result.summaryMarkdown.contains("## 核心结论"))
        XCTAssertTrue(result.summaryMarkdown.contains("## 关键讨论"))
        XCTAssertTrue(result.summaryMarkdown.contains("## 待办与跟进"))
        XCTAssertFalse(result.summaryMarkdown.contains("<capi_todos>"))
        XCTAssertFalse(result.summaryMarkdown.contains("</capi_todos>"))
        XCTAssertFalse(result.summaryMarkdown.contains("<capi_memories>"))
        XCTAssertFalse(result.summaryMarkdown.contains("</capi_memories>"))
        XCTAssertFalse(result.summaryMarkdown.contains("```"))

        // Verify todos.
        XCTAssertEqual(result.todos.count, 1)
        XCTAssertEqual(result.todos[0].title, "完成会议总结解析器适配")
        XCTAssertEqual(result.todos[0].owner, .me)
        XCTAssertEqual(result.todos[0].sourceMeetingID, "2026-12-03-1530-memory-sync")

        // Verify memory notes (both fact and guardrail).
        XCTAssertEqual(result.memoryNotes.count, 2)

        let factNote = result.memoryNotes[0]
        XCTAssertEqual(factNote.id, "mem-arch-decouple")
        XCTAssertEqual(factNote.kind, .fact)
        XCTAssertEqual(factNote.title, "会议与记忆模块解耦约定")
        XCTAssertEqual(factNote.tags, ["architecture", "memory"])

        let guardrailNote = result.memoryNotes[1]
        XCTAssertFalse(guardrailNote.id.isEmpty)
        XCTAssertEqual(guardrailNote.kind, .guardrail)
        XCTAssertEqual(guardrailNote.title, "禁止主线程同步大文件 IO")
        XCTAssertEqual(guardrailNote.tags, ["performance", "guardrail"])

        // Verify MeetingSummaryResult default value & Codable round-trip.
        let defaultResult = MeetingSummaryResult(summaryMarkdown: "仅正文")
        XCTAssertTrue(defaultResult.memoryNotes.isEmpty)
        XCTAssertTrue(defaultResult.todos.isEmpty)

        let encoded = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(MeetingSummaryResult.self, from: encoded)
        XCTAssertEqual(decoded, result)
    }

    func testMeetingSummaryOutputDegradesSafelyOnPartialOrBrokenBlocks() {
        let baseNow = ISO8601DateFormatter().date(from: "2026-12-03T16:00:00+08:00")!

        // Case 1: Only summary Markdown, no XML tags at all.
        let summaryOnly = "## 核心结论\n本次仅同步进度。\n\n## 关键讨论\n无。\n\n## 待办与跟进\n无。"
        let parsedSummaryOnly = MeetingSummarizerPrompt.parseSummaryOutput(summaryOnly, defaultNow: baseNow)
        XCTAssertEqual(parsedSummaryOnly.summaryMarkdown, summaryOnly)
        XCTAssertTrue(parsedSummaryOnly.todos.isEmpty)
        XCTAssertTrue(parsedSummaryOnly.memoryNotes.isEmpty)

        // Case 2: Broken <capi_todos> JSON, valid <capi_memories> JSON.
        let brokenTodosValidMemories = """
        ## 核心结论
        确立了发布红线。

        <capi_todos>[{broken json</capi_todos>

        <capi_memories>
        [
          {
            "kind": "guardrail",
            "title": "周五下午不发版",
            "content": "除紧急热修外，每周五 15:00 后禁止发布线上版本。",
            "tags": ["release"]
          }
        ]
        </capi_memories>
        """
        let parsedCase2 = MeetingSummarizerPrompt.parseSummaryOutput(brokenTodosValidMemories, defaultNow: baseNow)
        XCTAssertEqual(parsedCase2.summaryMarkdown, "## 核心结论\n确立了发布红线。")
        XCTAssertTrue(parsedCase2.todos.isEmpty)
        XCTAssertEqual(parsedCase2.memoryNotes.count, 1)
        XCTAssertEqual(parsedCase2.memoryNotes[0].kind, .guardrail)
        XCTAssertEqual(parsedCase2.memoryNotes[0].title, "周五下午不发版")

        // Case 3: Valid <capi_todos> JSON, broken <capi_memories> JSON.
        let validTodosBrokenMemories = """
        ## 核心结论
        明天继续压测。

        <capi_todos>
        [
          {
            "title": "输出压测报告",
            "owner": "counterpart"
          }
        ]
        </capi_todos>

        <capi_memories>not-even-json</capi_memories>
        """
        let parsedCase3 = MeetingSummarizerPrompt.parseSummaryOutput(validTodosBrokenMemories, defaultNow: baseNow)
        XCTAssertEqual(parsedCase3.summaryMarkdown, "## 核心结论\n明天继续压测。")
        XCTAssertEqual(parsedCase3.todos.count, 1)
        XCTAssertEqual(parsedCase3.todos[0].title, "输出压测报告")
        XCTAssertEqual(parsedCase3.todos[0].owner, .counterpart)
        XCTAssertTrue(parsedCase3.memoryNotes.isEmpty)
    }

    // MARK: - ReminderScheduler Headless Safety Tests

    @MainActor
    func testReminderSchedulerHeadlessSafeInXCTest() async throws {
        // Confirm xctest runs outside a .app bundle so UNUserNotificationCenter.current() is never touched.
        XCTAssertFalse(ReminderScheduler.isUserNotificationsAvailable)

        let tempDir = try makeTempDirectory()
        let store = TodoStore(directoryURL: tempDir)
        let now = ISO8601DateFormatter().date(from: "2026-12-03T15:30:00+08:00")!

        let dueItem = store.add(
            title: "提交会议纪要给老板",
            owner: .me,
            dueAt: now.addingTimeInterval(5 * 60),
            createdAt: now.addingTimeInterval(-600)
        )
        _ = store.add(
            title: "下周技术分享",
            owner: .me,
            dueAt: now.addingTimeInterval(7 * 86_400),
            createdAt: now
        )

        let scheduler = ReminderScheduler(todoStore: store, syncToAppleReminders: false)

        // Safe async auth request in headless mode returns false without crashing.
        let granted = await scheduler.requestNotificationAuthorization()
        XCTAssertFalse(granted)

        var triggeredIDs: [UUID] = []
        scheduler.onReminderTriggered = { item in
            triggeredIDs.append(item.id)
        }

        // Safe evaluate + start + stop lifecycle without crashing UNUserNotificationCenter.
        let triggered = scheduler.evaluateDueReminders(now: now)
        XCTAssertEqual(triggered.map(\.id), [dueItem.id])
        XCTAssertEqual(triggeredIDs, [dueItem.id])
        XCTAssertNotNil(store.item(id: dueItem.id)?.remindedAt)

        // Second evaluation at same timestamp should not double-notify.
        XCTAssertTrue(scheduler.evaluateDueReminders(now: now).isEmpty)

        // Handle SNOOZE_30M action.
        let snoozed = try XCTUnwrap(
            scheduler.handleNotificationAction(
                identifier: ReminderScheduler.snooze30MinutesActionIdentifier,
                todoID: dueItem.id,
                now: now
            )
        )
        XCTAssertNil(snoozed.remindedAt)
        XCTAssertEqual(snoozed.dueAt, now.addingTimeInterval(35 * 60))

        // Handle COMPLETE_TODO action.
        let completed = try XCTUnwrap(
            scheduler.handleNotificationAction(
                identifier: ReminderScheduler.completeActionIdentifier,
                todoID: dueItem.id,
                now: now
            )
        )
        XCTAssertTrue(completed.isCompleted)

        // Start & stop periodic timer cleanly in headless test process.
        scheduler.start()
        XCTAssertTrue(scheduler.isRunning)
        scheduler.stop()
        XCTAssertFalse(scheduler.isRunning)
    }

    // MARK: - DualStreamAudioMixer Tests

    func testDualStreamAudioMixerWritesMixedM4AWithRemoteSystemEnergyAndNoClipping() throws {
        let tempDir = try makeTempDirectory()

        // 1) Mixed recording: silent mic (16 kHz mono) + 880 Hz system audio (48 kHz stereo resampled via AVAudioConverter).
        let remoteOnlyURL = tempDir.appendingPathComponent("remote-only-mix.m4a")
        let micFormat16k = try XCTUnwrap(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
        )
        let sysFormat48kStereo = try XCTUnwrap(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)
        )

        let mixer1 = try DualStreamAudioMixer(outputFileURL: remoteOnlyURL, micInputFormat: micFormat16k)

        // Feed ~1.0 second in 100ms chunks (alternating system audio push and mic pull).
        for chunkIndex in 0..<10 {
            let sysBuf = makeStereoSineBuffer(
                format: sysFormat48kStereo,
                frameCount: 4_800,
                frequencyHz: 880.0,
                amplitude: 0.65,
                startSampleIndex: chunkIndex * 4_800
            )
            let convertedSys = mixer1.pushSystemBuffer(sysBuf)
            XCTAssertFalse(convertedSys.isEmpty)

            let silentMicBuf = makeMonoSineBuffer(
                format: micFormat16k,
                frameCount: 1_600,
                frequencyHz: 0.0,
                amplitude: 0.0,
                startSampleIndex: chunkIndex * 1_600
            )
            mixer1.processMicBuffer(silentMicBuf)
        }
        mixer1.close()

        let remoteAttrs = try FileManager.default.attributesOfItem(atPath: remoteOnlyURL.path)
        let remoteFileSize = (remoteAttrs[.size] as? NSNumber)?.int64Value ?? 0
        XCTAssertGreaterThan(remoteFileSize, 1_000, "Exported .m4a file must be non-empty")

        let decodedRemoteSamples = try readMonoFloatSamples(from: remoteOnlyURL)
        XCTAssertGreaterThan(decodedRemoteSamples.count, 8_000)

        let remoteRMS = computeRMS(decodedRemoteSamples)
        XCTAssertGreaterThan(remoteRMS, 0.15, "Re-read .m4a PCM must retain remote system audio energy")

        let energy880 = goertzelMagnitude(samples: decodedRemoteSamples, sampleRate: 16_000, targetHz: 880.0)
        let energy250 = goertzelMagnitude(samples: decodedRemoteSamples, sampleRate: 16_000, targetHz: 250.0)
        XCTAssertGreaterThan(energy880, energy250 * 4.0, "Remote 880 Hz tone should dominate when mic is silent")

        // 2) Overlapping loud dual streams (mic 250 Hz @ 0.9 + system 900 Hz @ 0.9): both audible, soft-saturated <= 1.0.
        let overlapURL = tempDir.appendingPathComponent("overlap-mix.m4a")
        let mixer2 = try DualStreamAudioMixer(outputFileURL: overlapURL, micInputFormat: micFormat16k)
        for chunkIndex in 0..<10 {
            let sysSamples = makeHarmonicSignal(
                sampleRate: 16_000,
                frameCount: 1_600,
                harmonics: [(900.0, 0.9)],
                startSampleIndex: chunkIndex * 1_600
            )
            let micSamples = makeHarmonicSignal(
                sampleRate: 16_000,
                frameCount: 1_600,
                harmonics: [(250.0, 0.9)],
                startSampleIndex: chunkIndex * 1_600
            )
            mixer2.pushSystemSamples(sysSamples)
            mixer2.processMicSamples(micSamples)
        }
        mixer2.close()

        let overlapSamples = try readMonoFloatSamples(from: overlapURL)
        XCTAssertGreaterThan(overlapSamples.count, 8_000)

        let overlapMaxAbs = overlapSamples.reduce(Float(0)) { max($0, abs($1)) }
        XCTAssertLessThanOrEqual(overlapMaxAbs, 1.05, "Soft saturation tanh((mic + sys) * 0.9) should prevent hard clipping")
        XCTAssertTrue(overlapSamples.allSatisfy(\.isFinite))

        let overlap250 = goertzelMagnitude(samples: overlapSamples, sampleRate: 16_000, targetHz: 250.0)
        let overlap900 = goertzelMagnitude(samples: overlapSamples, sampleRate: 16_000, targetHz: 900.0)
        let overlap1800 = goertzelMagnitude(samples: overlapSamples, sampleRate: 16_000, targetHz: 1_800.0)
        XCTAssertGreaterThan(overlap250, overlap1800 * 3.0, "Mic 250 Hz component must be present in mixed .m4a")
        XCTAssertGreaterThan(overlap900, overlap1800 * 3.0, "System 900 Hz component must be present in mixed .m4a")

        // 3) Single-track mic-only (system audio never arrives): must not block, pad with zeros cleanly, and preserve mic signal.
        let micOnlyURL = tempDir.appendingPathComponent("mic-only.m4a")
        let mixer3 = try DualStreamAudioMixer(outputFileURL: micOnlyURL, micInputFormat: micFormat16k)
        for chunkIndex in 0..<8 {
            let micSamples = makeHarmonicSignal(
                sampleRate: 16_000,
                frameCount: 1_600,
                harmonics: [(330.0, 0.7)],
                startSampleIndex: chunkIndex * 1_600
            )
            mixer3.processMicSamples(micSamples)
        }
        mixer3.close()

        let micOnlySamples = try readMonoFloatSamples(from: micOnlyURL)
        XCTAssertGreaterThan(computeRMS(micOnlySamples), 0.15)
        XCTAssertTrue(micOnlySamples.allSatisfy(\.isFinite))

        // 4) Rare system-only fallback (no mic input at all): close() flushes buffered system audio into .m4a.
        let sysOnlyURL = tempDir.appendingPathComponent("sys-only.m4a")
        let mixer4 = try DualStreamAudioMixer(outputFileURL: sysOnlyURL)
        let sysOnlySignal = makeHarmonicSignal(
            sampleRate: 16_000,
            frameCount: 12_000,
            harmonics: [(660.0, 0.65)]
        )
        mixer4.pushSystemSamples(sysOnlySignal)
        mixer4.close()

        let decodedSysOnly = try readMonoFloatSamples(from: sysOnlyURL)
        XCTAssertGreaterThan(computeRMS(decodedSysOnly), 0.15)
    }

    // MARK: - SpeakerClusterer Tests

    func testSpeakerClustererSeparatesDistinctVoicesAndReidentifiesConsistently() {
        let clusterer = SpeakerClusterer(sampleRate: 16_000)

        // Speaker A: ~120 Hz fundamental with low-frequency-weighted harmonic envelope.
        let speakerA1 = makeHarmonicSignal(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [
                (120.0, 0.55),
                (240.0, 0.35),
                (360.0, 0.22),
                (480.0, 0.12)
            ]
        )
        // Speaker B: ~235 Hz fundamental with mid-high-frequency emphasis.
        let speakerB1 = makeHarmonicSignal(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [
                (235.0, 0.20),
                (470.0, 0.25),
                (940.0, 0.40),
                (1645.0, 0.45),
                (2350.0, 0.30)
            ]
        )
        // Speaker A speaking again with slight pitch inflection (125 Hz) and lower volume (0.5x).
        let speakerA2 = makeHarmonicSignal(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [
                (125.0, 0.28),
                (250.0, 0.18),
                (375.0, 0.11),
                (500.0, 0.06)
            ],
            startSampleIndex: 2_000
        )
        // Speaker B speaking again with slight pitch inflection (242 Hz) and different volume.
        let speakerB2 = makeHarmonicSignal(
            sampleRate: 16_000,
            frameCount: 12_800,
            harmonics: [
                (242.0, 0.15),
                (484.0, 0.20),
                (968.0, 0.32),
                (1694.0, 0.36),
                (2420.0, 0.24)
            ],
            startSampleIndex: 3_500
        )

        XCTAssertEqual(clusterer.assignSpeaker(for: speakerA1), "参会人 A")
        XCTAssertEqual(clusterer.assignSpeaker(for: speakerB1), "参会人 B")
        XCTAssertEqual(clusterer.assignSpeaker(for: speakerA2), "参会人 A")
        XCTAssertEqual(clusterer.assignSpeaker(for: speakerB2), "参会人 B")
        XCTAssertEqual(clusterer.activeSpeakerCount, 2)

        // Very short or near-silent noise fragment must safely fall back to last speaker without creating a 3rd cluster.
        let tinySilence = [Float](repeating: 0.0005, count: 800)
        XCTAssertEqual(clusterer.assignSpeaker(for: tinySilence), "参会人 B")
        XCTAssertEqual(clusterer.activeSpeakerCount, 2)

        // Loud unvoiced white noise (no pitch structure) must also safely fall back without fragmenting clusters.
        var lcgState: UInt64 = 0x1234_5678_9ABC_DEF0
        let whiteNoise: [Float] = (0..<12_800).map { _ in
            lcgState = lcgState &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let unit = Float((lcgState >> 33) & 0xFFFF) / 32_768.0 - 1.0
            return unit * 0.25
        }
        XCTAssertNil(clusterer.extractEmbedding(from: whiteNoise))
        XCTAssertEqual(clusterer.assignSpeaker(for: whiteNoise), "参会人 B")
        XCTAssertEqual(clusterer.activeSpeakerCount, 2)

        // Streaming rolling-window workflow (pushAudio + identifyCurrentSpeaker).
        clusterer.reset()
        XCTAssertEqual(clusterer.activeSpeakerCount, 0)

        clusterer.pushAudio(speakerA1)
        XCTAssertEqual(clusterer.identifyCurrentSpeaker(consumeWindow: true), "参会人 A")
        clusterer.pushAudio(speakerB1)
        XCTAssertEqual(clusterer.identifyCurrentSpeaker(consumeWindow: true), "参会人 B")
        clusterer.pushAudio(speakerA2)
        XCTAssertEqual(clusterer.identifyCurrentSpeaker(consumeWindow: true), "参会人 A")
        XCTAssertEqual(clusterer.activeSpeakerCount, 2)
    }

    // MARK: - Multi-Speaker Serialization, Todo Assignee & Prompt Parsing Tests

    @MainActor
    func testMultiSpeakerTranscriptLabelsTodoAssigneesAndPromptPeopleMemories() throws {
        let baseNow = ISO8601DateFormatter().date(from: "2026-12-03T14:00:00+08:00")!
        let record = MeetingRecord(
            id: "2026-12-03-1400-multi-speaker-sync",
            title: "多端联调例会",
            startedAt: baseNow
        )

        let segments = [
            TranscriptSegment(speaker: .me, offsetSeconds: 5, text: "大家好，今天对齐一下多端发布分工。"),
            TranscriptSegment(speaker: .counterpart, offsetSeconds: 18, text: "我是李明，支付网关这周我来切灰度。", speakerLabel: "参会人 A"),
            TranscriptSegment(speaker: .counterpart, speakerLabel: "参会人 B", offsetSeconds: 34, text: "老张这边负责 iOS 端埋点验收，周五前给报告。")
        ]

        XCTAssertEqual(segments[0].speakerLabel, "我")
        XCTAssertEqual(segments[1].speakerLabel, "参会人 A")
        XCTAssertEqual(segments[2].speakerLabel, "参会人 B")

        let transcriptMD = MeetingTranscriptSerializer.renderMarkdown(record: record, segments: segments)
        XCTAssertTrue(transcriptMD.contains("- **[00:05] [我]**: 大家好，今天对齐一下多端发布分工。"))
        XCTAssertTrue(transcriptMD.contains("- **[00:18] [参会人 A]**: 我是李明，支付网关这周我来切灰度。"))
        XCTAssertTrue(transcriptMD.contains("- **[00:34] [参会人 B]**: 老张这边负责 iOS 端埋点验收，周五前给报告。"))

        // Verify MeetingRecorder preserves custom speakerLabel when flushing incrementally.
        let tempDir = try makeTempDirectory()
        let recorder = MeetingRecorder(meetingsBaseDirectory: tempDir)
        let (_, layout) = try recorder.prepareSession(
            title: "多端联调例会",
            startedAt: baseNow,
            meetingID: record.id
        )
        for seg in segments {
            recorder.appendFinalizedSegment(seg, now: baseNow.addingTimeInterval(seg.offsetSeconds))
        }
        let flushedMD = try String(contentsOf: layout.transcriptFileURL, encoding: .utf8)
        XCTAssertTrue(flushedMD.contains("- **[00:18] [参会人 A]**: 我是李明，支付网关这周我来切灰度。"))
        XCTAssertTrue(flushedMD.contains("- **[00:34] [参会人 B]**: 老张这边负责 iOS 端埋点验收，周五前给报告。"))

        // Verify legacy TranscriptSegment JSON without speakerLabel decodes safely.
        let legacyJSON = """
        {"id":"\(UUID().uuidString)","speaker":"[对方]","offsetSeconds":12,"text":"旧格式兼容"}
        """
        let decodedLegacy = try JSONDecoder().decode(TranscriptSegment.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.speakerLabel, "对方")
        XCTAssertEqual(decodedLegacy.markdownLine, "- **[00:12] [对方]**: 旧格式兼容")

        // Verify MeetingSummarizerPrompt includes knownPeopleContext & multi-speaker instructions.
        let prompt = MeetingSummarizerPrompt.buildPrompt(
            segments: segments,
            meetingTitle: "多端联调例会",
            startedAt: baseNow,
            knownPeopleContext: "- 李明：支付网关负责人\n- 老张：客户端架构师"
        )
        XCTAssertTrue(prompt.contains("## 参会人与角色"))
        XCTAssertTrue(prompt.contains("已知通讯录与团队人物上下文"))
        XCTAssertTrue(prompt.contains("李明：支付网关负责人"))
        XCTAssertTrue(prompt.contains("[参会人 A]"))
        XCTAssertTrue(prompt.contains("[参会人 B]"))
        XCTAssertTrue(prompt.contains("assignee"))

        // Verify multi-person <capi_todos> (with assignee / assigneeName) and people-role <capi_memories>.
        let llmOutput = """
        ## 参会人与角色
        - [我]：会议主持人，负责整体发布协调
        - 李明（参会人 A）：支付网关负责人
        - 老张（参会人 B）：iOS 端验收负责人

        ## 核心结论
        本周完成支付灰度切换与 iOS 端埋点验收。

        ## 关键讨论
        - 李明确认本周切换支付网关灰度
        - 老张确认周五前输出 iOS 埋点验收报告

        ## 待办与跟进
        - [我] 汇总发布清单
        - [李明] 完成支付网关灰度切换
        - [老张] 输出 iOS 埋点验收报告

        <capi_todos>
        [
          {
            "title": "汇总发布清单",
            "owner": "me",
            "assignee": "我",
            "dueISO8601": "2026-12-04T12:00:00+08:00"
          },
          {
            "title": "完成支付网关灰度切换",
            "owner": "counterpart",
            "assignee": "李明",
            "dueISO8601": "2026-12-05T18:00:00+08:00",
            "sourceQuote": "我是李明，支付网关这周我来切灰度。"
          },
          {
            "title": "输出 iOS 埋点验收报告",
            "assigneeName": "老张",
            "dueISO8601": "2026-12-05T18:00:00+08:00",
            "sourceQuote": "老张这边负责 iOS 端埋点验收，周五前给报告。"
          }
        ]
        </capi_todos>

        <capi_memories>
        [
          {
            "kind": "fact",
            "title": "团队分工：李明负责支付网关",
            "content": "李明（参会人 A）负责支付网关研发与灰度发布切换。",
            "tags": ["people", "payment", "role"]
          },
          {
            "kind": "fact",
            "title": "团队分工：老张负责 iOS 端埋点验收",
            "content": "老张（参会人 B）负责 iOS 客户端架构与埋点验收工作。",
            "tags": ["people", "ios", "role"]
          }
        ]
        </capi_memories>
        """

        let parsed = MeetingSummarizerPrompt.parseSummaryOutput(
            llmOutput,
            defaultNow: baseNow,
            meetingID: record.id
        )
        XCTAssertTrue(parsed.summaryMarkdown.contains("## 参会人与角色"))
        XCTAssertFalse(parsed.summaryMarkdown.contains("<capi_todos>"))
        XCTAssertFalse(parsed.summaryMarkdown.contains("<capi_memories>"))

        XCTAssertEqual(parsed.todos.count, 3)
        XCTAssertEqual(parsed.todos[0].owner, .me)
        XCTAssertEqual(parsed.todos[0].assigneeName, "我")
        XCTAssertEqual(parsed.todos[0].displayAssignee, "我")

        XCTAssertEqual(parsed.todos[1].owner, .counterpart)
        XCTAssertEqual(parsed.todos[1].assigneeName, "李明")
        XCTAssertEqual(parsed.todos[1].displayAssignee, "李明")

        XCTAssertEqual(parsed.todos[2].owner, .counterpart)
        XCTAssertEqual(parsed.todos[2].assigneeName, "老张")
        XCTAssertEqual(parsed.todos[2].displayAssignee, "老张")

        XCTAssertEqual(parsed.memoryNotes.count, 2)
        XCTAssertEqual(parsed.memoryNotes[0].kind, .fact)
        XCTAssertTrue(parsed.memoryNotes[0].content.contains("李明"))
        XCTAssertTrue(parsed.memoryNotes[1].content.contains("老张"))

        // Verify TodoStore persists assigneeName and mirrors [我] / [李明] / [老张] / [参会人 B] into todos.md.
        let todoDir = try makeTempDirectory()
        let todoStore = TodoStore(directoryURL: todoDir)
        todoStore.addAll(parsed.todos)
        todoStore.add(
            title: "跟进接口文档修订",
            owner: .counterpart,
            assigneeName: "参会人 B",
            createdAt: baseNow
        )

        let todosMD = try String(contentsOf: todoStore.markdownFileURL, encoding: .utf8)
        XCTAssertTrue(todosMD.contains("- [ ] [我] 汇总发布清单"))
        XCTAssertTrue(todosMD.contains("- [ ] [李明] 完成支付网关灰度切换"))
        XCTAssertTrue(todosMD.contains("- [ ] [老张] 输出 iOS 埋点验收报告"))
        XCTAssertTrue(todosMD.contains("- [ ] [参会人 B] 跟进接口文档修订"))

        let reloadedStore = TodoStore(directoryURL: todoDir)
        XCTAssertEqual(reloadedStore.items, todoStore.items)
    }

    // MARK: - Empty Transcript Fix, Audio Peak & Mono16k Buffer Tests

    func testMeasureAudioPeakDecibelsDistinguishesSilentAndAudibleWavAndM4A() throws {
        let tempDir = try makeTempDirectory()
        let pcmFormat16k = try XCTUnwrap(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)
        )

        // 1) Missing file returns nil.
        let missingURL = tempDir.appendingPathComponent("does-not-exist.m4a")
        XCTAssertNil(MeetingRecorder.measureAudioPeakDecibels(at: missingURL))

        // 2) Silent .wav returns finite value well below -48 dBFS.
        let silentWavURL = tempDir.appendingPathComponent("silent.wav")
        try writeMonoWavFile(at: silentWavURL, format: pcmFormat16k, samples: [Float](repeating: 0, count: 16_000))
        let silentWavPeak = try XCTUnwrap(MeetingRecorder.measureAudioPeakDecibels(at: silentWavURL))
        XCTAssertTrue(silentWavPeak.isFinite)
        XCTAssertLessThanOrEqual(silentWavPeak, MeetingPostProcessor.audibleSpeechPeakThresholdDecibels)

        // 3) Audible .wav (~0.5 amplitude -> ~-6.02 dBFS) returns accurate dBFS > -48 dBFS.
        let audibleWavURL = tempDir.appendingPathComponent("audible.wav")
        let audibleSamples = makeHarmonicSignal(sampleRate: 16_000, frameCount: 16_000, harmonics: [(440.0, 0.5)])
        try writeMonoWavFile(at: audibleWavURL, format: pcmFormat16k, samples: audibleSamples)
        let audibleWavPeak = try XCTUnwrap(MeetingRecorder.measureAudioPeakDecibels(at: audibleWavURL))
        XCTAssertGreaterThan(audibleWavPeak, MeetingPostProcessor.audibleSpeechPeakThresholdDecibels)
        XCTAssertEqual(audibleWavPeak, -6.02, accuracy: 0.35)

        // 4) Silent .m4a written via DualStreamAudioMixer returns peak well below -48 dBFS.
        let silentM4AURL = tempDir.appendingPathComponent("silent.m4a")
        let silentMixer = try DualStreamAudioMixer(outputFileURL: silentM4AURL, micInputFormat: pcmFormat16k)
        silentMixer.processMicSamples([Float](repeating: 0, count: 16_000))
        silentMixer.close()
        let silentM4APeak = try XCTUnwrap(MeetingRecorder.measureAudioPeakDecibels(at: silentM4AURL))
        XCTAssertTrue(silentM4APeak.isFinite)
        XCTAssertLessThan(silentM4APeak, MeetingPostProcessor.audibleSpeechPeakThresholdDecibels)

        // 5) Audible .m4a written via DualStreamAudioMixer returns peak clearly > -48 dBFS.
        let audibleM4AURL = tempDir.appendingPathComponent("audible.m4a")
        let audibleMixer = try DualStreamAudioMixer(outputFileURL: audibleM4AURL, micInputFormat: pcmFormat16k)
        audibleMixer.processMicSamples(audibleSamples)
        audibleMixer.close()
        let audibleM4APeak = try XCTUnwrap(MeetingRecorder.measureAudioPeakDecibels(at: audibleM4AURL))
        XCTAssertGreaterThan(audibleM4APeak, -15.0)
        XCTAssertGreaterThan(audibleM4APeak, MeetingPostProcessor.audibleSpeechPeakThresholdDecibels)
    }

    func testMono16kPCMBufferHelperFormatAndInterleavedSystemAudioConversion() throws {
        // Empty input returns nil safely.
        XCTAssertNil(DualStreamAudioMixer.makeMono16kPCMBuffer(from: []))

        // Direct mono samples produce clean 16 kHz mono non-interleaved Float32 PCM buffer.
        let samples: [Float] = [0.1, -0.25, 0.5, -0.75, 0.2]
        let directBuffer = try XCTUnwrap(DualStreamAudioMixer.makeMono16kPCMBuffer(from: samples))
        XCTAssertEqual(directBuffer.format.sampleRate, 16_000, accuracy: 0.01)
        XCTAssertEqual(directBuffer.format.channelCount, 1)
        XCTAssertEqual(directBuffer.format.commonFormat, .pcmFormatFloat32)
        XCTAssertFalse(directBuffer.format.isInterleaved)
        XCTAssertEqual(Int(directBuffer.frameLength), samples.count)

        let channelPtr = try XCTUnwrap(directBuffer.floatChannelData?[0])
        for i in 0..<samples.count {
            XCTAssertEqual(channelPtr[i], samples[i], accuracy: 1e-6)
        }

        // Interleaved stereo 48 kHz buffer (CoreAudio Process Tap style) converted via DualStreamAudioMixer
        // into clean 16 kHz mono non-interleaved Speech buffer retains signal energy.
        let tempDir = try makeTempDirectory()
        let outputURL = tempDir.appendingPathComponent("interleaved-tap.m4a")
        let mixer = try DualStreamAudioMixer(outputFileURL: outputURL)
        defer { mixer.close() }

        let interleaved48kStereo = try XCTUnwrap(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true)
        )
        let frameCount = 4_800
        let tapBuffer = try XCTUnwrap(
            AVAudioPCMBuffer(pcmFormat: interleaved48kStereo, frameCapacity: AVAudioFrameCount(frameCount))
        )
        tapBuffer.frameLength = AVAudioFrameCount(frameCount)
        let audioBuffer = tapBuffer.mutableAudioBufferList.pointee.mBuffers
        let rawFloats = try XCTUnwrap(audioBuffer.mData?.assumingMemoryBound(to: Float.self))
        let twoPi = 2.0 * Double.pi
        for frame in 0..<frameCount {
            let t = Double(frame) / 48_000.0
            let sample = 0.6 * Float(sin(twoPi * 600.0 * t))
            rawFloats[frame * 2] = sample
            rawFloats[frame * 2 + 1] = sample
        }

        let mono16k = mixer.pushSystemBuffer(tapBuffer)
        XCTAssertFalse(mono16k.isEmpty)

        let speechBuffer = try XCTUnwrap(DualStreamAudioMixer.makeMono16kPCMBuffer(from: mono16k))
        XCTAssertEqual(speechBuffer.format.sampleRate, 16_000, accuracy: 0.01)
        XCTAssertEqual(speechBuffer.format.channelCount, 1)
        XCTAssertEqual(speechBuffer.format.commonFormat, .pcmFormatFloat32)
        XCTAssertFalse(speechBuffer.format.isInterleaved)
        XCTAssertEqual(Int(speechBuffer.frameLength), mono16k.count)
        XCTAssertGreaterThan(computeRMS(mono16k), 0.15)
    }

    func testEmptyTranscriptGuardSkipsSummaryVaultAndFootprintsAcrossAllDiagnosisCases() throws {
        let tempDir = try makeTempDirectory()
        let vault = FileMemoryVault(rootURL: tempDir)
        let timeline = PersonalTimelineStore(fileURL: tempDir.appendingPathComponent("timeline.json"))
        let startedAt = ISO8601DateFormatter().date(from: "2026-12-03T14:00:00Z")!
        let endedAt = startedAt.addingTimeInterval(3742) // 62m 22s

        // Verify offline rescue gating rules.
        XCTAssertTrue(
            MeetingPostProcessor.shouldAttemptOfflineRescue(
                segments: [],
                hasAudioFile: true,
                speechAuthorized: true,
                peakDecibels: -12.0
            )
        )
        XCTAssertFalse(
            MeetingPostProcessor.shouldAttemptOfflineRescue(
                segments: [],
                hasAudioFile: true,
                speechAuthorized: false,
                peakDecibels: -12.0
            )
        )
        XCTAssertFalse(
            MeetingPostProcessor.shouldAttemptOfflineRescue(
                segments: [],
                hasAudioFile: true,
                speechAuthorized: true,
                peakDecibels: -62.0
            )
        )
        XCTAssertFalse(
            MeetingPostProcessor.shouldAttemptOfflineRescue(
                segments: [TranscriptSegment(speaker: .me, offsetSeconds: 1, text: "已有转写")],
                hasAudioFile: true,
                speechAuthorized: true,
                peakDecibels: -12.0
            )
        )

        // Helper to prepare a meeting directory with a real non-empty .m4a file.
        func makeMeeting(id: String, title: String) throws -> (MeetingRecord, MeetingDirectoryLayout) {
            let layout = MeetingDirectoryLayout(baseDirectory: vault.meetingsDirectoryURL, meetingID: id)
            try FileManager.default.createDirectory(at: layout.directoryURL, withIntermediateDirectories: true)
            let mixer = try DualStreamAudioMixer(outputFileURL: layout.audioFileURL)
            mixer.processMicSamples(makeHarmonicSignal(sampleRate: 16_000, frameCount: 8_000, harmonics: [(440.0, 0.5)]))
            mixer.close()
            let record = MeetingRecord(
                id: id,
                title: title,
                startedAt: startedAt,
                durationSeconds: endedAt.timeIntervalSince(startedAt),
                hasAudioFile: true
            )
            return (record, layout)
        }

        // Case 1: Speech TCC permission denied -> specific permission guidance, audio preserved, no summary/vault/footprints.
        let (rec1, layout1) = try makeMeeting(id: "2026-12-03-2208-no-speech-perm", title: "会议记录 22:08")
        let outcome1 = MeetingPostProcessor.recordEmptyTranscriptDiagnostic(
            record: rec1,
            layout: layout1,
            endedAt: endedAt,
            speechAuthorized: false,
            peakDecibels: -0.4,
            recorderError: nil,
            timeline: timeline,
            now: endedAt
        )
        XCTAssertEqual(outcome1.reason, .speechPermissionDenied)
        XCTAssertFalse(FileManager.default.fileExists(atPath: layout1.summaryFileURL.path))
        XCTAssertEqual(outcome1.timelineEntry.kind, .systemNotice)
        XCTAssertTrue(outcome1.timelineEntry.memoryFootprints.isEmpty)
        XCTAssertEqual(outcome1.timelineEntry.sourceFilePath, layout1.audioFileURL.path)
        XCTAssertTrue(outcome1.timelineEntry.text.contains("语音识别"))
        XCTAssertTrue(outcome1.timelineEntry.text.contains("系统设置 → 隐私与安全性 → 语音识别"))
        XCTAssertTrue(outcome1.timelineEntry.text.contains(layout1.audioFileURL.path))
        XCTAssertTrue(outcome1.timelineEntry.text.contains("1:02:22"))

        // Case 2: Speech authorized + audible audio (> -48 dBFS), but recognition failed -> reports peak & error detail.
        let (rec2, layout2) = try makeMeeting(id: "2026-12-03-2210-stt-failed", title: "架构评审")
        let outcome2 = MeetingPostProcessor.recordEmptyTranscriptDiagnostic(
            record: rec2,
            layout: layout2,
            endedAt: endedAt,
            speechAuthorized: true,
            peakDecibels: -6.5,
            recorderError: "离线语音识别失败（Code 1101）",
            timeline: timeline,
            now: endedAt.addingTimeInterval(1)
        )
        XCTAssertEqual(
            outcome2.reason,
            .audioDetectedButTranscriptionFailed(peakDecibels: -6.5, errorDetail: "离线语音识别失败（Code 1101）")
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: layout2.summaryFileURL.path))
        XCTAssertTrue(outcome2.timelineEntry.memoryFootprints.isEmpty)
        XCTAssertEqual(outcome2.timelineEntry.sourceFilePath, layout2.audioFileURL.path)
        XCTAssertTrue(outcome2.timelineEntry.text.contains("-6.5 dBFS"))
        XCTAssertTrue(outcome2.timelineEntry.text.contains("Code 1101"))

        // Case 3: Speech authorized + silent recording (<= -48 dBFS) -> reports low audio energy / silence.
        let (rec3, layout3) = try makeMeeting(id: "2026-12-03-2215-silent", title: "静音测试")
        let outcome3 = MeetingPostProcessor.recordEmptyTranscriptDiagnostic(
            record: rec3,
            layout: layout3,
            endedAt: endedAt,
            speechAuthorized: true,
            peakDecibels: -92.0,
            recorderError: nil,
            timeline: timeline,
            now: endedAt.addingTimeInterval(2)
        )
        XCTAssertEqual(outcome3.reason, .noAudibleSpeech(peakDecibels: -92.0))
        XCTAssertFalse(FileManager.default.fileExists(atPath: layout3.summaryFileURL.path))
        XCTAssertTrue(outcome3.timelineEntry.memoryFootprints.isEmpty)
        XCTAssertEqual(outcome3.timelineEntry.sourceFilePath, layout3.audioFileURL.path)
        XCTAssertTrue(outcome3.timelineEntry.text.contains("音频能量过低"))
        XCTAssertTrue(outcome3.timelineEntry.text.contains("-92.0 dBFS"))

        // Verify FileMemoryVault was NEVER polluted and sliding LLM context excludes these diagnostic notices.
        XCTAssertTrue(vault.listDocuments(tier: .meetingSummary).isEmpty)
        XCTAssertTrue(vault.listDocuments(tier: .episode).isEmpty)
        XCTAssertTrue(vault.listDocuments(tier: .fact).isEmpty)
        XCTAssertEqual(timeline.entries.count, 3)
        XCTAssertTrue(timeline.entries.allSatisfy { $0.memoryFootprints.isEmpty })
        XCTAssertTrue(timeline.buildRecentConversationContext().isEmpty)
    }

    // MARK: - Synthetic Audio Test Helpers

    private func writeMonoWavFile(at url: URL, format: AVAudioFormat, samples: [Float]) throws {
        let wavSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let file = try AVAudioFile(
            forWriting: url,
            settings: wavSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        let buffer = try XCTUnwrap(DualStreamAudioMixer.makeMono16kPCMBuffer(from: samples))
        try file.write(from: buffer)
    }

    private func makeHarmonicSignal(
        sampleRate: Double,
        frameCount: Int,
        harmonics: [(frequencyHz: Double, amplitude: Float)],
        startSampleIndex: Int = 0
    ) -> [Float] {
        var samples = [Float](repeating: 0, count: frameCount)
        let twoPi = 2.0 * Double.pi
        for i in 0..<frameCount {
            let t = Double(startSampleIndex + i) / sampleRate
            var value: Float = 0
            for (freq, amp) in harmonics where freq > 0 && amp != 0 {
                value += amp * Float(sin(twoPi * freq * t))
            }
            samples[i] = value
        }
        return samples
    }

    private func makeMonoSineBuffer(
        format: AVAudioFormat,
        frameCount: Int,
        frequencyHz: Double,
        amplitude: Float,
        startSampleIndex: Int = 0
    ) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))!
        buffer.frameLength = AVAudioFrameCount(frameCount)
        if let channel = buffer.floatChannelData?[0] {
            let twoPi = 2.0 * Double.pi
            for i in 0..<frameCount {
                if frequencyHz > 0 && amplitude > 0 {
                    let t = Double(startSampleIndex + i) / format.sampleRate
                    channel[i] = amplitude * Float(sin(twoPi * frequencyHz * t))
                } else {
                    channel[i] = 0
                }
            }
        }
        return buffer
    }

    private func makeStereoSineBuffer(
        format: AVAudioFormat,
        frameCount: Int,
        frequencyHz: Double,
        amplitude: Float,
        startSampleIndex: Int = 0
    ) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))!
        buffer.frameLength = AVAudioFrameCount(frameCount)
        if let channels = buffer.floatChannelData {
            let twoPi = 2.0 * Double.pi
            for i in 0..<frameCount {
                let t = Double(startSampleIndex + i) / format.sampleRate
                let sample = amplitude * Float(sin(twoPi * frequencyHz * t))
                channels[0][i] = sample
                if format.channelCount > 1 {
                    channels[1][i] = sample
                }
            }
        }
        return buffer
    }

    private func readMonoFloatSamples(from url: URL) throws -> [Float] {
        let audioFile = try AVAudioFile(forReading: url)
        let totalFrames = AVAudioFrameCount(max(0, audioFile.length))
        guard totalFrames > 0 else { return [] }

        let readFormat = try XCTUnwrap(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: audioFile.processingFormat.sampleRate,
                channels: 1,
                interleaved: false
            )
        )
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: readFormat, frameCapacity: totalFrames))
        try audioFile.read(into: buffer)
        guard let ptr = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return [] }
        return Array(UnsafeBufferPointer(start: ptr, count: Int(buffer.frameLength)))
    }

    private func computeRMS(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        return rms
    }

    /// Computes normalized Goertzel spectral magnitude at `targetHz` for deterministic frequency verification.
    private func goertzelMagnitude(samples: [Float], sampleRate: Double, targetHz: Double) -> Double {
        guard !samples.isEmpty else { return 0 }
        let n = samples.count
        let omega = 2.0 * Double.pi * targetHz / sampleRate
        let coeff = 2.0 * cos(omega)
        var sPrev: Double = 0
        var sPrev2: Double = 0
        for sample in samples {
            let s = Double(sample) + coeff * sPrev - sPrev2
            sPrev2 = sPrev
            sPrev = s
        }
        let power = sPrev2 * sPrev2 + sPrev * sPrev - coeff * sPrev * sPrev2
        return sqrt(max(0, power)) / Double(n)
    }

    @MainActor
    func testPrepareSessionSameMinuteGeneratesUniqueDirectories() throws {
        let dir = try makeTempDirectory()
        let recorder = MeetingRecorder(meetingsBaseDirectory: dir)
        let startedAt = Date(timeIntervalSince1970: 1_796_454_175) // 15:02:55 UTC-relative

        let first = try recorder.prepareSession(title: "会议记录 15:02", startedAt: startedAt)
        let second = try recorder.prepareSession(title: "会议记录 15:02", startedAt: startedAt)

        XCTAssertNotEqual(first.record.id, second.record.id)
        XCTAssertEqual(second.record.id, "\(first.record.id)-2")
        XCTAssertNotEqual(first.layout.directoryURL, second.layout.directoryURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.layout.metadataFileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.layout.metadataFileURL.path))
    }
}
