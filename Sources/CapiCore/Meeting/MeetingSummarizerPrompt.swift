import Foundation

/// Builds prompts for local Coding Harnesses to summarize dual-speaker meeting transcripts
/// and deterministically parses structured Markdown summaries, `<capi_todos>` action items,
/// and `<capi_memories>` long-term memory notes.
public enum MeetingSummarizerPrompt {
    public static let todosOpenTag = "<capi_todos>"
    public static let todosCloseTag = "</capi_todos>"
    public static let memoriesOpenTag = "<capi_memories>"
    public static let memoriesCloseTag = "</capi_memories>"

    private struct RawExtractedTodo: Decodable {
        var title: String
        var owner: String?
        var assignee: String?
        var assigneeName: String?
        var dueISO8601: String?
        var sourceQuote: String?
    }

    private struct RawExtractedMemory: Decodable {
        var id: String?
        var kind: String?
        var title: String
        var content: String
        var tags: [String]?
    }

    /// Builds a self-contained prompt from multi-speaker transcript segments plus optional user context,
    /// guardrails, and known people/team context for speaker identity resolution.
    public static func buildPrompt(
        segments: [TranscriptSegment],
        meetingTitle: String? = nil,
        startedAt: Date = Date(),
        userContext: String? = nil,
        guardrails: [String] = [],
        knownPeopleContext: String? = nil
    ) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let referenceTime = iso.string(from: startedAt)

        var sections: [String] = []
        sections.append("""
        你是一位专业、克制的会议纪要与行动项整理助手。请根据下方多声道/多人转写记录生成结构化中文会议纪要，推断参会人真实姓名与角色分工，提取明确可执行的待办事项（精确到具体负责人），并提炼值得长期沉淀进个人/团队记忆的稳定知识。

        ### 角色约定与说话人推断（务必严格遵守）
        - `[我]` 表示当前用户本人（本地麦克风声道）。
        - `[对方]`、`[参会人 A]`、`[参会人 B]` 等表示会议中的其他远端参会者（系统音频声道，可能已按声纹聚类区分多位发言人）。
        - 请结合对话语境中的称呼与自我介绍（例如“我是李明”、“老张负责联调”）以及已知通讯录/团队人物上下文，推断各 `[参会人 A/B/C]` 对应的真实姓名与职责分工；若无法确认真实姓名，请保留原始代号（如 `"参会人 A"`），切勿编造姓名。
        - 区分责任归属时：属于 `[我]` 承诺或需要执行的事项，其 `owner` 必须填 `"me"`、`assignee` 填 `"我"`；属于其他参会者承诺或需要对方推进的事项，其 `owner` 必须填 `"counterpart"`，并在 `assignee` 填写具体人名（如 `"李明"`、`"老张"`）或参会人代号（如 `"参会人 B"`）。
        """)

        if let meetingTitle = meetingTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !meetingTitle.isEmpty {
            sections.append("### 会议信息\n- 会议标题：\(meetingTitle)\n- 会议基准时间（用于换算相对日期）：\(referenceTime)")
        } else {
            sections.append("### 会议信息\n- 会议基准时间（用于换算相对日期）：\(referenceTime)")
        }

        if let userContext = userContext?.trimmingCharacters(in: .whitespacesAndNewlines), !userContext.isEmpty {
            sections.append("### 背景上下文\n\(userContext)")
        }

        if let knownPeople = knownPeopleContext?.trimmingCharacters(in: .whitespacesAndNewlines), !knownPeople.isEmpty {
            sections.append("### 已知通讯录与团队人物上下文\n\(knownPeople)")
        }

        if !guardrails.isEmpty {
            let formattedGuardrails = guardrails
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { "- \($0)" }
                .joined(separator: "\n")
            if !formattedGuardrails.isEmpty {
                sections.append("### 约束与偏好 (Guardrails)\n\(formattedGuardrails)")
            }
        }

        sections.append("""
        ### 输出格式要求
        1. 先输出干净、结构化的 Markdown 会议纪要，必须包含以下四个二级标题：
           - `## 参会人与角色`（列出 `[我]` 以及推断出的各 `[参会人 A/B/...]` 对应的姓名/代号与分工职责）
           - `## 核心结论`
           - `## 关键讨论`
           - `## 待办与跟进`
        2. 在纪要末尾输出 `<capi_todos>...</capi_todos>` 标签块，内部为一个合法的 JSON 数组（若无待办则输出 `<capi_todos>[]</capi_todos>`），数组元素的字段定义如下：
           - `title` (string, 必填)：简明清晰的待办动作描述
           - `owner` (string, 必填)：`"me"` 或 `"counterpart"`
           - `assignee` (string, 推荐必填)：具体负责人的真实姓名或参会人代号（例如 `"我"`、`"李明"`、`"老张"`、`"参会人 B"`）
           - `dueISO8601` (string, 可选)：如果会议提到明确截止时间，请结合会议基准时间换算为 ISO-8601 格式（例如 `"2026-12-05T18:00:00+08:00"`）；未提及则省略或填 `null`
           - `sourceQuote` (string, 可选)：支撑该待办的原话摘录
        3. 紧接着输出 `<capi_memories>...</capi_memories>` 标签块，从对话中提炼「长期值得记住的事实（团队约定、关键架构决策、人名职责、环境/业务术语、偏好与红线约束）」，尤其要主动把会议中新确认的「谁负责什么系统 / 团队成员角色与分工」沉淀为 `"fact"` 记忆，内部为一个合法的 JSON 数组（若无值得长期沉淀的信息则输出 `<capi_memories>[]</capi_memories>`），格式如下：
           `<capi_memories>[{"kind":"fact|guardrail|episode","title":"...","content":"...","tags":["..."]}]</capi_memories>`
           - `kind` (string, 必填)：
             - `"fact"`：稳定结论、架构决策、团队成员角色与系统负责范围、环境/业务术语等长期事实
             - `"guardrail"`：明确的红线禁忌、硬性约束或长期协作偏好
             - `"episode"`：具有重要背景参考价值的阶段性事件或里程碑记录
           - `title` (string, 必填)：简短可检索的标题
           - `content` (string, 必填)：自包含、脱离上下文也能看懂的精炼说明
           - `tags` (string[], 可选)：2-4 个简短主题标签
        4. 不要虚构转写中未出现的信息；待办标题不要重复包含 `[我]`、`[对方]` 或人名前缀；不要把一次性琐碎闲聊写入 `<capi_memories>`。
        """)

        let sortedSegments = segments.sorted { $0.offsetSeconds < $1.offsetSeconds }
        let transcriptBody: String
        if sortedSegments.isEmpty {
            transcriptBody = "（无转写内容）"
        } else {
            transcriptBody = sortedSegments.map(\.markdownLine).joined(separator: "\n")
        }
        sections.append("### 会议转写记录\n\(transcriptBody)")

        return sections.joined(separator: "\n\n")
    }

    /// Deterministically parses a post-meeting LLM response into a `MeetingSummaryResult`
    /// containing clean Markdown summary text, extracted `[TodoItem]` entries, and extracted
    /// `[MeetingMemoryNote]` items.
    ///
    /// Both `<capi_todos>...</capi_todos>` and `<capi_memories>...</capi_memories>` blocks
    /// (in any order, even when wrapped in code fences) are stripped from `summaryMarkdown`.
    /// Missing or malformed JSON in either block degrades safely to `[]` without affecting
    /// the other block or the summary Markdown.
    public static func parseSummaryOutput(
        _ response: String,
        defaultNow: Date = Date(),
        meetingID: String? = nil
    ) -> MeetingSummaryResult {
        var working = response

        let todosExtraction = extractTagBlock(
            openTag: todosOpenTag,
            closeTag: todosCloseTag,
            from: working
        )
        working = todosExtraction.remainingText

        let memoriesExtraction = extractTagBlock(
            openTag: memoriesOpenTag,
            closeTag: memoriesCloseTag,
            from: working
        )
        working = memoriesExtraction.remainingText

        let todos: [TodoItem]
        if let todosPayload = todosExtraction.payload {
            todos = decodeTodos(from: todosPayload, defaultNow: defaultNow, meetingID: meetingID)
        } else {
            todos = []
        }

        let memoryNotes: [MeetingMemoryNote]
        if let memoriesPayload = memoriesExtraction.payload {
            memoryNotes = decodeMemoryNotes(from: memoriesPayload)
        } else {
            memoryNotes = []
        }

        let cleanedSummary = unwrapOuterMarkdownFence(working)
        return MeetingSummaryResult(
            summaryMarkdown: cleanedSummary,
            todos: todos,
            memoryNotes: memoryNotes
        )
    }

    /// Tuple-returning convenience wrapper over `parseSummaryOutput(_:defaultNow:meetingID:)`.
    public static func parseResponse(
        _ response: String,
        defaultNow: Date = Date(),
        meetingID: String? = nil
    ) -> (summaryMarkdown: String, todos: [TodoItem]) {
        let parsed = parseSummaryOutput(response, defaultNow: defaultNow, meetingID: meetingID)
        return (summaryMarkdown: parsed.summaryMarkdown, todos: parsed.todos)
    }

    // MARK: - Private Parsing Helpers

    private static func extractTagBlock(
        openTag: String,
        closeTag: String,
        from text: String
    ) -> (remainingText: String, payload: String?) {
        guard let openRange = text.range(of: openTag, options: [.caseInsensitive, .backwards]),
              let closeRange = text.range(
                  of: closeTag,
                  options: [.caseInsensitive],
                  range: openRange.upperBound..<text.endIndex
              )
        else {
            return (remainingText: text, payload: nil)
        }

        let rawPayload = String(text[openRange.upperBound..<closeRange.lowerBound])
        let cleanedPayload = stripCodeFence(rawPayload)

        let prefix = String(text[..<openRange.lowerBound])
        let suffix = String(text[closeRange.upperBound...])
        let remaining = cleanTextAroundRemovedTag(prefix: prefix, suffix: suffix)

        return (remainingText: remaining, payload: cleanedPayload)
    }

    private static func decodeTodos(
        from jsonString: String,
        defaultNow: Date,
        meetingID: String?
    ) -> [TodoItem] {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return []
        }

        guard let rawItems = try? JSONDecoder().decode([RawExtractedTodo].self, from: data) else {
            return []
        }

        return rawItems.compactMap { raw in
            let title = raw.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }

            let rawAssignee = normalizeOptionalLabel(raw.assignee ?? raw.assigneeName)
            let owner = resolveTodoOwner(rawOwner: raw.owner, normalizedAssignee: rawAssignee)
            let resolvedAssignee = resolveAssigneeName(rawOwner: raw.owner, normalizedAssignee: rawAssignee)
            let dueAt = raw.dueISO8601.flatMap { parseISO8601Date($0) }
            let quote = raw.sourceQuote?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedQuote = (quote?.isEmpty == false) ? quote : nil

            return TodoItem(
                title: title,
                owner: owner,
                assigneeName: resolvedAssignee,
                dueAt: dueAt,
                isCompleted: false,
                sourceMeetingID: meetingID,
                sourceQuote: normalizedQuote,
                createdAt: defaultNow
            )
        }
    }

    private static let meOwnerTokens: Set<String> = ["me", "self", "myself", "我", "[我]", "本人"]
    private static let counterpartOwnerTokens: Set<String> = ["counterpart", "other", "them", "对方", "[对方]", "他人"]

    private static func normalizeOptionalLabel(_ raw: String?) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 {
            trimmed = String(trimmed.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func resolveTodoOwner(rawOwner: String?, normalizedAssignee: String?) -> TodoOwner {
        if let rawOwner = rawOwner?.trimmingCharacters(in: .whitespacesAndNewlines), !rawOwner.isEmpty {
            let lowered = rawOwner.lowercased()
            if meOwnerTokens.contains(lowered) {
                return .me
            }
            if counterpartOwnerTokens.contains(lowered) {
                return .counterpart
            }
            // Any explicit non-me speaker label or person name in `owner` maps to `.counterpart`.
            return .counterpart
        }
        if let normalizedAssignee {
            return meOwnerTokens.contains(normalizedAssignee.lowercased()) ? .me : .counterpart
        }
        return .me
    }

    private static func resolveAssigneeName(rawOwner: String?, normalizedAssignee: String?) -> String? {
        if let normalizedAssignee {
            return normalizedAssignee
        }
        if let candidate = normalizeOptionalLabel(rawOwner) {
            let lowered = candidate.lowercased()
            if !meOwnerTokens.contains(lowered) && !counterpartOwnerTokens.contains(lowered) {
                return candidate
            }
        }
        return nil
    }

    private static func decodeMemoryNotes(from jsonString: String) -> [MeetingMemoryNote] {
        let trimmed = jsonString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return []
        }

        guard let rawNotes = try? JSONDecoder().decode([RawExtractedMemory].self, from: data) else {
            return []
        }

        return rawNotes.compactMap { raw in
            let title = raw.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let content = raw.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !content.isEmpty else { return nil }

            let rawID = raw.id?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedID = (rawID?.isEmpty == false) ? rawID! : UUID().uuidString
            let kind = MeetingMemoryKind(parsing: raw.kind ?? "fact")

            var seenTags = Set<String>()
            var cleanedTags: [String] = []
            for tag in raw.tags ?? [] {
                let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !normalized.isEmpty, seenTags.insert(normalized).inserted {
                    cleanedTags.append(normalized)
                }
            }

            return MeetingMemoryNote(
                id: resolvedID,
                kind: kind,
                title: title,
                content: content,
                tags: cleanedTags
            )
        }
    }

    private static func parseISO8601Date(_ raw: String) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }

        let internet = ISO8601DateFormatter()
        internet.formatOptions = [.withInternetDateTime]
        if let date = internet.date(from: value) {
            return date
        }

        let localDateTimeFormatter = DateFormatter()
        localDateTimeFormatter.locale = Locale(identifier: "en_US_POSIX")
        localDateTimeFormatter.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            localDateTimeFormatter.dateFormat = format
            if let date = localDateTimeFormatter.date(from: value) {
                return date
            }
        }

        let fullDate = ISO8601DateFormatter()
        fullDate.formatOptions = [.withFullDate, .withDashSeparatorInDate]
        if let date = fullDate.date(from: value) {
            return date
        }

        return nil
    }

    /// Strips a single enclosing Markdown triple-backtick fence (e.g., ```json ... ```) if present.
    private static func stripCodeFence(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }

        var lines = trimmed.components(separatedBy: .newlines)
        guard lines.count >= 2 else { return trimmed }
        if lines.first?.trimmingCharacters(in: .whitespaces).hasPrefix("```") == true {
            lines.removeFirst()
        }
        if lines.last?.trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanTextAroundRemovedTag(prefix: String, suffix: String) -> String {
        var left = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        var right = suffix.trimmingCharacters(in: .whitespacesAndNewlines)

        // Case where the tag block itself was wrapped in a fenced code block:
        // left ends with "```" or "```xml" / "```json" and right starts with "```".
        let leftLines = left.components(separatedBy: .newlines)
        let rightLines = right.components(separatedBy: .newlines)
        if let lastLeft = leftLines.last?.trimmingCharacters(in: .whitespaces),
           lastLeft.hasPrefix("```"),
           let firstRight = rightLines.first?.trimmingCharacters(in: .whitespaces),
           firstRight == "```"
        {
            left = leftLines.dropLast().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            right = rightLines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if left.isEmpty {
            return right
        }
        if right.isEmpty {
            return left
        }
        return left + "\n\n" + right
    }

    private static func unwrapOuterMarkdownFence(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```"), trimmed.hasSuffix("```") else {
            return trimmed
        }
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count >= 3 else { return trimmed }
        let opening = lines[0].trimmingCharacters(in: .whitespaces).lowercased()
        let closing = lines[lines.count - 1].trimmingCharacters(in: .whitespaces)
        guard closing == "```",
              opening == "```" || opening == "```markdown" || opening == "```md"
        else {
            return trimmed
        }
        let inner = lines[1..<(lines.count - 1)].joined(separator: "\n")
        return inner.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
