import Foundation

/// Who wrote a channel message: the person, or Kooro (the speaker session or a worker's result).
public enum ChannelAuthor: String, Codable, Hashable, Sendable {
    case user
    case agent
}

/// One message in the channel. `seq` increases by one per message and is the only cursor the speaker reads by.
public struct ChannelMessage: Codable, Equatable, Identifiable, Sendable {
    public let seq: Int
    public let author: ChannelAuthor
    public let text: String
    /// The 在办 this message belongs to (a worker's result or question), `nil` for ordinary conversation.
    public let taskID: String?
    public let at: Date

    public var id: Int { seq }

    public init(seq: Int, author: ChannelAuthor, text: String, taskID: String? = nil, at: Date = Date()) {
        self.seq = seq
        self.author = author
        self.text = text
        self.taskID = taskID
        self.at = at
    }
}

/// `answer`: a lookup that ends in an answer. `task`: work that ends in something made or changed.
public enum ChannelTaskKind: String, Codable, Hashable, Sendable {
    case answer
    case task
}

/// The five states of a 在办. Only `doing` has a running turn; `waiting` keeps its worker session open for the answer.
public enum ChannelTaskState: String, Codable, Hashable, Sendable {
    case doing
    case waiting
    case stopped
    case done
    case failed

    /// The label the person sees.
    public var label: String {
        switch self {
        case .doing: return "在做"
        case .waiting: return "等你"
        case .stopped: return "停了"
        case .done: return "做完了"
        case .failed: return "失败了"
        }
    }

    /// The task has no worker turn running and none waiting for an answer.
    public var isEnded: Bool {
        self == .stopped || self == .done || self == .failed
    }
}

/// A question a worker put to the person; the 在办 waits on it.
public struct ChannelQuestion: Codable, Equatable, Sendable {
    public let text: String
    public let options: [String]

    public init(text: String, options: [String] = []) {
        self.text = text
        self.options = Array(options.prefix(3))
    }
}

/// One thing Kooro has on hand (在办). Every change to a task's work opens a new `round`; anything a worker reports
/// for an older round is ignored, so a late result can never overwrite what the person asked for since.
public struct ChannelTask: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: ChannelTaskKind
    public var title: String
    public var brief: String
    public var state: ChannelTaskState
    public var round: Int
    /// Progress in plain words, consecutive steps of one kind merged (`读文件 ×3`).
    public var steps: [String]
    public var question: ChannelQuestion?
    public var result: String?
    /// The harness's own conversation id, so a later round continues the same conversation.
    public var harnessSessionID: String?
    /// The user message that asked for this task.
    public let sourceSeq: Int
    public var updatedAt: Date

    public init(
        id: String,
        kind: ChannelTaskKind,
        title: String,
        brief: String,
        state: ChannelTaskState = .doing,
        round: Int = 1,
        steps: [String] = [],
        question: ChannelQuestion? = nil,
        result: String? = nil,
        harnessSessionID: String? = nil,
        sourceSeq: Int,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.brief = brief
        self.state = state
        self.round = round
        self.steps = steps
        self.question = question
        self.result = result
        self.harnessSessionID = harnessSessionID
        self.sourceSeq = sourceSeq
        self.updatedAt = updatedAt
    }
}

/// What the channel looks like at one moment; the UI only ever renders snapshots.
public struct ChannelSnapshot: Equatable, Sendable {
    public let messages: [ChannelMessage]
    public let tasks: [ChannelTask]
    /// Every user message up to this seq has been handled by a speaker round.
    public let answeredSeq: Int
    /// A speaker round is running: the person sees Kooro is typing.
    public let speaking: Bool

    public init(messages: [ChannelMessage], tasks: [ChannelTask], answeredSeq: Int, speaking: Bool) {
        self.messages = messages
        self.tasks = tasks
        self.answeredSeq = answeredSeq
        self.speaking = speaking
    }

    /// Tasks in the order the person reads them: waiting on them first, then running, then ended (newest first).
    public var ledger: [ChannelTask] {
        func rank(_ state: ChannelTaskState) -> Int {
            switch state {
            case .waiting: return 0
            case .doing: return 1
            default: return 2
            }
        }
        return tasks.sorted { lhs, rhs in
            let l = rank(lhs.state), r = rank(rhs.state)
            return l != r ? l < r : lhs.updatedAt > rhs.updatedAt
        }
    }
}
