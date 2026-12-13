import Foundation
import XCTest
@testable import CapiCore

/// A harness session the test drives by hand: it records what the channel sends and reports what the test emits.
final class FakeChannelSession: ChannelHarnessSession, @unchecked Sendable {
    let spec: ChannelSessionSpec
    let events: AsyncStream<ChannelHarnessEvent>
    private let continuation: AsyncStream<ChannelHarnessEvent>.Continuation
    private let lock = NSLock()
    private var _sent: [String] = []
    private var _closed = false

    init(spec: ChannelSessionSpec) {
        self.spec = spec
        (events, continuation) = AsyncStream.makeStream(of: ChannelHarnessEvent.self)
    }

    var sent: [String] { lock.withLock { _sent } }
    var closed: Bool { lock.withLock { _closed } }

    func send(_ text: String) throws {
        lock.withLock { _sent.append(text) }
    }

    func close() {
        let first = lock.withLock { () -> Bool in
            defer { _closed = true }
            return !_closed
        }
        if first {
            continuation.yield(.exited(status: 15))
            continuation.finish()
        }
    }

    func emit(_ event: ChannelHarnessEvent) {
        continuation.yield(event)
    }

    func finishTurn(_ text: String, failed: Bool = false, inputPending: Bool = false) {
        emit(.turnEnded(text: text, failed: failed, inputPending: inputPending))
    }
}

/// Every session a channel started, in order.
final class FakeSessionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var _sessions: [FakeChannelSession] = []

    var sessions: [FakeChannelSession] { lock.withLock { _sessions } }
    var speakers: [FakeChannelSession] { sessions.filter { $0.spec.role == .speaker } }
    var workers: [FakeChannelSession] { sessions.filter { $0.spec.role == .worker } }

    lazy var factory: ChannelSessionFactory = { [unowned self] spec in
        let session = FakeChannelSession(spec: spec)
        self.lock.withLock { self._sessions.append(session) }
        return session
    }
}

final class ChannelHostTests: XCTestCase {
    private var root: URL!
    private var registry: FakeSessionRegistry!
    private var store: ChannelStore!
    private var host: ChannelHost!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("kooro-channel-\(UUID().uuidString)")
        registry = FakeSessionRegistry()
        store = ChannelStore()
        host = ChannelHost(store: store, workRoot: root, makeSession: registry.factory)
        await host.start()
    }

    override func tearDown() async throws {
        await host.shutdown()
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func waitFor(
        _ what: String,
        timeout: TimeInterval = 5,
        _ condition: @escaping () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTFail("timed out waiting for \(what)")
        throw CancellationError()
    }

    private var speaker: FakeChannelSession { registry.speakers.last! }

    /// The person says something and the speaker's next round input arrives.
    private func say(_ text: String) async throws {
        let before = speaker.sent.count
        await host.say(text)
        try await waitFor("speaker round") { self.speaker.sent.count > before }
    }

    private func agentMessages() async -> [String] {
        await store.snapshot().messages.filter { $0.author == .agent }.map(\.text)
    }

    private func task(_ id: String) async -> ChannelTask? {
        await store.task(id)
    }

    /// Speaker dispatches one task and its worker starts.
    private func dispatchOne(title: String = "查本周会议的待办") async throws -> FakeChannelSession {
        try await say("帮我\(title)")
        speaker.finishTurn("""
        好，我同时开始查。
        <kooro_channel>[{"op":"dispatch","kind":"task","title":"\(title)","brief":"用户要\(title)"}]</kooro_channel>
        """)
        try await waitFor("worker started") { self.registry.workers.count == 1 && !self.registry.workers[0].sent.isEmpty }
        return registry.workers[0]
    }

    // MARK: Speaker

    func testSpeakerRepliesAndDispatchesWithoutWaitingForTheWork() async throws {
        let worker = try await dispatchOne()

        let replies = await agentMessages()
        XCTAssertEqual(replies, ["好，我同时开始查。"])
        let t1 = await task("t1")
        XCTAssertEqual(t1?.state, .doing)
        XCTAssertEqual(t1?.round, 1)
        XCTAssertTrue(worker.sent[0].contains("用户要查本周会议的待办"))
        XCTAssertEqual(worker.spec.workingDirectory.lastPathComponent, "t1")
        let speaking = await store.snapshot().speaking
        XCTAssertFalse(speaking)
    }

    func testRoundInputCarriesEveryTaskAsItStandsNow() async throws {
        let worker = try await dispatchOne()
        worker.emit(.toolUse(name: "Read", summary: "a.md"))
        worker.emit(.toolUse(name: "Read", summary: "b.md"))
        try await waitFor("steps merged") { await self.task("t1")?.steps == ["读文件 ×2"] }

        try await say("到哪了？")
        let input = speaker.sent.last!
        XCTAssertTrue(input.contains("到哪了？"))
        XCTAssertTrue(input.contains("t1 · 任务 · 在做 · 查本周会议的待办 · 第1轮 · 最近：读文件 ×2"))
    }

    func testReplyIsNotSentWhenThePersonSpokeAgainDuringTheRound() async throws {
        try await say("明天下午有空吗")
        await host.say("算了，改问后天")
        speaker.finishTurn("明天下午有空。")

        try await waitFor("second round") { self.speaker.sent.count == 2 }
        let replies = await agentMessages()
        XCTAssertEqual(replies, [])
        let second = speaker.sent[1]
        XCTAssertTrue(second.contains("上一轮的输出没有执行"))
        XCTAssertTrue(second.contains("明天下午有空吗"))
        XCTAssertTrue(second.contains("算了，改问后天"))

        speaker.finishTurn("后天下午有空。")
        try await waitFor("reply") { await self.agentMessages() == ["后天下午有空。"] }
        let answered = await store.snapshot().answeredSeq
        let last = await store.lastUserSeq()
        XCTAssertEqual(answered, last)
    }

    // MARK: Workers

    func testWorkerResultSettlesTheTaskAndEndsItsSession() async throws {
        let worker = try await dispatchOne()
        worker.emit(.started(sessionID: "s-1"))
        worker.finishTurn("本周有 3 条待办。")

        try await waitFor("done") { await self.task("t1")?.state == .done }
        let t1 = await task("t1")
        XCTAssertEqual(t1?.result, "本周有 3 条待办。")
        XCTAssertEqual(t1?.harnessSessionID, "s-1")
        let last = await store.snapshot().messages.last
        XCTAssertEqual(last?.text, "本周有 3 条待办。")
        XCTAssertEqual(last?.taskID, "t1")
        XCTAssertTrue(worker.closed)
    }

    func testAdditionReachesTheRunningWorkerInsteadOfOpeningAnotherTask() async throws {
        let worker = try await dispatchOne()

        try await say("只要我自己的")
        XCTAssertTrue(speaker.sent.last!.contains("t1 · 任务 · 在做"))
        speaker.finishTurn("""
        好，我转给正在查的那件。
        <kooro_channel>[{"op":"send","task":"t1","text":"只要用户自己的待办"}]</kooro_channel>
        """)
        try await waitFor("addition delivered") { worker.sent.count == 2 }
        XCTAssertEqual(worker.sent[1], "用户补充：只要用户自己的待办")
        XCTAssertEqual(registry.workers.count, 1)

        // The turn that ended before taking the addition is not the end of the work.
        worker.finishTurn("本周有 3 条待办。", inputPending: true)
        try await Task.sleep(nanoseconds: 50_000_000)
        let stillDoing = await task("t1")?.state
        XCTAssertEqual(stillDoing, .doing)

        worker.finishTurn("你自己的待办有 1 条。")
        try await waitFor("done") { await self.task("t1")?.state == .done }
        let result = await task("t1")?.result
        XCTAssertEqual(result, "你自己的待办有 1 条。")
    }

    func testStopEndsTheWorkerAndLaterReportsAreIgnored() async throws {
        let worker = try await dispatchOne()

        try await say("停一下")
        speaker.finishTurn("""
        好，停了。
        <kooro_channel>[{"op":"stop","task":"t1"}]</kooro_channel>
        """)
        try await waitFor("stopped") { await self.task("t1")?.state == .stopped }
        XCTAssertTrue(worker.closed)

        worker.finishTurn("迟到的结果")
        try await Task.sleep(nanoseconds: 50_000_000)
        let t1 = await task("t1")
        XCTAssertEqual(t1?.state, .stopped)
        XCTAssertNil(t1?.result)
    }

    func testQuestionWaitsAndTheAnswerContinuesTheSameSession() async throws {
        let worker = try await dispatchOne()
        worker.finishTurn("""
        找到两种整理方式。
        <kooro_ask>{"question":"按项目分还是按日期分？","options":["按项目","按日期"]}</kooro_ask>
        """)
        try await waitFor("waiting") { await self.task("t1")?.state == .waiting }
        let waiting = await task("t1")
        XCTAssertEqual(waiting?.question, ChannelQuestion(text: "按项目分还是按日期分？", options: ["按项目", "按日期"]))
        XCTAssertFalse(worker.closed)
        let asked = await store.snapshot().messages.last?.text
        XCTAssertEqual(asked, "找到两种整理方式。\n\n按项目分还是按日期分？\n· 按项目\n· 按日期")

        try await say("按项目")
        XCTAssertTrue(speaker.sent.last!.contains("t1 · 任务 · 等你"))
        speaker.finishTurn("""
        好。
        <kooro_channel>[{"op":"send","task":"t1","text":"按项目分"}]</kooro_channel>
        """)
        try await waitFor("answer delivered") { worker.sent.count == 2 }
        XCTAssertEqual(worker.sent[1], "用户回复：按项目分")
        let resumed = await task("t1")
        XCTAssertEqual(resumed?.state, .doing)
        XCTAssertEqual(resumed?.round, 2)
        XCTAssertNil(resumed?.question)

        worker.finishTurn("按项目整理好了。")
        try await waitFor("done") { await self.task("t1")?.state == .done }
        XCTAssertEqual(registry.workers.count, 1)
    }

    func testFollowUpOnAnEndedTaskOpensTheNextRoundInTheSameConversation() async throws {
        let worker = try await dispatchOne()
        worker.emit(.started(sessionID: "s-1"))
        worker.emit(.toolUse(name: "Grep", summary: "TODO"))
        worker.finishTurn("本周有 3 条待办。")
        try await waitFor("done") { await self.task("t1")?.state == .done }

        try await say("再按优先级排一下")
        speaker.finishTurn("""
        好。
        <kooro_channel>[{"op":"send","task":"t1","text":"按优先级排序"}]</kooro_channel>
        """)
        try await waitFor("second worker") { self.registry.workers.count == 2 && !self.registry.workers[1].sent.isEmpty }
        let next = registry.workers[1]
        XCTAssertEqual(next.spec.resumeSessionID, "s-1")
        XCTAssertTrue(next.sent[0].contains("接着做（t1，第2轮）"))
        XCTAssertTrue(next.sent[0].contains("上一轮的结果：本周有 3 条待办。"))
        XCTAssertTrue(next.sent[0].contains("用户这次说：按优先级排序"))
        let t1 = await task("t1")
        XCTAssertEqual(t1?.state, .doing)
        XCTAssertNil(t1?.result)
    }

    func testWorkerThatExitsMidTurnFailsItsTask() async throws {
        let worker = try await dispatchOne()
        worker.close()
        try await waitFor("failed") { await self.task("t1")?.state == .failed }
        let last = await store.snapshot().messages.last
        XCTAssertEqual(last?.taskID, "t1")
        XCTAssertTrue(last?.text.hasPrefix("「查本周会议的待办」没做成") == true)
    }

    // MARK: Store

    func testReopenedChannelShowsRunningTasksAsStopped() async throws {
        let file = root.appendingPathComponent("channel.json")
        let saved = ChannelStore(fileURL: file)
        await saved.append(.user, "帮我查")
        _ = await saved.createTask(kind: .task, title: "查", brief: "查", sourceSeq: 1)

        let reopened = ChannelStore(fileURL: file)
        let snapshot = await reopened.snapshot()
        XCTAssertEqual(snapshot.messages.map(\.text), ["帮我查"])
        XCTAssertEqual(snapshot.tasks.first?.state, .stopped)
    }

    // MARK: Protocol

    func testSpeakerOutputSplitsReplyFromOperations() {
        let output = ChannelProtocol.parseSpeakerOutput("""
        好的，我同时开始。
        <kooro_channel>[{"op":"dispatch","kind":"answer","title":"查天气","brief":"明天台北"},{"op":"stop","task":"t2"},{"op":"unknown"}]</kooro_channel>
        """)
        XCTAssertEqual(output.reply, "好的，我同时开始。")
        XCTAssertEqual(output.operations, [
            .dispatch(kind: .answer, title: "查天气", brief: "明天台北"),
            .stop(taskID: "t2")
        ])
        XCTAssertEqual(ChannelProtocol.parseSpeakerOutput("只说话").operations, [])
    }

    func testStepsMergeConsecutiveToolsOfOneKind() {
        var steps: [String] = []
        for tool in ["Read", "Read", "Read", "Bash", "Read"] {
            steps = ChannelProtocol.appendStep(ChannelProtocol.stepCategory(toolName: tool), to: steps)
        }
        XCTAssertEqual(steps, ["读文件 ×3", "跑命令", "读文件"])
    }

    func testSpeakerRunsWithoutToolsAndWorkerKeepsClaudeCodePrompt() {
        let dir = URL(fileURLWithPath: "/tmp")
        let speaker = ClaudeStreamSession.arguments(for: ChannelSessionSpec(role: .speaker, systemPrompt: "S", workingDirectory: dir))
        XCTAssertEqual(Array(speaker.prefix(6)), ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"])
        XCTAssertTrue(speaker.contains("--system-prompt"))
        let tools = speaker.firstIndex(of: "--tools")!
        XCTAssertEqual(speaker[tools + 1], "")

        let worker = ClaudeStreamSession.arguments(for: ChannelSessionSpec(
            role: .worker, systemPrompt: "W", workingDirectory: dir, resumeSessionID: "s-1"
        ))
        XCTAssertTrue(worker.contains("--append-system-prompt"))
        XCTAssertFalse(worker.contains("--tools"))
        XCTAssertEqual(Array(worker.suffix(2)), ["--resume", "s-1"])
    }

    func testMapperReportsWhetherSentInputReachedTheTurn() {
        var mapper = ClaudeStreamMapper()
        func line(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }

        XCTAssertEqual(mapper.map(line: line(["type": "system", "subtype": "init", "session_id": "s-9"])), [.started(sessionID: "s-9")])
        mapper.sent("u1")
        mapper.sent("u2")
        XCTAssertEqual(mapper.map(line: line([
            "type": "assistant",
            "user_message_uuids": ["u1"],
            "message": ["content": [["type": "tool_use", "name": "Read", "input": ["file_path": "/a/b.md"]]]]
        ])), [.toolUse(name: "Read", summary: "/a/b.md")])
        XCTAssertEqual(
            mapper.map(line: line(["type": "result", "subtype": "success", "num_turns": 2, "result": "ok", "is_error": false])),
            [.turnEnded(text: "ok", failed: false, inputPending: true)]
        )
        _ = mapper.map(line: line(["type": "assistant", "user_message_uuid": "u2", "message": ["content": []]]))
        XCTAssertEqual(
            mapper.map(line: line(["type": "result", "subtype": "success", "num_turns": 1, "result": "ok2", "is_error": false])),
            [.turnEnded(text: "ok2", failed: false, inputPending: false)]
        )
        XCTAssertEqual(mapper.map(line: line(["type": "result", "subtype": "success", "num_turns": 0, "result": ""])), [])
    }

    func testMapperWithoutEchoesTreatsEverythingSentAsRead() {
        var mapper = ClaudeStreamMapper()
        mapper.sent("u1")
        let line = try! JSONSerialization.data(withJSONObject: ["type": "result", "subtype": "error_during_execution", "num_turns": 1, "is_error": true, "errors": ["boom"]])
        XCTAssertEqual(mapper.map(line: line), [.turnEnded(text: "boom", failed: true, inputPending: false)])
    }
}
