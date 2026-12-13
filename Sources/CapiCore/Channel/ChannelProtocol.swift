import Foundation

/// One thing the speaker asks the channel to do besides talking.
public enum SpeakerOperation: Equatable, Sendable {
    /// Open a new 在办 and start a worker on it.
    case dispatch(kind: ChannelTaskKind, title: String, brief: String)
    /// Hand what the person said to an existing 在办.
    case send(taskID: String, text: String)
    /// Stop an existing 在办.
    case stop(taskID: String)
}

/// What one speaker round said: the reply the person sees, and the operations after it.
public struct SpeakerOutput: Equatable, Sendable {
    public let reply: String
    public let operations: [SpeakerOperation]
}

/// The text formats between the channel and its sessions. Kooro's other outputs use XML-tagged blocks the same way.
public enum ChannelProtocol {
    public static let operationsTag = "kooro_channel"
    public static let askTag = "kooro_ask"
    /// At most this many new messages go into one speaker round.
    public static let batchLimit = 50

    // MARK: Speaker

    /// The input of one speaker round: the new messages, then every 在办 as it stands now. What changes from round to
    /// round is all here, so the system prompt stays the same for the whole conversation.
    public static func speakerRoundInput(
        newMessages: [ChannelMessage],
        ledger: [ChannelTask],
        previousOutputDiscarded: Bool
    ) -> String {
        var lines = ["<kooro-round>"]
        if previousOutputDiscarded {
            lines.append("（你上一轮的输出没有执行：那时用户又说了话。把下面所有新消息合起来重新决定。）")
        }
        lines.append("<新消息>")
        for message in newMessages.suffix(batchLimit) {
            lines.append("[#\(message.seq) \(timeText(message.at))] \(message.text)")
        }
        lines.append("</新消息>")
        lines.append("<在办>")
        if ledger.isEmpty {
            lines.append("（没有）")
        }
        for task in ledger {
            lines.append(ledgerLine(task))
        }
        lines.append("</在办>")
        lines.append("</kooro-round>")
        return lines.joined(separator: "\n")
    }

    /// One 在办 as the speaker reads it.
    public static func ledgerLine(_ task: ChannelTask) -> String {
        var parts = [
            task.id,
            task.kind == .task ? "任务" : "查询",
            task.state.label,
            task.title,
            "第\(task.round)轮"
        ]
        if let last = task.steps.last {
            parts.append("最近：\(last)")
        }
        if task.state == .waiting, let question = task.question {
            let options = question.options.isEmpty ? "" : "（选项：\(question.options.joined(separator: " / "))）"
            parts.append("在问：\(question.text)\(options)")
        }
        if let result = task.result, task.state == .done || task.state == .failed {
            parts.append("结果：\(oneLine(result, limit: 80))")
        }
        return parts.joined(separator: " · ")
    }

    /// The speaker writes its reply as plain text and puts its operations in one `<kooro_channel>` JSON array.
    /// Operations that do not parse are left out; the reply is whatever text stands outside the block.
    public static func parseSpeakerOutput(_ text: String) -> SpeakerOutput {
        let (outside, inside) = extract(tag: operationsTag, from: text)
        var operations: [SpeakerOperation] = []
        if let inside,
           let data = inside.data(using: .utf8),
           let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for item in items {
                switch item["op"] as? String {
                case "dispatch":
                    let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let brief = (item["brief"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { continue }
                    let kind = ChannelTaskKind(rawValue: item["kind"] as? String ?? "") ?? .task
                    operations.append(.dispatch(kind: kind, title: title, brief: brief.isEmpty ? title : brief))
                case "send":
                    guard let task = item["task"] as? String, let body = item["text"] as? String else { continue }
                    operations.append(.send(taskID: task, text: body))
                case "stop":
                    guard let task = item["task"] as? String else { continue }
                    operations.append(.stop(taskID: task))
                default:
                    continue
                }
            }
        }
        return SpeakerOutput(reply: outside, operations: operations)
    }

    // MARK: Worker

    /// The first message of a worker: the task as the speaker wrote it.
    public static func workerBrief(_ task: ChannelTask) -> String {
        "任务（\(task.id)）：\(task.title)\n\n\(task.brief)"
    }

    /// A worker's turn ends either with a result for the person, or with one question they have to answer.
    public static func parseWorkerOutput(_ text: String) -> (result: String, question: ChannelQuestion?) {
        let (outside, inside) = extract(tag: askTag, from: text)
        guard let inside,
              let data = inside.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let question = (object["question"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !question.isEmpty else {
            return (outside, nil)
        }
        return (outside, ChannelQuestion(text: question, options: object["options"] as? [String] ?? []))
    }

    /// What reaches a running worker when the person adds to or changes its task.
    public static func workerAddition(_ text: String) -> String {
        "用户补充：\(text)"
    }

    /// What reaches a worker waiting on its question.
    public static func workerAnswer(_ text: String) -> String {
        "用户回复：\(text)"
    }

    /// The first message of a new round on an ended 在办: where it stood, then what the person said now.
    public static func resumeBrief(_ task: ChannelTask, text: String) -> String {
        var lines = ["这件事接着做（\(task.id)，第\(task.round)轮）：\(task.title)"]
        if !task.steps.isEmpty {
            lines.append("之前做过：\(task.steps.joined(separator: "，"))")
        }
        if let question = task.question {
            lines.append("上一轮问了用户：\(question.text)")
        }
        if let result = task.result {
            lines.append("上一轮的结果：\(result)")
        }
        lines.append("用户这次说：\(text)")
        return lines.joined(separator: "\n")
    }

    // MARK: Steps

    /// The person's word for what a tool call does.
    public static func stepCategory(toolName: String) -> String {
        switch toolName {
        case "Read", "NotebookRead": return "读文件"
        case "Grep", "Glob", "LS": return "搜索文件"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "改文件"
        case "Bash": return "跑命令"
        case "WebFetch", "WebSearch": return "查网页"
        case "Task", "Agent": return "派子任务"
        case "TodoWrite": return "列计划"
        default: return "用工具 \(toolName)"
        }
    }

    /// Adds one step, merging it with the last one when they are of the same kind.
    public static func appendStep(_ category: String, to steps: [String]) -> [String] {
        var steps = steps
        if let last = steps.last {
            let (lastCategory, count) = splitCount(last)
            if lastCategory == category {
                steps[steps.count - 1] = "\(category) ×\(count + 1)"
                return steps
            }
        }
        steps.append(category)
        return steps
    }

    // MARK: Private

    private static func splitCount(_ step: String) -> (String, Int) {
        guard let range = step.range(of: " ×", options: .backwards),
              let count = Int(step[range.upperBound...]) else {
            return (step, 1)
        }
        return (String(step[..<range.lowerBound]), count)
    }

    private static func extract(tag: String, from text: String) -> (outside: String, inside: String?) {
        guard let open = text.range(of: "<\(tag)>"),
              let close = text.range(of: "</\(tag)>", range: open.upperBound..<text.endIndex) else {
            return (text.trimmingCharacters(in: .whitespacesAndNewlines), nil)
        }
        let inside = String(text[open.upperBound..<close.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let outside = (String(text[..<open.lowerBound]) + String(text[close.upperBound...]))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (outside, inside)
    }

    private static func oneLine(_ text: String, limit: Int) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
    }

    private static func timeText(_ date: Date) -> String {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
