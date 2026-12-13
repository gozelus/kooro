// Kooro channel demo: runs the channel engine (Sources/CapiCore/Channel) in a terminal, with the speaker and workers
// as real Claude Code sessions. Each line typed on stdin is one message from you.
//
//   bash scripts/channel_demo.sh                  # talk to it
//   bash scripts/channel_demo.sh < lines.txt      # feed messages from a file
//
// Environment: KOORO_CLAUDE (path of the claude binary, default: found on PATH), KOORO_MODEL (optional model id),
// KOORO_DEMO_LABEL (optional text shown after the title), KOORO_DEMO_DIR (where the channel is kept, default a new
// temporary directory).

import Foundation

let environment = ProcessInfo.processInfo.environment

func findClaude() -> URL? {
    if let explicit = environment["KOORO_CLAUDE"], !explicit.isEmpty {
        return URL(fileURLWithPath: explicit)
    }
    for directory in (environment["PATH"] ?? "").split(separator: ":") {
        let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent("claude")
        if FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }
    }
    return nil
}

guard let claude = findClaude() else {
    FileHandle.standardError.write(Data("找不到 claude：请安装 Claude Code，或用 KOORO_CLAUDE 指定路径。\n".utf8))
    exit(1)
}

let root = environment["KOORO_DEMO_DIR"].map { URL(fileURLWithPath: $0) }
    ?? FileManager.default.temporaryDirectory.appendingPathComponent("kooro-channel-demo-\(UUID().uuidString.prefix(8))")
let store = ChannelStore(fileURL: root.appendingPathComponent("channel.json"))
let host = ChannelHost(
    store: store,
    workRoot: root,
    modelID: environment["KOORO_MODEL"],
    makeSession: { spec in
        try ClaudeStreamSession(executableURL: claude, spec: spec, environment: environment)
    }
)

// MARK: Rendering

let width = 96
let started = Date()

func clock(_ date: Date) -> String {
    let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
    return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
}

func displayWidth(_ text: String) -> Int {
    text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) }
}

/// Splits text into lines no wider than `limit` display columns.
func wrap(_ text: String, limit: Int) -> [String] {
    var lines: [String] = []
    for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
        var line = ""
        for character in paragraph {
            if displayWidth(line + String(character)) > limit {
                lines.append(line)
                line = ""
            }
            line.append(character)
        }
        lines.append(line)
    }
    return lines
}

func pad(_ text: String, _ columns: Int) -> String {
    text + String(repeating: " ", count: max(0, columns - displayWidth(text)))
}

let dim = "\u{1B}[2m", bold = "\u{1B}[1m", reset = "\u{1B}[0m"
let blue = "\u{1B}[38;5;33m", green = "\u{1B}[38;5;35m", amber = "\u{1B}[38;5;178m", red = "\u{1B}[38;5;167m", gray = "\u{1B}[38;5;245m"

func stateColor(_ state: ChannelTaskState) -> String {
    switch state {
    case .doing: return blue
    case .waiting: return amber
    case .done: return green
    case .failed: return red
    case .stopped: return gray
    }
}

func render(_ snapshot: ChannelSnapshot) {
    var out: [String] = []
    let elapsed = Int(Date().timeIntervalSince(started))
    let label = environment["KOORO_DEMO_LABEL"].map { " · \($0)" } ?? ""
    out.append("\(bold)Kooro 频道\(reset)\(dim)\(label) · 已运行 \(elapsed) 秒\(reset)")
    out.append("\(dim)\(String(repeating: "─", count: width))\(reset)")

    var conversation: [String] = []
    for message in snapshot.messages {
        let who: String
        switch message.author {
        case .user: who = "\(bold)你\(reset)        "
        case .agent: who = message.taskID.map { "\(green)Kooro·\($0)\(reset)  " } ?? "\(green)Kooro\(reset)     "
        }
        let body = wrap(message.text, limit: width - 22)
        conversation.append("\(dim)\(clock(message.at))\(reset)  \(who)\(body.first ?? "")")
        for rest in body.dropFirst() {
            conversation.append(String(repeating: " ", count: 20) + rest)
        }
    }
    if snapshot.speaking {
        conversation.append(String(repeating: " ", count: 10) + "\(dim)Kooro 正在输入…\(reset)")
    }
    let shown = conversation.suffix(22)
    out.append(contentsOf: shown)
    out.append(contentsOf: Array(repeating: "", count: max(0, 22 - shown.count)))

    out.append("\(dim)\(String(repeating: "─", count: width))\(reset)")
    out.append("\(bold)在办\(reset)")
    let ledger = snapshot.ledger
    if ledger.isEmpty {
        out.append("\(dim)（没有）\(reset)")
    }
    for task in ledger.prefix(6) {
        var line = "\(task.id)  \(stateColor(task.state))\(pad(task.state.label, 6))\(reset)  \(pad(task.title, 34))  \(dim)第\(task.round)轮\(reset)"
        if task.state == .waiting, let question = task.question {
            line += "  \(amber)在问：\(question.text)\(reset)"
        } else if !task.steps.isEmpty {
            line += "  \(dim)\(task.steps.suffix(3).joined(separator: " → "))\(reset)"
        }
        out.append(line)
    }
    FileHandle.standardOutput.write(Data(("\u{1B}[H\u{1B}[2J" + out.joined(separator: "\n") + "\n").utf8))
}

// MARK: Run

Task {
    for await snapshot in await store.updates() {
        render(snapshot)
    }
}

// Redraw once a second so the clock moves while nothing else does.
Task {
    while true {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        render(await store.snapshot())
    }
}

// stdin is read on its own thread, so a blocking read never holds up the channel.
let (lines, lineSink) = AsyncStream.makeStream(of: String.self)
Thread {
    while let line = readLine() {
        lineSink.yield(line)
    }
    lineSink.finish()
}.start()

Task {
    await host.start()
    for await line in lines {
        await host.say(line)
    }
    // Input ended: give running work time to finish, then leave.
    let deadline = Date().addingTimeInterval(TimeInterval(environment["KOORO_DEMO_LINGER"].flatMap(Double.init) ?? 30))
    while Date() < deadline {
        let snapshot = await store.snapshot()
        if !snapshot.speaking && !snapshot.tasks.contains(where: { $0.state == .doing }) { break }
        try? await Task.sleep(nanoseconds: 200_000_000)
    }
    render(await store.snapshot())
    await host.shutdown()
    exit(0)
}

dispatchMain()
