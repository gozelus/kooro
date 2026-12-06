import Foundation

// MARK: - Capi Agent Single-Engine Configuration Models

/// Lightweight UI representation of a supported local Coding Plan CLI harness.
struct CockpitHarnessItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let pickerTitle: String
    let commandName: String
    let executablePath: String?
    let isAvailable: Bool
    let statusText: String
    let quotaText: String?
    let isSelected: Bool

    init(
        id: String,
        name: String,
        pickerTitle: String? = nil,
        commandName: String,
        executablePath: String? = nil,
        isAvailable: Bool,
        statusText: String,
        quotaText: String? = nil,
        isSelected: Bool = false
    ) {
        self.id = id
        self.name = name
        self.pickerTitle = pickerTitle ?? name
        self.commandName = commandName
        self.executablePath = executablePath
        self.isAvailable = isAvailable
        self.statusText = statusText
        self.quotaText = quotaText
        self.isSelected = isSelected
    }
}

/// Selectable model option for the currently chosen CLI harness.
struct CockpitModelOption: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// Selectable reasoning effort level (`low` / `medium` / `high` / `xhigh`).
struct CockpitEffortOption: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let shortLabel: String
    let displayName: String

    init(id: String, shortLabel: String, displayName: String) {
        self.id = id
        self.shortLabel = shortLabel
        self.displayName = displayName
    }

    static let standardOptions: [CockpitEffortOption] = [
        CockpitEffortOption(id: "low", shortLabel: "低", displayName: "低 · 极速"),
        CockpitEffortOption(id: "medium", shortLabel: "中", displayName: "中 · 均衡"),
        CockpitEffortOption(id: "high", shortLabel: "高", displayName: "高 · 深度"),
        CockpitEffortOption(id: "xhigh", shortLabel: "超高", displayName: "超高 · 极限")
    ]
}

/// Unified single-engine configuration surfaced in both Menu Bar Cockpit and Settings (`Capi Agent`).
struct CockpitAgentConfig: Equatable, Sendable {
    var supportedHarnesses: [CockpitHarnessItem]
    var selectedHarnessID: String
    var availableModels: [CockpitModelOption]
    var selectedModelID: String
    var effortOptions: [CockpitEffortOption]
    var selectedEffortID: String
    var permissionModeLabel: String

    init(
        supportedHarnesses: [CockpitHarnessItem] = [],
        selectedHarnessID: String = "claude",
        availableModels: [CockpitModelOption] = [CockpitModelOption(id: "default", title: "跟随 CLI 默认")],
        selectedModelID: String = "default",
        effortOptions: [CockpitEffortOption] = CockpitEffortOption.standardOptions,
        selectedEffortID: String = "medium",
        permissionModeLabel: String = "Auto 权限"
    ) {
        self.supportedHarnesses = supportedHarnesses
        self.selectedHarnessID = selectedHarnessID
        self.availableModels = availableModels.isEmpty
            ? [CockpitModelOption(id: "default", title: "跟随 CLI 默认")]
            : availableModels
        self.selectedModelID = selectedModelID
        self.effortOptions = effortOptions.isEmpty
            ? CockpitEffortOption.standardOptions
            : effortOptions
        self.selectedEffortID = selectedEffortID
        self.permissionModeLabel = permissionModeLabel
    }

    var selectedHarness: CockpitHarnessItem? {
        supportedHarnesses.first(where: { $0.id == selectedHarnessID })
            ?? supportedHarnesses.first(where: \.isSelected)
            ?? supportedHarnesses.first
    }

    var selectedHarnessShortName: String {
        selectedHarness?.name ?? "Claude"
    }

    var selectedModelTitle: String {
        availableModels.first(where: { $0.id == selectedModelID })?.title ?? "跟随 CLI 默认"
    }

    var modelSummaryLabel: String {
        if selectedModelID == "default" || selectedModelID.isEmpty {
            return "默认模型"
        }
        return selectedModelTitle
    }

    /// Compact model name for tight top-bar capsules (strips redundant harness prefix like `"Claude Sonnet"` -> `"Sonnet"`).
    var compactModelShortLabel: String {
        if selectedModelID == "default" || selectedModelID.isEmpty {
            return "默认"
        }
        let title = selectedModelTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = selectedHarnessShortName + " "
        if title.hasPrefix(prefix) {
            let stripped = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty {
                return stripped
            }
        }
        return title
    }

    var effortShortLabel: String {
        effortOptions.first(where: { $0.id == selectedEffortID })?.shortLabel ?? "中"
    }

    var effortDisplayName: String {
        effortOptions.first(where: { $0.id == selectedEffortID })?.displayName ?? "中 · 均衡"
    }

    var compactPermissionBadge: String {
        permissionModeLabel.contains("Auto") ? "Auto" : permissionModeLabel
    }
}

// MARK: - Background Agent Task, Conversation & Action Approval Models

/// Lifecycle state of a background assistant task rendered in the Menu Bar Cockpit.
enum CockpitTaskStatus: String, Equatable, Hashable, Sendable {
    case running
    case awaitingApproval
    case completed
    case failed
}

/// Resolution state of a high-risk proposed action embedded inside the single-stream timeline.
enum CockpitActionResolution: String, Equatable, Hashable, Sendable {
    case pending
    case approved
    case ignored
    case guardrailed
}

/// A single concrete mutating action proposed by an agent that requires explicit user confirmation.
struct CockpitProposedAction: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let command: String
    let targetEntity: String
    let reason: String?
    let isDestructive: Bool
    var resolution: CockpitActionResolution
    var resolutionNote: String?

    init(
        id: String,
        title: String,
        command: String,
        targetEntity: String,
        reason: String? = nil,
        isDestructive: Bool = false,
        resolution: CockpitActionResolution = .pending,
        resolutionNote: String? = nil
    ) {
        self.id = id
        self.title = title
        self.command = command
        self.targetEntity = targetEntity
        self.reason = reason
        self.isDestructive = isDestructive
        self.resolution = resolution
        self.resolutionNote = resolutionNote
    }
}

// MARK: - Single-Stream Personal Agent Models

/// An active background worker spawned by Capi while the single-stream conversation stays responsive.
struct CockpitActiveWorker: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let harnessName: String
    let elapsedSeconds: Int
    let livePreview: String?
    let startedAt: Date?

    init(
        id: String,
        title: String,
        harnessName: String,
        elapsedSeconds: Int = 0,
        livePreview: String? = nil,
        startedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.harnessName = harnessName
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.livePreview = livePreview
        self.startedAt = startedAt
    }

    var formattedElapsed: String {
        CockpitDurationFormatter.format(seconds: elapsedSeconds)
    }
}

/// Kind of entry in Capi's continuous single-stream personal timeline.
enum CockpitStreamItemKind: String, Equatable, Hashable, Sendable {
    case user
    case capi
    case meetingBrief
}

/// A single chronological entry inside Capi's continuous Personal Agent timeline.
struct CockpitStreamItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let kind: CockpitStreamItemKind
    let timestampLabel: String
    let viaLauncher: Bool
    let engineBadge: String?
    let markdownBody: String
    let proposedActions: [CockpitProposedAction]
    let memoryFootprints: [String]
    let sourceNotePath: String?

    init(
        id: String,
        kind: CockpitStreamItemKind,
        timestampLabel: String = "",
        viaLauncher: Bool = false,
        engineBadge: String? = nil,
        markdownBody: String,
        proposedActions: [CockpitProposedAction] = [],
        memoryFootprints: [String] = [],
        sourceNotePath: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.timestampLabel = timestampLabel
        self.viaLauncher = viaLauncher
        self.engineBadge = engineBadge
        self.markdownBody = markdownBody
        self.proposedActions = proposedActions
        self.memoryFootprints = memoryFootprints
        self.sourceNotePath = sourceNotePath
    }
}

/// Single conversation turn displayed inside `AgentSessionDetailView`.
struct CockpitChatMessage: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let isUser: Bool
    let authorLabel: String
    let timestampLabel: String
    let markdownText: String
    let proposedActions: [CockpitProposedAction]

    init(
        id: String,
        isUser: Bool,
        authorLabel: String,
        timestampLabel: String = "",
        markdownText: String,
        proposedActions: [CockpitProposedAction] = []
    ) {
        self.id = id
        self.isUser = isUser
        self.authorLabel = authorLabel
        self.timestampLabel = timestampLabel
        self.markdownText = markdownText
        self.proposedActions = proposedActions
    }
}

/// Background agent task item shown in the Cockpit's Agents section and Session Detail View.
struct CockpitTaskItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let promptSummary: String
    let harnessName: String
    let modelLabel: String?
    let status: CockpitTaskStatus
    let elapsedSeconds: Int
    let diagnosisSummary: String?
    let proposedActions: [CockpitProposedAction]
    let errorMessage: String?
    let messages: [CockpitChatMessage]
    let liveOutputPreview: String?
    let episodeFilePath: String?

    init(
        id: String,
        promptSummary: String,
        harnessName: String,
        modelLabel: String? = nil,
        status: CockpitTaskStatus,
        elapsedSeconds: Int = 0,
        diagnosisSummary: String? = nil,
        proposedActions: [CockpitProposedAction] = [],
        errorMessage: String? = nil,
        messages: [CockpitChatMessage] = [],
        liveOutputPreview: String? = nil,
        episodeFilePath: String? = nil
    ) {
        self.id = id
        self.promptSummary = promptSummary
        self.harnessName = harnessName
        self.modelLabel = modelLabel
        self.status = status
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.diagnosisSummary = diagnosisSummary
        self.proposedActions = proposedActions
        self.errorMessage = errorMessage
        self.messages = messages
        self.liveOutputPreview = liveOutputPreview
        self.episodeFilePath = episodeFilePath
    }

    var formattedElapsed: String {
        CockpitDurationFormatter.format(seconds: elapsedSeconds)
    }

    var userTurnCount: Int {
        let count = messages.filter(\.isUser).count
        return max(1, count)
    }

    var latestAssistantMarkdown: String? {
        if let reply = messages.last(where: { !$0.isUser && !$0.markdownText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return reply.markdownText
        }
        if let summary = diagnosisSummary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return summary
        }
        return nil
    }
}

// MARK: - Todo & Source Note Models

/// Ownership tag for meeting-extracted or personal action items.
enum CockpitTodoOwner: String, Equatable, Hashable, Sendable {
    case me
    case other

    var tagLabel: String {
        switch self {
        case .me: return "我"
        case .other: return "对方"
        }
    }
}

/// Upcoming or overdue todo item displayed in the Menu Bar Cockpit.
struct CockpitTodoItem: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let owner: CockpitTodoOwner
    let assigneeLabel: String
    let dueTimeLabel: String
    let isOverdue: Bool
    let isCompleted: Bool
    let sourceNoteTitle: String?
    let sourceNotePath: String?

    init(
        id: String,
        title: String,
        owner: CockpitTodoOwner,
        assigneeLabel: String? = nil,
        dueTimeLabel: String,
        isOverdue: Bool = false,
        isCompleted: Bool = false,
        sourceNoteTitle: String? = nil,
        sourceNotePath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.owner = owner
        let trimmedAssignee = assigneeLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.assigneeLabel = trimmedAssignee.isEmpty ? owner.tagLabel : trimmedAssignee
        self.dueTimeLabel = dueTimeLabel
        self.isOverdue = isOverdue
        self.isCompleted = isCompleted
        self.sourceNoteTitle = sourceNoteTitle
        self.sourceNotePath = sourceNotePath
    }

    /// Formats `assigneeLabel` cleanly in bracketed tag form (`[我]`, `[李明]`, `[参会人 B]`, `[对方]`) without double brackets.
    var bracketedAssigneeLabel: String {
        let trimmed = assigneeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
            return trimmed
        }
        return "[\(trimmed.isEmpty ? owner.tagLabel : trimmed)]"
    }
}

/// Citation chip linking an inline answer back to a local Markdown note.
struct CockpitNoteCitation: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let dateLabel: String
    let filePath: String

    init(id: String, title: String, dateLabel: String, filePath: String) {
        self.id = id
        self.title = title
        self.dateLabel = dateLabel
        self.filePath = filePath
    }
}

// MARK: - Dual-Stream Meeting State

/// Live state of the dual-stream (microphone + system audio) meeting recorder.
struct CockpitMeetingState: Equatable, Hashable, Sendable {
    let isRecording: Bool
    let isFinalizing: Bool
    let elapsedSeconds: Int
    let audioSourceLabel: String
    let activeTitle: String?
    let liveTranscriptPreview: String?
    let warningMessage: String?
    let finalizingStatusLabel: String?
    let startedAt: Date?

    init(
        isRecording: Bool = false,
        isFinalizing: Bool = false,
        elapsedSeconds: Int = 0,
        audioSourceLabel: String = "双轨混录中：麦克风 [我] + 系统声 [多人区分]",
        activeTitle: String? = nil,
        liveTranscriptPreview: String? = nil,
        warningMessage: String? = nil,
        finalizingStatusLabel: String? = nil,
        startedAt: Date? = nil
    ) {
        self.isRecording = isRecording
        self.isFinalizing = isFinalizing
        self.elapsedSeconds = max(0, elapsedSeconds)
        self.audioSourceLabel = audioSourceLabel
        self.activeTitle = activeTitle
        self.liveTranscriptPreview = liveTranscriptPreview
        self.warningMessage = warningMessage
        self.finalizingStatusLabel = finalizingStatusLabel
        self.startedAt = startedAt
    }

    var formattedElapsed: String {
        CockpitDurationFormatter.format(seconds: elapsedSeconds)
    }
}

// MARK: - Ephemeral Memory Disk Footprint

/// Real-time disk usage summary for `~/.capi/memory/` audio and Markdown text stores.
struct MemoryFootprintSummary: Equatable, Hashable, Sendable {
    let totalBytes: Int64
    let audioBytes: Int64
    let memoryTextBytes: Int64
    let expiredFileCount: Int
    let expiredBytes: Int64
    let memoryDirectoryPath: String

    init(
        totalBytes: Int64 = 0,
        audioBytes: Int64 = 0,
        memoryTextBytes: Int64 = 0,
        expiredFileCount: Int = 0,
        expiredBytes: Int64 = 0,
        memoryDirectoryPath: String = "~/.kooro/memory"
    ) {
        self.totalBytes = max(0, totalBytes)
        self.audioBytes = max(0, audioBytes)
        self.memoryTextBytes = max(0, memoryTextBytes)
        self.expiredFileCount = max(0, expiredFileCount)
        self.expiredBytes = max(0, expiredBytes)
        self.memoryDirectoryPath = memoryDirectoryPath
    }

    var totalFormatted: String {
        CockpitByteFormatter.format(bytes: totalBytes)
    }

    var audioFormatted: String {
        CockpitByteFormatter.format(bytes: audioBytes)
    }

    var memoryTextFormatted: String {
        CockpitByteFormatter.format(bytes: memoryTextBytes)
    }

    var expiredFormatted: String {
        CockpitByteFormatter.format(bytes: expiredBytes)
    }

    var formattedSummaryLine: String {
        "当前占用 \(totalFormatted) · 录音 \(audioFormatted) · 记忆文本 \(memoryTextFormatted)"
    }
}

// MARK: - Menu Bar Cockpit State & Callbacks

/// Semantic severity for transient Menu Bar Cockpit status banners (avoids locale-dependent substring matching).
enum CockpitBannerSeverity: String, Equatable, Hashable, Sendable {
    case info
    case success
    case warning
}

/// Cross-shard alias matching the HIG remediation contract.
typealias CockpitViewState = MenuBarCockpitState

/// Aggregated immutable view data for `MenuBarCockpitView`.
struct MenuBarCockpitState: Equatable, Sendable {
    var agentConfig: CockpitAgentConfig
    var tasks: [CockpitTaskItem]
    var selectedTaskID: String?
    var todos: [CockpitTodoItem]
    var meeting: CockpitMeetingState
    var memoryFootprint: MemoryFootprintSummary
    var launcherShortcutLabel: String
    var statusBanner: String?
    var statusBannerSeverity: CockpitBannerSeverity
    var streamItems: [CockpitStreamItem]
    var activeWorkers: [CockpitActiveWorker]
    var liveStreamingMarkdown: String?
    var liveStreamingEngineBadge: String?
    var liveStreamingEntryID: String?
    var guardrailsPreview: [String]

    /// Alias for callers referencing `liveStreamingItemID` (PM-21).
    var liveStreamingItemID: String? { liveStreamingEntryID }

    init(
        agentConfig: CockpitAgentConfig = CockpitAgentConfig(),
        tasks: [CockpitTaskItem] = [],
        selectedTaskID: String? = nil,
        todos: [CockpitTodoItem] = [],
        meeting: CockpitMeetingState = CockpitMeetingState(),
        memoryFootprint: MemoryFootprintSummary = MemoryFootprintSummary(),
        launcherShortcutLabel: String = "⌘⌘",
        statusBanner: String? = nil,
        streamItems: [CockpitStreamItem] = [],
        activeWorkers: [CockpitActiveWorker] = [],
        liveStreamingMarkdown: String? = nil,
        liveStreamingEngineBadge: String? = nil,
        guardrailsPreview: [String] = [],
        statusBannerSeverity: CockpitBannerSeverity = .info,
        liveStreamingEntryID: String? = nil
    ) {
        self.agentConfig = agentConfig
        self.tasks = tasks
        self.selectedTaskID = selectedTaskID
        self.todos = todos
        self.meeting = meeting
        self.memoryFootprint = memoryFootprint
        self.launcherShortcutLabel = launcherShortcutLabel
        self.statusBanner = statusBanner
        self.statusBannerSeverity = statusBannerSeverity
        self.streamItems = streamItems
        self.activeWorkers = activeWorkers
        self.liveStreamingMarkdown = liveStreamingMarkdown
        self.liveStreamingEngineBadge = liveStreamingEngineBadge
        self.liveStreamingEntryID = liveStreamingEntryID
        self.guardrailsPreview = guardrailsPreview
    }
}

/// Decoupled action closures for `MenuBarCockpitView` and `AgentSessionDetailView`.
struct MenuBarCockpitCallbacks: Sendable {
    var onToggleMeetingRecording: @MainActor @Sendable () -> Void
    var onOpenSettings: @MainActor @Sendable () -> Void
    var onSelectHarness: @MainActor @Sendable (String) -> Void
    var onSelectModel: @MainActor @Sendable (String) -> Void
    var onSelectEffort: @MainActor @Sendable (String) -> Void
    var onSelectTask: @MainActor @Sendable (String) -> Void
    var onBackFromTask: @MainActor @Sendable () -> Void
    var onSendTaskFollowUp: @MainActor @Sendable (String, String) -> Void
    var onCopyTaskReply: @MainActor @Sendable (String) -> Void
    var onOpenTaskLogFile: @MainActor @Sendable (String) -> Void
    var onDismissTask: @MainActor @Sendable (String) -> Void
    var onCancelTask: @MainActor @Sendable (String) -> Void
    var onApproveAction: @MainActor @Sendable (String, CockpitProposedAction) -> Void
    var onIgnoreAction: @MainActor @Sendable (String, CockpitProposedAction) -> Void
    var onGuardrailAction: @MainActor @Sendable (String, CockpitProposedAction) -> Void
    var onToggleTodoComplete: @MainActor @Sendable (String) -> Void
    var onSnoozeTodo: @MainActor @Sendable (String, Int) -> Void
    var onOpenTodoSourceNote: @MainActor @Sendable (CockpitTodoItem) -> Void
    var onOpenMemoryFolder: @MainActor @Sendable () -> Void
    var onSummonLauncher: @MainActor @Sendable () -> Void
    var onCloseCockpit: @MainActor @Sendable () -> Void
    var onQuitApp: @MainActor @Sendable () -> Void

    // Single-stream Personal Agent callbacks
    var onSendMessage: @MainActor @Sendable (String) -> Void {
        didSet { usesCustomSendMessage = true }
    }
    var onCancelWorker: @MainActor @Sendable (String) -> Void {
        didSet { usesCustomCancelWorker = true }
    }
    var onResolveStreamAction: @MainActor @Sendable (String, CockpitProposedAction, CockpitActionResolution) -> Void {
        didSet { usesCustomResolveStreamAction = true }
    }
    var onOpenStreamSourceFile: @MainActor @Sendable (String) -> Void {
        didSet { usesCustomOpenStreamSourceFile = true }
    }
    var onCopyMarkdownText: @MainActor @Sendable (String) -> Void {
        didSet { usesCustomCopyMarkdownText = true }
    }

    private(set) var usesCustomSendMessage: Bool
    private(set) var usesCustomCancelWorker: Bool
    private(set) var usesCustomResolveStreamAction: Bool
    private(set) var usesCustomOpenStreamSourceFile: Bool
    private(set) var usesCustomCopyMarkdownText: Bool

    init(
        onToggleMeetingRecording: @escaping @MainActor @Sendable () -> Void = {},
        onOpenSettings: @escaping @MainActor @Sendable () -> Void = {},
        onSelectHarness: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSelectModel: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSelectEffort: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSelectTask: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onBackFromTask: @escaping @MainActor @Sendable () -> Void = {},
        onSendTaskFollowUp: @escaping @MainActor @Sendable (String, String) -> Void = { _, _ in },
        onCopyTaskReply: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenTaskLogFile: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onDismissTask: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onCancelTask: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onApproveAction: @escaping @MainActor @Sendable (String, CockpitProposedAction) -> Void = { _, _ in },
        onIgnoreAction: @escaping @MainActor @Sendable (String, CockpitProposedAction) -> Void = { _, _ in },
        onGuardrailAction: @escaping @MainActor @Sendable (String, CockpitProposedAction) -> Void = { _, _ in },
        onToggleTodoComplete: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSnoozeTodo: @escaping @MainActor @Sendable (String, Int) -> Void = { _, _ in },
        onOpenTodoSourceNote: @escaping @MainActor @Sendable (CockpitTodoItem) -> Void = { _ in },
        onOpenMemoryFolder: @escaping @MainActor @Sendable () -> Void = {},
        onSummonLauncher: @escaping @MainActor @Sendable () -> Void = {},
        onCloseCockpit: @escaping @MainActor @Sendable () -> Void = {},
        onQuitApp: @escaping @MainActor @Sendable () -> Void = {},
        onSendMessage: (@MainActor @Sendable (String) -> Void)? = nil,
        onCancelWorker: (@MainActor @Sendable (String) -> Void)? = nil,
        onResolveStreamAction: (@MainActor @Sendable (String, CockpitProposedAction, CockpitActionResolution) -> Void)? = nil,
        onOpenStreamSourceFile: (@MainActor @Sendable (String) -> Void)? = nil,
        onCopyMarkdownText: (@MainActor @Sendable (String) -> Void)? = nil
    ) {
        self.onToggleMeetingRecording = onToggleMeetingRecording
        self.onOpenSettings = onOpenSettings
        self.onSelectHarness = onSelectHarness
        self.onSelectModel = onSelectModel
        self.onSelectEffort = onSelectEffort
        self.onSelectTask = onSelectTask
        self.onBackFromTask = onBackFromTask
        self.onSendTaskFollowUp = onSendTaskFollowUp
        self.onCopyTaskReply = onCopyTaskReply
        self.onOpenTaskLogFile = onOpenTaskLogFile
        self.onDismissTask = onDismissTask
        self.onCancelTask = onCancelTask
        self.onApproveAction = onApproveAction
        self.onIgnoreAction = onIgnoreAction
        self.onGuardrailAction = onGuardrailAction
        self.onToggleTodoComplete = onToggleTodoComplete
        self.onSnoozeTodo = onSnoozeTodo
        self.onOpenTodoSourceNote = onOpenTodoSourceNote
        self.onOpenMemoryFolder = onOpenMemoryFolder
        self.onSummonLauncher = onSummonLauncher
        self.onCloseCockpit = onCloseCockpit
        self.onQuitApp = onQuitApp
        self.usesCustomSendMessage = onSendMessage != nil
        self.usesCustomCancelWorker = onCancelWorker != nil
        self.usesCustomResolveStreamAction = onResolveStreamAction != nil
        self.usesCustomOpenStreamSourceFile = onOpenStreamSourceFile != nil
        self.usesCustomCopyMarkdownText = onCopyMarkdownText != nil
        self.onSendMessage = onSendMessage ?? { _ in }
        self.onCancelWorker = onCancelWorker ?? { _ in }
        self.onResolveStreamAction = onResolveStreamAction ?? { _, _, _ in }
        self.onOpenStreamSourceFile = onOpenStreamSourceFile ?? { _ in }
        self.onCopyMarkdownText = onCopyMarkdownText ?? { _ in }
    }
}

// MARK: - Launcher Inline Assistant Mode

/// Display mode for inline fast answers embedded inside the Root Launcher.
enum LauncherAssistantMode: Equatable, Hashable, Sendable {
    /// Two keyboard-selectable rows: background CLI handoff (`↵`) vs inline memory answer (`⌘↵`).
    case routeChoice
    /// Quick meeting recorder trigger when user types `记会` / `录音`.
    case meetingCommand
    /// Actively retrieving local memory / meeting notes for an inline answer.
    case answering
    /// Completed inline concise Markdown answer with optional note citations.
    case answered
}

// MARK: - Assistant & Memory Settings Tab State & Callbacks

/// Retention day presets for audio recordings and raw transcripts/logs.
enum MemoryRetentionPresets {
    static let audioDays: [Int] = [1, 3, 7, 14, 30]
    static let defaultAudioDays: Int = 7

    static let transcriptDays: [Int] = [7, 30, 90]
    static let defaultTranscriptDays: Int = 30

    static func audioLabel(for days: Int) -> String {
        days == defaultAudioDays ? "\(days) 天（默认）" : "\(days) 天"
    }

    static func transcriptLabel(for days: Int) -> String {
        days == defaultTranscriptDays ? "\(days) 天（默认）" : "\(days) 天"
    }
}

/// View data for `AssistantSettingsTabView`.
struct AssistantSettingsState: Equatable, Sendable {
    var agentConfig: CockpitAgentConfig
    var guardrailsMarkdown: String
    var audioRetentionDays: Int
    var transcriptRetentionDays: Int
    var syncTodosToReminders: Bool
    var footprint: MemoryFootprintSummary
    var lastCleanupSummary: String?
    var isCleaningUp: Bool

    init(
        agentConfig: CockpitAgentConfig = CockpitAgentConfig(),
        guardrailsMarkdown: String = "",
        audioRetentionDays: Int = MemoryRetentionPresets.defaultAudioDays,
        transcriptRetentionDays: Int = MemoryRetentionPresets.defaultTranscriptDays,
        syncTodosToReminders: Bool = false,
        footprint: MemoryFootprintSummary = MemoryFootprintSummary(),
        lastCleanupSummary: String? = nil,
        isCleaningUp: Bool = false
    ) {
        self.agentConfig = agentConfig
        self.guardrailsMarkdown = guardrailsMarkdown
        self.audioRetentionDays = audioRetentionDays
        self.transcriptRetentionDays = transcriptRetentionDays
        self.syncTodosToReminders = syncTodosToReminders
        self.footprint = footprint
        self.lastCleanupSummary = lastCleanupSummary
        self.isCleaningUp = isCleaningUp
    }
}

/// Decoupled action closures for `AssistantSettingsTabView`.
struct AssistantSettingsCallbacks: Sendable {
    var onSelectHarness: @MainActor @Sendable (String) -> Void
    var onSelectModel: @MainActor @Sendable (String) -> Void
    var onSelectEffort: @MainActor @Sendable (String) -> Void
    var onRefreshHarnesses: @MainActor @Sendable () -> Void
    var onUpdateGuardrails: @MainActor @Sendable (String) -> Void
    var onChangeAudioRetentionDays: @MainActor @Sendable (Int) -> Void
    var onChangeTranscriptRetentionDays: @MainActor @Sendable (Int) -> Void
    var onToggleSyncReminders: @MainActor @Sendable (Bool) -> Void
    var onCleanExpiredFiles: @MainActor @Sendable () -> Void
    var onOpenMemoryFolder: @MainActor @Sendable () -> Void

    init(
        onSelectHarness: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSelectModel: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onSelectEffort: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onRefreshHarnesses: @escaping @MainActor @Sendable () -> Void = {},
        onUpdateGuardrails: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onChangeAudioRetentionDays: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onChangeTranscriptRetentionDays: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onToggleSyncReminders: @escaping @MainActor @Sendable (Bool) -> Void = { _ in },
        onCleanExpiredFiles: @escaping @MainActor @Sendable () -> Void = {},
        onOpenMemoryFolder: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.onSelectHarness = onSelectHarness
        self.onSelectModel = onSelectModel
        self.onSelectEffort = onSelectEffort
        self.onRefreshHarnesses = onRefreshHarnesses
        self.onUpdateGuardrails = onUpdateGuardrails
        self.onChangeAudioRetentionDays = onChangeAudioRetentionDays
        self.onChangeTranscriptRetentionDays = onChangeTranscriptRetentionDays
        self.onToggleSyncReminders = onToggleSyncReminders
        self.onCleanExpiredFiles = onCleanExpiredFiles
        self.onOpenMemoryFolder = onOpenMemoryFolder
    }
}

// MARK: - Formatting Helpers

enum CockpitDurationFormatter {
    static func format(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

enum CockpitByteFormatter {
    static func format(bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let kb = 1_000.0
        let mb = 1_000_000.0
        let gb = 1_000_000_000.0
        let value = Double(clamped)
        if value >= gb {
            return String(format: "%.2f GB", value / gb)
        }
        if value >= mb {
            return String(format: "%.1f MB", value / mb)
        }
        if value >= kb {
            return String(format: "%.1f KB", value / kb)
        }
        return "\(clamped) B"
    }
}

// MARK: - Preview & Snapshot Fixtures

extension CockpitAgentConfig {
    static let sample = CockpitAgentConfig(
        supportedHarnesses: [
            CockpitHarnessItem(
                id: "claude",
                name: "Claude",
                pickerTitle: "Claude Code",
                commandName: "claude",
                executablePath: "/opt/homebrew/bin/claude",
                isAvailable: true,
                statusText: "已就绪",
                quotaText: "CLI",
                isSelected: true
            ),
            CockpitHarnessItem(
                id: "codex",
                name: "Codex",
                pickerTitle: "Codex CLI",
                commandName: "codex",
                executablePath: "/opt/homebrew/bin/codex",
                isAvailable: true,
                statusText: "已就绪",
                quotaText: "CLI",
                isSelected: false
            ),
            CockpitHarnessItem(
                id: "agy",
                name: "Antigravity",
                pickerTitle: "Antigravity",
                commandName: "agy",
                executablePath: "/usr/local/bin/agy",
                isAvailable: true,
                statusText: "已就绪",
                quotaText: "CLI",
                isSelected: false
            )
        ],
        selectedHarnessID: "claude",
        availableModels: [
            CockpitModelOption(id: "default", title: "跟随 CLI 默认"),
            CockpitModelOption(id: "sonnet", title: "Claude Sonnet"),
            CockpitModelOption(id: "opus", title: "Claude Opus"),
            CockpitModelOption(id: "fable", title: "Claude Fable"),
            CockpitModelOption(id: "haiku", title: "Claude Haiku")
        ],
        selectedModelID: "sonnet",
        effortOptions: CockpitEffortOption.standardOptions,
        selectedEffortID: "medium",
        permissionModeLabel: "Auto 权限"
    )
}

extension MenuBarCockpitState {
    static let sample = MenuBarCockpitState(
        agentConfig: .sample,
        tasks: [
            CockpitTaskItem(
                id: "task-cpu",
                promptSummary: "排查 Mac 为什么突然变卡且风扇狂转",
                harnessName: "Claude",
                modelLabel: "Claude Sonnet",
                status: .awaitingApproval,
                elapsedSeconds: 14,
                diagnosisSummary: "检测到孤立的 **mds_stores** 索引子进程持续占用 `186%` CPU，已自动避开正在运行的 OrbStack 容器。",
                proposedActions: [
                    CockpitProposedAction(
                        id: "act-1",
                        title: "温和重启异常的 mds_stores 索引进程",
                        command: "kill -15 48210",
                        targetEntity: "mds_stores",
                        reason: "系统将自动拉起新进程，不会丢失索引数据",
                        isDestructive: false
                    )
                ],
                messages: [
                    CockpitChatMessage(
                        id: "msg-cpu-1",
                        isUser: true,
                        authorLabel: "我",
                        timestampLabel: "15:42",
                        markdownText: "排查 Mac 为什么突然变卡且风扇狂转"
                    ),
                    CockpitChatMessage(
                        id: "msg-cpu-2",
                        isUser: false,
                        authorLabel: "Claude",
                        timestampLabel: "15:42",
                        markdownText: """
                        ### 排查结果
                        已直接执行 `ps` 与 `vm_stat` 检查，当前 **CPU 瓶颈** 来自 Spotlight 索引子进程：

                        - `mds_stores` (PID `48210`) 持续占用 **186.4% CPU**，运行已超 40 分钟
                        - OrbStack 内的 `redis` 与 `postgres` 容器合计仅占 **4.2% CPU**，按你的红线规则保持不动

                        ```bash
                        PID    %CPU  MEM   COMMAND
                        48210  186.4 1.8G  /System/Library/Frameworks/CoreServices.framework/mds_stores
                        19042   14.1 620M  Google Chrome Helper (Renderer)
                        ```
                        """
                    ),
                    CockpitChatMessage(
                        id: "msg-cpu-3",
                        isUser: true,
                        authorLabel: "我",
                        timestampLabel: "15:43",
                        markdownText: "重启这个进程会导致文件搜索丢失吗？如果安全就给我一条温和处理的命令。"
                    ),
                    CockpitChatMessage(
                        id: "msg-cpu-4",
                        isUser: false,
                        authorLabel: "Claude",
                        timestampLabel: "15:43",
                        markdownText: "不会丢失任何文件或已有索引。发送 `SIGTERM` (`kill -15`) 后，**launchd** 会在数秒内拉起干净的 `mds_stores` 进程并从上次检查点续跑。你可以确认下方操作：",
                        proposedActions: [
                            CockpitProposedAction(
                                id: "act-1",
                                title: "温和重启异常的 mds_stores 索引进程",
                                command: "kill -15 48210",
                                targetEntity: "mds_stores",
                                reason: "系统将自动拉起新进程，不会丢失索引数据",
                                isDestructive: false
                            )
                        ]
                    )
                ],
                episodeFilePath: "~/.kooro/memory/episodes/qa-task-cpu.md"
            ),
            CockpitTaskItem(
                id: "task-fx",
                promptSummary: "美金对人民币汇率",
                harnessName: "Claude",
                modelLabel: "Claude Sonnet",
                status: .completed,
                elapsedSeconds: 6,
                diagnosisSummary: "实时参考汇率 **1 USD ≈ 7.24 CNY**（`100 USD ≈ 724.10 CNY`），已通过联网查询确认。",
                messages: [
                    CockpitChatMessage(
                        id: "msg-fx-1",
                        isUser: true,
                        authorLabel: "我",
                        timestampLabel: "15:28",
                        markdownText: "美金对人民币汇率"
                    ),
                    CockpitChatMessage(
                        id: "msg-fx-2",
                        isUser: false,
                        authorLabel: "Claude",
                        timestampLabel: "15:28",
                        markdownText: """
                        ### 实时美元兑人民币汇率
                        - **参考汇率**：`1 USD = 7.2410 CNY`
                        - **反向换算**：`1 CNY ≈ 0.1381 USD`
                        - **常用金额**：`100 USD ≈ 724.10 CNY` · `1,000 USD ≈ 7,241.00 CNY`
                        """
                    )
                ],
                episodeFilePath: "~/.kooro/memory/episodes/qa-task-fx.md"
            ),
            CockpitTaskItem(
                id: "task-log",
                promptSummary: "汇总今天上午两场评审会的接口变更",
                harnessName: "Codex",
                modelLabel: "默认模型",
                status: .running,
                elapsedSeconds: 27,
                liveOutputPreview: "正在检索今天上午两场评审会纪要并比对 REST/WebSocket 字段差异…"
            )
        ],
        selectedTaskID: nil,
        todos: [
            CockpitTodoItem(
                id: "todo-1",
                title: "确认 v0.2 菜单栏交互切图与快捷键文案",
                owner: .me,
                dueTimeLabel: "今天 16:00",
                isOverdue: false,
                isCompleted: false,
                sourceNoteTitle: "Kooro v0.2 设计评审",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-03-kooro-v02.md"
            ),
            CockpitTodoItem(
                id: "todo-2",
                title: "补齐 ScreenCaptureKit 系统音频回落测试",
                owner: .other,
                dueTimeLabel: "逾期 25m",
                isOverdue: true,
                isCompleted: false,
                sourceNoteTitle: "音频双轨技术同步",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-03-audio-sync.md"
            ),
            CockpitTodoItem(
                id: "todo-3",
                title: "整理开源贡献者 HarnessAdapter 接入模板",
                owner: .me,
                dueTimeLabel: "明天 11:00",
                isOverdue: false,
                isCompleted: false,
                sourceNoteTitle: "开源发布排期",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-02-oss-plan.md"
            )
        ],
        meeting: CockpitMeetingState(
            isRecording: true,
            elapsedSeconds: 862,
            audioSourceLabel: "双轨：麦克风 + 系统声"
        ),
        memoryFootprint: MemoryFootprintSummary(
            totalBytes: 12_400_000,
            audioBytes: 11_800_000,
            memoryTextBytes: 600_000,
            expiredFileCount: 2,
            expiredBytes: 4_200_000
        ),
        launcherShortcutLabel: "⌘⌘"
    )

    /// Rich single-stream Personal Agent fixture covering `⌘⌘` inquiry, Auto diagnosis with
    /// embedded action approval + memory footprints, dual-track multi-speaker meeting brief,
    /// cross-engine `Codex` follow-up, active background worker, and multi-assignee todos.
    static let singleStreamSample = MenuBarCockpitState(
        agentConfig: .sample,
        todos: [
            CockpitTodoItem(
                id: "ss-todo-1",
                title: "确认 v0.3 单流菜单栏交互与顶栏大脑抽屉文案",
                owner: .me,
                assigneeLabel: "我",
                dueTimeLabel: "今天 17:30",
                isOverdue: false,
                isCompleted: false,
                sourceNoteTitle: "Kooro 单流交互评审",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-03-single-stream/summary.md"
            ),
            CockpitTodoItem(
                id: "ss-todo-2",
                title: "补齐 ScreenCaptureKit 系统音频回落与多人声纹聚类测试",
                owner: .other,
                assigneeLabel: "李明",
                dueTimeLabel: "逾期 25m",
                isOverdue: true,
                isCompleted: false,
                sourceNoteTitle: "音频双轨技术同步",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-03-audio-sync/summary.md"
            ),
            CockpitTodoItem(
                id: "ss-todo-3",
                title: "补充 Homebrew Formula 与开源贡献者接入文档",
                owner: .other,
                assigneeLabel: "参会人 B",
                dueTimeLabel: "明天 11:00",
                isOverdue: false,
                isCompleted: false,
                sourceNoteTitle: "开源发布排期",
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-02-oss-plan/summary.md"
            )
        ],
        meeting: CockpitMeetingState(
            isRecording: false,
            isFinalizing: false,
            elapsedSeconds: 0,
            audioSourceLabel: "双轨混录中：麦克风 [我] + 系统声 [多人区分]",
            activeTitle: nil,
            liveTranscriptPreview: nil
        ),
        memoryFootprint: MemoryFootprintSummary(
            totalBytes: 12_400_000,
            audioBytes: 11_800_000,
            memoryTextBytes: 600_000,
            expiredFileCount: 2,
            expiredBytes: 4_200_000
        ),
        launcherShortcutLabel: "⌘⌘",
        streamItems: [
            CockpitStreamItem(
                id: "stream-1",
                kind: .user,
                timestampLabel: "15:40",
                viaLauncher: true,
                markdownBody: "排查 Mac 为什么突然变卡且风扇狂转"
            ),
            CockpitStreamItem(
                id: "stream-2",
                kind: .capi,
                timestampLabel: "15:41",
                engineBadge: "Claude · Sonnet",
                markdownBody: """
                ### Auto 排查结论
                已直接执行 `ps` 与 `vm_stat`，当前 **CPU 瓶颈** 来自异常 Spotlight 索引子进程：

                - `mds_stores` (PID `48210`) 持续占用 **186.4% CPU**，已卡住 42 分钟
                - OrbStack 内的 `redis` / `postgres` 容器合计仅占 **4.2% CPU**，已按红线跳过

                ```bash
                PID    %CPU  MEM   COMMAND
                48210  186.4 1.8G  /System/Library/Frameworks/CoreServices.framework/mds_stores
                19042   14.1 620M  Google Chrome Helper (Renderer)
                ```
                """,
                proposedActions: [
                    CockpitProposedAction(
                        id: "ss-act-1",
                        title: "温和重启异常的 mds_stores 索引进程",
                        command: "kill -15 48210",
                        targetEntity: "mds_stores",
                        reason: "launchd 会在数秒内拉起新进程，不会丢失文件与索引",
                        isDestructive: false,
                        resolution: .pending
                    ),
                    CockpitProposedAction(
                        id: "ss-act-0",
                        title: "跳过重启 OrbStack 本地容器",
                        command: "orb restart",
                        targetEntity: "OrbStack",
                        reason: "匹配用户红线规则",
                        isDestructive: true,
                        resolution: .guardrailed,
                        resolutionNote: "命中 GUARDRAILS.md"
                    )
                ],
                memoryFootprints: [
                    "偏好：排查卡顿时默认跳过 OrbStack / Docker 容器"
                ],
                sourceNotePath: "~/.kooro/memory/episodes/2026-12-03-cpu-diagnosis.md"
            ),
            CockpitStreamItem(
                id: "stream-3",
                kind: .meetingBrief,
                timestampLabel: "15:48",
                engineBadge: "双轨纪要 · 3 人",
                markdownBody: """
                ### 音频双轨技术同步（14:55 – 15:46）
                - **[我]**：单流驾驶舱彻底去掉 Session 列表，所有对话与纪要按时间线汇流
                - **[李明]**：系统声权限拒绝时自动降级到单轨麦克风，并在顶栏给出轻提示
                - **[参会人 B]**：开源发布前补齐 `README` 与 `HarnessAdapter` 扩展示例
                """,
                memoryFootprints: [
                    "沉淀 3 条多人待办（[我] / [李明] / [参会人 B]）与会议摘要"
                ],
                sourceNotePath: "~/.kooro/memory/meetings/2026-12-03-audio-sync/summary.md"
            ),
            CockpitStreamItem(
                id: "stream-4",
                kind: .user,
                timestampLabel: "15:52",
                viaLauncher: false,
                markdownBody: "切到 Codex 接着刚才李明说的，给我一段权限不足时降级单轨麦克风的 Swift 骨架"
            ),
            CockpitStreamItem(
                id: "stream-5",
                kind: .capi,
                timestampLabel: "15:52",
                engineBadge: "Codex · 默认",
                markdownBody: """
                已承接 15:48 会议上下文，最小回落骨架如下：

                ```swift
                func startCapture() async throws -> AudioTrackMode {
                    guard await hasScreenAudioPermission() else {
                        return try startMicOnlyFallback(banner: "系统声未授权，已降级单轨")
                    }
                    return try await startDualTrackCapture()
                }
                ```
                """,
                memoryFootprints: [
                    "跨引擎续聊已继承 `2026-12-03-audio-sync` 上下文"
                ]
            )
        ],
        activeWorkers: [
            CockpitActiveWorker(
                id: "worker-schema-diff",
                title: "比对上午两场评审会的接口字段变更",
                harnessName: "Codex",
                elapsedSeconds: 27,
                livePreview: "正在检索 meetings/2026-12-03 并汇总 REST 字段差异…"
            )
        ],
        liveStreamingMarkdown: nil,
        liveStreamingEngineBadge: nil,
        guardrailsPreview: [
            "严禁停止或重启 Docker / OrbStack 容器",
            "禁止直接执行 rm -rf 删除用户目录文件",
            "修改系统配置前必须先给出完整命令供确认"
        ]
    )
}

extension AssistantSettingsState {
    static let sample = AssistantSettingsState(
        agentConfig: .sample,
        guardrailsMarkdown: """
        - 严禁停止或重启 Docker / OrbStack 容器
        - 禁止直接执行 rm -rf 删除用户目录文件
        - 修改系统配置前必须先给出完整命令供确认
        """,
        audioRetentionDays: 7,
        transcriptRetentionDays: 30,
        syncTodosToReminders: true,
        footprint: MenuBarCockpitState.sample.memoryFootprint
    )
}
