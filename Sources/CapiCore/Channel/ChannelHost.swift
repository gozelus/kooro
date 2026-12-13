import Foundation

/// Runs a channel: one speaker session that answers within seconds and hands work out, and one worker session per
/// 在办. The person can keep talking while workers run; what they say about a 在办 reaches that worker at its next
/// step. Everything the person sees comes from the `ChannelStore`.
public actor ChannelHost {
    public let store: ChannelStore
    private let makeSession: ChannelSessionFactory
    private let workRoot: URL
    private let modelID: String?
    private let permissionMode: String

    private struct Slot {
        let token = UUID()
        let session: any ChannelHarnessSession
    }

    private struct WorkerSlot {
        let slot: Slot
        /// The round the worker's current turn belongs to; a turn of an older round settles nothing.
        var turnRound: Int
    }

    private var speaker: Slot?
    /// The newest user message the running speaker round covers; nil when no round runs.
    private var speakerRoundThrough: Int?
    /// The last speaker round was not applied because the person spoke again while it ran.
    private var discardedLastRound = false
    private var workers: [String: WorkerSlot] = [:]

    /// `workRoot` holds the speaker's directory and one directory per 在办 its worker runs in.
    public init(
        store: ChannelStore,
        workRoot: URL,
        modelID: String? = nil,
        permissionMode: String = "auto",
        makeSession: @escaping ChannelSessionFactory
    ) {
        self.store = store
        self.workRoot = workRoot
        self.modelID = modelID
        self.permissionMode = permissionMode
        self.makeSession = makeSession
    }

    /// Starts the speaker ahead of the first message, so the first answer does not wait for a cold start.
    public func start() async {
        _ = await speakerSession()
        await openSpeakerRound()
    }

    /// The person says something. It is recorded at once; the speaker takes it in its next round.
    public func say(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await store.append(.user, trimmed)
        await openSpeakerRound()
    }

    /// Ends every session. 在办 that were running read as stopped the next time the channel is opened.
    public func shutdown() {
        speaker?.session.close()
        speaker = nil
        for worker in workers.values {
            worker.slot.session.close()
        }
        workers.removeAll()
    }

    // MARK: Speaker

    private func speakerSession() async -> Slot? {
        if let speaker { return speaker }
        let directory = workRoot.appendingPathComponent("speaker", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let spec = ChannelSessionSpec(
            role: .speaker,
            systemPrompt: ChannelPrompts.speaker,
            workingDirectory: directory,
            modelID: modelID,
            permissionMode: permissionMode
        )
        do {
            let slot = Slot(session: try makeSession(spec))
            speaker = slot
            listen(to: slot) { host, event in await host.handleSpeaker(event, token: slot.token) }
            return slot
        } catch {
            await store.append(.agent, "Kooro 没能启动对话会话：\(error.localizedDescription)")
            return nil
        }
    }

    /// Opens a round when none runs and the person has said something not yet handled.
    private func openSpeakerRound() async {
        guard speakerRoundThrough == nil else { return }
        speakerRoundThrough = 0
        let fresh = await store.unansweredUserMessages()
        guard let last = fresh.last, let slot = await speakerSession() else {
            speakerRoundThrough = nil
            return
        }
        speakerRoundThrough = last.seq
        let input = ChannelProtocol.speakerRoundInput(
            newMessages: fresh,
            ledger: await store.snapshot().ledger,
            previousOutputDiscarded: discardedLastRound
        )
        discardedLastRound = false
        await store.setSpeaking(true)
        do {
            try slot.session.send(input)
        } catch {
            await endSpeaker(slot, notice: "Kooro 的对话会话断开了：\(error.localizedDescription)")
        }
    }

    private func handleSpeaker(_ event: ChannelHarnessEvent, token: UUID) async {
        guard let slot = speaker, slot.token == token else { return }
        switch event {
        case let .turnEnded(text, failed, inputPending):
            guard !inputPending, let through = speakerRoundThrough, through > 0 else { return }
            speakerRoundThrough = nil
            if failed {
                await store.append(.agent, "这一轮没能回答：\(text)")
                await store.markAnswered(through: through)
            } else if await store.lastUserSeq() > through {
                // The person spoke again while this round ran: nothing of it is applied, and the next round sees
                // every message together.
                discardedLastRound = true
            } else {
                await apply(ChannelProtocol.parseSpeakerOutput(text))
                await store.markAnswered(through: through)
            }
            await store.setSpeaking(false)
            await openSpeakerRound()
        case .exited:
            await endSpeaker(slot, notice: speakerRoundThrough == nil ? nil : "Kooro 的对话会话意外结束了，请再说一次。")
        case .started, .toolUse:
            return
        }
    }

    private func endSpeaker(_ slot: Slot, notice: String?) async {
        guard speaker?.token == slot.token else { return }
        slot.session.close()
        speaker = nil
        if let through = speakerRoundThrough, through > 0 {
            await store.markAnswered(through: through)
        }
        speakerRoundThrough = nil
        if let notice {
            await store.append(.agent, notice)
        }
        await store.setSpeaking(false)
    }

    private func apply(_ output: SpeakerOutput) async {
        if !output.reply.isEmpty {
            await store.append(.agent, output.reply)
        }
        for operation in output.operations {
            switch operation {
            case let .dispatch(kind, title, brief):
                let task = await store.createTask(kind: kind, title: title, brief: brief, sourceSeq: await store.lastUserSeq())
                await startWorker(task, firstMessage: ChannelProtocol.workerBrief(task), resume: nil)
            case let .send(taskID, text):
                await send(text, to: taskID)
            case let .stop(taskID):
                await stop(taskID)
            }
        }
    }

    // MARK: Workers

    /// What the person said about a 在办. A running worker takes it at its next step; a waiting one takes it as the
    /// answer; an ended one starts its next round.
    private func send(_ text: String, to taskID: String) async {
        guard let task = await store.task(taskID) else { return }
        switch task.state {
        case .doing:
            if let worker = workers[taskID] {
                do {
                    try worker.slot.session.send(ChannelProtocol.workerAddition(text))
                    await store.updateTask(taskID) { $0.steps = ChannelProtocol.appendStep("收到补充", to: $0.steps) }
                } catch {
                    await workerEnded(taskID, token: worker.slot.token, reason: error.localizedDescription)
                }
            }
        case .waiting:
            guard let next = await store.updateTask(taskID, {
                $0.round += 1
                $0.state = .doing
                $0.steps = ChannelProtocol.appendStep("收到回复", to: $0.steps)
            }) else { return }
            if var worker = workers[taskID] {
                worker.turnRound = next.round
                workers[taskID] = worker
                do {
                    try worker.slot.session.send(ChannelProtocol.workerAnswer(text))
                    await store.updateTask(taskID) { $0.question = nil }
                } catch {
                    await workerEnded(taskID, token: worker.slot.token, reason: error.localizedDescription)
                }
            } else {
                let brief = ChannelProtocol.resumeBrief(next, text: text)
                await store.updateTask(taskID) { $0.question = nil }
                await startWorker(next, firstMessage: brief, resume: next.harnessSessionID)
            }
        case .stopped, .done, .failed:
            guard let next = await store.updateTask(taskID, {
                $0.round += 1
                $0.state = .doing
            }) else { return }
            let brief = ChannelProtocol.resumeBrief(next, text: text)
            await store.updateTask(taskID) {
                $0.result = nil
                $0.question = nil
            }
            await startWorker(next, firstMessage: brief, resume: next.harnessSessionID)
        }
    }

    /// Stops a 在办: its worker session ends, and the person can ask to go on later.
    private func stop(_ taskID: String) async {
        guard let task = await store.task(taskID), task.state == .doing || task.state == .waiting else { return }
        workers.removeValue(forKey: taskID)?.slot.session.close()
        await store.updateTask(taskID) { $0.state = .stopped }
    }

    private func startWorker(_ task: ChannelTask, firstMessage: String, resume: String?) async {
        let directory = workRoot.appendingPathComponent("tasks", isDirectory: true)
            .appendingPathComponent(task.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let spec = ChannelSessionSpec(
            role: .worker,
            systemPrompt: ChannelPrompts.worker,
            workingDirectory: directory,
            resumeSessionID: resume,
            modelID: modelID,
            permissionMode: permissionMode
        )
        let slot: Slot
        do {
            slot = Slot(session: try makeSession(spec))
        } catch {
            await fail(task.id, reason: "没能启动：\(error.localizedDescription)")
            return
        }
        workers[task.id] = WorkerSlot(slot: slot, turnRound: task.round)
        listen(to: slot) { host, event in await host.handleWorker(event, taskID: task.id, token: slot.token) }
        do {
            try slot.session.send(firstMessage)
        } catch {
            await workerEnded(task.id, token: slot.token, reason: error.localizedDescription)
        }
    }

    private func handleWorker(_ event: ChannelHarnessEvent, taskID: String, token: UUID) async {
        guard let worker = workers[taskID], worker.slot.token == token,
              let task = await store.task(taskID) else { return }
        switch event {
        case let .started(sessionID):
            await store.updateTask(taskID) { $0.harnessSessionID = sessionID }
        case let .toolUse(name, _):
            guard task.state == .doing else { return }
            await store.updateTask(taskID) {
                $0.steps = ChannelProtocol.appendStep(ChannelProtocol.stepCategory(toolName: name), to: $0.steps)
            }
        case let .turnEnded(text, failed, inputPending):
            guard !inputPending, task.state == .doing, worker.turnRound == task.round else { return }
            if failed {
                await fail(taskID, reason: text)
                return
            }
            let (result, question) = ChannelProtocol.parseWorkerOutput(text)
            if let question {
                await store.updateTask(taskID) {
                    $0.state = .waiting
                    $0.question = question
                }
                let options = question.options.isEmpty ? "" : "\n" + question.options.map { "· \($0)" }.joined(separator: "\n")
                let lead = result.isEmpty ? "" : result + "\n\n"
                await store.append(.agent, lead + question.text + options, taskID: taskID)
            } else {
                workers.removeValue(forKey: taskID)?.slot.session.close()
                await store.updateTask(taskID) {
                    $0.state = .done
                    $0.result = result
                }
                await store.append(.agent, result, taskID: taskID)
            }
        case let .exited(status):
            await workerEnded(taskID, token: token, reason: "会话意外结束（退出码 \(status)）")
        }
    }

    /// The worker's session is gone. A running 在办 fails; a waiting one keeps waiting and starts a new session when
    /// the person answers.
    private func workerEnded(_ taskID: String, token: UUID, reason: String) async {
        guard let worker = workers[taskID], worker.slot.token == token else { return }
        workers.removeValue(forKey: taskID)
        worker.slot.session.close()
        if await store.task(taskID)?.state == .doing {
            await fail(taskID, reason: reason)
        }
    }

    private func fail(_ taskID: String, reason: String) async {
        workers.removeValue(forKey: taskID)?.slot.session.close()
        guard let task = await store.updateTask(taskID, {
            $0.state = .failed
            $0.result = reason
        }) else { return }
        await store.append(.agent, "「\(task.title)」没做成：\(reason)", taskID: taskID)
    }

    private func listen(to slot: Slot, _ handle: @escaping @Sendable (ChannelHost, ChannelHarnessEvent) async -> Void) {
        let events = slot.session.events
        Task { [weak self] in
            for await event in events {
                guard let self else { return }
                await handle(self, event)
            }
        }
    }
}
