import Foundation

/// Supported local Coding Plan CLI harnesses.
public enum HarnessKind: String, CaseIterable, Codable, Hashable, Sendable {
    case claude
    case codex
    case agy
    case gemini

    /// Harnesses officially surfaced in Capi Agent configuration UI.
    /// `.gemini` is retained solely for backward-compatible Codable decoding.
    public static let supportedAgentHarnesses: [HarnessKind] = [.claude, .codex, .agy]

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex CLI"
        case .agy: return "Antigravity"
        case .gemini: return "Gemini CLI"
        }
    }

    public var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .agy: return "Antigravity"
        case .gemini: return "Gemini"
        }
    }

    public var defaultBinaryName: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex"
        case .agy: return "agy"
        case .gemini: return "gemini"
        }
    }
}

/// Reasoning depth / thinking effort passed to local Coding Plan CLI harnesses.
public enum ReasoningEffort: String, CaseIterable, Codable, Hashable, Sendable {
    case low
    case medium
    case high
    case xhigh

    public var shortLabel: String {
        switch self {
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        case .xhigh: return "超高"
        }
    }

    public var displayName: String {
        switch self {
        case .low: return "低 · 极速"
        case .medium: return "中 · 均衡"
        case .high: return "高 · 深度"
        case .xhigh: return "超高 · 极限"
        }
    }
}

/// Selectable model option for a specific Coding Plan CLI harness.
public struct HarnessModelOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// Curated catalog of supported models per CLI harness.
public enum HarnessModelCatalog {
    public static let defaultModelID = "default"
    public static let defaultOption = HarnessModelOption(id: defaultModelID, title: "跟随 CLI 默认")

    public static func models(for kind: HarnessKind) -> [HarnessModelOption] {
        switch kind {
        case .claude:
            return [
                defaultOption,
                HarnessModelOption(id: "sonnet", title: "Claude Sonnet"),
                HarnessModelOption(id: "opus", title: "Claude Opus"),
                HarnessModelOption(id: "fable", title: "Claude Fable"),
                HarnessModelOption(id: "haiku", title: "Claude Haiku")
            ]
        case .codex:
            return [
                defaultOption,
                HarnessModelOption(id: "gpt-6-astra", title: "GPT-6 Astra"),
                HarnessModelOption(id: "gpt-6.1-sol", title: "GPT-6.1 Sol"),
                HarnessModelOption(id: "gpt-6.1-terra", title: "GPT-6.1 Terra"),
                HarnessModelOption(id: "gpt-6-sol", title: "GPT-6 Sol"),
                HarnessModelOption(id: "gpt-6-luna", title: "GPT-6 Luna"),
                HarnessModelOption(id: "gpt-5.6-sol", title: "GPT-5.6 Sol")
            ]
        case .agy:
            return [
                defaultOption,
                HarnessModelOption(id: "gemini-4-neon", title: "Gemini 4 Neon"),
                HarnessModelOption(id: "gemini-4-carbon", title: "Gemini 4 Carbon"),
                HarnessModelOption(id: "gemini-4-hydrogen", title: "Gemini 4 Hydrogen"),
                HarnessModelOption(id: "claude-sonnet-5-5", title: "Claude Sonnet 5.5"),
                HarnessModelOption(id: "claude-opus-5-5", title: "Claude Opus 5.5"),
                HarnessModelOption(id: "gemini-pro-orchestrator-neon", title: "Orchestrator Neon")
            ]
        case .gemini:
            return [defaultOption]
        }
    }

    public static func title(for modelID: String?, harness: HarnessKind) -> String {
        let normalized = normalizedModelID(modelID, for: harness)
        if let option = models(for: harness).first(where: { $0.id == normalized }) {
            return option.title
        }
        return normalized
    }

    public static func compactTitle(for modelID: String?, harness: HarnessKind) -> String {
        let normalized = normalizedModelID(modelID, for: harness)
        if normalized == defaultModelID {
            return "默认模型"
        }
        return title(for: normalized, harness: harness)
    }

    public static func normalizedModelID(_ modelID: String?, for kind: HarnessKind) -> String {
        let trimmed = modelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, trimmed != defaultModelID else {
            return defaultModelID
        }
        return trimmed
    }
}

/// Execution configuration (model, reasoning effort, session continuity, and permission mode)
/// passed when building a CLI harness invocation.
public struct HarnessExecutionConfig: Equatable, Sendable {
    public var modelID: String?
    public var effort: ReasoningEffort
    public var sessionID: UUID?
    public var resumeSession: Bool
    public var permissionMode: String

    public static let `default` = HarnessExecutionConfig()

    public init(
        modelID: String? = nil,
        effort: ReasoningEffort = .medium,
        sessionID: UUID? = nil,
        resumeSession: Bool = false,
        permissionMode: String = "auto"
    ) {
        self.modelID = modelID
        self.effort = effort
        self.sessionID = sessionID
        self.resumeSession = resumeSession
        let trimmedMode = permissionMode.trimmingCharacters(in: .whitespacesAndNewlines)
        self.permissionMode = trimmedMode.isEmpty ? "auto" : trimmedMode
    }

    /// Returns the concrete model identifier to pass via `--model` / `-m`, or `nil` when following CLI default.
    public var explicitModelID: String? {
        let trimmed = modelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, trimmed != HarnessModelCatalog.defaultModelID else {
            return nil
        }
        return trimmed
    }
}

/// Availability and credential configuration status of a local CLI harness.
public struct HarnessStatus: Codable, Equatable, Hashable, Sendable {
    public let kind: HarnessKind
    public let isInstalled: Bool
    public let isConfigured: Bool
    public let binaryURL: URL?
    public let version: String?
    public let detail: String

    public var isReady: Bool {
        isInstalled && isConfigured
    }

    public init(
        kind: HarnessKind,
        isInstalled: Bool,
        isConfigured: Bool,
        binaryURL: URL? = nil,
        version: String? = nil,
        detail: String = ""
    ) {
        self.kind = kind
        self.isInstalled = isInstalled
        self.isConfigured = isConfigured
        self.binaryURL = binaryURL
        self.version = version
        self.detail = detail
    }
}

/// Concrete executable invocation prepared by a `HarnessAdapter`.
public struct HarnessInvocation: Equatable, Sendable {
    public let executableURL: URL
    public let arguments: [String]
    public let environment: [String: String]
    public let workingDirectory: URL?
    public let stdinData: Data?

    public init(
        executableURL: URL,
        arguments: [String],
        environment: [String: String] = [:],
        workingDirectory: URL? = nil,
        stdinData: Data? = nil
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.stdinData = stdinData
    }
}

/// Errors produced when locating or invoking a harness adapter.
public enum HarnessAdapterError: Error, LocalizedError, Equatable, Sendable {
    case binaryNotFound(HarnessKind)
    case adapterNotRegistered(HarnessKind)
    case processLaunchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let kind):
            return "未找到 \(kind.displayName) 可执行文件（\(kind.defaultBinaryName)）"
        case .adapterNotRegistered(let kind):
            return "未注册 \(kind.displayName) 适配器"
        case .processLaunchFailed(let message):
            return "启动 CLI 失败：\(message)"
        }
    }
}

/// A concrete remediation command proposed by a harness inside `<capi_actions>[...]</capi_actions>`.
/// Never executed automatically; requires explicit user approval or rejection (which writes to `GUARDRAILS.md`).
public struct ProposedAction: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var command: String
    public var targetEntity: String
    public var isDestructive: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        command: String,
        targetEntity: String,
        isDestructive: Bool = false
    ) {
        self.id = id
        self.title = title
        self.command = command
        self.targetEntity = targetEntity
        self.isDestructive = isDestructive
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case command
        case targetEntity
        case targetEntitySnake = "target_entity"
        case isDestructive
        case isDestructiveSnake = "is_destructive"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decode(String.self, forKey: .title)
        self.command = try container.decode(String.self, forKey: .command)
        let entity = try container.decodeIfPresent(String.self, forKey: .targetEntity)
            ?? container.decodeIfPresent(String.self, forKey: .targetEntitySnake)
            ?? ""
        self.targetEntity = entity.isEmpty ? self.title : entity
        self.isDestructive = try container.decodeIfPresent(Bool.self, forKey: .isDestructive)
            ?? container.decodeIfPresent(Bool.self, forKey: .isDestructiveSnake)
            ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(command, forKey: .command)
        try container.encode(targetEntity, forKey: .targetEntity)
        try container.encode(isDestructive, forKey: .isDestructive)
    }
}

/// Lifecycle status of an agent task executed via `HarnessTaskRunner`.
public enum AgentTaskStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case running
    case awaitingApproval
    case completed
    case failed
    case cancelled
}

/// Speaker role in a multi-turn agent conversation.
public enum AgentChatRole: String, Codable, Hashable, Sendable {
    case user
    case assistant
}

/// Single turn message within an `AgentTaskRecord` conversation stream.
public struct AgentChatMessage: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var role: AgentChatRole
    public var content: String
    public var createdAt: Date
    public var proposedActions: [ProposedAction]

    public init(
        id: UUID = UUID(),
        role: AgentChatRole,
        content: String,
        createdAt: Date = Date(),
        proposedActions: [ProposedAction] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.proposedActions = proposedActions
    }
}

/// Complete record of an agent diagnosis/execution task routed through a local Coding Plan harness.
public struct AgentTaskRecord: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var prompt: String
    public var harness: HarnessKind
    public var status: AgentTaskStatus
    public var createdAt: Date
    public var completedAt: Date?
    public var summaryMarkdown: String
    public var proposedActions: [ProposedAction]
    public var assimilatedMemories: [MemoryCandidate]
    public var logsPreview: String
    public var messages: [AgentChatMessage]
    public var liveOutput: String
    public var episodeFileURL: URL?
    public var modelID: String?
    public var effort: ReasoningEffort?

    public init(
        id: UUID = UUID(),
        prompt: String,
        harness: HarnessKind,
        status: AgentTaskStatus = .running,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        summaryMarkdown: String = "",
        proposedActions: [ProposedAction] = [],
        assimilatedMemories: [MemoryCandidate] = [],
        logsPreview: String = "",
        messages: [AgentChatMessage] = [],
        liveOutput: String = "",
        episodeFileURL: URL? = nil,
        modelID: String? = nil,
        effort: ReasoningEffort? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.harness = harness
        self.status = status
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.summaryMarkdown = summaryMarkdown
        self.proposedActions = proposedActions
        self.assimilatedMemories = assimilatedMemories
        self.logsPreview = logsPreview
        self.messages = messages
        self.liveOutput = liveOutput
        self.episodeFileURL = episodeFileURL
        self.modelID = modelID
        self.effort = effort
    }

    private enum CodingKeys: String, CodingKey {
        case id, prompt, harness, status, createdAt, completedAt
        case summaryMarkdown, proposedActions, assimilatedMemories, logsPreview
        case messages, liveOutput, episodeFileURL, modelID, effort
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.prompt = try container.decode(String.self, forKey: .prompt)
        self.harness = try container.decode(HarnessKind.self, forKey: .harness)
        self.status = try container.decode(AgentTaskStatus.self, forKey: .status)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        self.summaryMarkdown = try container.decodeIfPresent(String.self, forKey: .summaryMarkdown) ?? ""
        self.proposedActions = try container.decodeIfPresent([ProposedAction].self, forKey: .proposedActions) ?? []
        self.assimilatedMemories = try container.decodeIfPresent([MemoryCandidate].self, forKey: .assimilatedMemories) ?? []
        self.logsPreview = try container.decodeIfPresent(String.self, forKey: .logsPreview) ?? ""
        self.messages = try container.decodeIfPresent([AgentChatMessage].self, forKey: .messages) ?? []
        self.liveOutput = try container.decodeIfPresent(String.self, forKey: .liveOutput) ?? ""
        self.episodeFileURL = try container.decodeIfPresent(URL.self, forKey: .episodeFileURL)
        self.modelID = try container.decodeIfPresent(String.self, forKey: .modelID)
        self.effort = try container.decodeIfPresent(ReasoningEffort.self, forKey: .effort)
    }
}

/// Execution outcome of an explicitly approved `ProposedAction`.
public struct ActionExecutionResult: Codable, Equatable, Sendable {
    public let action: ProposedAction
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public var succeeded: Bool {
        exitCode == 0
    }

    public init(
        action: ProposedAction,
        exitCode: Int32,
        stdout: String,
        stderr: String
    ) {
        self.action = action
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// Snapshot describing a concurrently running agent worker dispatched on the continuous personal timeline.
public struct ActiveWorkerInfo: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var harness: HarnessKind
    public var modelID: String?
    public var startedAt: Date
    public var liveOutput: String

    public init(
        id: UUID = UUID(),
        title: String,
        harness: HarnessKind,
        modelID: String? = nil,
        startedAt: Date = Date(),
        liveOutput: String = ""
    ) {
        self.id = id
        self.title = title
        self.harness = harness
        self.modelID = modelID
        self.startedAt = startedAt
        self.liveOutput = liveOutput
    }
}
