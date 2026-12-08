import AppKit
import CapiCore
import Combine
import Foundation
import Observation
import os

/// Lightweight opt-in telemetry counters used by `--verify-uiux-gates` and `--verify-live-panel`
/// to verify `LazyVStack` virtualization and zero scroll-time selection churn with zero production overhead.
@MainActor
enum LauncherScrollTelemetry {
    static var isRecording: Bool = false
    static var rowBodyEvaluations: Int = 0
    static var selectionMutations: Int = 0

    static func reset() {
        rowBodyEvaluations = 0
        selectionMutations = 0
    }

    @inline(__always)
    static func recordRowBodyEvaluation() {
        if isRecording {
            rowBodyEvaluations &+= 1
        }
    }

    @inline(__always)
    static func recordSelectionMutation() {
        if isRecording {
            selectionMutations &+= 1
        }
    }
}

private final class CachedDateFormatter: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let formatter: DateFormatter

    init(dateFormat: String, localeIdentifier: String = "en_US_POSIX") {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: localeIdentifier)
        fmt.dateFormat = dateFormat
        self.formatter = fmt
    }

    func string(from date: Date) -> String {
        lock.withLock { formatter.string(from: date) }
    }
}

/// Debug / headless verification overrides for macOS accessibility display flags (PM-01, PM-20).
struct CapiAccessibilityOverrides: Equatable, Sendable {
    var reduceMotion: Bool?
    var reduceTransparency: Bool?
    var increaseContrast: Bool?

    init(
        reduceMotion: Bool? = nil,
        reduceTransparency: Bool? = nil,
        increaseContrast: Bool? = nil
    ) {
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast
    }
}

private final class StreamingChunkAccumulator: Sendable {
    private struct Storage {
        var buffer = ""
        var lastPushUptime: TimeInterval = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: Storage())

    func append(_ chunk: String, minInterval: TimeInterval = 0.045) -> String? {
        guard !chunk.isEmpty else { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        let rawBufferToClean: String? = state.withLock { s in
            s.buffer.append(chunk)
            guard (now - s.lastPushUptime) >= minInterval else { return nil }
            s.lastPushUptime = now
            return s.buffer
        }
        guard let rawBufferToClean else { return nil }
        let preview = HarnessTaskRunner.cleanStreamingPreview(rawBufferToClean)
        return preview.isEmpty ? nil : preview
    }
}

enum SurfaceMode: Equatable {
    case launcher
    case clipboard
}

enum LauncherToastStyle: Equatable {
    case success
    case warning
}

struct ContextualAction: Identifiable, Equatable {
    let id: String
    let title: String
    let symbolName: String
    let shortcut: String
    let isDestructive: Bool
}

struct LauncherSection: Identifiable, Equatable {
    let id: String
    let title: String
    let rows: [RankedLauncherItem]
}

enum LauncherStageMode: Equatable, Hashable, Sendable {
    case idle
    case running(workerID: UUID)
    case fast
    case recall(entryID: UUID)
    case meeting
}

enum LauncherAgentRoute: String, Equatable, Hashable, Sendable {
    case background
    case fastAnswer
}

struct FastConversationTurn: Identifiable, Equatable, Sendable {
    let id: UUID
    let query: String
    let answerMarkdown: String
    let citations: [CockpitNoteCitation]
}

struct LauncherSteeringNote: Identifiable, Equatable, Sendable {
    let id = UUID()
    let text: String
    let elapsed: String
}

struct RankedWindowSnapItem: Equatable, Sendable {
    let action: WindowSnapAction
    let match: SearchMatchResult?
    let totalScore: Double
}

struct RankedSnippetItem: Equatable, Sendable {
    let item: SnippetItem
    let match: SearchMatchResult?
    let totalScore: Double
}

struct RankedScriptCommandItem: Equatable, Sendable {
    let command: ScriptCommandItem
    let inlineArgument: String
    let match: SearchMatchResult?
    let totalScore: Double
}

enum LauncherTrayItem: Identifiable, Equatable {
    case liveMeeting(isFinalizing: Bool, title: String, subtitle: String, elapsedLabel: String, hasWarning: Bool)
    case updateReady(tagName: String, title: String, subtitle: String)
    case updateAvailable(tagName: String, title: String, subtitle: String)
    case runningWorker(workerID: UUID, title: String, subtitle: String)
    case approvalEntry(entryID: UUID, title: String, subtitle: String)
    case recallEntry(entryID: UUID, title: String, subtitle: String)
    case calculator(CalculatorResult)
    case quicklink(QuicklinkMatch)
    case snippet(RankedSnippetItem)
    case windowSnap(RankedWindowSnapItem)
    case scriptCommand(RankedScriptCommandItem)
    case fileHit(FileSearchHit)
    case app(RankedLauncherItem)

    var id: String {
        switch self {
        case .liveMeeting:
            return "tray-live-meeting"
        case .updateReady(let tag, _, _):
            return "tray-update-ready-\(tag)"
        case .updateAvailable(let tag, _, _):
            return "tray-update-available-\(tag)"
        case .runningWorker(let id, _, _):
            return "tray-worker-\(id.uuidString)"
        case .approvalEntry(let id, _, _):
            return "tray-approval-\(id.uuidString)"
        case .recallEntry(let id, _, _):
            return "tray-recall-\(id.uuidString)"
        case .calculator(let calc):
            return "tray-calc-\(calc.normalizedExpression)-\(calc.categoryBadge)"
        case .quicklink(let match):
            return "tray-quicklink-\(match.item.id.uuidString)"
        case .snippet(let ranked):
            return "tray-snippet-\(ranked.item.id.uuidString)"
        case .windowSnap(let ranked):
            return "tray-win-\(ranked.action.rawValue)"
        case .scriptCommand(let ranked):
            return "tray-script-\(ranked.command.id)"
        case .fileHit(let hit):
            return "tray-file-\(hit.id)"
        case .app(let ranked):
            return "tray-app-\(ranked.id)"
        }
    }

    var isAgentGroup: Bool {
        switch self {
        case .liveMeeting, .updateReady, .updateAvailable, .runningWorker, .approvalEntry, .recallEntry:
            return true
        case .calculator, .quicklink, .snippet, .windowSnap, .scriptCommand, .fileHit, .app:
            return false
        }
    }

    var isTallRow: Bool {
        switch self {
        case .liveMeeting, .updateReady, .updateAvailable, .runningWorker, .approvalEntry, .recallEntry, .calculator:
            return true
        case .quicklink, .snippet, .windowSnap, .scriptCommand, .fileHit, .app:
            return false
        }
    }
}

/// Central `@Observable @MainActor` state container driving Capi's Launcher, Clipboard History,
/// Contextual Actions Popover, Menu Bar Cockpit, Dual-Stream Meeting Recorder, Local Memory Vault,
/// Coding Plan Harness Router, and Settings surfaces.
@Observable
@MainActor
final class CapiAppModel {
    // Core Dependencies
    let preferencesStore: PreferencesStore
    let frecencyStore: FrecencyStore
    let clipboardStore: ClipboardStore
    let appScanner: AppScanner
    var clipboardMonitor: ClipboardMonitor?

    // v0.2 Personal Assistant, Memory & Meeting Dependencies
    let memoryVault: FileMemoryVault
    let timelineStore: PersonalTimelineStore
    let memoryAssimilator = MemoryAssimilator()
    let harnessRegistry: HarnessRegistry
    let harnessRunner: HarnessTaskRunner
    let todoStore: TodoStore
    let meetingRecorder: MeetingRecorder
    let reminderScheduler: ReminderScheduler
    let updateService: AppUpdateService

    // Raycast Baseline Parity Subsystems
    let quicklinkStore: QuicklinkStore
    let snippetStore: SnippetStore
    let scriptCommandStore: ScriptCommandStore
    let fileSearchService: LocalFileSearchService

    // Callbacks wired by AppDelegate
    var onDismissPanel: (() -> Void)?
    var onDismissPanelRestoringFocus: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenCockpit: (() -> Void)?
    var onCloseCockpit: (() -> Void)?
    var onSummonLauncher: (() -> Void)?
    var onPreferencesChanged: ((CapiPreferences) -> Void)?
    var onPanelHeightNeeded: ((CGFloat) -> Void)?
    var onPanelSizeNeeded: ((CGFloat, CGFloat) -> Void)?
    var onQueryEffectiveScale: (() -> CGFloat?)?
    var onResetPanelPosition: (() -> Void)?
    var onStatusBarNeedsUpdate: (() -> Void)?
    var onDeliverNotification: ((_ identifier: String, _ title: String, _ body: String, _ category: String, _ userInfo: [String: String]) -> Void)?
    var onOpenFileOverride: ((URL) -> Void)?
    var onOpenURLOverride: ((URL) -> Void)?

    // Snapshot testing flag (renders pure SwiftUI caret text inside ImageRenderer, suppresses live probes/timers)
    var isSnapshotMode = false

    // Accessibility display preferences (PM-01: synced from NSWorkspace + debug overrides for HeadlessRunner)
    var prefersReducedMotion: Bool = false
    var prefersReducedTransparency: Bool = false
    var prefersIncreasedContrast: Bool = false
    var accessibilityGeneration: Int = 0
    var accessibilityOverrides: CapiAccessibilityOverrides? = nil {
        didSet {
            if accessibilityOverrides != oldValue {
                refreshAccessibilityPreferences()
            }
        }
    }
    @ObservationIgnored private var accessibilityObserverCancellable: AnyCancellable?
    @ObservationIgnored private var systemPermissionObservers: [NSObjectProtocol] = []

    // Synchronous panel size flush & scroll telemetry (Step 4)
    @ObservationIgnored private var isFlushingPanelSize: Bool = false
    @ObservationIgnored private var lastNotifiedPanelWidth: CGFloat?
    @ObservationIgnored private var lastNotifiedPanelHeight: CGFloat?
    @ObservationIgnored private var lastNotifiedZoomScale: CGFloat?

    // Cached thread-safe date formatters (PM-07: zero per-second DateFormatter allocations)
    private nonisolated static let hourMinuteFormatter = CachedDateFormatter(dateFormat: "HH:mm")
    private nonisolated static let monthDayHourMinuteFormatter = CachedDateFormatter(dateFormat: "MM-dd HH:mm")
    private nonisolated static let monthDayFormatter = CachedDateFormatter(dateFormat: "MM-dd")

    // Preferences
    var preferences: CapiPreferences

    // Surface state
    let mascot = MascotController()
    var surfaceMode: SurfaceMode = .launcher
    var openedClipboardFromLauncher: Bool = false
    var launcherStageMode: LauncherStageMode = .idle {
        didSet {
            if launcherStageMode != oldValue {
                measuredLauncherStageHeight = nil
                syncMascotContext()
                notifyDesiredPanelHeight()
            }
        }
    }
    var launcherAgentRoute: LauncherAgentRoute = .fastAnswer
    var fastConversationHistory: [FastConversationTurn] = []
    var fastTurnGeneration: Int = 0
    var dismissedLauncherTrayEntryIDs: Set<UUID> = []
    var workerSteeringNotes: [UUID: [LauncherSteeringNote]] = [:]
    var cancelledWorkersInStage: [UUID: CockpitActiveWorker] = [:]
    var lastFastQuery: String = ""
    var isStreamingInlineAnswer: Bool = false
    var launcherPastedChips: [ComposerPastedChip] = []
    var launcherComposerHeight: CGFloat = 22
    var measuredLauncherStageHeight: CGFloat?
    @ObservationIgnored private var inlineAnswerCancelClosure: (@Sendable () -> Void)?
    @ObservationIgnored private var fileSearchTask: Task<Void, Never>?
    private var wasAgentIntent: Bool = false

    // Raycast Baseline Observable State
    var quicklinks: [QuicklinkItem] = []
    var snippets: [SnippetItem] = []
    var scriptCommands: [ScriptCommandItem] = []
    var currentCalculatorResult: CalculatorResult?
    var matchedQuicklinks: [QuicklinkMatch] = []
    var matchedSnippets: [RankedSnippetItem] = []
    var matchedWindowSnaps: [RankedWindowSnapItem] = []
    var matchedScriptCommands: [RankedScriptCommandItem] = []
    var fileSearchHits: [FileSearchHit] = []
    var isSearchingFiles: Bool = false
    var pendingConfirmedScriptID: String?
    var lastProductivityImportMessage: String?

    var launcherQuery: String = "" {
        didSet {
            if launcherQuery != oldValue {
                let didIncreaseLength = launcherQuery.count > oldValue.count
                if launcherQuery.isEmpty {
                    launcherComposerHeight = 22
                }
                if launcherStageMode == .idle {
                    measuredLauncherStageHeight = nil
                    resetInlineAssistantSession()
                    recomputeLauncherResults()
                    let nowAgent = isAgentComposeIntent
                    if !isSnapshotMode {
                        if nowAgent && !wasAgentIntent {
                            mascot.impulse(hopVy: -38, roll: -0.11, wideMs: 520)
                        } else if didIncreaseLength && !launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            mascot.impulse(squash: 0.95)
                        }
                    }
                    wasAgentIntent = nowAgent
                } else if !isSnapshotMode && didIncreaseLength {
                    mascot.impulse(squash: 0.96)
                }
                syncMascotContext()
            }
        }
    }
    var clipboardQuery: String = "" {
        didSet {
            if clipboardQuery != oldValue {
                recomputeClipboardEntries()
            }
        }
    }
    var clipboardFilter: ClipboardFilterCategory = .all {
        didSet {
            if clipboardFilter != oldValue {
                recomputeClipboardEntries()
            }
        }
    }

    // Focus trigger incremented whenever the panel is summoned or mode switches
    var searchFocusTrigger: Int = 0

    // Discovered items & filtered results
    var allLauncherItems: [LauncherItem] = []
    var rankedLauncherItems: [RankedLauncherItem] = []
    var launcherSections: [LauncherSection] = []
    private var appDirectoryWatcher: AppDirectoryWatcher?
    private var lastAppDirectoryFingerprint: UInt64 = 0
    private var appRescanTask: Task<Void, Never>?
    private var lastEmptyMatchRescanUptime: TimeInterval = 0
    var selectedLauncherIndex: Int = 0 {
        didSet {
            if selectedLauncherIndex != oldValue {
                LauncherScrollTelemetry.recordSelectionMutation()
                syncMascotContext()
            }
        }
    }
    var keyboardSelectionGeneration: Int = 0
    var hoveredLauncherID: String?

    var filteredClipboardEntries: [ClipboardEntry] = []
    var selectedClipboardID: UUID?
    var hoveredClipboardID: UUID?
    var totalClipboardCount: Int = 0

    // Contextual Actions Popover (`⌘K`)
    var isActionsPopoverOpen: Bool = false
    var selectedActionIndex: Int = 0

    // Transient footer feedback (e.g. "已复制", "已固定", "已写入常驻红线", or permission warning)
    var statusMessage: String?
    var statusToastStyle: LauncherToastStyle = .success
    private var statusClearTask: Task<Void, Never>?

    // Frontmost app captured right before summoning the panel
    weak var previousFrontmostApp: NSRunningApplication?

    // Accessibility & launch-at-login cached flags for Settings UI
    var isAccessibilityTrusted: Bool = PasteService.isAccessibilityTrusted
    var isLaunchAtLoginEnabled: Bool = AppActionService.isLaunchAtLoginEnabled

    // MARK: - v0.2 Assistant, Memory, Meeting & Cockpit Observable State

    var harnessStatuses: [HarnessStatus] = []
    var hasProbedHarnesses: Bool = false
    var timelineEntries: [TimelineEntry] = []
    var activeWorkers: [ActiveWorkerInfo] = []
    var agentTasks: [AgentTaskRecord] = []
    var selectedCockpitTaskID: String?
    var todos: [TodoItem] = []
    var guardrailsMarkdown: String = ""
    var storageFootprint: StorageFootprint = StorageFootprint()
    var lastCleanupSummary: String?
    var isCleaningUpMemory: Bool = false
    var cockpitStatusBanner: String?
    var cockpitStatusBannerSeverity: CockpitBannerSeverity = .info
    private var cockpitBannerClearTask: Task<Void, Never>?

    // Meeting UI state synchronized with `meetingRecorder`
    var isMeetingRecording: Bool = false
    var isMeetingSystemAudioCaptured: Bool = false
    var isFinalizingMeeting: Bool = false
    var activeMeetingTitle: String?
    var meetingStartedAt: Date?
    var meetingLiveTranscriptPreview: String?
    var meetingWarningMessage: String?
    var meetingErrorMessage: String?
    var meetingFinalizingStatusLabel: String?
    private var isMeetingSpeechPermissionMissing: Bool = false
    private var latestMeetingPartialChannel: MeetingSpeaker?
    private var meetingCancellables: Set<AnyCancellable> = []

    // Zero-idle-polling 1s ticker (only active while recording or an agent task is `.running`)
    var tickerNow: Date = Date()
    private var activeTickTask: Task<Void, Never>?

    // Auto-Update observable state
    var updateStatus: AppUpdateStatus = .idle
    private var periodicUpdateTask: Task<Void, Never>?

    // Launcher Inline Assistant state
    var assistantInlineMode: LauncherAssistantMode = .routeChoice
    var assistantAnswerMarkdown: String = ""
    var assistantSourceCitations: [CockpitNoteCitation] = []
    var assistantErrorMessage: String?
    private var inlineAnswerTask: Task<Void, Never>?
    private var guardrailsSaveTask: Task<Void, Never>?

    init(
        preferencesStore: PreferencesStore = PreferencesStore(),
        frecencyStore: FrecencyStore = FrecencyStore(),
        clipboardStore: ClipboardStore? = nil,
        appScanner: AppScanner = AppScanner(),
        memoryVault: FileMemoryVault? = nil,
        timelineStore: PersonalTimelineStore? = nil,
        harnessRegistry: HarnessRegistry = HarnessRegistry(),
        harnessRunner: HarnessTaskRunner? = nil,
        todoStore: TodoStore? = nil,
        meetingRecorder: MeetingRecorder? = nil,
        reminderScheduler: ReminderScheduler? = nil,
        updateService: AppUpdateService = AppUpdateService(),
        quicklinkStore: QuicklinkStore? = nil,
        snippetStore: SnippetStore? = nil,
        scriptCommandStore: ScriptCommandStore? = nil,
        fileSearchService: LocalFileSearchService = LocalFileSearchService(),
        isSnapshotMode: Bool = false
    ) {
        self.preferencesStore = preferencesStore
        self.frecencyStore = frecencyStore
        let loadedPrefs = preferencesStore.load()
        self.preferences = loadedPrefs
        self.clipboardStore = clipboardStore ?? ClipboardStore(
            maxItems: loadedPrefs.maxClipboardItems,
            privacyFilter: loadedPrefs.clipboardPrivacyFilter
        )
        self.appScanner = appScanner

        let resolvedVault = memoryVault ?? FileMemoryVault()
        self.memoryVault = resolvedVault
        let resolvedTimelineStore = timelineStore ?? PersonalTimelineStore(
            fileURL: resolvedVault.rootURL.appendingPathComponent("timeline.json", isDirectory: false)
        )
        self.timelineStore = resolvedTimelineStore
        self.harnessRegistry = harnessRegistry
        self.harnessRunner = harnessRunner ?? HarnessTaskRunner(
            registry: harnessRegistry,
            vault: resolvedVault
        )
        let resolvedTodoStore = todoStore ?? TodoStore(directoryURL: resolvedVault.rootURL)
        self.todoStore = resolvedTodoStore
        self.meetingRecorder = meetingRecorder ?? MeetingRecorder(
            meetingsBaseDirectory: resolvedVault.meetingsDirectoryURL,
            audioRetentionInterval: TimeInterval(max(1, loadedPrefs.audioRetentionDays)) * 86_400,
            transcriptRetentionInterval: TimeInterval(max(1, loadedPrefs.transcriptRetentionDays)) * 86_400
        )
        self.reminderScheduler = reminderScheduler ?? ReminderScheduler(
            todoStore: resolvedTodoStore,
            syncToAppleReminders: loadedPrefs.syncTodosToAppleReminders
        )
        self.updateService = updateService
        let snapshotStoresRoot = isSnapshotMode
            ? FileManager.default.temporaryDirectory
                .appendingPathComponent("capi-snapshot-stores-\(UUID().uuidString)", isDirectory: true)
            : nil
        let resolvedQuicklinkStore = quicklinkStore ?? QuicklinkStore(
            fileURL: snapshotStoresRoot?.appendingPathComponent("quicklinks.json", isDirectory: false)
                ?? QuicklinkStore.defaultFileURL
        )
        let resolvedSnippetStore = snippetStore ?? SnippetStore(
            fileURL: snapshotStoresRoot?.appendingPathComponent("snippets.json", isDirectory: false)
                ?? SnippetStore.defaultFileURL
        )
        let resolvedScriptStore = scriptCommandStore ?? ScriptCommandStore(
            scriptsDirectory: snapshotStoresRoot?.appendingPathComponent("scripts", isDirectory: true)
                ?? ScriptCommandStore.defaultScriptsDirectory
        )
        self.quicklinkStore = resolvedQuicklinkStore
        self.snippetStore = resolvedSnippetStore
        self.scriptCommandStore = resolvedScriptStore
        self.fileSearchService = fileSearchService
        self.isSnapshotMode = isSnapshotMode
        if isSnapshotMode {
            self.tickerNow = Date(timeIntervalSince1970: 1_765_008_000)
            self.mascot.setPanelVisible(false, isSnapshotMode: true, reduceMotion: true)
        }

        // Lightweight local reads only; never block cold start on CLI probes or reaping
        self.quicklinks = resolvedQuicklinkStore.items
        self.snippets = resolvedSnippetStore.items
        self.scriptCommands = resolvedScriptStore.commands
        self.guardrailsMarkdown = resolvedVault.readGuardrails()
        self.timelineEntries = resolvedTimelineStore.entries
        self.todos = resolvedTodoStore.items
        refreshAccessibilityPreferences()
        if !isSnapshotMode {
            accessibilityObserverCancellable = NSWorkspace.shared.notificationCenter
                .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.refreshAccessibilityPreferences()
                    }
                }
            if !PasteService.isRunningUnderAutomatedTest {
                let tccObserver = DistributedNotificationCenter.default().addObserver(
                    forName: NSNotification.Name("com.apple.accessibility.api"),
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(150))
                        self?.refreshSystemPermissions()
                    }
                }
                let activeObserver = NotificationCenter.default.addObserver(
                    forName: NSApplication.didBecomeActiveNotification,
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.refreshSystemPermissions()
                    }
                }
                systemPermissionObservers = [tccObserver, activeObserver]
            }
            wireMeetingRecorderObservation()
        }
        recomputeClipboardEntries()
        syncMascotContext()
    }

    // MARK: - Accessibility Display Preferences (PM-01)

    /// Effective material style after applying macOS Reduce Transparency (PM-10).
    var effectiveMaterialStyle: MaterialStyle {
        preferences.effectiveMaterialStyle(reduceTransparency: prefersReducedTransparency)
    }

    /// Reads `NSWorkspace` accessibility display preferences (honoring `accessibilityOverrides` in tests)
    /// and bumps `accessibilityGeneration` so SwiftUI and AppKit consumers react live without relaunch.
    func refreshAccessibilityPreferences() {
        let workspace = NSWorkspace.shared
        let baseRM = isSnapshotMode ? true : workspace.accessibilityDisplayShouldReduceMotion
        let baseRT = isSnapshotMode ? false : workspace.accessibilityDisplayShouldReduceTransparency
        let baseIC = isSnapshotMode ? false : workspace.accessibilityDisplayShouldIncreaseContrast

        prefersReducedMotion = accessibilityOverrides?.reduceMotion ?? baseRM
        prefersReducedTransparency = accessibilityOverrides?.reduceTransparency ?? baseRT
        prefersIncreasedContrast = accessibilityOverrides?.increaseContrast ?? baseIC
        accessibilityGeneration &+= 1
    }

    // MARK: - Assistant Services Startup / Shutdown (Non-Blocking)

    /// Starts non-blocking background initialization for normal interactive launches.
    /// Skipped automatically in snapshot/test mode.
    func startAssistantServices() {
        guard !isSnapshotMode else { return }

        ClipboardImageCache.shared.prewarm(entries: clipboardStore.entries, store: clipboardStore)
        guardrailsMarkdown = memoryVault.readGuardrails()
        timelineEntries = timelineStore.entries
        reloadTodos()

        // 1. Background TTL reaping + timeline pruning + disk footprint measurement
        let vault = memoryVault
        let timeline = timelineStore
        let policy = preferences.retentionPolicy
        let timelineRetentionDays = preferences.transcriptRetentionDays
        Task.detached(priority: .utility) { [weak self] in
            _ = vault.reapExpiredFiles(policy: policy)
            _ = timeline.pruneExpired(retentionDays: timelineRetentionDays)
            let prunedEntries = timeline.entries
            let footprint = vault.storageFootprint(policy: policy)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.timelineEntries = prunedEntries
                self.storageFootprint = footprint
                self.onStatusBarNeedsUpdate?()
            }
        }

        // 2. Asynchronous local Coding Plan CLI probe
        refreshHarnessesAsync()

        // 3. Proactive Todo Reminder scheduler
        reminderScheduler.syncToAppleReminders = preferences.syncTodosToAppleReminders
        reminderScheduler.onReminderTriggered = { [weak self] todo in
            guard let self else { return }
            self.reloadTodos()
            let now = Date()
            let isOverdue = (todo.dueAt ?? now) <= now
            let title = isOverdue
                ? "待办已到期 · \(todo.displayAssignee)"
                : "待办提醒 · \(todo.displayAssignee)"
            self.deliverSystemNotification(
                identifier: "capi.todo.\(todo.id.uuidString)",
                title: title,
                body: todo.title,
                category: ReminderScheduler.categoryIdentifier,
                userInfo: [ReminderScheduler.todoIDUserInfoKey: todo.id.uuidString]
            )
        }
        reminderScheduler.onNotificationActionHandled = { [weak self] updated in
            guard let self else { return }
            self.reloadTodos()
            let verb = updated.isCompleted ? "已完成待办" : "已延后待办"
            self.showCockpitBanner("\(verb)：\(updated.title)", severity: .success)
        }
        reminderScheduler.start()

        // 4. Non-blocking periodic background update checker (8s initial delay, then every 12h)
        periodicUpdateTask?.cancel()
        periodicUpdateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            while !Task.isCancelled {
                guard let self else { return }
                if self.preferences.automaticallyChecksForUpdates {
                    await self.checkForAppUpdates(userInitiated: false)
                }
                try? await Task.sleep(nanoseconds: 43_200_000_000_000)
            }
        }

        // 5. Real-time kernel filesystem watcher on application folders (zero idle polling)
        if appDirectoryWatcher == nil {
            let watcher = AppDirectoryWatcher(directories: appScanner.searchDirectories) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.rescanApplicationsIfChangedAsync(force: true)
                }
            }
            watcher.start()
            appDirectoryWatcher = watcher
        }
    }

    func stopAssistantServices() {
        accessibilityObserverCancellable?.cancel()
        accessibilityObserverCancellable = nil
        isFlushingPanelSize = false
        periodicUpdateTask?.cancel()
        periodicUpdateTask = nil
        appRescanTask?.cancel()
        appRescanTask = nil
        appDirectoryWatcher?.stop()
        appDirectoryWatcher = nil
        activeTickTask?.cancel()
        activeTickTask = nil
        inlineAnswerTask?.cancel()
        inlineAnswerTask = nil
        fileSearchTask?.cancel()
        fileSearchTask = nil
        guardrailsSaveTask?.cancel()
        guardrailsSaveTask = nil
        reminderScheduler.stop()
        if isMeetingRecording {
            _ = meetingRecorder.stopRecording()
            isMeetingRecording = false
            isMeetingSystemAudioCaptured = false
            meetingLiveTranscriptPreview = nil
            meetingWarningMessage = nil
            meetingFinalizingStatusLabel = nil
            isMeetingSpeechPermissionMissing = false
            latestMeetingPartialChannel = nil
        }
    }

    // MARK: - App Auto-Update

    func checkForAppUpdates(userInitiated: Bool = true) async {
        switch updateStatus {
        case .checking, .downloading, .installing:
            return
        default:
            break
        }

        updateStatus = .checking
        onStatusBarNeedsUpdate?()

        let result = await updateService.checkForUpdates()
        updateStatus = result
        onStatusBarNeedsUpdate?()

        if !userInitiated {
            if case .updateAvailable = result, preferences.automaticallyDownloadsUpdates {
                await downloadAvailableUpdate()
            }
            return
        }

        switch result {
        case .upToDate(let currentVersion, _):
            showTransientStatus("已是最新版本 v\(currentVersion)")
        case .updateAvailable(let info):
            showTransientStatus("发现新版本 \(info.tagName)")
        case .failed(let message):
            showTransientStatus("检查更新失败：\(message)")
        default:
            break
        }
    }

    func downloadAvailableUpdate() async {
        guard let releaseInfo = updateStatus.releaseInfo else { return }
        switch updateStatus {
        case .downloading, .installing:
            return
        default:
            break
        }

        updateStatus = .downloading(info: releaseInfo, progress: 0)
        onStatusBarNeedsUpdate?()

        let result = await updateService.downloadAndStage(release: releaseInfo) { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if case .downloading(let currentInfo, _) = self.updateStatus {
                    self.updateStatus = .downloading(info: currentInfo, progress: progress)
                }
            }
        }

        updateStatus = result
        onStatusBarNeedsUpdate?()

        if case .readyToInstall(let info, _) = result {
            showTransientStatus("新版本 \(info.tagName) 已下载就绪")
            deliverSystemNotification(
                identifier: "capi.update.\(info.tagName)",
                title: "Kooro \(info.tagName) 已就绪",
                body: "新版本已完成签名校验，点击立即重启更新",
                category: "CAPI_UPDATE_READY",
                userInfo: [:]
            )
        } else if case .failed(let message) = result {
            showTransientStatus("下载更新失败：\(message)")
        }
    }

    func installReadyUpdateAndRelaunch() {
        guard case .readyToInstall(let info, let stagedURL) = updateStatus else { return }
        let targetAppURL: URL = {
            if Bundle.main.bundleURL.pathExtension == "app" {
                return Bundle.main.bundleURL
            }
            return URL(fileURLWithPath: "/Applications/Kooro.app")
        }()

        updateStatus = .installing(info)
        onStatusBarNeedsUpdate?()

        do {
            try updateService.installStagedAppAndRelaunch(
                stagedAppURL: stagedURL,
                targetAppURL: targetAppURL
            )
            if !isSnapshotMode {
                NSApp.terminate(nil)
            }
        } catch {
            updateStatus = .failed(error.localizedDescription)
            onStatusBarNeedsUpdate?()
            showTransientStatus("更新安装失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Panel Lifecycle

    func prepareForSummon(mode: SurfaceMode, previousApp: NSRunningApplication?) {
        self.previousFrontmostApp = previousApp
        self.isActionsPopoverOpen = false
        self.selectedActionIndex = 0
        self.statusMessage = nil
        self.statusToastStyle = .success
        self.hoveredLauncherID = nil
        self.hoveredClipboardID = nil
        self.openedClipboardFromLauncher = false
        self.lastNotifiedPanelWidth = nil
        self.lastNotifiedPanelHeight = nil
        self.lastNotifiedZoomScale = nil
        self.surfaceMode = mode

        if mode == .launcher {
            self.launcherStageMode = .idle
            self.launcherAgentRoute = .fastAnswer
            self.fastConversationHistory = []
            self.fastTurnGeneration = 0
            self.wasAgentIntent = false
            self.measuredLauncherStageHeight = nil
            self.launcherPastedChips = []
            self.launcherComposerHeight = 22
            self.fileSearchTask?.cancel()
            self.fileSearchTask = nil
            self.fileSearchHits = []
            self.isSearchingFiles = false
            self.pendingConfirmedScriptID = nil
            if !isSnapshotMode {
                QuickLookPreviewController.shared.closeIfVisible()
                let scStore = scriptCommandStore
                Task.detached(priority: .utility) { [weak self] in
                    let reloaded = scStore.reload()
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.scriptCommands = reloaded
                    }
                }
            }
            self.launcherQuery = ""
            resetInlineAssistantSession()
            refreshRunningStatus()
            recomputeLauncherResults()
            if !isSnapshotMode {
                rescanApplicationsIfChangedAsync(force: false)
            }
        } else {
            self.fileSearchTask?.cancel()
            self.fileSearchTask = nil
            self.fileSearchHits = []
            self.isSearchingFiles = false
            self.pendingConfirmedScriptID = nil
            if !isSnapshotMode {
                QuickLookPreviewController.shared.closeIfVisible()
            }
            self.clipboardQuery = ""
            self.clipboardFilter = .all
            recomputeClipboardEntries()
        }

        searchFocusTrigger += 1
        keyboardSelectionGeneration += 1
        updateActiveTickTimer(assumeSurfaceVisible: true)
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    func enterClipboardHistory() {
        isActionsPopoverOpen = false
        selectedActionIndex = 0
        openedClipboardFromLauncher = true
        surfaceMode = .clipboard
        clipboardQuery = ""
        clipboardFilter = .all
        recomputeClipboardEntries()
        searchFocusTrigger += 1
        keyboardSelectionGeneration += 1
        updateActiveTickTimer(assumeSurfaceVisible: true)
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    func returnToLauncher() {
        isActionsPopoverOpen = false
        selectedActionIndex = 0
        openedClipboardFromLauncher = false
        surfaceMode = .launcher
        recomputeLauncherResults()
        searchFocusTrigger += 1
        keyboardSelectionGeneration += 1
        updateActiveTickTimer(assumeSurfaceVisible: true)
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    var desiredPanelWidth: CGFloat {
        switch surfaceMode {
        case .launcher:
            return LauncherPanel.launcherWidth
        case .clipboard:
            return LauncherPanel.clipboardWidth
        }
    }

    static let canonicalLauncherIdleHeight: CGFloat = 368

    /// Computes Spotlight-aligned panel height: fixed `canonicalLauncherIdleHeight` (`368pt`) while typing/filtering
    /// to eliminate vertical jitter, compact `102pt+` composer height when composing an Agent request, and
    /// adaptive height for active detail stages (curtained from bottom edge via top-pinned `LauncherPanel`).
    var desiredPanelHeight: CGFloat {
        switch surfaceMode {
        case .clipboard:
            return 468
        case .launcher:
            let outerVerticalPadding: CGFloat = 16
            let chipsExtra: CGFloat = launcherPastedChips.isEmpty ? 0 : 30
            let multilineExtra: CGFloat = max(0, launcherComposerHeight - 22)
            let isFastStage = (launcherStageMode == .fast && !isQuickNoteCommand)
            let baseWell: CGFloat = isFastStage ? 45 : (isAgentComposeIntent ? 86 : 51)
            let searchWellHeight: CGFloat = baseWell + chipsExtra + multilineExtra
            let fastFooterExtra: CGFloat = isFastStage ? 32 : 0
            let stageTopGap: CGFloat = isFastStage ? 2.0 : 6.0
            let maxLauncherH = max(440.0, 355.0 + searchWellHeight)

            if let measured = measuredLauncherStageHeight,
               !isSnapshotMode,
               launcherStageMode != .idle || isQuickNoteCommand
            {
                return min(maxLauncherH, outerVerticalPadding + searchWellHeight + stageTopGap + measured + fastFooterExtra)
            }

            if isQuickNoteCommand {
                return min(maxLauncherH, outerVerticalPadding + searchWellHeight + 82)
            }

            switch launcherStageMode {
            case .idle:
                if isAgentComposeIntent {
                    return 102.0 + chipsExtra + multilineExtra
                }
                return Self.canonicalLauncherIdleHeight + chipsExtra + multilineExtra

            case .running(let workerID):
                let notesCount = workerSteeringNotes[workerID]?.count ?? 0
                let rawStream = activeWorkers.first(where: { $0.id == workerID })?.liveOutput
                    ?? cancelledWorkersInStage[workerID]?.livePreview
                    ?? ""
                let streamLines = min(
                    6,
                    rawStream
                        .components(separatedBy: .newlines)
                        .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                        .count
                )
                let streamExtra: CGFloat = streamLines > 0
                    ? min(136.0, 50.0 + CGFloat(streamLines) * 16.0)
                    : 0.0
                let stageHeight: CGFloat = 148.0 + streamExtra + CGFloat(notesCount) * 30.0
                return min(maxLauncherH, outerVerticalPadding + searchWellHeight + stageHeight)

            case .fast:
                let historyExtra = CGFloat(min(fastConversationHistory.count, 2)) * 78.0
                if assistantInlineMode == .answering
                    && assistantAnswerMarkdown.isEmpty
                    && fastConversationHistory.isEmpty
                {
                    return min(maxLauncherH, outerVerticalPadding + searchWellHeight + fastFooterExtra + 96.0)
                }
                let lineCount = max(2, min(8, assistantAnswerMarkdown.components(separatedBy: .newlines).count + 1))
                let citationExtra: CGFloat = assistantSourceCitations.isEmpty ? 0 : 30
                let stageHeight = historyExtra + CGFloat(lineCount) * 21.0 + citationExtra + 62.0
                return min(maxLauncherH, max(172.0, outerVerticalPadding + searchWellHeight + fastFooterExtra + stageHeight))

            case .recall(let entryID):
                let entry = timelineEntries.first(where: { $0.id == entryID })
                let actionCount = entry?.proposedActions.count ?? 0
                let textLines = max(3, min(7, (entry?.text ?? "").components(separatedBy: .newlines).count + 1))
                let bodyHeight = CGFloat(textLines) * 19.0 + 46.0
                let actionExtra = CGFloat(min(actionCount, 2)) * 56.0
                let stageHeight = 52.0 + bodyHeight + actionExtra
                return min(maxLauncherH, max(216.0, outerVerticalPadding + searchWellHeight + stageHeight))

            case .meeting:
                return min(maxLauncherH, outerVerticalPadding + searchWellHeight + 178.0)
            }
        }
    }

    func notifyDesiredPanelHeight() {
        // Synchronous @MainActor geometry sync keeps SwiftUI and `LauncherPanel` in the same runloop frame
        // (zero 1-frame async divergence or top-edge bounce).
        guard !isFlushingPanelSize else { return }
        isFlushingPanelSize = true
        defer { isFlushingPanelSize = false }
        flushDesiredPanelSize()
    }

    private func flushDesiredPanelSize() {
        let width = desiredPanelWidth
        let height = desiredPanelHeight
        let zoom = uiZoomScale
        if let prevW = lastNotifiedPanelWidth,
           let prevH = lastNotifiedPanelHeight,
           let prevZ = lastNotifiedZoomScale,
           abs(prevW - width) <= 0.5,
           abs(prevH - height) <= 0.5,
           abs(prevZ - zoom) <= 0.001
        {
            return
        }
        lastNotifiedPanelWidth = width
        lastNotifiedPanelHeight = height
        lastNotifiedZoomScale = zoom
        if let onPanelSizeNeeded {
            onPanelSizeNeeded(width, height)
        } else {
            onPanelHeightNeeded?(height)
        }
    }

    func updateMeasuredStageHeight(_ height: CGFloat) {
        guard !isSnapshotMode, height > 1.0 else { return }
        let rounded = height.rounded(.up)
        let target: CGFloat
        if isStreamingInlineAnswer, let existing = measuredLauncherStageHeight {
            target = max(existing, rounded)
        } else {
            target = rounded
        }
        if abs((measuredLauncherStageHeight ?? 0) - target) > 0.5 {
            measuredLauncherStageHeight = target
            notifyDesiredPanelHeight()
        }
    }

    func updateLauncherComposerHeight(_ height: CGFloat) {
        let clamped = max(22, height.rounded(.up))
        guard abs(launcherComposerHeight - clamped) > 0.5 else { return }
        launcherComposerHeight = clamped
        if surfaceMode == .launcher {
            notifyDesiredPanelHeight()
        }
    }

    func appendLauncherPastedChips(_ chips: [ComposerPastedChip]) {
        guard !chips.isEmpty else { return }
        let previouslyAgent = isAgentComposeIntent
        launcherPastedChips.append(contentsOf: chips)
        measuredLauncherStageHeight = nil
        if launcherStageMode == .idle {
            recomputeLauncherResults()
        }
        if !isSnapshotMode && isAgentComposeIntent && !previouslyAgent {
            mascot.impulse(hopVy: -38, roll: -0.11, wideMs: 520)
            wasAgentIntent = true
        }
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    func removeLauncherPastedChip(id: UUID) {
        launcherPastedChips.removeAll { $0.id == id }
        if launcherStageMode == .idle {
            recomputeLauncherResults()
            wasAgentIntent = isAgentComposeIntent
        }
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    @discardableResult
    func removeLastLauncherPastedChip() -> Bool {
        guard !launcherPastedChips.isEmpty else { return false }
        launcherPastedChips.removeLast()
        if launcherStageMode == .idle {
            recomputeLauncherResults()
            wasAgentIntent = isAgentComposeIntent
        }
        syncMascotContext()
        notifyDesiredPanelHeight()
        return true
    }

    func expandLauncherPastedChip(_ chip: ComposerPastedChip) {
        launcherPastedChips.removeAll { $0.id == chip.id }
        let sep = (launcherQuery.isEmpty || launcherQuery.hasSuffix(" ") || launcherQuery.hasSuffix("\n")) ? "" : " "
        launcherQuery += sep + chip.rawText
        searchFocusTrigger += 1
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    func clearLauncherComposer() {
        let hadChips = !launcherPastedChips.isEmpty
        launcherPastedChips = []
        launcherComposerHeight = 22
        wasAgentIntent = false
        launcherQuery = ""
        if hadChips {
            if launcherStageMode == .idle {
                recomputeLauncherResults()
            } else {
                notifyDesiredPanelHeight()
            }
            syncMascotContext()
        }
    }

    func composedLauncherText(rawText: String? = nil) -> String {
        ComposerPastedChip.composePrompt(chips: launcherPastedChips, text: rawText ?? launcherQuery)
    }

    // MARK: - App Discovery

    func scanApplications() {
        let items = appScanner.scan()
        lastAppDirectoryFingerprint = appScanner.directoryFingerprint()
        self.allLauncherItems = items
        if !isSnapshotMode {
            let urls = items.compactMap(\.bundleURL)
            AppIconCache.shared.prewarm(bundleURLs: urls, synchronousCount: 16)
        }
        recomputeLauncherResults()
    }

    /// Re-scans application directories off the main thread when filesystem metadata changed (or when `force`
    /// is set by `AppDirectoryWatcher`), keeping `allLauncherItems` fresh for newly installed apps without restarts.
    func rescanApplicationsIfChangedAsync(force: Bool = false) {
        guard !isSnapshotMode else { return }
        appRescanTask?.cancel()
        let scanner = appScanner
        let knownFingerprint = lastAppDirectoryFingerprint
        appRescanTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let currentFingerprint = scanner.directoryFingerprint()
            guard force || currentFingerprint != knownFingerprint else { return }
            let scanned = scanner.scan()
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, !self.isSnapshotMode else { return }
                self.lastAppDirectoryFingerprint = currentFingerprint
                if scanned != self.allLauncherItems {
                    self.allLauncherItems = scanned
                    let urls = scanned.compactMap(\.bundleURL)
                    AppIconCache.shared.prewarm(bundleURLs: urls, synchronousCount: 4)
                    self.recomputeLauncherResults()
                }
            }
        }
    }

    func refreshRunningStatus() {
        guard !allLauncherItems.isEmpty else { return }
        let running = AppScanner.currentRunningApplications()
        var changed = false
        var addedNewRunningApp = false
        var updated = allLauncherItems

        var bundleIDCounts: [String: Int] = [:]
        var knownBundleURLs: Set<URL> = []
        var usedIDs: Set<String> = []
        for item in updated {
            usedIDs.insert(item.id)
            guard !item.isBuiltIn else { continue }
            if let bid = item.bundleIdentifier?.lowercased(), !bid.isEmpty {
                bundleIDCounts[bid, default: 0] += 1
            }
            if let url = item.bundleURL?.standardizedFileURL {
                knownBundleURLs.insert(url)
            }
        }

        for idx in updated.indices {
            guard !updated[idx].isBuiltIn else { continue }
            let urlMatch = updated[idx].bundleURL.map { running.bundleURLs.contains($0.standardizedFileURL) } ?? false
            let sharesBundleID = updated[idx].bundleIdentifier.map { (bundleIDCounts[$0.lowercased()] ?? 0) > 1 } ?? false
            let bidMatch = !sharesBundleID && (updated[idx].bundleIdentifier.map { running.bundleIDs.contains($0) } ?? false)
            let isNowRunning = urlMatch || bidMatch
            if updated[idx].isRunning != isNowRunning {
                updated[idx].isRunning = isNowRunning
                changed = true
            }
        }

        if !isSnapshotMode {
            let trashPrefix = NSHomeDirectory() + "/.Trash/"
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                guard let bundleURL = app.bundleURL?.standardizedFileURL,
                      bundleURL.pathExtension.lowercased() == "app",
                      !bundleURL.path.hasPrefix(trashPrefix),
                      knownBundleURLs.insert(bundleURL).inserted,
                      let discovered = appScanner.makeItem(
                        for: bundleURL,
                        runningBundleIDs: running.bundleIDs,
                        runningBundleURLs: running.bundleURLs
                      )
                else {
                    continue
                }
                let itemToInsert: LauncherItem
                if usedIDs.insert(discovered.id).inserted {
                    itemToInsert = discovered
                } else {
                    let uniqueID = "\(discovered.id)#\(bundleURL.resolvingSymlinksInPath().path.lowercased())"
                    usedIDs.insert(uniqueID)
                    itemToInsert = LauncherItem(
                        id: uniqueID,
                        kind: discovered.kind,
                        displayName: discovered.displayName,
                        alternateNames: discovered.alternateNames,
                        pinyinIndex: discovered.pinyinIndex,
                        alternatePinyinIndices: discovered.alternatePinyinIndices,
                        isRunning: true
                    )
                }
                updated.append(itemToInsert)
                changed = true
                addedNewRunningApp = true
            }
        }

        if addedNewRunningApp {
            updated.sort {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
        if changed {
            allLauncherItems = updated
            if addedNewRunningApp {
                recomputeLauncherResults()
            }
        }
    }

    // MARK: - Launcher Ranking & Selection

    static func isBareFileSearchPrefix(_ raw: String) -> Bool {
        let withoutNewlines = raw.trimmingCharacters(in: .newlines)
        let leadingTrimmed = String(withoutNewlines.drop(while: \.isWhitespace))
        guard !leadingTrimmed.isEmpty else { return false }
        guard FileSearchTrigger.extractFileQuery(from: raw) == nil else { return false }

        if leadingTrimmed.hasPrefix("'")
            || leadingTrimmed.hasPrefix("文件:")
            || leadingTrimmed.hasPrefix("文件：")
            || leadingTrimmed.hasPrefix("文件 ")
        {
            return true
        }
        let lower = leadingTrimmed.lowercased()
        return lower.hasPrefix("f ") || lower.hasPrefix("file ")
    }

    var isFileSearchMode: Bool {
        FileSearchTrigger.extractFileQuery(from: launcherQuery) != nil
            || Self.isBareFileSearchPrefix(launcherQuery)
    }

    func recomputeLauncherResults() {
        pendingConfirmedScriptID = nil
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if isFileSearchMode {
            currentCalculatorResult = nil
            matchedQuicklinks = []
            matchedSnippets = []
            matchedWindowSnaps = []
            matchedScriptCommands = []
            rankedLauncherItems = []
            launcherSections = []

            fileSearchTask?.cancel()
            fileSearchTask = nil

            if let fileQuery = FileSearchTrigger.extractFileQuery(from: launcherQuery), !isSnapshotMode {
                isSearchingFiles = true
                let service = fileSearchService
                fileSearchTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(25))
                    guard !Task.isCancelled else { return }
                    let hits = await service.search(query: fileQuery, limit: 20)
                    guard let self, !Task.isCancelled, self.isFileSearchMode else { return }
                    self.fileSearchHits = hits
                    self.isSearchingFiles = false
                    self.selectedLauncherIndex = 0
                    self.syncQuickLookPreviewForSelection()
                    if self.surfaceMode == .launcher {
                        self.syncMascotContext()
                        self.notifyDesiredPanelHeight()
                    }
                }
            } else {
                fileSearchHits = []
                isSearchingFiles = false
                selectedLauncherIndex = 0
                if !isSnapshotMode {
                    QuickLookPreviewController.shared.closeIfVisible()
                }
            }

            if surfaceMode == .launcher {
                syncMascotContext()
                notifyDesiredPanelHeight()
            }
            return
        }

        fileSearchTask?.cancel()
        fileSearchTask = nil
        fileSearchHits = []
        isSearchingFiles = false
        if !isSnapshotMode {
            QuickLookPreviewController.shared.closeIfVisible()
        }

        var ranked = SearchMatcher.rank(
            items: allLauncherItems,
            query: launcherQuery,
            frecencyStore: frecencyStore
        )
        if launcherQuery.hasPrefix("窗口 ") {
            ranked.removeAll { $0.item.builtInCommand == .windowManagement }
        }
        self.rankedLauncherItems = ranked
        self.launcherSections = buildLauncherSections(from: ranked, query: launcherQuery)

        if !isSnapshotMode && !trimmed.isEmpty && rankedLauncherItems.isEmpty {
            let nowUptime = ProcessInfo.processInfo.systemUptime
            if nowUptime - lastEmptyMatchRescanUptime > 1.0 {
                lastEmptyMatchRescanUptime = nowUptime
                rescanApplicationsIfChangedAsync(force: false)
            }
        }

        if trimmed.isEmpty {
            currentCalculatorResult = nil
            matchedQuicklinks = []
            matchedSnippets = []
            matchedScriptCommands = []
            let scores = frecencyStore.allScores()
            matchedWindowSnaps = WindowSnapAction.allCases
                .compactMap { action -> RankedWindowSnapItem? in
                    let score = scores["capi.window.\(action.rawValue)"] ?? 0.0
                    guard score >= 0.05 else { return nil }
                    return RankedWindowSnapItem(action: action, match: nil, totalScore: score)
                }
                .sorted { $0.totalScore > $1.totalScore }
        } else {
            currentCalculatorResult = CalculatorEngine.evaluate(trimmed)
            let now = Date()

            matchedQuicklinks = quicklinkStore.matching(query: trimmed, allowFuzzy: false).compactMap { match -> QuicklinkMatch? in
                let isFuzzyOnly = (match.matchedKeyword == nil) && (match.searchMatch?.kind == .fuzzy)
                guard !isFuzzyOnly else { return nil }
                let boost = frecencyStore.searchBoost(for: "capi.quicklink.\(match.item.id.uuidString)", at: now)
                guard boost > 0 else { return match }
                return QuicklinkMatch(
                    item: match.item,
                    extractedArgument: match.extractedArgument,
                    matchedKeyword: match.matchedKeyword,
                    score: match.score + boost,
                    searchMatch: match.searchMatch
                )
            }

            matchedWindowSnaps = WindowSnapAction.allCases.compactMap { action -> RankedWindowSnapItem? in
                guard let m = SearchMatcher.match(
                    query: trimmed,
                    displayName: action.displayName,
                    alternateNames: action.alternateSearchNames,
                    allowFuzzy: false
                ), m.kind != .fuzzy else {
                    return nil
                }
                let boost = frecencyStore.searchBoost(for: "capi.window.\(action.rawValue)", at: now)
                return RankedWindowSnapItem(action: action, match: m, totalScore: m.score + boost)
            }
            .sorted { $0.totalScore > $1.totalScore }

            matchedSnippets = snippetStore.items.compactMap { snippet -> RankedSnippetItem? in
                let boost = frecencyStore.searchBoost(for: "capi.snippet.\(snippet.id.uuidString)", at: now)
                if !snippet.keyword.isEmpty && trimmed.caseInsensitiveCompare(snippet.keyword) == .orderedSame {
                    return RankedSnippetItem(item: snippet, match: nil, totalScore: 1450.0 + boost)
                }
                let alts = ([snippet.keyword] + snippet.tags).filter { !$0.isEmpty }
                guard let m = SearchMatcher.match(
                    query: trimmed,
                    displayName: snippet.title,
                    alternateNames: alts,
                    allowFuzzy: false
                ), m.kind != .fuzzy else {
                    return nil
                }
                return RankedSnippetItem(item: snippet, match: m, totalScore: m.score + boost)
            }
            .sorted { $0.totalScore > $1.totalScore }

            matchedScriptCommands = scriptCommands.compactMap { cmd -> RankedScriptCommandItem? in
                let boost = frecencyStore.searchBoost(for: "capi.script.\(cmd.id)", at: now)
                let stem = cmd.fileURL.deletingPathExtension().lastPathComponent
                if !cmd.arguments.isEmpty {
                    let triggers = [cmd.title, stem]
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    for trigger in triggers where trimmed.count > trigger.count {
                        let loweredTrimmed = trimmed.lowercased()
                        let loweredTrigger = trigger.lowercased()
                        if loweredTrimmed.hasPrefix(loweredTrigger) {
                            let sepIdx = trimmed.index(trimmed.startIndex, offsetBy: trigger.count)
                            if sepIdx < trimmed.endIndex, trimmed[sepIdx].isWhitespace {
                                let arg = String(trimmed[sepIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
                                if !arg.isEmpty {
                                    return RankedScriptCommandItem(
                                        command: cmd,
                                        inlineArgument: arg,
                                        match: nil,
                                        totalScore: 1480.0 + boost
                                    )
                                }
                            }
                        }
                    }
                }
                var alts: [String] = []
                if let pkg = cmd.packageName, !pkg.isEmpty { alts.append(pkg) }
                if let desc = cmd.description, !desc.isEmpty { alts.append(desc) }
                if !stem.isEmpty { alts.append(stem) }
                guard let m = SearchMatcher.match(
                    query: trimmed,
                    displayName: cmd.title,
                    alternateNames: alts,
                    allowFuzzy: false
                ), m.kind != .fuzzy else {
                    return nil
                }
                return RankedScriptCommandItem(command: cmd, inlineArgument: "", match: m, totalScore: m.score + boost)
            }
            .sorted { lhs, rhs in
                if lhs.totalScore != rhs.totalScore { return lhs.totalScore > rhs.totalScore }
                return lhs.command.title.localizedCaseInsensitiveCompare(rhs.command.title) == .orderedAscending
            }
        }

        let trayCount = visibleLauncherTrayItems.count
        if trayCount == 0 {
            selectedLauncherIndex = 0
        } else {
            selectedLauncherIndex = min(selectedLauncherIndex, trayCount - 1)
            if !launcherQuery.isEmpty {
                selectedLauncherIndex = 0
            }
        }
        if surfaceMode == .launcher {
            syncMascotContext()
            notifyDesiredPanelHeight()
        }
    }

    private func buildLauncherSections(from ranked: [RankedLauncherItem], query: String) -> [LauncherSection] {
        guard !ranked.isEmpty else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmed.isEmpty {
            return [LauncherSection(id: "best-matches", title: "最佳匹配", rows: ranked)]
        }

        let frequentRows = ranked.filter { $0.totalScore >= 0.05 }
        let frequentIDs = Set(frequentRows.prefix(6).map(\.id))
        let topFrequent = Array(frequentRows.prefix(6))
        let builtIns = ranked.filter { $0.item.isBuiltIn && !frequentIDs.contains($0.id) }
        let apps = ranked.filter { !$0.item.isBuiltIn && !frequentIDs.contains($0.id) }

        var sections: [LauncherSection] = []
        if !topFrequent.isEmpty {
            sections.append(LauncherSection(id: "frequent", title: "常用", rows: topFrequent))
        }
        if !builtIns.isEmpty {
            sections.append(LauncherSection(id: "builtin", title: "内建", rows: builtIns))
        }
        if !apps.isEmpty {
            sections.append(LauncherSection(id: "apps", title: "应用", rows: apps))
        }
        // Re-align flat `rankedLauncherItems` order to match visual section order so ↑/↓ & ⌘1-9 never disagree!
        let flattened = sections.flatMap(\.rows)
        if flattened.map(\.id) != rankedLauncherItems.map(\.id) {
            rankedLauncherItems = flattened
        }
        return sections
    }

    var selectedLauncherTrayItem: LauncherTrayItem? {
        let items = visibleLauncherTrayItems
        guard items.indices.contains(selectedLauncherIndex) else { return nil }
        return items[selectedLauncherIndex]
    }

    var selectedLauncherItem: RankedLauncherItem? {
        if case .app(let ranked) = selectedLauncherTrayItem {
            return ranked
        }
        return nil
    }

    func globalIndex(for itemID: String) -> Int? {
        visibleLauncherTrayItems.firstIndex { $0.id == itemID }
    }

    func appShortcutDigit(for trayID: String) -> Int? {
        let selectable = visibleLauncherTrayItems.filter { !$0.isAgentGroup }
        guard let idx = selectable.firstIndex(where: { $0.id == trayID }), idx < 9 else {
            return nil
        }
        return idx + 1
    }

    var selectedFileHitURL: URL? {
        if case .fileHit(let hit) = selectedLauncherTrayItem {
            return hit.url
        }
        return nil
    }

    func toggleQuickLookForSelection() {
        guard !isSnapshotMode, let url = selectedFileHitURL else { return }
        QuickLookPreviewController.shared.togglePreview(for: url)
    }

    func syncQuickLookPreviewForSelection() {
        guard !isSnapshotMode else { return }
        if let url = selectedFileHitURL {
            QuickLookPreviewController.shared.updatePreviewIfVisible(for: url)
        } else {
            QuickLookPreviewController.shared.closeIfVisible()
        }
    }

    var isAgentComposeIntent: Bool {
        guard surfaceMode == .launcher, launcherStageMode == .idle else { return false }
        if isQuickNoteCommand { return false }
        if !launcherPastedChips.isEmpty { return true }
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isExplicitAssistantQuery { return true }
        if isFileSearchMode
            || currentCalculatorResult != nil
            || !matchedQuicklinks.isEmpty
            || !matchedWindowSnaps.isEmpty
            || !matchedSnippets.isEmpty
            || !matchedScriptCommands.isEmpty
        {
            return false
        }
        if preferences.enableSmartAssistantFallback,
           rankedLauncherItems.isEmpty || !hasHighConfidenceLauncherMatch
        {
            if Self.looksLikeNaturalLanguageAgentQuery(trimmed) {
                return true
            }
            // PM-05: Keep Agent Compose active across CJK edits/backspaces ("今天" -> "今") until cleared,
            // and keep ASCII compose stable while trimmed.count >= 8 (exiting back to app search below 8).
            if wasAgentIntent && (trimmed.count >= 8 || trimmed.unicodeScalars.contains(where: Self.isCJKScalar)) {
                return true
            }
        }
        return false
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
    }

    static func looksLikeNaturalLanguageAgentQuery(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.hasSuffix("?") || trimmed.hasSuffix("？") {
            return true
        }
        if trimmed.contains("\n") {
            return true
        }
        var cjkCount = 0
        for scalar in trimmed.unicodeScalars where isCJKScalar(scalar) {
            cjkCount += 1
            if cjkCount >= 2 {
                return true
            }
        }
        if trimmed.contains(where: \.isWhitespace) && trimmed.count >= 5 {
            return true
        }
        return trimmed.count >= 12
    }

    func promoteCurrentQueryToAgentCompose() {
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isExplicitAssistantQuery else { return }
        launcherQuery = "? \(trimmed)"
    }

    var visibleLauncherTrayItems: [LauncherTrayItem] {
        guard surfaceMode == .launcher, launcherStageMode == .idle else { return [] }
        if isQuickNoteCommand { return [] }
        if isAgentComposeIntent { return [] }
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            var agentRows: [LauncherTrayItem] = []

            if isMeetingRecording || isFinalizingMeeting || meetingErrorMessage != nil {
                if isFinalizingMeeting {
                    agentRows.append(
                        .liveMeeting(
                            isFinalizing: true,
                            title: activeMeetingTitle.map { "正在生成纪要 · \($0)" } ?? "正在生成会议纪要…",
                            subtitle: meetingFinalizingStatusLabel ?? "正在分离说话人并整理会议纪要与待办…",
                            elapsedLabel: "整理中",
                            hasWarning: false
                        )
                    )
                } else if isMeetingRecording {
                    let subtitle = meetingLiveTranscriptPreview
                        ?? (meetingWarningMessage != nil
                            ? "仅保存本地录音 · 未开启语音识别权限"
                            : (isMeetingSystemAudioCaptured ? "双轨混录中 · 麦克风 [我] + 系统声" : "单轨录音中 · 仅麦克风"))
                    agentRows.append(
                        .liveMeeting(
                            isFinalizing: false,
                            title: activeMeetingTitle ?? "正在会议录音",
                            subtitle: subtitle,
                            elapsedLabel: "REC \(CockpitDurationFormatter.format(seconds: currentMeetingElapsedSeconds))",
                            hasWarning: meetingWarningMessage != nil
                        )
                    )
                } else if let err = meetingErrorMessage {
                    agentRows.append(
                        .liveMeeting(
                            isFinalizing: false,
                            title: "会议录音未能启动",
                            subtitle: err,
                            elapsedLabel: "需授权",
                            hasWarning: true
                        )
                    )
                }
            }

            switch updateStatus {
            case .readyToInstall(let info, _):
                agentRows.append(
                    .updateReady(
                        tagName: info.tagName,
                        title: "新版本 \(info.tagName) 已就绪",
                        subtitle: "按 Return 重启并完成更新"
                    )
                )
            case .updateAvailable(let info):
                agentRows.append(
                    .updateAvailable(
                        tagName: info.tagName,
                        title: "发现新版本 \(info.tagName)",
                        subtitle: "按 Return 立即下载更新或查看版本说明"
                    )
                )
            default:
                break
            }

            if let latestRecall = timelineEntries.last(where: { entry in
                let isRecallKind = entry.kind == .assistant
                    || entry.kind == .meetingBrief
                    || (entry.kind == .systemNotice && entry.engineBadge == "会议录音诊断")
                return isRecallKind
                    && !dismissedLauncherTrayEntryIDs.contains(entry.id)
                    && !entry.proposedActions.contains(where: { (entry.actionResolutions[$0.id] ?? .pending) == .pending })
            }) {
                agentRows.append(
                    .recallEntry(
                        entryID: latestRecall.id,
                        title: Self.launcherTitle(for: latestRecall, in: timelineEntries),
                        subtitle: Self.launcherRecallSubtitle(for: latestRecall, now: tickerNow)
                    )
                )
            }

            for worker in activeWorkers.reversed() {
                let elapsed = max(0, Int(tickerNow.timeIntervalSince(worker.startedAt).rounded(.down)))
                let harnessName = Self.shortHarnessName(worker.harness)
                agentRows.append(
                    .runningWorker(
                        workerID: worker.id,
                        title: worker.title,
                        subtitle: "\(harnessName) · \(CockpitDurationFormatter.format(seconds: elapsed))"
                    )
                )
            }

            for entry in timelineEntries.reversed() {
                let pending = entry.proposedActions.filter {
                    (entry.actionResolutions[$0.id] ?? .pending) == .pending
                }
                guard let action = pending.first else { continue }
                let detail = action.targetEntity.isEmpty ? action.command : action.targetEntity
                agentRows.append(
                    .approvalEntry(
                        entryID: entry.id,
                        title: action.title,
                        subtitle: String(detail.prefix(48))
                    )
                )
            }

            let cappedAgents = Array(agentRows.prefix(3))
            let windowRows = matchedWindowSnaps.prefix(4).map { LauncherTrayItem.windowSnap($0) }
            let appRows = rankedLauncherItems.map { LauncherTrayItem.app($0) }
            return cappedAgents + windowRows + appRows
        }

        if isFileSearchMode {
            return fileSearchHits.map { LauncherTrayItem.fileHit($0) }
        }

        if isAgentComposeIntent {
            return []
        }

        var pinnedTop: [LauncherTrayItem] = []
        if let calc = currentCalculatorResult {
            pinnedTop.append(.calculator(calc))
        }
        let argQuicklinks = matchedQuicklinks.filter { $0.matchedKeyword != nil && !$0.extractedArgument.isEmpty }
        pinnedTop.append(contentsOf: argQuicklinks.map { .quicklink($0) })
        let argScripts = matchedScriptCommands.filter { !$0.inlineArgument.isEmpty }
        pinnedTop.append(contentsOf: argScripts.map { .scriptCommand($0) })

        let remainingQuicklinks = matchedQuicklinks.filter { !($0.matchedKeyword != nil && !$0.extractedArgument.isEmpty) }
        let remainingScripts = matchedScriptCommands.filter { $0.inlineArgument.isEmpty }

        var scoredCandidates: [(score: Double, tieRank: Int, item: LauncherTrayItem)] = []
        scoredCandidates.reserveCapacity(
            rankedLauncherItems.count + remainingQuicklinks.count + matchedSnippets.count + matchedWindowSnaps.count + remainingScripts.count
        )
        for ranked in rankedLauncherItems {
            scoredCandidates.append((ranked.totalScore, 0, .app(ranked)))
        }
        for q in remainingQuicklinks {
            scoredCandidates.append((q.score, 1, .quicklink(q)))
        }
        for s in matchedSnippets {
            scoredCandidates.append((s.totalScore, 2, .snippet(s)))
        }
        for w in matchedWindowSnaps {
            scoredCandidates.append((w.totalScore, 3, .windowSnap(w)))
        }
        for sc in remainingScripts {
            scoredCandidates.append((sc.totalScore, 4, .scriptCommand(sc)))
        }
        scoredCandidates.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.tieRank < rhs.tieRank
        }
        return Array((pinnedTop + scoredCandidates.map(\.item)).prefix(24))
    }

    func syncMascotContext() {
        let mode: MascotBehaviorContext.Stage
        switch launcherStageMode {
        case .idle:
            mode = .idle
        case .running(let workerID):
            if activeWorkers.contains(where: { $0.id == workerID }) {
                mode = .running
            } else {
                mode = .recall
            }
        case .fast:
            mode = (assistantInlineMode == .answering || isStreamingInlineAnswer) ? .fastLoading : .fastSettled
        case .recall:
            mode = .recall
        case .meeting:
            mode = isFinalizingMeeting ? .running : .idle
        }

        mascot.updateContext(
            MascotBehaviorContext(
                stage: mode,
                isAgentComposeIntent: isAgentComposeIntent,
                queryLength: composedLauncherText().count,
                selectedRowIndex: selectedLauncherIndex
            )
        )
    }

    // MARK: - Touchpoint A & B: Quick-Note & Launcher Natural-Language Assistant Routing

    /// Non-nil when the current Launcher query is a `⌘⌘` quick-note command (`记住：...`, `remember:...`, `rem:...`).
    var quickNotePayload: String? {
        MemoryAssimilator.extractQuickNotePayload(from: launcherQuery)
    }

    var isQuickNoteCommand: Bool {
        quickNotePayload != nil
    }

    var quickNoteTargetsGuardrail: Bool {
        guard let payload = quickNotePayload else { return false }
        return MemoryAssimilator.looksLikeGuardrail(payload)
    }

    var isMeetingCommandQuery: Bool {
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let exactMatches = ["记会", "开始记会", "结束记会", "录音"]
        if exactMatches.contains(trimmed) {
            return true
        }
        let prefixes = ["记会 ", "记会：", "记会:", "开始记会 ", "开始记会：", "开始记会:", "录音 ", "录音：", "录音:"]
        return prefixes.contains { trimmed.hasPrefix($0) }
    }

    var extractedMeetingCommandTitle: String? {
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["开始记会：", "开始记会:", "开始记会 ", "记会：", "记会:", "记会 ", "录音：", "录音:", "录音 "]
        for prefix in prefixes where trimmed.hasPrefix(prefix) {
            let remainder = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return remainder.isEmpty ? nil : remainder
        }
        return nil
    }

    var isExplicitAssistantQuery: Bool {
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.hasPrefix("?")
            || trimmed.hasPrefix("？")
            || trimmed.hasPrefix("问：")
            || trimmed.hasPrefix("问:")
    }

    /// True when the top ranked app/command match is a direct prefix, Pinyin, acronym, or strong substring/alternate hit.
    var hasHighConfidenceLauncherMatch: Bool {
        rankedLauncherItems.contains { ranked in
            guard let match = ranked.match else { return false }
            switch match.kind {
            case .exactPrefix, .pinyin, .acronym:
                return true
            case .substring:
                return match.score >= 820
            case .alternateName:
                return match.score >= 850
            case .fuzzy:
                return false
            }
        }
    }

    private var cleanedAssistantQuery: String {
        let trimmed = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["问：", "问:", "？", "?"]
        var stripped = trimmed
        for prefix in prefixes where trimmed.hasPrefix(prefix) {
            stripped = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            break
        }
        return ComposerPastedChip.composePrompt(chips: launcherPastedChips, text: stripped)
    }

    private func resetInlineAssistantSession() {
        inlineAnswerCancelClosure?()
        inlineAnswerCancelClosure = nil
        inlineAnswerTask?.cancel()
        inlineAnswerTask = nil
        isStreamingInlineAnswer = false
        assistantInlineMode = .routeChoice
        assistantAnswerMarkdown = ""
        assistantSourceCitations = []
        assistantErrorMessage = nil
        fastConversationHistory = []
    }

    func stopInlineAssistantAnswer() {
        inlineAnswerCancelClosure?()
        inlineAnswerCancelClosure = nil
        inlineAnswerTask?.cancel()
        inlineAnswerTask = nil
        isStreamingInlineAnswer = false
        if !assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            assistantInlineMode = .answered
            syncMascotContext()
            notifyDesiredPanelHeight()
        } else {
            returnToLauncherIdleStage()
        }
    }

    func saveAssistantConclusionToMemory(title: String, markdown: String) {
        let cleanedBody = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedBody.isEmpty else { return }
        let rawTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = cleanedBody
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "Kooro 记忆"
        let cleanFirst = firstLine.trimmingCharacters(in: CharacterSet(charactersIn: "#-*• "))
        let effectiveTitle = rawTitle.isEmpty
            ? String((cleanFirst.isEmpty ? firstLine : cleanFirst).prefix(44))
            : String(rawTitle.prefix(48))

        let vault = memoryVault
        let policy = preferences.retentionPolicy
        let candidate = MemoryCandidate(
            kind: .fact,
            title: effectiveTitle,
            content: cleanedBody,
            tags: ["capi-saved"],
            source: "launcher"
        )
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _ = try await Task.detached(priority: .utility) {
                    try await MemoryAssimilator.assimilate(
                        candidates: [candidate],
                        into: vault,
                        retentionPolicy: policy
                    )
                }.value
                self.refreshStorageFootprintAsync(policy: policy)
                self.showTransientStatus("已存入长期记忆")
                self.mascot.impulse(hopVy: -36, squash: 0.88, happyMs: 900)
            } catch {
                self.showTransientStatus("记忆写入失败：\(error.localizedDescription)")
            }
        }
    }

    /// Touchpoint A: Saves a `记住：...` / `remember:...` command directly into `GUARDRAILS.md` or `facts/`
    /// and mirrors both the user command and Capi's direct-memory confirmation into `PersonalTimelineStore`.
    func executeQuickNoteCommand() {
        let raw = launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payload = MemoryAssimilator.extractQuickNotePayload(from: raw) else { return }

        let vault = memoryVault
        let assimilator = memoryAssimilator
        let timeline = timelineStore
        let policy = preferences.retentionPolicy

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let saved = try await assimilator.assimilateQuickNote(raw, into: vault) {
                    self.guardrailsMarkdown = vault.readGuardrails()
                    self.refreshStorageFootprintAsync(policy: policy)
                    self.launcherQuery = ""

                    let now = Date()
                    let userEntry = TimelineEntry(
                        kind: .user,
                        text: raw,
                        viaLauncher: true,
                        createdAt: now
                    )
                    let footprint: String
                    let replyMarkdown: String
                    let sourcePath: String?
                    if saved.kind == .guardrail {
                        footprint = "常驻红线：\(saved.title)"
                        replyMarkdown = "已写入常驻红线（`GUARDRAILS.md`）：\n\n- **\(payload)**\n\n后续无论切换 Claude、Codex 还是 Antigravity，都会自动遵守此红线。"
                        sourcePath = vault.guardrailsURL.path
                        self.showTransientStatus("已写入常驻红线（GUARDRAILS.md）")
                        self.showCockpitBanner("已记住红线：\(saved.title)", severity: .success)
                    } else {
                        footprint = "永久事实：\(saved.title)"
                        replyMarkdown = "已存入永久记忆（`facts/`）：\n\n- **\(payload)**\n\n已建立本地 FTS5 检索索引，后续跨引擎对话可直接引用。"
                        sourcePath = vault.factsDirectoryURL
                            .appendingPathComponent("\(saved.id).md", isDirectory: false)
                            .path
                        self.showTransientStatus("已存入永久记忆：\(saved.title)")
                        self.showCockpitBanner("已记住事实：\(saved.title)", severity: .success)
                    }
                    let assistantEntry = TimelineEntry(
                        kind: .assistant,
                        text: replyMarkdown,
                        viaLauncher: true,
                        engineBadge: "本地记忆直写",
                        memoryFootprints: [footprint],
                        sourceFilePath: sourcePath,
                        createdAt: now.addingTimeInterval(0.001)
                    )
                    timeline.appendAll([userEntry, assistantEntry])
                    self.timelineEntries = timeline.entries
                    self.onStatusBarNeedsUpdate?()
                }
            } catch {
                self.showTransientStatus("记忆写入失败：\(error.localizedDescription)")
            }
        }
    }

    /// Touchpoint B (Route 1 - `↵`): Dispatches a stateless, cross-engine personal timeline turn
    /// via `HarnessTaskRunner.dispatchAgentTurn(...)` and immediately dismisses the Launcher panel.
    func dispatchBackgroundAssistantTask() {
        let prompt = cleanedAssistantQuery
        guard !prompt.isEmpty else { return }
        mascot.impulse(squash: 0.86, nodPitch: 0.34, happyMs: 850)
        dispatchSingleStreamMessage(prompt, viaLauncher: true)
    }

    /// Dispatches an ad-hoc query string into the background without clearing an unrelated fast-stage answer first.
    func dispatchPromptToBackgroundFromLauncher(_ rawPrompt: String) {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        fastConversationHistory = []
        fastTurnGeneration = 0
        launcherStageMode = .idle
        selectedLauncherIndex = 0
        mascot.impulse(squash: 0.86, nodPitch: 0.34, happyMs: 850)
        dispatchSingleStreamMessage(prompt, viaLauncher: true)
    }

    /// Unified single-stream entry point used by both `⌘⌘` Launcher (`viaLauncher: true`) and
    /// Menu Bar Cockpit's persistent bottom composer (`viaLauncher: false`).
    /// Never binds a single-vendor CLI session ID (`--session-id` / `--resume`), relying on
    /// `PersonalTimelineStore` sliding context + FTS5 local memory so switching engines stays seamless.
    func dispatchSingleStreamMessage(_ rawPrompt: String, viaLauncher: Bool) {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }

        guard let harnessKind = selectedOrReadyHarnessKind() else {
            let errMsg = "未检测到可用的本地 Coding Plan CLI，请先在「设置 → 助理与记忆」检查。"
            if viaLauncher {
                assistantErrorMessage = errMsg
                assistantInlineMode = .answered
                launcherStageMode = .fast
                notifyDesiredPanelHeight()
            } else {
                showCockpitBanner(errMsg, severity: .warning)
            }
            return
        }

        if viaLauncher {
            clearLauncherComposer()
            (onDismissPanelRestoringFocus ?? onDismissPanel)?()
        }

        let execConfig = executionConfig(for: harnessKind)
        let runner = harnessRunner
        let timeline = timelineStore
        let policy = preferences.retentionPolicy
        let vault = memoryVault
        let harnessTitle = Self.shortHarnessName(harnessKind)

        showCockpitBanner(
            viaLauncher
                ? "已派发给 \(harnessTitle) 后台排查"
                : "已发给 \(harnessTitle) 处理",
            severity: .info
        )

        Task { @MainActor [weak self] in
            let finalEntry = await runner.dispatchAgentTurn(
                prompt: prompt,
                viaLauncher: viaLauncher,
                harness: harnessKind,
                config: execConfig,
                timeline: timeline,
                readOnly: true,
                memoryLimit: 5,
                timeoutSeconds: 120,
                retentionPolicy: policy,
                onWorkerUpdate: { [weak self] workers in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.activeWorkers = workers
                        self.timelineEntries = self.timelineStore.entries
                        self.updateActiveTickTimer()
                        self.syncMascotContext()
                        self.onStatusBarNeedsUpdate?()
                        if self.launcherStageMode == .idle {
                            self.notifyDesiredPanelHeight()
                        }
                    }
                }
            )

            guard let self else { return }
            self.activeWorkers = runner.activeWorkersSnapshot()
            self.timelineEntries = self.timelineStore.entries
            self.guardrailsMarkdown = vault.readGuardrails()
            self.refreshStorageFootprintAsync(policy: policy)
            self.updateActiveTickTimer()
            self.onStatusBarNeedsUpdate?()

            if case .running(let watchedID) = self.launcherStageMode,
               !self.activeWorkers.contains(where: { $0.id == watchedID }),
               self.cancelledWorkersInStage[watchedID] == nil
            {
                self.launcherStageMode = .recall(entryID: finalEntry.id)
                self.mascot.impulse(hopVy: -50, squash: 0.86, roll: -0.13, happyMs: 1200)
            }
            self.syncMascotContext()
            if self.surfaceMode == .launcher {
                self.notifyDesiredPanelHeight()
            }

            switch finalEntry.kind {
            case .assistant:
                if !finalEntry.proposedActions.isEmpty {
                    let count = finalEntry.proposedActions.count
                    self.showCockpitBanner("\(harnessTitle) 已产出 \(count) 项待确认操作建议", severity: .warning)
                    self.deliverSystemNotification(
                        identifier: "capi.agent.\(finalEntry.id.uuidString)",
                        title: "\(harnessTitle) 排查完成（待确认）",
                        body: finalEntry.proposedActions.first?.title ?? prompt,
                        category: "CAPI_AGENT_APPROVAL",
                        userInfo: ["openCockpit": "true", "entryID": finalEntry.id.uuidString]
                    )
                } else {
                    let preview = finalEntry.text
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first(where: { !$0.isEmpty }) ?? prompt
                    self.showCockpitBanner("\(harnessTitle) 已完成：\(prompt)", severity: .success)
                    self.deliverSystemNotification(
                        identifier: "capi.agent.\(finalEntry.id.uuidString)",
                        title: "\(harnessTitle) 排查完成",
                        body: String(preview.prefix(120)),
                        category: "CAPI_AGENT_DONE",
                        userInfo: ["openCockpit": "true", "entryID": finalEntry.id.uuidString]
                    )
                }
            case .systemNotice:
                let noticeSeverity: CockpitBannerSeverity = finalEntry.text.hasPrefix("已取消") ? .info : .warning
                self.showCockpitBanner(finalEntry.text, severity: noticeSeverity)
                if !finalEntry.text.hasPrefix("已取消") {
                    self.deliverSystemNotification(
                        identifier: "capi.agent.error.\(finalEntry.id.uuidString)",
                        title: "\(harnessTitle) 执行失败",
                        body: String(finalEntry.text.prefix(120)),
                        category: "CAPI_AGENT_ERROR",
                        userInfo: ["openCockpit": "true", "entryID": finalEntry.id.uuidString]
                    )
                }
            case .user, .meetingBrief:
                break
            }
        }
    }

    /// Touchpoint B (Route 1 - `↵` in `.fastAnswer` default route, or `.fast` multi-turn follow-up):
    /// Performs an inline quick answer inside the Launcher panel backed by `FileMemoryVault` + `TodoStore`,
    /// streamed token-by-token from the ready Coding Plan CLI with graceful offline fallback.
    func answerInlineInLauncher(explicitQuery: String? = nil, contextBlock: String? = nil) {
        inlineAnswerCancelClosure?()
        inlineAnswerCancelClosure = nil
        inlineAnswerTask?.cancel()

        let rawClean: String
        if let explicitQuery {
            rawClean = explicitQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            rawClean = cleanedAssistantQuery
        }
        let isMeetingLookup = (explicitQuery == nil) && isMeetingCommandQuery && extractedMeetingCommandTitle == nil
        let effectiveQuery = isMeetingLookup ? "" : ((explicitQuery == nil ? extractedMeetingCommandTitle : nil) ?? rawClean)

        let wasAlreadyInFastStage = (launcherStageMode == .fast)
        if wasAlreadyInFastStage {
            let priorAnswer = assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lastFastQuery.isEmpty && !priorAnswer.isEmpty {
                fastConversationHistory.append(
                    FastConversationTurn(
                        id: UUID(),
                        query: lastFastQuery,
                        answerMarkdown: priorAnswer,
                        citations: assistantSourceCitations
                    )
                )
                if fastConversationHistory.count > 4 {
                    fastConversationHistory = Array(fastConversationHistory.suffix(4))
                }
            }
        } else {
            fastConversationHistory = []
            fastTurnGeneration = 0
        }

        if !effectiveQuery.isEmpty {
            lastFastQuery = effectiveQuery
        }

        fastTurnGeneration &+= 1
        if !wasAlreadyInFastStage {
            measuredLauncherStageHeight = nil
        }
        assistantInlineMode = .answering
        isStreamingInlineAnswer = false
        assistantAnswerMarkdown = ""
        assistantSourceCitations = []
        assistantErrorMessage = nil
        launcherStageMode = .fast
        if explicitQuery != nil || !launcherQuery.isEmpty || !launcherPastedChips.isEmpty {
            clearLauncherComposer()
        }
        if !isSnapshotMode {
            mascot.impulse(squash: 0.94, nodPitch: -0.14, wideMs: 260)
        }
        syncMascotContext()
        notifyDesiredPanelHeight()

        let vault = memoryVault
        let todoSnapshot = todoStore.items
        let readyHarness = selectedOrReadyHarnessKind()
        let runner = harnessRunner
        let combinedThreadContext: String? = {
            var parts: [String] = fastConversationHistory.map {
                "用户：\($0.query)\nKooro：\($0.answerMarkdown)"
            }
            if let extra = contextBlock?.trimmingCharacters(in: .whitespacesAndNewlines), !extra.isEmpty {
                parts.append(extra)
            }
            return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
        }()
        let hasExplicitContext = !(combinedThreadContext?.isEmpty ?? true)

        inlineAnswerTask = Task { @MainActor [weak self] in
            let retrieval = await Task.detached(priority: .userInitiated) {
                Self.retrieveLocalContext(
                    query: effectiveQuery,
                    vault: vault,
                    todos: todoSnapshot,
                    preferMeetings: isMeetingLookup
                )
            }.value

            guard let self, !Task.isCancelled else { return }
            self.assistantSourceCitations = retrieval.citations

            if let harnessKind = readyHarness,
               !effectiveQuery.isEmpty,
               (!retrieval.hits.isEmpty || !retrieval.matchingTodos.isEmpty || hasExplicitContext || effectiveQuery.contains("http") || effectiveQuery.count >= 8)
            {
                let qaPrompt = Self.buildInlineQuickAnswerPrompt(
                    query: effectiveQuery,
                    guardrails: vault.readGuardrails(),
                    hits: retrieval.hits,
                    todos: retrieval.matchingTodos,
                    contextBlock: combinedThreadContext
                )
                let accumulator = StreamingChunkAccumulator()
                self.isStreamingInlineAnswer = true
                let result = await runner.runRawPrompt(
                    qaPrompt,
                    harness: harnessKind,
                    config: self.executionConfig(for: harnessKind),
                    readOnly: true,
                    timeoutSeconds: 45,
                    onHandleCreated: { [weak self] cancelClosure in
                        Task { @MainActor [weak self] in
                            self?.inlineAnswerCancelClosure = cancelClosure
                        }
                    },
                    onStdoutChunk: { [weak self, accumulator] chunk in
                        guard let cleanPreview = accumulator.append(chunk) else { return }
                        Task { @MainActor [weak self] in
                            guard let self, self.launcherStageMode == .fast, self.isStreamingInlineAnswer else { return }
                            self.assistantAnswerMarkdown = cleanPreview
                            if self.assistantInlineMode != .answered {
                                self.assistantInlineMode = .answered
                            }
                            // PM-03 / PM-08: Never reset measuredLauncherStageHeight = nil per chunk;
                            // keep height grow-only during streaming to eliminate <=22Hz height flapping.
                            self.notifyDesiredPanelHeight()
                        }
                    }
                )
                self.isStreamingInlineAnswer = false
                self.inlineAnswerCancelClosure = nil
                guard !Task.isCancelled else { return }

                let trimmedReply = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if result.succeeded && !trimmedReply.isEmpty {
                    let parsed = HarnessTaskRunner.parseOutput(trimmedReply)
                    self.assistantAnswerMarkdown = parsed.summaryMarkdown.isEmpty ? trimmedReply : parsed.summaryMarkdown
                    self.measuredLauncherStageHeight = nil
                    self.assistantInlineMode = .answered
                    self.syncMascotContext()
                    self.mascot.impulse(hopVy: -52, squash: 0.86, roll: -0.13, happyMs: 1300)
                    self.notifyDesiredPanelHeight()
                    return
                }
            }

            // Graceful local fallback (no CLI available, empty query lookup, or CLI timeout)
            self.isStreamingInlineAnswer = false
            self.inlineAnswerCancelClosure = nil
            self.assistantAnswerMarkdown = Self.formatOfflineLocalAnswer(
                query: effectiveQuery,
                hits: retrieval.hits,
                todos: retrieval.matchingTodos,
                preferMeetings: isMeetingLookup
            )
            self.measuredLauncherStageHeight = nil
            self.assistantInlineMode = .answered
            self.syncMascotContext()
            self.mascot.impulse(hopVy: -52, squash: 0.86, roll: -0.13, happyMs: 1300)
            self.notifyDesiredPanelHeight()
        }
    }

    func copyInlineAssistantAnswer() {
        let text = assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showTransientStatus("已复制速答内容")
    }

    // MARK: - Clipboard Querying & Selection

    func recomputeClipboardEntries(preferredSelectionID: UUID? = nil) {
        let allEntries = clipboardStore.entries
        if self.totalClipboardCount != allEntries.count {
            self.totalClipboardCount = allEntries.count
        }
        let filtered = clipboardStore.filteredEntries(category: clipboardFilter, query: clipboardQuery)
        if self.filteredClipboardEntries != filtered {
            self.filteredClipboardEntries = filtered
        }

        if !isSnapshotMode {
            ClipboardImageCache.shared.prewarm(entries: allEntries, store: clipboardStore)
        }

        if let preferredSelectionID,
           filtered.contains(where: { $0.id == preferredSelectionID })
        {
            if selectedClipboardID != preferredSelectionID {
                selectedClipboardID = preferredSelectionID
            }
            return
        }

        if let currentID = selectedClipboardID,
           filtered.contains(where: { $0.id == currentID })
        {
            return
        }
        let nextID = filtered.first?.id
        if selectedClipboardID != nextID {
            selectedClipboardID = nextID
        }
    }

    var selectedClipboardEntry: ClipboardEntry? {
        guard let id = selectedClipboardID else { return filteredClipboardEntries.first }
        return filteredClipboardEntries.first { $0.id == id }
    }

    // MARK: - Keyboard Navigation

    func moveSelection(delta: Int) {
        if isActionsPopoverOpen {
            let actions = currentContextualActions
            guard !actions.isEmpty else { return }
            selectedActionIndex = (selectedActionIndex + delta + actions.count) % actions.count
            return
        }

        switch surfaceMode {
        case .launcher:
            if isQuickNoteCommand || launcherStageMode != .idle || isAgentComposeIntent {
                return
            }
            let items = visibleLauncherTrayItems
            guard !items.isEmpty else { return }
            let next = max(0, min(items.count - 1, selectedLauncherIndex + delta))
            selectedLauncherIndex = next
            pendingConfirmedScriptID = nil
            keyboardSelectionGeneration += 1
            syncQuickLookPreviewForSelection()
            mascot.impulse(squash: 0.96, nodPitch: delta > 0 ? 0.08 : -0.06)
        case .clipboard:
            guard !filteredClipboardEntries.isEmpty else { return }
            let currentIdx = filteredClipboardEntries.firstIndex { $0.id == selectedClipboardID } ?? 0
            let nextIdx = max(0, min(filteredClipboardEntries.count - 1, currentIdx + delta))
            selectedClipboardID = filteredClipboardEntries[nextIdx].id
            keyboardSelectionGeneration += 1
        }
    }

    func handleTab(shiftPressed: Bool) {
        switch surfaceMode {
        case .clipboard:
            cycleClipboardFilter(backward: shiftPressed)
        case .launcher:
            if launcherStageMode == .idle && isAgentComposeIntent {
                launcherAgentRoute = (launcherAgentRoute == .background) ? .fastAnswer : .background
                if launcherAgentRoute == .fastAnswer {
                    mascot.impulse(hopVy: -28, roll: 0.12, wideMs: 400)
                } else {
                    mascot.impulse(squash: 0.93, nodPitch: 0.22)
                }
            }
        }
    }

    func cycleClipboardFilter(backward: Bool = false) {
        guard surfaceMode == .clipboard else { return }
        clipboardFilter = backward ? clipboardFilter.previous() : clipboardFilter.next()
    }

    func handleEscape() {
        if isActionsPopoverOpen {
            isActionsPopoverOpen = false
            return
        }
        if !isSnapshotMode && QuickLookPreviewController.shared.isVisible {
            QuickLookPreviewController.shared.closeIfVisible()
            return
        }
        if surfaceMode == .clipboard {
            if !clipboardQuery.isEmpty {
                clipboardQuery = ""
            } else if openedClipboardFromLauncher {
                returnToLauncher()
            } else {
                (onDismissPanelRestoringFocus ?? onDismissPanel)?()
            }
            return
        }
        if !launcherQuery.isEmpty || !launcherPastedChips.isEmpty {
            clearLauncherComposer()
            return
        }
        if launcherStageMode != .idle {
            returnToLauncherIdleStage()
            return
        }
        (onDismissPanelRestoringFocus ?? onDismissPanel)?()
    }

    func handleReturn(commandModifier: Bool) {
        if isActionsPopoverOpen {
            let actions = currentContextualActions
            if actions.indices.contains(selectedActionIndex) {
                executeContextualAction(actions[selectedActionIndex])
            }
            return
        }

        switch surfaceMode {
        case .launcher:
            // Touchpoint A: `记住：...` / `remember:...`
            if isQuickNoteCommand {
                executeQuickNoteCommand()
                return
            }

            switch launcherStageMode {
            case .running(let workerID):
                let composed = composedLauncherText()
                guard !composed.isEmpty else { return }
                sendWorkerSteeringNote(composed, for: workerID)
                return

            case .fast:
                let composed = composedLauncherText()
                if !composed.isEmpty {
                    if commandModifier {
                        var threadLines = fastConversationHistory.map { "用户：\($0.query)\nKooro：\($0.answerMarkdown)" }
                        let currentAns = assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !lastFastQuery.isEmpty && !currentAns.isEmpty {
                            threadLines.append("用户：\(lastFastQuery)\nKooro：\(currentAns)")
                        }
                        let contextualPrompt = threadLines.isEmpty
                            ? composed
                            : "[此前对话]\n\(threadLines.joined(separator: "\n\n"))\n\n[新问题]\n\(composed)"
                        dispatchPromptToBackgroundFromLauncher(contextualPrompt)
                        clearLauncherComposer()
                    } else {
                        answerInlineInLauncher(explicitQuery: composed)
                    }
                    return
                }
                if commandModifier && !lastFastQuery.isEmpty {
                    var threadLines = fastConversationHistory.map { "用户：\($0.query)\nKooro：\($0.answerMarkdown)" }
                    let currentAns = assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !currentAns.isEmpty {
                        threadLines.append("用户：\(lastFastQuery)\nKooro：\(currentAns)")
                    }
                    let escalatePrompt = threadLines.isEmpty
                        ? lastFastQuery
                        : "[此前对话]\n\(threadLines.joined(separator: "\n\n"))\n\n[转后台深度排查]\n\(lastFastQuery)"
                    dispatchPromptToBackgroundFromLauncher(escalatePrompt)
                }
                return

            case .recall(let entryID):
                let composed = composedLauncherText()
                let entryText = timelineEntries.first(where: { $0.id == entryID })?.text
                if !composed.isEmpty {
                    if commandModifier {
                        let contextualPrompt: String
                        if let entryText, !entryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            contextualPrompt = "[基于此前结论]\n\(String(entryText.prefix(4_000)))\n\n[追问]\n\(composed)"
                        } else {
                            contextualPrompt = composed
                        }
                        dispatchPromptToBackgroundFromLauncher(contextualPrompt)
                        clearLauncherComposer()
                    } else {
                        answerInlineInLauncher(explicitQuery: composed, contextBlock: entryText)
                    }
                    return
                }
                if let entry = timelineEntries.first(where: { $0.id == entryID }) {
                    if let pending = firstPendingCockpitAction(for: entry) {
                        if commandModifier {
                            resolveLauncherApproval(
                                entryID: entryID,
                                action: pending,
                                resolution: .approved
                            )
                            return
                        }
                    } else {
                        markLauncherEntryRead(entryID)
                    }
                }
                return

            case .meeting:
                let composed = composedLauncherText()
                if composed.isEmpty {
                    if !isFinalizingMeeting {
                        toggleMeetingRecording()
                    }
                } else {
                    dispatchPromptToBackgroundFromLauncher(composed)
                    clearLauncherComposer()
                }
                return

            case .idle:
                if isAgentComposeIntent {
                    if commandModifier {
                        dispatchBackgroundAssistantTask()
                    } else if launcherAgentRoute == .fastAnswer {
                        answerInlineInLauncher()
                    } else {
                        dispatchBackgroundAssistantTask()
                    }
                    return
                }

                if let trayItem = selectedLauncherTrayItem {
                    activateTrayItem(trayItem, commandModifier: commandModifier)
                    return
                }
                if !launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    promoteCurrentQueryToAgentCompose()
                }
            }

        case .clipboard:
            guard let entry = selectedClipboardEntry else { return }
            if commandModifier {
                copyClipboardEntryOnly(entry)
            } else {
                pasteClipboardEntry(entry)
            }
        }
    }

    func activateTrayItem(_ item: LauncherTrayItem, commandModifier: Bool = false) {
        isActionsPopoverOpen = false
        switch item {
        case .liveMeeting:
            launcherQuery = ""
            launcherStageMode = .meeting
            mascot.impulse(squash: 0.93, nodPitch: 0.14)

        case .updateReady:
            launcherQuery = ""
            mascot.impulse(hopVy: -28, squash: 0.90, happyMs: 600)
            installReadyUpdateAndRelaunch()

        case .updateAvailable:
            launcherQuery = ""
            mascot.impulse(squash: 0.92, nodPitch: 0.14)
            onOpenSettings?()
            Task { @MainActor [weak self] in
                await self?.downloadAvailableUpdate()
            }

        case .runningWorker(let workerID, _, _):
            launcherQuery = ""
            launcherStageMode = .running(workerID: workerID)
            mascot.impulse(squash: 0.93, roll: -0.09)

        case .approvalEntry(let entryID, _, _), .recallEntry(let entryID, _, _):
            launcherQuery = ""
            launcherStageMode = .recall(entryID: entryID)
            mascot.impulse(hopVy: -24, squash: 0.92, nodPitch: 0.12)

        case .calculator(let calc):
            if commandModifier {
                let pasted = PasteService.pasteText(
                    calc.copyValue,
                    monitor: clipboardMonitor,
                    targetApp: previousFrontmostApp,
                    autoPaste: true,
                    hidePanel: { [weak self] in
                        self?.onDismissPanel?()
                    }
                )
                if !pasted {
                    showTransientStatus("已复制结果：\(calc.copyValue)")
                }
            } else {
                PasteService.copyText(calc.copyValue, monitor: clipboardMonitor)
                mascot.impulse(squash: 0.90, nodPitch: 0.22, happyMs: 650)
                showTransientStatus("已复制结果：\(calc.copyValue)")
            }

        case .fileHit(let hit):
            if !isSnapshotMode {
                QuickLookPreviewController.shared.closeIfVisible()
            }
            onDismissPanel?()
            if commandModifier {
                NSWorkspace.shared.activateFileViewerSelecting([hit.url])
            } else {
                NSWorkspace.shared.open(hit.url)
            }

        case .windowSnap(let ranked):
            performWindowSnapFromLauncher(ranked.action)

        case .quicklink(let match):
            if match.item.requiresQueryArgument && match.extractedArgument.isEmpty && !commandModifier {
                let trigger = match.item.keywords.first(where: { !$0.isEmpty }) ?? match.item.title
                launcherQuery = "\(trigger) "
                searchFocusTrigger += 1
                showTransientStatus("输入参数后按 ↵ 打开")
                return
            }
            let clipboardText = NSPasteboard.general.string(forType: .string) ?? ""
            guard let url = match.item.resolveURL(argument: match.extractedArgument, clipboardText: clipboardText) else {
                showTransientStatus("无效的快捷链接模板")
                return
            }
            recordExtensionFrecency("capi.quicklink.\(match.item.id.uuidString)")
            if commandModifier {
                PasteService.copyText(url.absoluteString, monitor: clipboardMonitor)
                showTransientStatus("已复制链接")
            } else {
                mascot.impulse(squash: 0.90, nodPitch: 0.22)
                onDismissPanel?()
                NSWorkspace.shared.open(url)
            }

        case .snippet(let ranked):
            let clipboardText = NSPasteboard.general.string(forType: .string) ?? ""
            let expanded = ranked.item.resolvedContent(clipboardText: clipboardText)
            recordExtensionFrecency("capi.snippet.\(ranked.item.id.uuidString)")
            if commandModifier {
                PasteService.copyText(expanded, monitor: clipboardMonitor)
                mascot.impulse(squash: 0.90, nodPitch: 0.22, happyMs: 650)
                showTransientStatus("已复制片段")
            } else {
                let pasted = PasteService.pasteText(
                    expanded,
                    monitor: clipboardMonitor,
                    targetApp: previousFrontmostApp,
                    autoPaste: preferences.autoPasteOnReturn,
                    hidePanel: { [weak self] in
                        self?.onDismissPanel?()
                    }
                )
                if !pasted {
                    showTransientStatus("已复制片段到剪贴板")
                }
            }

        case .scriptCommand(let ranked):
            if commandModifier {
                onDismissPanel?()
                NSWorkspace.shared.activateFileViewerSelecting([ranked.command.fileURL])
                return
            }
            if ranked.inlineArgument.isEmpty && ranked.command.arguments.contains(where: { !$0.optional }) {
                launcherQuery = "\(ranked.command.title) "
                searchFocusTrigger += 1
                showTransientStatus("请输入参数：\(ranked.command.arguments.first?.placeholder ?? "参数")")
                return
            }
            if ranked.command.needsConfirmation && pendingConfirmedScriptID != ranked.command.id {
                pendingConfirmedScriptID = ranked.command.id
                showTransientStatus("再次按 ↵ 确认执行：\(ranked.command.title)")
                return
            }
            pendingConfirmedScriptID = nil
            recordExtensionFrecency("capi.script.\(ranked.command.id)")
            executeScriptCommand(ranked.command, inlineArgument: ranked.inlineArgument)

        case .app(let ranked):
            if commandModifier && !ranked.item.isBuiltIn {
                revealLauncherItem(ranked.item)
            } else {
                mascot.impulse(squash: 0.90, nodPitch: 0.25)
                activateLauncherItem(ranked.item)
            }
        }
    }

    func performWindowSnapFromLauncher(_ action: WindowSnapAction) {
        let outcome = WindowManagerService.shared.perform(action, on: previousFrontmostApp)
        handleWindowSnapOutcome(outcome, action: action, dismissPanelOnSuccess: true, showStatusToast: true)
    }

    func effectiveWindowSnapBinding(for action: WindowSnapAction) -> HotkeyBinding {
        let configured = preferences.windowSnapHotkey(for: action)
        if !configured.isDisabled {
            return configured
        }
        return CapiPreferences.classicWindowSnapPreset[action.rawValue] ?? .disabled
    }

    var selectedRunningAppBundleIdentifierForWindowSnap: String? {
        guard surfaceMode == .launcher,
              launcherStageMode == .idle,
              !isAgentComposeIntent,
              !isQuickNoteCommand,
              case .app(let ranked) = selectedLauncherTrayItem,
              !ranked.item.isBuiltIn,
              ranked.item.isRunning,
              let bundleID = ranked.item.bundleIdentifier,
              !bundleID.isEmpty
        else {
            return nil
        }
        return bundleID
    }

    private func matchingWindowSnapAction(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> WindowSnapAction? {
        var targetModifiers: HotkeyModifiers = []
        if modifiers.contains(.control) { targetModifiers.insert(.control) }
        if modifiers.contains(.option) { targetModifiers.insert(.option) }
        if modifiers.contains(.shift) { targetModifiers.insert(.shift) }
        if modifiers.contains(.command) { targetModifiers.insert(.command) }
        guard !targetModifiers.isEmpty else { return nil }

        for action in WindowSnapAction.allCases {
            let binding = effectiveWindowSnapBinding(for: action)
            guard case .keyChord(let bindingCode, let bindingMods) = binding,
                  bindingMods == targetModifiers
            else {
                continue
            }
            let normalizedKeyCode: UInt32 = (keyCode == 76) ? VirtualKeyCode.returnKey : UInt32(keyCode)
            if bindingCode == normalizedKeyCode {
                return action
            }
        }
        return nil
    }

    func performGlobalWindowSnap(
        _ action: WindowSnapAction,
        targetApp: NSRunningApplication?,
        showStatusToast: Bool
    ) {
        let outcome = WindowManagerService.shared.perform(action, on: targetApp)
        handleWindowSnapOutcome(outcome, action: action, dismissPanelOnSuccess: false, showStatusToast: showStatusToast)
    }

    func snapRunningApp(bundleIdentifier: String, action: WindowSnapAction) {
        let outcome = WindowManagerService.shared.snapFrontWindow(
            ofBundleIdentifier: bundleIdentifier,
            action: action
        )
        handleWindowSnapOutcome(outcome, action: action, dismissPanelOnSuccess: true, showStatusToast: true)
    }

    private func handleWindowSnapOutcome(
        _ outcome: WindowSnapExecutionResult,
        action: WindowSnapAction,
        dismissPanelOnSuccess: Bool,
        showStatusToast: Bool
    ) {
        switch outcome {
        case .applied(let message):
            recordExtensionFrecency("capi.window.\(action.rawValue)")
            if dismissPanelOnSuccess {
                mascot.impulse(squash: 0.90, nodPitch: 0.22, happyMs: 650)
                (onDismissPanelRestoringFocus ?? onDismissPanel)?()
            }
            if showStatusToast {
                showTransientStatus(message)
            }
        case .accessibilityPermissionRequired:
            PasteService.requestAccessibilityPermission()
            refreshSystemPermissions()
            if showStatusToast {
                showTransientStatus("请先在系统设置中开启 Kooro 辅助功能权限", style: .warning)
            }
        case .noFocusableWindow:
            if showStatusToast {
                showTransientStatus("未找到可调整的应用窗口", style: .warning)
            }
        case .failed(let message):
            if showStatusToast {
                showTransientStatus(message, style: .warning)
            }
        }
    }

    private func recordExtensionFrecency(_ itemID: String) {
        let store = frecencyStore
        Task.detached(priority: .utility) {
            store.recordUsage(for: itemID)
        }
    }

    func executeScriptCommand(_ command: ScriptCommandItem, inlineArgument: String = "") {
        let args = inlineArgument.isEmpty ? [] : [inlineArgument]
        switch command.mode {
        case .silent:
            onDismissPanel?()
            Task { @MainActor [weak self] in
                let result = await ScriptCommandRunner.run(command, arguments: args)
                guard let self, result.exitCode != 0 else { return }
                let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                self.deliverSystemNotification(
                    identifier: "capi.script.\(command.title)",
                    title: "脚本执行失败 · \(command.title)",
                    body: detail.isEmpty ? "退出码 \(result.exitCode)" : String(detail.prefix(120)),
                    category: "CAPI_SCRIPT_ERROR",
                    userInfo: [:]
                )
            }

        case .compact, .inline:
            showTransientStatus("正在运行 \(command.title)…")
            Task { @MainActor [weak self] in
                let result = await ScriptCommandRunner.run(command, arguments: args)
                guard let self else { return }
                if result.timedOut {
                    self.showTransientStatus("脚本超时：\(command.title)", style: .warning)
                } else if result.exitCode == 0 {
                    let msg = result.lastLineSummary.isEmpty
                        ? "已完成：\(command.title)"
                        : result.lastLineSummary
                    self.mascot.impulse(squash: 0.90, nodPitch: 0.20, happyMs: 700)
                    self.showTransientStatus(String(msg.prefix(80)))
                } else {
                    let errLine = result.stderr
                        .components(separatedBy: .newlines)
                        .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""
                    self.showTransientStatus("脚本失败 (\(result.exitCode))：\(String(errLine.prefix(60)))", style: .warning)
                }
            }

        case .fullOutput:
            inlineAnswerCancelClosure?()
            inlineAnswerCancelClosure = nil
            inlineAnswerTask?.cancel()
            launcherQuery = ""
            lastFastQuery = command.title
            assistantSourceCitations = []
            assistantErrorMessage = nil
            isStreamingInlineAnswer = true
            assistantInlineMode = .answered
            assistantAnswerMarkdown = "正在运行脚本 **\(command.title)**…"
            measuredLauncherStageHeight = nil
            launcherStageMode = .fast
            syncMascotContext()
            notifyDesiredPanelHeight()

            inlineAnswerTask = Task { @MainActor [weak self] in
                let result = await ScriptCommandRunner.run(command, arguments: args)
                guard let self, !Task.isCancelled else { return }
                self.isStreamingInlineAnswer = false
                var sections: [String] = []
                let stdoutTrimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                let stderrTrimmed = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if !stdoutTrimmed.isEmpty {
                    sections.append("```\n\(stdoutTrimmed)\n```")
                }
                if !stderrTrimmed.isEmpty {
                    sections.append("**错误输出**\n```\n\(stderrTrimmed)\n```")
                }
                if sections.isEmpty {
                    sections.append(result.timedOut ? "脚本执行超时。" : "脚本已执行完成（无标准输出）。")
                }
                let statusTag = result.timedOut
                    ? "超时"
                    : (result.exitCode == 0 ? "成功" : "退出码 \(result.exitCode)")
                sections.append("_状态：\(statusTag) · 耗时 \(result.durationMs)ms_")
                self.assistantAnswerMarkdown = sections.joined(separator: "\n\n")
                self.measuredLauncherStageHeight = nil
                self.assistantInlineMode = .answered
                self.syncMascotContext()
                self.mascot.impulse(hopVy: -42, squash: 0.88, roll: -0.10, happyMs: 1100)
                self.notifyDesiredPanelHeight()
            }
        }
    }

    func returnToLauncherIdleStage() {
        inlineAnswerTask?.cancel()
        inlineAnswerTask = nil
        pendingConfirmedScriptID = nil
        if !isSnapshotMode {
            QuickLookPreviewController.shared.closeIfVisible()
        }
        launcherPastedChips = []
        launcherComposerHeight = 22
        wasAgentIntent = false
        fastConversationHistory = []
        fastTurnGeneration = 0
        launcherQuery = ""
        launcherAgentRoute = .fastAnswer
        launcherStageMode = .idle
        mascot.impulse(squash: 0.94, nodPitch: 0.14)
        recomputeLauncherResults()
    }

    func sendWorkerSteeringNote(_ text: String, for workerID: UUID) {
        let elapsedSeconds: Int = {
            if let worker = activeWorkers.first(where: { $0.id == workerID }) {
                return max(0, Int(tickerNow.timeIntervalSince(worker.startedAt).rounded(.down)))
            }
            return cancelledWorkersInStage[workerID]?.elapsedSeconds ?? 0
        }()
        let elapsedLabel = CockpitDurationFormatter.format(seconds: elapsedSeconds)
        workerSteeringNotes[workerID, default: []].append(
            LauncherSteeringNote(text: text, elapsed: elapsedLabel)
        )
        clearLauncherComposer()
        mascot.impulse(squash: 0.89, nodPitch: 0.26, happyMs: 650)
        notifyDesiredPanelHeight()
        showTransientStatus("已追加说明")
        dispatchSingleStreamMessage(text, viaLauncher: false)
    }

    func stopWorkerFromLauncher(workerID: UUID) {
        if let worker = activeWorkers.first(where: { $0.id == workerID }) {
            let elapsed = max(0, Int(tickerNow.timeIntervalSince(worker.startedAt).rounded(.down)))
            cancelledWorkersInStage[workerID] = CockpitActiveWorker(
                id: worker.id.uuidString,
                title: worker.title,
                harnessName: Self.shortHarnessName(worker.harness),
                elapsedSeconds: elapsed,
                livePreview: worker.liveOutput
            )
        }
        cancelActiveWorker(idString: workerID.uuidString)
        mascot.impulse(hopVy: -22, roll: 0.10, wideMs: 480)
        syncMascotContext()
        notifyDesiredPanelHeight()
    }

    func markLauncherEntryRead(_ entryID: UUID) {
        dismissedLauncherTrayEntryIDs.insert(entryID)
        selectedLauncherIndex = 0
        mascot.impulse(squash: 0.90, nodPitch: 0.24, happyMs: 700)
        returnToLauncherIdleStage()
        showTransientStatus("已归档")
    }

    func resolveLauncherApproval(
        entryID: UUID,
        action: CockpitProposedAction,
        resolution: CockpitActionResolution
    ) {
        mascot.impulse(hopVy: -48, squash: 0.86, happyMs: 1100)
        resolveStreamAction(
            entryIDString: entryID.uuidString,
            cockpitAction: action,
            resolution: resolution
        )
    }

    func triggerQuickSelect(digit: Int) {
        guard surfaceMode == .launcher,
              launcherStageMode == .idle,
              !isActionsPopoverOpen,
              !isQuickNoteCommand,
              !isAgentComposeIntent
        else {
            return
        }
        let selectableWithIndices = visibleLauncherTrayItems.enumerated().filter { !$0.element.isAgentGroup }
        let offset = digit - 1
        guard selectableWithIndices.indices.contains(offset) else { return }
        let hit = selectableWithIndices[offset]
        selectedLauncherIndex = hit.offset
        activateTrayItem(hit.element, commandModifier: false)
    }

    // MARK: - Launcher Actions

    func activateLauncherItem(_ item: LauncherItem) {
        isActionsPopoverOpen = false
        switch item.kind {
        case .builtIn(let command):
            switch command {
            case .clipboardHistory:
                enterClipboardHistory()
            case .windowManagement:
                launcherStageMode = .idle
                launcherQuery = "窗口 "
                selectedLauncherIndex = 0
                searchFocusTrigger += 1
                recomputeLauncherResults()
            case .toggleMeeting:
                launcherQuery = ""
                launcherStageMode = .meeting
                toggleMeetingRecording()
            case .openCockpit:
                onDismissPanel?()
                onOpenCockpit?()
            case .settings:
                onDismissPanel?()
                onOpenSettings?()
            }
            let store = frecencyStore
            let itemID = item.id
            Task.detached(priority: .utility) {
                store.recordUsage(for: itemID)
            }
        case .application:
            onDismissPanel?()
            AppActionService.openApplication(item: item, frecencyStore: frecencyStore)
        }
    }

    func revealLauncherItem(_ item: LauncherItem) {
        guard !item.isBuiltIn else { return }
        isActionsPopoverOpen = false
        onDismissPanel?()
        AppActionService.revealInFinder(item: item)
    }

    func copyLauncherItemPath(_ item: LauncherItem) {
        guard !item.isBuiltIn else { return }
        isActionsPopoverOpen = false
        AppActionService.copyPath(item: item, monitor: clipboardMonitor)
        showTransientStatus("已复制路径")
    }

    func quitLauncherItem(_ item: LauncherItem, force: Bool) {
        guard !item.isBuiltIn, item.isRunning else { return }
        isActionsPopoverOpen = false
        AppActionService.quitApplication(item: item, force: force)
        showTransientStatus(force ? "已强制退出" : "已发送退出请求")
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            self?.refreshRunningStatus()
            self?.recomputeLauncherResults()
        }
    }

    // MARK: - Clipboard Actions (Including Touchpoint D: Pin-to-Memory Sync)

    func pasteClipboardEntry(_ entry: ClipboardEntry) {
        isActionsPopoverOpen = false
        let pasted = PasteService.paste(
            entry: entry,
            store: clipboardStore,
            monitor: clipboardMonitor,
            targetApp: previousFrontmostApp,
            autoPaste: preferences.autoPasteOnReturn,
            hidePanel: { [weak self] in
                self?.onDismissPanel?()
            }
        )
        if !pasted {
            showTransientStatus("已复制到剪贴板")
        }
    }

    func copyClipboardEntryOnly(_ entry: ClipboardEntry) {
        isActionsPopoverOpen = false
        if PasteService.writeToPasteboard(entry: entry, store: clipboardStore, monitor: clipboardMonitor) {
            showTransientStatus("已复制")
        }
    }

    func togglePinSelectedClipboard() {
        guard let entry = selectedClipboardEntry else { return }
        togglePinClipboardEntry(entry)
    }

    func togglePinClipboardEntry(_ entry: ClipboardEntry) {
        let willBePinned = !entry.isPinned
        let neighborID: UUID? = {
            guard !willBePinned, clipboardFilter == .pinned,
                  let idx = filteredClipboardEntries.firstIndex(where: { $0.id == entry.id })
            else {
                return entry.id
            }
            if idx + 1 < filteredClipboardEntries.count {
                return filteredClipboardEntries[idx + 1].id
            }
            if idx > 0 {
                return filteredClipboardEntries[idx - 1].id
            }
            return nil
        }()
        clipboardStore.togglePin(id: entry.id)
        recomputeClipboardEntries(preferredSelectionID: neighborID)
        isActionsPopoverOpen = false

        // Touchpoint D: Synchronize pinned text-category clipboard entries with permanent `facts/` memory
        if !isSnapshotMode, let textPayload = Self.memoryTextPayload(for: entry.content) {
            let entryID = entry.id.uuidString
            let vault = memoryVault
            let assimilator = memoryAssimilator
            let policy = preferences.retentionPolicy
            Task { @MainActor [weak self] in
                if willBePinned {
                    try? await assimilator.syncPinnedClipboardItem(
                        id: entryID,
                        text: textPayload,
                        into: vault
                    )
                } else {
                    try? await assimilator.removePinnedClipboardItem(
                        id: entryID,
                        from: vault
                    )
                }
                self?.refreshStorageFootprintAsync(policy: policy)
            }
            showTransientStatus(willBePinned ? "已固定并同步至永久记忆" : "已取消固定并移出永久记忆")
        } else {
            showTransientStatus(willBePinned ? "已固定" : "已取消固定")
        }
    }

    func deleteSelectedClipboard() {
        guard let entry = selectedClipboardEntry else { return }
        deleteClipboardEntry(entry)
    }

    func deleteClipboardEntry(_ entry: ClipboardEntry) {
        let neighborID: UUID? = {
            guard let idx = filteredClipboardEntries.firstIndex(where: { $0.id == entry.id }) else {
                return nil
            }
            if idx + 1 < filteredClipboardEntries.count {
                return filteredClipboardEntries[idx + 1].id
            }
            if idx > 0 {
                return filteredClipboardEntries[idx - 1].id
            }
            return nil
        }()
        let wasPinnedText = entry.isPinned && Self.memoryTextPayload(for: entry.content) != nil
        clipboardStore.delete(id: entry.id)
        recomputeClipboardEntries(preferredSelectionID: neighborID)
        isActionsPopoverOpen = false
        if !isSnapshotMode && wasPinnedText {
            let entryID = entry.id.uuidString
            let vault = memoryVault
            let assimilator = memoryAssimilator
            Task {
                try? await assimilator.removePinnedClipboardItem(id: entryID, from: vault)
            }
        }
        showTransientStatus("已删除")
    }

    func clearUnpinnedClipboard() {
        clipboardStore.clearUnpinned()
        recomputeClipboardEntries()
        isActionsPopoverOpen = false
        showTransientStatus("已清空未固定记录")
    }

    // MARK: - Touchpoint E: Dual-Stream Meeting Recorder + Summary + Todo + Memory Distillation

    func toggleMeetingRecording(title: String? = nil) {
        guard !isFinalizingMeeting else { return }
        if meetingRecorder.isRecording {
            stopAndSummarizeMeeting()
        } else {
            startMeetingRecording(title: title)
        }
    }

    private func startMeetingRecording(title: String?) {
        meetingErrorMessage = nil
        let resolvedTitle: String
        if let supplied = title?.trimmingCharacters(in: .whitespacesAndNewlines), !supplied.isEmpty {
            resolvedTitle = supplied
        } else {
            resolvedTitle = "会议记录 \(Self.hourMinuteFormatter.string(from: Date()))"
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let permissions = await MeetingRecorder.requestPermissions()
            guard permissions.microphone else {
                let errText = "需要麦克风权限才能开始记会，请前往「系统设置 → 隐私与安全性 → 麦克风」授权"
                self.meetingErrorMessage = errText
                self.showCockpitBanner(
                    "⚠ \(errText)",
                    severity: .warning,
                    duration: .seconds(8)
                )
                self.showTransientStatus("需要麦克风权限")
                self.notifyDesiredPanelHeight()
                return
            }

            let speechAuthorized = permissions.speech && MeetingRecorder.isSpeechRecognitionAuthorized

            do {
                let record = try self.meetingRecorder.startRecording(
                    title: resolvedTitle,
                    startedAt: Date(),
                    enableSystemAudio: true
                )
                self.meetingErrorMessage = nil
                self.isMeetingRecording = self.meetingRecorder.isRecording
                self.isMeetingSystemAudioCaptured = self.meetingRecorder.isSystemAudioCaptured
                self.activeMeetingTitle = record.title
                self.meetingStartedAt = record.startedAt
                self.meetingLiveTranscriptPreview = nil
                self.meetingFinalizingStatusLabel = nil
                self.isMeetingSpeechPermissionMissing = !speechAuthorized
                self.meetingWarningMessage = speechAuthorized
                    ? nil
                    : "未开启「语音识别」权限，仅保存本地录音（无法实时转写）。请前往 系统设置 → 隐私与安全性 → 语音识别 开启。"
                self.latestMeetingPartialChannel = nil
                self.tickerNow = Date()
                self.updateActiveTickTimer()
                self.onStatusBarNeedsUpdate?()
                self.notifyDesiredPanelHeight()

                if !speechAuthorized {
                    let warnNote = "⚠ 缺少「语音识别」权限，当前仅保存本地录音、无法实时转写；请前往 系统设置 → 隐私与安全性 → 语音识别 开启"
                    self.showCockpitBanner(warnNote, severity: .warning, duration: .seconds(10))
                    self.showTransientStatus("缺少语音识别权限（仅录音频）")
                } else {
                    let modeNote = self.isMeetingSystemAudioCaptured
                        ? "已开始双轨记会（麦克风 + 系统声）"
                        : "已开始记会（仅麦克风，系统声未捕获）"
                    self.showCockpitBanner(modeNote, severity: .info)
                    self.showTransientStatus(modeNote)
                }
            } catch {
                self.isMeetingRecording = false
                self.isMeetingSystemAudioCaptured = false
                self.meetingWarningMessage = nil
                self.isMeetingSpeechPermissionMissing = false
                self.meetingErrorMessage = error.localizedDescription
                self.showCockpitBanner("记会启动失败：\(error.localizedDescription)", severity: .warning)
                self.showTransientStatus("记会启动失败")
                self.notifyDesiredPanelHeight()
            }
        }
    }

    private func stopAndSummarizeMeeting() {
        let hadSystemAudio = isMeetingSystemAudioCaptured
        let endedAt = Date()
        let stoppedRecord = meetingRecorder.stopRecording(endedAt: endedAt)
        let initialSegments = meetingRecorder.segments
        let initialRecorderError = meetingRecorder.lastErrorMessage
        let layout = meetingRecorder.currentLayout

        isMeetingRecording = false
        isMeetingSystemAudioCaptured = false
        meetingLiveTranscriptPreview = nil
        meetingWarningMessage = nil
        isMeetingSpeechPermissionMissing = false
        latestMeetingPartialChannel = nil
        isFinalizingMeeting = true
        meetingFinalizingStatusLabel = "正在整理会议纪要与待办…"
        updateActiveTickTimer()
        onStatusBarNeedsUpdate?()
        showCockpitBanner("记会已结束，正在整理纪要与待办…", severity: .info)

        guard let record = stoppedRecord, let layout else {
            isFinalizingMeeting = false
            meetingFinalizingStatusLabel = nil
            activeMeetingTitle = nil
            meetingStartedAt = nil
            onStatusBarNeedsUpdate?()
            return
        }

        let vault = memoryVault
        let timeline = timelineStore
        let assimilator = memoryAssimilator
        let runner = harnessRunner
        let readyHarness = selectedOrReadyHarnessKind()
        let policy = preferences.retentionPolicy
        let shouldSyncReminders = preferences.syncTodosToAppleReminders

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isFinalizingMeeting = false
                self.meetingFinalizingStatusLabel = nil
                self.activeMeetingTitle = nil
                self.meetingStartedAt = nil
                self.onStatusBarNeedsUpdate?()
                self.refreshStorageFootprintAsync(policy: policy)
            }

            var segments = initialSegments

            if segments.isEmpty {
                let speechAuthorized = MeetingRecorder.isSpeechRecognitionAuthorized
                let audioURL = layout.audioFileURL
                let peakDecibels: Float? = record.hasAudioFile
                    ? await Task.detached(priority: .userInitiated) {
                        MeetingRecorder.measureAudioPeakDecibels(at: audioURL)
                    }.value
                    : nil

                if MeetingPostProcessor.shouldAttemptOfflineRescue(
                    segments: segments,
                    hasAudioFile: record.hasAudioFile,
                    speechAuthorized: speechAuthorized,
                    peakDecibels: peakDecibels
                ) {
                    self.meetingFinalizingStatusLabel = "正在从本地录音补全转写…"
                    self.showCockpitBanner("正在从本地录音补全转写…", severity: .info, duration: .seconds(8))
                    let rescued = await self.meetingRecorder.transcribeRecordedFileIfNeeded(at: audioURL)
                    if !rescued.isEmpty {
                        segments = self.meetingRecorder.segments.isEmpty ? rescued : self.meetingRecorder.segments
                        self.meetingFinalizingStatusLabel = "正在分离说话人并整理会议纪要与待办…"
                    }
                }

                if segments.isEmpty {
                    let diagnosticError = self.meetingRecorder.lastErrorMessage ?? initialRecorderError
                    let outcome = MeetingPostProcessor.recordEmptyTranscriptDiagnostic(
                        record: record,
                        layout: layout,
                        endedAt: endedAt,
                        speechAuthorized: speechAuthorized,
                        peakDecibels: peakDecibels,
                        recorderError: diagnosticError,
                        timeline: timeline
                    )
                    self.timelineEntries = timeline.entries
                    if self.launcherStageMode == .meeting {
                        self.launcherStageMode = .recall(entryID: outcome.timelineEntry.id)
                    }
                    self.showCockpitBanner(outcome.bannerMessage, severity: .warning, duration: .seconds(10))
                    self.deliverSystemNotification(
                        identifier: "capi.meeting.empty.\(record.id)",
                        title: outcome.notificationTitle,
                        body: outcome.notificationBody,
                        category: "CAPI_MEETING_READY",
                        userInfo: [
                            "openCockpit": "true",
                            "filePath": outcome.timelineEntry.sourceFilePath ?? layout.audioFileURL.path,
                            "meetingID": record.id
                        ]
                    )
                    return
                }
            }

            let transcriptText: String = {
                if let diskText = try? String(contentsOf: layout.transcriptFileURL, encoding: .utf8),
                   !diskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    return diskText
                }
                return MeetingTranscriptSerializer.renderMarkdown(record: record, segments: segments)
            }()

            let guardrails = vault.guardrailRules()
            let peopleHits = vault.search(query: "参会 角色 团队 负责", limit: 6)
            let knownPeopleContext: String? = peopleHits.isEmpty ? nil : peopleHits.enumerated().map { idx, hit in
                let snippet = hit.snippet
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return "[\(idx + 1)] \(hit.title): \(snippet)"
            }.joined(separator: "\n")

            let summarizerPrompt = MeetingSummarizerPrompt.buildPrompt(
                segments: segments,
                meetingTitle: record.title,
                startedAt: record.startedAt,
                guardrails: guardrails,
                knownPeopleContext: knownPeopleContext
            )

            var rawLLMOutput: String?
            if let harnessKind = readyHarness {
                let response = await runner.runRawPrompt(
                    summarizerPrompt,
                    harness: harnessKind,
                    config: self.executionConfig(for: harnessKind),
                    readOnly: true,
                    timeoutSeconds: 90
                )
                let trimmed = response.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if response.succeeded && !trimmed.isEmpty {
                    rawLLMOutput = trimmed
                }
            }

            let summaryResult: MeetingSummaryResult
            if let rawLLMOutput {
                summaryResult = MeetingSummarizerPrompt.parseSummaryOutput(
                    rawLLMOutput,
                    defaultNow: Date(),
                    meetingID: record.id
                )
            } else {
                summaryResult = MeetingSummaryResult(
                    summaryMarkdown: Self.buildFallbackMeetingSummary(record: record, segments: segments),
                    todos: [],
                    memoryNotes: []
                )
            }

            // 1. Write permanent `summary.md` with YAML frontmatter and index in vault
            let summaryDocID = "meeting:\(record.id):summary"
            let summaryFM = MemoryFrontmatter(
                id: summaryDocID,
                tier: .meetingSummary,
                title: record.title,
                createdAt: record.startedAt,
                expiresAt: nil,
                pinned: record.isPinned,
                durable: true,
                ttlDays: nil,
                tags: ["meeting", "summary"],
                source: "meeting:\(record.id)"
            )
            let summaryFileContent = summaryFM.render(body: summaryResult.summaryMarkdown)
            try? summaryFileContent.write(to: layout.summaryFileURL, atomically: true, encoding: .utf8)
            try? vault.indexDocument(
                MemoryDocument(
                    id: summaryDocID,
                    tier: .meetingSummary,
                    title: record.title,
                    body: summaryResult.summaryMarkdown,
                    createdAt: record.startedAt,
                    expiresAt: nil,
                    pinned: record.isPinned,
                    fileURL: layout.summaryFileURL,
                    tags: ["meeting", "summary"]
                )
            )

            // Update `metadata.json` with summary preview & todo count
            var updatedRecord = record
            updatedRecord.summaryPreview = String(
                summaryResult.summaryMarkdown
                    .replacingOccurrences(of: "\n", with: " ")
                    .prefix(160)
            )
            updatedRecord.extractedTodoCount = summaryResult.todos.count
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let metaData = try? encoder.encode(updatedRecord) {
                try? metaData.write(to: layout.metadataFileURL, options: .atomic)
            }

            // 2. Persist todos into `TodoStore` and optionally sync to Apple Reminders
            if !summaryResult.todos.isEmpty {
                let insertedTodos = self.todoStore.addAll(summaryResult.todos)
                if shouldSyncReminders {
                    for todo in insertedTodos where todo.owner == .me {
                        _ = self.reminderScheduler.syncTodoToAppleReminders(todo)
                    }
                }
                self.reloadTodos()
            }

            // 3. Map `MeetingMemoryNote` -> `[MemoryCandidate]` and assimilate into vault
            let memoryCandidates: [MemoryCandidate] = summaryResult.memoryNotes.map { note in
                let kind: MemoryAssimilationKind
                switch note.kind {
                case .guardrail: kind = .guardrail
                case .fact: kind = .fact
                case .episode: kind = .episode
                }
                return MemoryCandidate(
                    id: note.id,
                    kind: kind,
                    title: note.title,
                    content: note.content,
                    tags: note.tags,
                    source: "meeting:\(record.id)",
                    durable: kind != .episode
                )
            }
            let assimilateReport = (try? await assimilator.indexMeetingArtifacts(
                meetingId: record.id,
                title: record.title,
                summaryMarkdown: summaryResult.summaryMarkdown,
                transcriptText: transcriptText,
                candidates: memoryCandidates,
                into: vault,
                retentionPolicy: policy
            )) ?? AssimilateResult()

            self.guardrailsMarkdown = vault.readGuardrails()

            // 4. Append `.meetingBrief` entry into `PersonalTimelineStore` so meeting conclusions flow directly
            // into the single-stream Cockpit and stay available to cross-engine follow-up turns.
            let distinctSpeakers = Set(segments.map(\.resolvedSpeakerLabel))
            let briefBadge: String = {
                if hadSystemAudio {
                    return distinctSpeakers.count >= 2
                        ? "双轨纪要 · \(distinctSpeakers.count) 人"
                        : "双轨纪要"
                }
                return "单轨纪要"
            }()

            var briefFootprints: [String] = []
            if !summaryResult.todos.isEmpty {
                var seenAssignees = Set<String>()
                let assignees = summaryResult.todos.compactMap { item -> String? in
                    let label = "[\(item.displayAssignee)]"
                    return seenAssignees.insert(label).inserted ? label : nil
                }
                let assigneeText = assignees.prefix(4).joined(separator: " / ")
                briefFootprints.append("沉淀 \(summaryResult.todos.count) 条多人待办（\(assigneeText)）与会议摘要")
            }
            for note in summaryResult.memoryNotes.prefix(3) {
                let prefix: String
                switch note.kind {
                case .guardrail: prefix = "常驻红线"
                case .fact: prefix = "永久事实"
                case .episode: prefix = "近期事件"
                }
                briefFootprints.append("\(prefix)：\(note.title)")
            }
            if briefFootprints.isEmpty && assimilateReport.totalSaved > 0 {
                briefFootprints.append("已归档会议纪要")
            }

            let briefMarkdown = Self.buildMeetingBriefTimelineMarkdown(
                record: updatedRecord,
                endedAt: endedAt,
                summaryMarkdown: summaryResult.summaryMarkdown,
                todos: summaryResult.todos
            )
            let briefEntry = TimelineEntry(
                kind: .meetingBrief,
                text: briefMarkdown,
                viaLauncher: false,
                engineBadge: briefBadge,
                memoryFootprints: briefFootprints,
                sourceFilePath: layout.summaryFileURL.path,
                createdAt: Date()
            )
            timeline.append(briefEntry)
            self.timelineEntries = timeline.entries
            if self.launcherStageMode == .meeting {
                self.launcherStageMode = .recall(entryID: briefEntry.id)
            }

            let todoCount = summaryResult.todos.count
            let durableCount = assimilateReport.savedFacts + assimilateReport.savedGuardrails
            let finishNote = "会议纪要已就绪 · 提取 \(todoCount) 条待办、沉淀 \(durableCount) 条长期记忆"
            self.showCockpitBanner(finishNote, severity: .success)
            self.deliverSystemNotification(
                identifier: "capi.meeting.\(record.id)",
                title: "会议纪要已就绪：\(record.title)",
                body: "已提取 \(todoCount) 条待办，沉淀 \(durableCount) 条长期记忆，点击打开单流驾驶舱查看",
                category: "CAPI_MEETING_READY",
                userInfo: [
                    "openCockpit": "true",
                    "filePath": layout.summaryFileURL.path,
                    "meetingID": record.id
                ]
            )
        }
    }

    private func wireMeetingRecorderObservation() {
        meetingRecorder.onSegmentFinalized = { [weak self] _ in
            self?.syncMeetingLiveTranscriptPreview()
        }
        meetingRecorder.$partialCounterpartText
            .sink { [weak self] text in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if !trimmed.isEmpty {
                        self.latestMeetingPartialChannel = .counterpart
                    }
                    self.syncMeetingLiveTranscriptPreview()
                }
            }
            .store(in: &meetingCancellables)

        meetingRecorder.$partialMeText
            .sink { [weak self] text in
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if !trimmed.isEmpty {
                        self.latestMeetingPartialChannel = .me
                    }
                    self.syncMeetingLiveTranscriptPreview()
                }
            }
            .store(in: &meetingCancellables)

        meetingRecorder.$segments
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncMeetingLiveTranscriptPreview()
                }
            }
            .store(in: &meetingCancellables)

        meetingRecorder.$lastErrorMessage
            .sink { [weak self] errorMessage in
                let trimmed = errorMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                Task { @MainActor [weak self] in
                    guard let self, self.isMeetingRecording, !self.isMeetingSpeechPermissionMissing else { return }
                    if !trimmed.isEmpty {
                        self.meetingWarningMessage = trimmed
                    }
                }
            }
            .store(in: &meetingCancellables)
    }

    private func syncMeetingLiveTranscriptPreview() {
        guard isMeetingRecording else {
            meetingLiveTranscriptPreview = nil
            return
        }

        let counterpartText = meetingRecorder.partialCounterpartText.trimmingCharacters(in: .whitespacesAndNewlines)
        let meText = meetingRecorder.partialMeText.trimmingCharacters(in: .whitespacesAndNewlines)

        if (!counterpartText.isEmpty || !meText.isEmpty || !meetingRecorder.segments.isEmpty),
           !isMeetingSpeechPermissionMissing
        {
            meetingWarningMessage = nil
        }

        if latestMeetingPartialChannel == .me, !meText.isEmpty {
            meetingLiveTranscriptPreview = "[我] \(meText)"
            return
        }
        if !counterpartText.isEmpty {
            let speakerLabel = meetingRecorder.counterpartSpeakerClusterer.currentSpeakerLabel
            meetingLiveTranscriptPreview = "[\(speakerLabel)] \(counterpartText)"
            return
        }
        if !meText.isEmpty {
            meetingLiveTranscriptPreview = "[我] \(meText)"
            return
        }
        if let lastSegment = meetingRecorder.segments.last {
            let cleaned = lastSegment.markdownLine.replacingOccurrences(of: "**", with: "")
            meetingLiveTranscriptPreview = cleaned.hasPrefix("- ") ? String(cleaned.dropFirst(2)) : cleaned
            return
        }
        meetingLiveTranscriptPreview = nil
    }

    // MARK: - Touchpoint C: Cockpit & Settings State Projection & Callbacks

    var activeWorkerCount: Int {
        activeWorkers.count
    }

    var pendingApprovalCount: Int {
        let timelinePending = timelineEntries.reduce(0) { count, entry in
            count + entry.proposedActions.filter { action in
                (entry.actionResolutions[action.id] ?? .pending) == .pending
            }.count
        }
        let legacyPending = agentTasks.reduce(0) { count, task in
            task.status == .awaitingApproval ? (count + max(1, task.proposedActions.count)) : count
        }
        return timelinePending + legacyPending
    }

    var hasRunningAgentTask: Bool {
        !activeWorkers.isEmpty || agentTasks.contains { $0.status == .running }
    }

    var hasAwaitingApprovalTask: Bool {
        pendingApprovalCount > 0
    }

    var currentMeetingElapsedSeconds: Int {
        guard isMeetingRecording, let started = meetingStartedAt else { return 0 }
        return max(0, Int(tickerNow.timeIntervalSince(started).rounded(.down)))
    }

    var meetingAudioSourceLabel: String {
        if isMeetingRecording {
            return isMeetingSystemAudioCaptured
                ? "双轨混录中：麦克风 [我] + 系统声 [多人区分]"
                : "单轨录音中：麦克风 [我]（系统声未捕获）"
        }
        return "双轨混录中：麦克风 [我] + 系统声 [多人区分]"
    }

    var currentCockpitMeetingState: CockpitMeetingState {
        CockpitMeetingState(
            isRecording: isMeetingRecording,
            isFinalizing: isFinalizingMeeting,
            elapsedSeconds: currentMeetingElapsedSeconds,
            audioSourceLabel: meetingAudioSourceLabel,
            activeTitle: activeMeetingTitle,
            liveTranscriptPreview: isMeetingRecording ? meetingLiveTranscriptPreview : nil,
            warningMessage: isMeetingRecording ? meetingWarningMessage : nil,
            finalizingStatusLabel: isFinalizingMeeting ? meetingFinalizingStatusLabel : nil,
            startedAt: isMeetingRecording ? meetingStartedAt : nil
        )
    }

    var guardrailsPreviewLines: [String] {
        guardrailsMarkdown
            .components(separatedBy: .newlines)
            .compactMap { rawLine -> String? in
                var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
                for bullet in ["- ", "* ", "• "] {
                    if line.hasPrefix(bullet) {
                        line = String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        break
                    }
                }
                return line.isEmpty ? nil : line
            }
    }

    var effectivePreferredHarness: HarnessKind {
        preferences.preferredHarness == .gemini ? .claude : preferences.preferredHarness
    }

    func executionConfig(for kind: HarnessKind) -> HarnessExecutionConfig {
        let modelID = preferences.selectedModelID(for: kind)
        return HarnessExecutionConfig(
            modelID: modelID,
            effort: preferences.reasoningEffort,
            permissionMode: "auto"
        )
    }

    var cockpitHarnessItems: [CockpitHarnessItem] {
        let statusByKind = Dictionary(uniqueKeysWithValues: harnessStatuses.map { ($0.kind, $0) })
        let selectedKind = effectivePreferredHarness
        return HarnessKind.supportedAgentHarnesses.map { kind in
            let status = statusByKind[kind]
            let isAvailable = status?.isReady ?? (status?.isInstalled ?? false)
            let statusText: String
            if let status {
                if status.isReady {
                    statusText = "已就绪"
                } else if status.isInstalled {
                    statusText = "未登录"
                } else {
                    statusText = "未安装"
                }
            } else {
                statusText = hasProbedHarnesses ? "未安装" : "检测中"
            }

            return CockpitHarnessItem(
                id: kind.rawValue,
                name: Self.shortHarnessName(kind),
                pickerTitle: kind.displayName,
                commandName: kind.defaultBinaryName,
                executablePath: status?.binaryURL?.path,
                isAvailable: isAvailable,
                statusText: statusText,
                quotaText: isAvailable ? (status?.version.map { Self.compactVersion($0) } ?? "CLI") : nil,
                isSelected: selectedKind == kind
            )
        }
    }

    var cockpitAgentConfig: CockpitAgentConfig {
        let selectedKind = effectivePreferredHarness
        let models = HarnessModelCatalog.models(for: selectedKind).map {
            CockpitModelOption(id: $0.id, title: $0.title)
        }
        let selectedModelID = preferences.selectedModelID(for: selectedKind)
        let effortOptions = ReasoningEffort.allCases.map {
            CockpitEffortOption(id: $0.rawValue, shortLabel: $0.shortLabel, displayName: $0.displayName)
        }

        return CockpitAgentConfig(
            supportedHarnesses: cockpitHarnessItems,
            selectedHarnessID: selectedKind.rawValue,
            availableModels: models,
            selectedModelID: selectedModelID,
            effortOptions: effortOptions,
            selectedEffortID: preferences.reasoningEffort.rawValue,
            permissionModeLabel: "Auto 权限"
        )
    }

    var memoryFootprintSummary: MemoryFootprintSummary {
        let displayPath: String
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        if memoryVault.rootURL.path.hasPrefix(homePath) {
            displayPath = "~" + String(memoryVault.rootURL.path.dropFirst(homePath.count))
        } else {
            displayPath = memoryVault.rootURL.path
        }
        return MemoryFootprintSummary(
            totalBytes: storageFootprint.totalBytes,
            audioBytes: storageFootprint.audioBytes,
            memoryTextBytes: storageFootprint.markdownBytes,
            expiredFileCount: storageFootprint.reapableFileCount,
            expiredBytes: storageFootprint.reapableBytes,
            memoryDirectoryPath: displayPath
        )
    }

    var cockpitState: MenuBarCockpitState {
        let now = tickerNow
        let timeFormatter = Self.hourMinuteFormatter

        let mapAction: (ProposedAction) -> CockpitProposedAction = { act in
            CockpitProposedAction(
                id: act.id.uuidString,
                title: act.title,
                command: act.command,
                targetEntity: act.targetEntity,
                reason: act.isDestructive ? "此操作会修改或停止本地状态，请确认后执行" : nil,
                isDestructive: act.isDestructive
            )
        }

        let taskItems: [CockpitTaskItem] = agentTasks.prefix(10).map { record in
            let endRef = record.completedAt ?? now
            let elapsed = max(0, Int(endRef.timeIntervalSince(record.createdAt).rounded(.down)))
            let mappedStatus: CockpitTaskStatus
            let errorText: String?
            switch record.status {
            case .running:
                mappedStatus = .running
                errorText = nil
            case .awaitingApproval:
                mappedStatus = .awaitingApproval
                errorText = nil
            case .completed:
                mappedStatus = .completed
                errorText = nil
            case .failed:
                mappedStatus = .failed
                errorText = record.summaryMarkdown.isEmpty ? "执行失败" : record.summaryMarkdown
            case .cancelled:
                mappedStatus = .failed
                errorText = "任务已取消"
            }

            let harnessShort = Self.shortHarnessName(record.harness)
            let actions = record.proposedActions.map(mapAction)
            let mappedMessages: [CockpitChatMessage] = record.messages.map { msg in
                CockpitChatMessage(
                    id: msg.id.uuidString,
                    isUser: msg.role == .user,
                    authorLabel: msg.role == .user ? "我" : harnessShort,
                    timestampLabel: timeFormatter.string(from: msg.createdAt),
                    markdownText: msg.content,
                    proposedActions: msg.proposedActions.map(mapAction)
                )
            }

            let modelLabel: String? = record.modelID.map {
                HarnessModelCatalog.compactTitle(for: $0, harness: record.harness)
            }

            return CockpitTaskItem(
                id: record.id.uuidString,
                promptSummary: record.prompt,
                harnessName: harnessShort,
                modelLabel: modelLabel,
                status: mappedStatus,
                elapsedSeconds: elapsed,
                diagnosisSummary: record.summaryMarkdown.isEmpty ? nil : record.summaryMarkdown,
                proposedActions: actions,
                errorMessage: errorText,
                messages: mappedMessages,
                liveOutputPreview: record.liveOutput.isEmpty ? nil : record.liveOutput,
                episodeFilePath: record.episodeFileURL?.path
            )
        }

        let sortedTodos = todos.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            switch (lhs.dueAt, rhs.dueAt) {
            case let (l?, r?) where l != r:
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.createdAt > rhs.createdAt
            }
        }

        let mapResolution: (ActionResolutionState) -> CockpitActionResolution = { res in
            switch res {
            case .pending: return .pending
            case .approved: return .approved
            case .ignored: return .ignored
            case .guardrailed: return .guardrailed
            }
        }

        let streamItems: [CockpitStreamItem] = timelineEntries.map { entry in
            let mappedKind: CockpitStreamItemKind
            switch entry.kind {
            case .user:
                mappedKind = .user
            case .assistant, .systemNotice:
                mappedKind = .capi
            case .meetingBrief:
                mappedKind = .meetingBrief
            }

            let resolvedBadge: String? = {
                if entry.kind == .systemNotice {
                    let base = entry.engineBadge?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return base.isEmpty ? "系统提示" : "\(base) · 提示"
                }
                return entry.engineBadge
            }()

            let mappedActions: [CockpitProposedAction] = entry.proposedActions.map { act in
                CockpitProposedAction(
                    id: act.id.uuidString,
                    title: act.title,
                    command: act.command,
                    targetEntity: act.targetEntity,
                    reason: act.isDestructive ? "此操作会修改或停止本地状态，请确认后执行" : nil,
                    isDestructive: act.isDestructive,
                    resolution: mapResolution(entry.actionResolutions[act.id] ?? .pending),
                    resolutionNote: entry.actionNotes[act.id]
                )
            }

            return CockpitStreamItem(
                id: entry.id.uuidString,
                kind: mappedKind,
                timestampLabel: timeFormatter.string(from: entry.createdAt),
                viaLauncher: entry.viaLauncher,
                engineBadge: resolvedBadge,
                markdownBody: entry.text,
                proposedActions: mappedActions,
                memoryFootprints: entry.memoryFootprints,
                sourceNotePath: entry.sourceFilePath
            )
        }

        let cockpitWorkers: [CockpitActiveWorker] = activeWorkers.map { worker in
            let elapsed = max(0, Int(now.timeIntervalSince(worker.startedAt).rounded(.down)))
            let preview = worker.liveOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            return CockpitActiveWorker(
                id: worker.id.uuidString,
                title: worker.title,
                harnessName: Self.shortHarnessName(worker.harness),
                elapsedSeconds: elapsed,
                livePreview: preview.isEmpty ? nil : preview,
                startedAt: worker.startedAt
            )
        }

        let streamingWorker = activeWorkers.last(where: {
            !$0.liveOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) ?? activeWorkers.last
        let liveStreamingEntryID: String? = streamingWorker?.id.uuidString
        let liveStreamingMarkdown: String? = streamingWorker?.liveOutput
        let liveStreamingEngineBadge: String? = streamingWorker.map { worker in
            let harnessShort = Self.shortHarnessName(worker.harness)
            if let modelID = worker.modelID, !modelID.isEmpty {
                let modelTitle = HarnessModelCatalog.compactTitle(for: modelID, harness: worker.harness)
                let prefix = harnessShort + " "
                let shortModel = modelTitle.hasPrefix(prefix)
                    ? String(modelTitle.dropFirst(prefix.count))
                    : modelTitle
                return "\(harnessShort) · \(shortModel)"
            }
            return "\(harnessShort) · 默认"
        }

        let todoItems: [CockpitTodoItem] = sortedTodos.map { item in
            let isOverdue = !item.isCompleted && (item.dueAt.map { $0 < now } ?? false)
            let dueLabel = Self.formatTodoDueLabel(item.dueAt, now: now)
            let notePath: String? = item.sourceMeetingID.map { meetingID in
                memoryVault.meetingsDirectoryURL
                    .appendingPathComponent(meetingID, isDirectory: true)
                    .appendingPathComponent("summary.md", isDirectory: false)
                    .path
            }
            return CockpitTodoItem(
                id: item.id.uuidString,
                title: item.title,
                owner: item.owner == .me ? .me : .other,
                assigneeLabel: item.displayAssignee,
                dueTimeLabel: dueLabel,
                isOverdue: isOverdue,
                isCompleted: item.isCompleted,
                sourceNoteTitle: item.sourceMeetingID,
                sourceNotePath: notePath
            )
        }

        let shortcutLabel = preferences.launcherHotkey.isDisabled
            ? "⌘⌘"
            : preferences.launcherHotkey.compactLabel

        return MenuBarCockpitState(
            agentConfig: cockpitAgentConfig,
            tasks: taskItems,
            selectedTaskID: selectedCockpitTaskID,
            todos: todoItems,
            meeting: currentCockpitMeetingState,
            memoryFootprint: memoryFootprintSummary,
            launcherShortcutLabel: shortcutLabel,
            statusBanner: cockpitStatusBanner,
            streamItems: streamItems,
            activeWorkers: cockpitWorkers,
            liveStreamingMarkdown: liveStreamingMarkdown,
            liveStreamingEngineBadge: liveStreamingEngineBadge,
            guardrailsPreview: guardrailsPreviewLines,
            statusBannerSeverity: cockpitStatusBannerSeverity,
            liveStreamingEntryID: liveStreamingEntryID
        )
    }

    var cockpitCallbacks: MenuBarCockpitCallbacks {
        MenuBarCockpitCallbacks(
            onToggleMeetingRecording: { [weak self] in
                self?.toggleMeetingRecording()
            },
            onOpenSettings: { [weak self] in
                self?.onOpenSettings?()
            },
            onSelectHarness: { [weak self] id in
                self?.selectPreferredHarness(id: id)
            },
            onSelectModel: { [weak self] id in
                self?.selectPreferredModel(id: id)
            },
            onSelectEffort: { [weak self] id in
                self?.selectReasoningEffort(id: id)
            },
            onSelectTask: { [weak self] taskID in
                self?.selectedCockpitTaskID = taskID
            },
            onBackFromTask: { [weak self] in
                self?.selectedCockpitTaskID = nil
            },
            onSendTaskFollowUp: { [weak self] _, prompt in
                self?.dispatchSingleStreamMessage(prompt, viaLauncher: false)
            },
            onCopyTaskReply: { [weak self] taskID in
                self?.copyTaskReply(taskIDString: taskID)
            },
            onOpenTaskLogFile: { [weak self] path in
                self?.openTaskLogFile(path: path)
            },
            onDismissTask: { [weak self] taskID in
                self?.dismissTask(idString: taskID)
            },
            onCancelTask: { [weak self] taskID in
                self?.cancelActiveWorker(idString: taskID)
            },
            onApproveAction: { [weak self] entryID, action in
                self?.resolveStreamAction(entryIDString: entryID, cockpitAction: action, resolution: .approved)
            },
            onIgnoreAction: { [weak self] entryID, action in
                self?.resolveStreamAction(entryIDString: entryID, cockpitAction: action, resolution: .ignored)
            },
            onGuardrailAction: { [weak self] entryID, action in
                self?.resolveStreamAction(entryIDString: entryID, cockpitAction: action, resolution: .guardrailed)
            },
            onToggleTodoComplete: { [weak self] todoID in
                self?.toggleTodoComplete(idString: todoID)
            },
            onSnoozeTodo: { [weak self] todoID, minutes in
                self?.snoozeTodo(idString: todoID, minutes: minutes)
            },
            onOpenTodoSourceNote: { [weak self] todo in
                guard let self else { return }
                if let path = todo.sourceNotePath {
                    self.openFileAtPath(path)
                } else {
                    self.openMemoryFolderInFinder()
                }
            },
            onOpenMemoryFolder: { [weak self] in
                self?.openMemoryFolderInFinder()
            },
            onSummonLauncher: { [weak self] in
                self?.onSummonLauncher?()
            },
            onCloseCockpit: { [weak self] in
                self?.onCloseCockpit?()
            },
            onQuitApp: {
                NSApp.terminate(nil)
            },
            onSendMessage: { [weak self] prompt in
                self?.dispatchSingleStreamMessage(prompt, viaLauncher: false)
            },
            onCancelWorker: { [weak self] workerID in
                self?.cancelActiveWorker(idString: workerID)
            },
            onResolveStreamAction: { [weak self] entryID, action, resolution in
                self?.resolveStreamAction(entryIDString: entryID, cockpitAction: action, resolution: resolution)
            },
            onOpenStreamSourceFile: { [weak self] path in
                self?.openFileAtPath(path)
            },
            onCopyMarkdownText: { [weak self] markdown in
                self?.copyMarkdownText(markdown)
            }
        )
    }

    var assistantSettingsState: AssistantSettingsState {
        AssistantSettingsState(
            agentConfig: cockpitAgentConfig,
            guardrailsMarkdown: guardrailsMarkdown,
            audioRetentionDays: preferences.audioRetentionDays,
            transcriptRetentionDays: preferences.transcriptRetentionDays,
            syncTodosToReminders: preferences.syncTodosToAppleReminders,
            footprint: memoryFootprintSummary,
            lastCleanupSummary: lastCleanupSummary,
            isCleaningUp: isCleaningUpMemory
        )
    }

    var assistantSettingsCallbacks: AssistantSettingsCallbacks {
        AssistantSettingsCallbacks(
            onSelectHarness: { [weak self] id in
                self?.selectPreferredHarness(id: id)
            },
            onSelectModel: { [weak self] id in
                self?.selectPreferredModel(id: id)
            },
            onSelectEffort: { [weak self] id in
                self?.selectReasoningEffort(id: id)
            },
            onRefreshHarnesses: { [weak self] in
                self?.refreshHarnessesAsync()
            },
            onUpdateGuardrails: { [weak self] updated in
                self?.updateGuardrailsMarkdown(updated)
            },
            onChangeAudioRetentionDays: { [weak self] days in
                guard let self else { return }
                self.updatePreferences { $0.audioRetentionDays = days }
                self.refreshStorageFootprintAsync()
            },
            onChangeTranscriptRetentionDays: { [weak self] days in
                guard let self else { return }
                self.updatePreferences { $0.transcriptRetentionDays = days }
                self.refreshStorageFootprintAsync()
            },
            onToggleSyncReminders: { [weak self] enabled in
                self?.setSyncTodosToAppleReminders(enabled)
            },
            onCleanExpiredFiles: { [weak self] in
                self?.cleanExpiredMemoryFilesNow()
            },
            onOpenMemoryFolder: { [weak self] in
                self?.openMemoryFolderInFinder()
            }
        )
    }

    // MARK: - Cockpit & Assistant Action Handlers

    func selectPreferredHarness(id: String) {
        guard let rawKind = Self.harnessKind(fromID: id) else { return }
        let kind: HarnessKind = (rawKind == .gemini) ? .claude : rawKind
        updatePreferences { $0.preferredHarness = kind }
        showCockpitBanner("Kooro Agent 引擎已切换为 \(Self.shortHarnessName(kind))", severity: .info)
    }

    func selectPreferredModel(id: String) {
        let kind = effectivePreferredHarness
        updatePreferences { $0.setSelectedModelID(id, for: kind) }
        let label = HarnessModelCatalog.compactTitle(for: id, harness: kind)
        showCockpitBanner("\(Self.shortHarnessName(kind)) 模型已切换为 \(label)", severity: .info)
    }

    func selectReasoningEffort(id: String) {
        guard let effort = ReasoningEffort(rawValue: id) else { return }
        updatePreferences { $0.reasoningEffort = effort }
        showCockpitBanner("思考强度已切换为「\(effort.displayName)」", severity: .info)
    }

    func sendTaskFollowUp(taskIDString: String, prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let taskUUID = UUID(uuidString: taskIDString),
              let existing = agentTasks.first(where: { $0.id == taskUUID }),
              existing.status != .running
        else {
            return
        }

        let execConfig = executionConfig(for: existing.harness)
        let runner = harnessRunner
        let policy = preferences.retentionPolicy
        let vault = memoryVault

        Task { @MainActor [weak self] in
            let updated = await runner.continueTask(
                taskID: taskUUID,
                followUpPrompt: trimmed,
                config: execConfig,
                readOnly: true,
                memoryLimit: 5,
                timeoutSeconds: 120,
                retentionPolicy: policy,
                onRecordUpdate: { [weak self] liveRecord in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.upsertAgentTask(liveRecord)
                        self.updateActiveTickTimer()
                        self.onStatusBarNeedsUpdate?()
                    }
                }
            )

            guard let self, let finalRecord = updated else { return }
            self.upsertAgentTask(finalRecord)
            self.guardrailsMarkdown = vault.readGuardrails()
            self.refreshStorageFootprintAsync(policy: policy)
            self.updateActiveTickTimer()
            self.onStatusBarNeedsUpdate?()

            let harnessTitle = Self.shortHarnessName(finalRecord.harness)
            switch finalRecord.status {
            case .awaitingApproval:
                self.showCockpitBanner("\(harnessTitle) 已产出 \(finalRecord.proposedActions.count) 项待确认建议", severity: .warning)
            case .completed:
                self.showCockpitBanner("\(harnessTitle) 已回复追问", severity: .success)
            case .failed:
                self.showCockpitBanner("\(harnessTitle) 追问失败：\(finalRecord.summaryMarkdown)", severity: .warning)
            case .cancelled, .running:
                break
            }
        }
    }

    func copyTaskReply(taskIDString: String) {
        guard let taskUUID = UUID(uuidString: taskIDString),
              let record = agentTasks.first(where: { $0.id == taskUUID })
        else {
            return
        }
        let replyText = record.messages.last(where: { $0.role == .assistant && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.content
            ?? record.summaryMarkdown
        let trimmed = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        showCockpitBanner("已复制完整回复", severity: .success)
    }

    func openTaskLogFile(path: String) {
        openFileAtPath(path)
    }

    func dismissTask(idString: String) {
        guard let taskUUID = UUID(uuidString: idString) else { return }
        agentTasks.removeAll { $0.id == taskUUID }
        if selectedCockpitTaskID == idString {
            selectedCockpitTaskID = nil
        }
        updateActiveTickTimer()
        onStatusBarNeedsUpdate?()
    }

    func refreshHarnessesAsync() {
        guard !isSnapshotMode else { return }
        let registry = harnessRegistry
        Task { @MainActor [weak self] in
            let statuses = await registry.checkAllStatuses()
            guard let self else { return }
            self.harnessStatuses = statuses
            self.hasProbedHarnesses = true
            self.onStatusBarNeedsUpdate?()
        }
    }

    func refreshAssistantSettingsData() {
        guard !isSnapshotMode else { return }
        guardrailsMarkdown = memoryVault.readGuardrails()
        timelineEntries = timelineStore.entries
        reloadTodos()
        refreshStorageFootprintAsync()
        updateActiveTickTimer(assumeSurfaceVisible: true)
        if !hasProbedHarnesses {
            refreshHarnessesAsync()
        }
    }

    func updateGuardrailsMarkdown(_ updated: String) {
        guardrailsMarkdown = updated
        guard !isSnapshotMode else { return }
        guardrailsSaveTask?.cancel()
        let vault = memoryVault
        let policy = preferences.retentionPolicy
        guardrailsSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            vault.writeGuardrails(updated)
            self?.refreshStorageFootprintAsync(policy: policy)
        }
    }

    func setSyncTodosToAppleReminders(_ enabled: Bool) {
        if enabled {
            Task { @MainActor [weak self] in
                let granted = ReminderScheduler.isAppleRemindersAuthorized
                    ? true
                    : await ReminderScheduler.requestAppleRemindersAccess()
                guard let self else { return }
                self.updatePreferences { $0.syncTodosToAppleReminders = granted }
                self.reminderScheduler.syncToAppleReminders = granted
                if !granted {
                    self.showCockpitBanner("未获得「提醒事项」访问权限，请在系统设置中授权", severity: .warning)
                }
            }
        } else {
            updatePreferences { $0.syncTodosToAppleReminders = false }
            reminderScheduler.syncToAppleReminders = false
        }
    }

    func cleanExpiredMemoryFilesNow() {
        guard !isCleaningUpMemory else { return }
        isCleaningUpMemory = true
        lastCleanupSummary = nil

        let vault = memoryVault
        let timeline = timelineStore
        let policy = preferences.retentionPolicy
        let timelineRetentionDays = preferences.transcriptRetentionDays
        Task.detached(priority: .userInitiated) { [weak self] in
            let report = vault.reapExpiredFiles(policy: policy)
            let prunedTimeline = timeline.pruneExpired(retentionDays: timelineRetentionDays)
            let updatedEntries = timeline.entries
            let footprint = vault.storageFootprint(policy: policy)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.timelineEntries = updatedEntries
                self.storageFootprint = footprint
                self.isCleaningUpMemory = false
                if report.totalDeletedCount > 0 || prunedTimeline > 0 {
                    let reclaimed = CockpitByteFormatter.format(bytes: report.reclaimedBytes)
                    if prunedTimeline > 0 {
                        self.lastCleanupSummary = "已清理 \(report.totalDeletedCount) 个过期文件（释放 \(reclaimed)）及 \(prunedTimeline) 条旧流水"
                    } else {
                        self.lastCleanupSummary = "已清理 \(report.totalDeletedCount) 个过期文件，释放 \(reclaimed)"
                    }
                } else {
                    self.lastCleanupSummary = "当前没有可清理的过期文件"
                }
                self.onStatusBarNeedsUpdate?()
            }
        }
    }

    func refreshStorageFootprintAsync(policy: RetentionPolicy? = nil) {
        guard !isSnapshotMode else { return }
        let vault = memoryVault
        let effectivePolicy = policy ?? preferences.retentionPolicy
        Task.detached(priority: .utility) { [weak self] in
            let footprint = vault.storageFootprint(policy: effectivePolicy)
            await MainActor.run { [weak self] in
                self?.storageFootprint = footprint
            }
        }
    }

    func cancelActiveWorker(idString: String) {
        guard let uuid = UUID(uuidString: idString) else { return }
        if activeWorkers.contains(where: { $0.id == uuid }) {
            harnessRunner.cancelWorker(id: uuid)
            activeWorkers = harnessRunner.activeWorkersSnapshot()
            updateActiveTickTimer()
            onStatusBarNeedsUpdate?()
            showCockpitBanner("已取消后台分身任务", severity: .info)
            return
        }
        cancelAgentTask(idString: idString)
    }

    func copyMarkdownText(_ markdown: String) {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(trimmed, forType: .string)
        showCockpitBanner("已复制 Markdown 原文", severity: .success)
    }

    func resolveStreamAction(
        entryIDString: String,
        cockpitAction: CockpitProposedAction,
        resolution: CockpitActionResolution
    ) {
        guard let entryUUID = UUID(uuidString: entryIDString),
              let actionUUID = UUID(uuidString: cockpitAction.id),
              let entry = timelineStore.entries.first(where: { $0.id == entryUUID }),
              let proposed = entry.proposedActions.first(where: { $0.id == actionUUID })
        else {
            switch resolution {
            case .approved:
                approveProposedAction(taskIDString: entryIDString, cockpitAction: cockpitAction)
            case .ignored:
                ignoreProposedAction(taskIDString: entryIDString, cockpitAction: cockpitAction)
            case .guardrailed:
                rejectAndGuardrailProposedAction(taskIDString: entryIDString, cockpitAction: cockpitAction)
            case .pending:
                break
            }
            return
        }

        switch resolution {
        case .pending:
            return

        case .approved:
            let runner = harnessRunner
            let timeline = timelineStore
            showCockpitBanner("正在执行：\(proposed.title)…", severity: .info)
            Task { @MainActor [weak self] in
                do {
                    let result = try await runner.approveAndExecute(action: proposed)
                    guard let self else { return }
                    let note: String
                    if result.succeeded {
                        let firstLine = result.stdout
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .first(where: { !$0.isEmpty })
                        note = firstLine.map { String($0.prefix(64)) } ?? "退出码 0"
                        self.showCockpitBanner("已执行完成：\(proposed.title)", severity: .success)
                    } else {
                        let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                        let msg = detail.isEmpty ? "退出码 \(result.exitCode)" : String(detail.prefix(80))
                        note = "执行失败：\(msg)"
                        self.showCockpitBanner("执行失败（\(proposed.title)）：\(msg)", severity: .warning)
                    }
                    timeline.resolveAction(
                        entryID: entryUUID,
                        actionID: proposed.id,
                        resolution: .approved,
                        note: note
                    )
                    self.timelineEntries = timeline.entries
                } catch {
                    guard let self else { return }
                    timeline.resolveAction(
                        entryID: entryUUID,
                        actionID: proposed.id,
                        resolution: .approved,
                        note: "执行失败：\(error.localizedDescription)"
                    )
                    self.timelineEntries = timeline.entries
                    self.showCockpitBanner("执行失败：\(error.localizedDescription)", severity: .warning)
                }
                self?.onStatusBarNeedsUpdate?()
            }

        case .ignored:
            timelineStore.resolveAction(
                entryID: entryUUID,
                actionID: proposed.id,
                resolution: .ignored,
                note: "用户已忽略"
            )
            timelineEntries = timelineStore.entries
            showCockpitBanner("已忽略建议：\(proposed.title)", severity: .info)
            onStatusBarNeedsUpdate?()

        case .guardrailed:
            _ = harnessRunner.rejectAndRememberGuardrail(for: proposed, vault: memoryVault)
            guardrailsMarkdown = memoryVault.readGuardrails()
            timelineStore.resolveAction(
                entryID: entryUUID,
                actionID: proposed.id,
                resolution: .guardrailed,
                note: "已写入 GUARDRAILS.md"
            )
            let entity = proposed.targetEntity.trimmingCharacters(in: .whitespacesAndNewlines)
            let targetLabel = entity.isEmpty ? proposed.title : entity
            let footprint = "常驻红线：别碰「\(targetLabel)」"
            timelineStore.updateEntry(id: entryUUID) { item in
                if !item.memoryFootprints.contains(footprint) {
                    item.memoryFootprints.append(footprint)
                }
            }
            timelineEntries = timelineStore.entries
            refreshStorageFootprintAsync()
            showCockpitBanner("已写入永久红线：别碰「\(targetLabel)」", severity: .success)
            onStatusBarNeedsUpdate?()
        }
    }

    func cancelAgentTask(idString: String) {
        guard let uuid = UUID(uuidString: idString) else { return }
        harnessRunner.cancel(taskID: uuid)
        if let idx = agentTasks.firstIndex(where: { $0.id == uuid }) {
            agentTasks[idx].status = .cancelled
            agentTasks[idx].completedAt = Date()
            agentTasks[idx].summaryMarkdown = "任务已取消。"
        }
        updateActiveTickTimer()
        onStatusBarNeedsUpdate?()
        showCockpitBanner("已取消后台任务", severity: .info)
    }

    func approveProposedAction(taskIDString: String, cockpitAction: CockpitProposedAction) {
        guard let (taskIdx, proposed) = findProposedAction(taskIDString: taskIDString, actionIDString: cockpitAction.id) else {
            return
        }

        let runner = harnessRunner
        showCockpitBanner("正在执行：\(proposed.title)…", severity: .info)

        Task { @MainActor [weak self] in
            do {
                let result = try await runner.approveAndExecute(action: proposed)
                guard let self else { return }
                self.removeProposedAction(taskIDString: taskIDString, actionID: proposed.id, fallbackIndex: taskIdx)
                if result.succeeded {
                    self.showCockpitBanner("已执行完成：\(proposed.title)", severity: .success)
                } else {
                    let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    let msg = detail.isEmpty ? "退出码 \(result.exitCode)" : String(detail.prefix(80))
                    self.showCockpitBanner("执行失败（\(proposed.title)）：\(msg)", severity: .warning)
                }
            } catch {
                self?.showCockpitBanner("执行失败：\(error.localizedDescription)", severity: .warning)
            }
            self?.onStatusBarNeedsUpdate?()
        }
    }

    func ignoreProposedAction(taskIDString: String, cockpitAction: CockpitProposedAction) {
        guard let (taskIdx, proposed) = findProposedAction(taskIDString: taskIDString, actionIDString: cockpitAction.id) else {
            return
        }
        removeProposedAction(taskIDString: taskIDString, actionID: proposed.id, fallbackIndex: taskIdx)
        showCockpitBanner("已忽略建议：\(proposed.title)", severity: .info)
        onStatusBarNeedsUpdate?()
    }

    func rejectAndGuardrailProposedAction(taskIDString: String, cockpitAction: CockpitProposedAction) {
        guard let (taskIdx, proposed) = findProposedAction(taskIDString: taskIDString, actionIDString: cockpitAction.id) else {
            return
        }
        _ = harnessRunner.rejectAndRememberGuardrail(for: proposed, vault: memoryVault)
        guardrailsMarkdown = memoryVault.readGuardrails()
        removeProposedAction(taskIDString: taskIDString, actionID: proposed.id, fallbackIndex: taskIdx)
        refreshStorageFootprintAsync()
        showCockpitBanner("已写入永久红线：别碰「\(proposed.targetEntity)」", severity: .success)
        onStatusBarNeedsUpdate?()
    }

    func reloadTodos() {
        todos = todoStore.items
    }

    func toggleTodoComplete(idString: String) {
        guard let uuid = UUID(uuidString: idString) else { return }
        _ = todoStore.toggleComplete(id: uuid)
        reloadTodos()
    }

    func snoozeTodo(idString: String, minutes: Int) {
        guard let uuid = UUID(uuidString: idString) else { return }
        _ = todoStore.snooze(id: uuid, by: TimeInterval(max(1, minutes) * 60), from: Date())
        reloadTodos()
        showCockpitBanner("已将待办延后 \(minutes) 分钟", severity: .info)
    }

    func openMemoryFolderInFinder() {
        NSWorkspace.shared.open(memoryVault.rootURL)
    }

    func openFileAtPath(_ rawPath: String) {
        let expanded = (rawPath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        if let override = onOpenFileOverride {
            override(url)
            return
        }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(memoryVault.rootURL)
        }
    }

    func openMeetingPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else {
            return
        }
        if let override = onOpenURLOverride {
            override(url)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openCockpitFromLauncher() {
        onDismissPanel?()
        onOpenCockpit?()
    }

    func expandLastLauncherPastedChip() {
        guard let last = launcherPastedChips.last else { return }
        expandLauncherPastedChip(last)
    }

    func cyclePreferredHarness() {
        let supported = cockpitAgentConfig.supportedHarnesses
        let available = supported.filter(\.isAvailable)
        let pool = available.count >= 2 ? available : supported
        guard !pool.isEmpty else { return }
        let currentIdx = pool.firstIndex { $0.id == cockpitAgentConfig.selectedHarnessID } ?? -1
        let next = pool[(currentIdx + 1) % pool.count]
        selectPreferredHarness(id: next.id)
        mascot.impulse(squash: 0.93, roll: 0.11)
        showTransientStatus("已切换引擎 · \(next.name)")
    }

    func cyclePreferredModel() {
        let models = cockpitAgentConfig.availableModels
        guard !models.isEmpty else { return }
        let currentIdx = models.firstIndex { $0.id == cockpitAgentConfig.selectedModelID } ?? -1
        let next = models[(currentIdx + 1) % models.count]
        selectPreferredModel(id: next.id)
        mascot.impulse(squash: 0.93, roll: 0.11)
        showTransientStatus("已切换模型 · \(next.title)")
    }

    func cycleReasoningEffort() {
        let efforts = cockpitAgentConfig.effortOptions
        guard !efforts.isEmpty else { return }
        let currentIdx = efforts.firstIndex { $0.id == cockpitAgentConfig.selectedEffortID } ?? -1
        let next = efforts[(currentIdx + 1) % efforts.count]
        selectReasoningEffort(id: next.id)
        mascot.impulse(squash: 0.94, nodPitch: 0.18)
        let label = next.id == "medium" ? "Auto" : next.shortLabel
        showTransientStatus("思考强度 · \(label)")
    }

    func firstPendingCockpitAction(for entry: TimelineEntry) -> CockpitProposedAction? {
        guard let proposed = entry.proposedActions.first(where: {
            (entry.actionResolutions[$0.id] ?? .pending) == .pending
        }) else {
            return nil
        }
        return CockpitProposedAction(
            id: proposed.id.uuidString,
            title: proposed.title,
            command: proposed.command,
            targetEntity: proposed.targetEntity,
            isDestructive: proposed.isDestructive,
            resolution: .pending,
            resolutionNote: entry.actionNotes[proposed.id]
        )
    }

    // MARK: - Unified Panel Keyboard Router (Zero Mouse-Only Controls)

    @MainActor
    func handlePanelKeyCommand(
        keyCode: UInt16,
        charactersIgnoringModifiers rawChars: String,
        modifiers rawMods: NSEvent.ModifierFlags,
        isEditingText: Bool
    ) -> Bool {
        let mods = rawMods.intersection([.command, .option, .control, .shift])
        let chars = rawChars.lowercased()

        // Selected running app window-snap chord (`⌃⌥←/→/↑/↓/↵/D/G/C/⇥/⌫` etc.) — works both in Launcher & while ⌘K menu is open
        if let bundleID = selectedRunningAppBundleIdentifierForWindowSnap,
           let snapAction = matchingWindowSnapAction(keyCode: keyCode, modifiers: mods)
        {
            isActionsPopoverOpen = false
            snapRunningApp(bundleIdentifier: bundleID, action: snapAction)
            return true
        }

        // UI Zoom (`⌘+`, `⌘=`, `⌘-`, `⌘0`)
        let isZoomIn = (mods == .command && (chars == "=" || chars == "+" || keyCode == 24 || keyCode == 69))
            || (mods == [.command, .shift] && (chars == "+" || chars == "=" || keyCode == 24))
        if isZoomIn {
            zoomInUI()
            return true
        }
        if mods == .command && (chars == "-" || keyCode == 27 || keyCode == 78) {
            zoomOutUI()
            return true
        }
        if mods == .command && (chars == "0" || keyCode == 29 || keyCode == 82) {
            resetUIZoom()
            return true
        }

        // ⌃P / ⌃N navigation parity
        if mods == .control {
            if chars == "p" {
                moveSelection(delta: -1)
                return true
            }
            if chars == "n" {
                moveSelection(delta: 1)
                return true
            }
        }

        // ⌘↵ (Inline Quick Answer / Approval Execution / Reveal in Finder / Copy-only)
        if mods == .command && (keyCode == 36 || keyCode == 76) {
            handleReturn(commandModifier: true)
            return true
        }

        // Non-editing navigation fallback (e.g. when focus left field editor)
        if !isEditingText && mods.isEmpty {
            switch keyCode {
            case 126: // Up arrow
                moveSelection(delta: -1)
                return true
            case 125: // Down arrow
                moveSelection(delta: 1)
                return true
            case 36, 76: // Return / Keypad Enter
                handleReturn(commandModifier: false)
                return true
            case 48: // Tab
                handleTab(shiftPressed: false)
                return true
            case 53: // Escape
                handleEscape()
                return true
            case 49 where surfaceMode == .launcher && QuickLookPreviewController.shared.isVisible:
                toggleQuickLookForSelection()
                return true
            default:
                break
            }
        } else if !isEditingText && mods == .shift && keyCode == 48 {
            handleTab(shiftPressed: true)
            return true
        }

        // ⌘, opens Settings
        if mods == .command && chars == "," {
            onOpenSettings?()
            return true
        }

        // ⌘K toggles Contextual Actions Popover (available across every mode & stage)
        if mods == .command && chars == "k" {
            toggleActionsPopover()
            return true
        }

        // Launcher mode & detail stages
        if surfaceMode == .launcher {
            // ⇧⌘V switches cleanly into Clipboard History from inside Launcher
            if mods == [.command, .shift] && chars == "v" {
                enterClipboardHistory()
                return true
            }

            // ⌃⌘M opens live/finalizing Meeting stage
            if mods == [.command, .control] && chars == "m",
               (isMeetingRecording || isFinalizingMeeting),
               launcherStageMode != .meeting
            {
                launcherQuery = ""
                launcherStageMode = .meeting
                return true
            }

            // ⌘E expands the condensed Smart Pasted Chip back into editable text
            if mods == .command && chars == "e", !launcherPastedChips.isEmpty {
                expandLastLauncherPastedChip()
                return true
            }

            if launcherStageMode == .idle && isAgentComposeIntent {
                if mods == [.command, .shift] && chars == "e" {
                    cyclePreferredHarness()
                    return true
                }
                if mods == [.command, .shift] && chars == "m" {
                    cyclePreferredModel()
                    return true
                }
                if mods == [.command, .shift] && chars == "t" {
                    cycleReasoningEffort()
                    return true
                }
            }

            switch launcherStageMode {
            case .running(let workerID):
                if mods == .command && chars == "." && activeWorkers.contains(where: { $0.id == workerID }) {
                    stopWorkerFromLauncher(workerID: workerID)
                    return true
                }
                if mods == .command && chars == "o" {
                    openCockpitFromLauncher()
                    return true
                }

            case .fast:
                if mods == .command && chars == "." && (isStreamingInlineAnswer || assistantInlineMode == .answering) {
                    stopInlineAssistantAnswer()
                    return true
                }
                if mods == .command && chars == "s" && !isStreamingInlineAnswer && !assistantAnswerMarkdown.isEmpty {
                    saveAssistantConclusionToMemory(title: lastFastQuery, markdown: assistantAnswerMarkdown)
                    return true
                }
                if mods == [.command, .shift] && chars == "c" && !assistantAnswerMarkdown.isEmpty {
                    copyInlineAssistantAnswer()
                    return true
                }
                if mods == .command, let digit = Int(chars), (1...3).contains(digit),
                   assistantSourceCitations.indices.contains(digit - 1)
                {
                    openFileAtPath(assistantSourceCitations[digit - 1].filePath)
                    return true
                }

            case .recall(let entryID):
                let entry = timelineEntries.first(where: { $0.id == entryID })
                if let entry, let pending = firstPendingCockpitAction(for: entry) {
                    if mods == .command && chars == "i" {
                        resolveLauncherApproval(entryID: entryID, action: pending, resolution: .ignored)
                        return true
                    }
                    if mods == .command && chars == "g" {
                        resolveLauncherApproval(entryID: entryID, action: pending, resolution: .guardrailed)
                        return true
                    }
                    if mods == .command && keyCode == UInt16(VirtualKeyCode.delete) && composedLauncherText().isEmpty {
                        resolveLauncherApproval(entryID: entryID, action: pending, resolution: .ignored)
                        return true
                    }
                }
                if mods == .command && chars == "s", let entry {
                    saveAssistantConclusionToMemory(
                        title: Self.launcherTitle(for: entry, in: timelineEntries),
                        markdown: entry.text
                    )
                    return true
                }
                if mods == .command && chars == "o", let path = entry?.sourceFilePath, !path.isEmpty {
                    openFileAtPath(path)
                    return true
                }
                if mods == [.command, .shift] && chars == "c", let entry {
                    copyMarkdownText(entry.text)
                    return true
                }
                if mods == .command && chars == "d" {
                    markLauncherEntryRead(entryID)
                    return true
                }

            case .meeting:
                if mods == .command && chars == "." && isMeetingRecording && !isFinalizingMeeting {
                    toggleMeetingRecording()
                    return true
                }
                if mods == .command && chars == "o" {
                    openCockpitFromLauncher()
                    return true
                }
                if mods == [.command, .shift] && chars == "p" {
                    openMeetingPrivacySettings()
                    return true
                }

            case .idle:
                if mods == .command && chars == "." && isMeetingRecording && !isFinalizingMeeting {
                    toggleMeetingRecording()
                    return true
                }
                // ⌘1–⌘9 quick select
                if mods == .command, let digit = Int(chars), (1...9).contains(digit) {
                    triggerQuickSelect(digit: digit)
                    return true
                }
                // ⌘Y or ⌥Space toggles QuickLook for selected local file
                if (mods == .command && chars == "y") || (mods == .option && keyCode == 49) {
                    if selectedFileHitURL != nil {
                        toggleQuickLookForSelection()
                        return true
                    }
                }
                // ⇧⌘C copies path / calculator result / script path / inline answer
                if mods == [.command, .shift] && chars == "c" {
                    if assistantInlineMode == .answered {
                        copyInlineAssistantAnswer()
                        return true
                    }
                    if let fileURL = selectedFileHitURL {
                        PasteService.copyText(fileURL.path, monitor: clipboardMonitor)
                        showTransientStatus("已复制文件路径")
                        return true
                    }
                    if case .calculator(let calc) = selectedLauncherTrayItem {
                        PasteService.copyText(calc.copyValue, monitor: clipboardMonitor)
                        showTransientStatus("已复制结果：\(calc.copyValue)")
                        return true
                    }
                    if case .scriptCommand(let ranked) = selectedLauncherTrayItem {
                        PasteService.copyText(ranked.command.fileURL.path, monitor: clipboardMonitor)
                        showTransientStatus("已复制脚本路径")
                        return true
                    }
                    if let selected = selectedLauncherItem?.item, !selected.isBuiltIn {
                        copyLauncherItemPath(selected)
                        return true
                    }
                }
                // ⌘Q / ⌥⌘Q quit or force quit running app
                if mods == .command && chars == "q",
                   let selected = selectedLauncherItem?.item,
                   !selected.isBuiltIn,
                   selected.isRunning
                {
                    quitLauncherItem(selected, force: false)
                    return true
                }
                if mods == [.command, .option] && chars == "q",
                   let selected = selectedLauncherItem?.item,
                   !selected.isBuiltIn,
                   selected.isRunning
                {
                    quitLauncherItem(selected, force: true)
                    return true
                }
            }
        }

        // Clipboard-specific shortcuts
        if surfaceMode == .clipboard {
            if mods == .command && chars == "p" {
                togglePinSelectedClipboard()
                return true
            }
            if mods == [.command, .shift] && keyCode == UInt16(VirtualKeyCode.delete) {
                clearUnpinnedClipboard()
                return true
            }
            if keyCode == UInt16(VirtualKeyCode.delete) {
                if mods == .command || (mods.isEmpty && clipboardQuery.isEmpty) {
                    deleteSelectedClipboard()
                    return true
                }
            }
        }

        return false
    }

    // MARK: - Contextual Actions (`⌘K`)

    func toggleActionsPopover() {
        guard !currentContextualActions.isEmpty else { return }
        isActionsPopoverOpen.toggle()
        selectedActionIndex = 0
    }

    var currentContextualActions: [ContextualAction] {
        switch surfaceMode {
        case .launcher:
            if isQuickNoteCommand {
                return [
                    ContextualAction(id: "execQuickNote", title: "保存记忆条目", symbolName: "bookmark.fill", shortcut: "↵", isDestructive: false)
                ]
            }

            switch launcherStageMode {
            case .running(let workerID):
                var actions: [ContextualAction] = []
                if activeWorkers.contains(where: { $0.id == workerID }) {
                    actions.append(ContextualAction(id: "stopWorker", title: "停止后台任务", symbolName: "stop.circle", shortcut: "⌘.", isDestructive: true))
                }
                actions.append(ContextualAction(id: "openCockpit", title: "打开助理驾驶舱", symbolName: "rectangle.portrait.and.arrow.right", shortcut: "⌘O", isDestructive: false))
                actions.append(ContextualAction(id: "backIdle", title: "返回列表", symbolName: "arrow.uturn.backward", shortcut: "Esc", isDestructive: false))
                return actions

            case .fast:
                if assistantInlineMode == .answering || isStreamingInlineAnswer {
                    return [
                        ContextualAction(id: "stopFast", title: "停止回答", symbolName: "stop.circle", shortcut: "⌘.", isDestructive: true)
                    ]
                }
                var actions: [ContextualAction] = []
                if !assistantAnswerMarkdown.isEmpty {
                    actions.append(ContextualAction(id: "saveFastMemory", title: "存入永久记忆", symbolName: "bookmark.fill", shortcut: "⌘S", isDestructive: false))
                    actions.append(ContextualAction(id: "copyFast", title: "复制回答内容", symbolName: "doc.on.doc", shortcut: "⇧⌘C", isDestructive: false))
                }
                if !lastFastQuery.isEmpty {
                    actions.append(ContextualAction(id: "escalateFast", title: "转后台深度排查", symbolName: "desktopcomputer", shortcut: "⌘↵", isDestructive: false))
                }
                for (idx, cite) in assistantSourceCitations.prefix(3).enumerated() {
                    actions.append(ContextualAction(id: "openCitation:\(idx)", title: "打开引用：\(cite.title)", symbolName: "doc.text", shortcut: "⌘\(idx + 1)", isDestructive: false))
                }
                return actions

            case .recall(let entryID):
                guard let entry = timelineEntries.first(where: { $0.id == entryID }) else { return [] }
                var actions: [ContextualAction] = []
                if let pending = firstPendingCockpitAction(for: entry) {
                    actions.append(ContextualAction(id: "approvePending", title: "允许执行：\(pending.title)", symbolName: "checkmark.circle", shortcut: "⌘↵", isDestructive: pending.isDestructive))
                    actions.append(ContextualAction(id: "ignorePending", title: "跳过此操作", symbolName: "minus.circle", shortcut: "⌘I", isDestructive: false))
                    actions.append(ContextualAction(id: "guardrailPending", title: "记住：别碰此项", symbolName: "shield.fill", shortcut: "⌘G", isDestructive: false))
                }
                actions.append(ContextualAction(id: "saveRecallMemory", title: "存入永久记忆", symbolName: "bookmark.fill", shortcut: "⌘S", isDestructive: false))
                if let path = entry.sourceFilePath, !path.isEmpty {
                    actions.append(ContextualAction(id: "openRecallSource", title: "打开原文文件", symbolName: "doc.text", shortcut: "⌘O", isDestructive: false))
                } else {
                    actions.append(ContextualAction(id: "copyRecall", title: "复制内容", symbolName: "doc.on.doc", shortcut: "⇧⌘C", isDestructive: false))
                }
                actions.append(ContextualAction(id: "markRead", title: "标记已阅归档", symbolName: "tray.and.arrow.down", shortcut: "⌘D", isDestructive: false))
                return actions

            case .meeting:
                var actions: [ContextualAction] = []
                if !isFinalizingMeeting {
                    actions.append(
                        ContextualAction(
                            id: "toggleMeeting",
                            title: isMeetingRecording ? "结束并生成纪要" : "重新开始录音",
                            symbolName: isMeetingRecording ? "stop.circle" : "record.circle",
                            shortcut: "↵",
                            isDestructive: isMeetingRecording
                        )
                    )
                }
                actions.append(ContextualAction(id: "openCockpit", title: "打开助理驾驶舱", symbolName: "rectangle.portrait.and.arrow.right", shortcut: "⌘O", isDestructive: false))
                if let msg = meetingErrorMessage ?? meetingWarningMessage, !msg.isEmpty {
                    actions.append(ContextualAction(id: "openPrivacy", title: "打开麦克风隐私设置", symbolName: "mic.slash", shortcut: "⇧⌘P", isDestructive: false))
                }
                return actions

            case .idle:
                if isAgentComposeIntent {
                    var actions: [ContextualAction] = [
                        ContextualAction(
                            id: "toggleRoute",
                            title: launcherAgentRoute == .background ? "切换为面板快答" : "切换为后台执行",
                            symbolName: launcherAgentRoute == .background ? "bolt" : "desktopcomputer",
                            shortcut: "Tab",
                            isDestructive: false
                        ),
                        ContextualAction(
                            id: "cycleEngine",
                            title: "切换执行引擎（当前：\(cockpitAgentConfig.selectedHarnessShortName)）",
                            symbolName: "cpu",
                            shortcut: "⇧⌘E",
                            isDestructive: false
                        ),
                        ContextualAction(
                            id: "cycleModel",
                            title: "切换模型（当前：\(cockpitAgentConfig.compactModelShortLabel)）",
                            symbolName: "sparkles",
                            shortcut: "⇧⌘M",
                            isDestructive: false
                        ),
                        ContextualAction(
                            id: "cycleEffort",
                            title: "切换思考强度（当前：\(cockpitAgentConfig.effortShortLabel)）",
                            symbolName: "gauge.medium",
                            shortcut: "⇧⌘T",
                            isDestructive: false
                        )
                    ]
                    if !launcherPastedChips.isEmpty {
                        actions.append(ContextualAction(id: "expandChip", title: "展开已粘贴内容", symbolName: "arrow.up.left.and.arrow.down.right", shortcut: "⌘E", isDestructive: false))
                        actions.append(ContextualAction(id: "removeChip", title: "移除已粘贴内容", symbolName: "xmark.circle", shortcut: "⌫", isDestructive: false))
                    }
                    return actions
                }

                var actions: [ContextualAction] = []
                if let trayItem = selectedLauncherTrayItem {
                    switch trayItem {
                    case .calculator:
                        actions = [
                            ContextualAction(id: "calcCopy", title: "复制计算结果", symbolName: "doc.on.doc", shortcut: "↵", isDestructive: false),
                            ContextualAction(id: "calcPaste", title: "粘贴计算结果", symbolName: "doc.on.clipboard", shortcut: "⌘↵", isDestructive: false)
                        ]
                    case .fileHit:
                        actions = [
                            ContextualAction(id: "fileOpen", title: "打开文件", symbolName: "arrow.up.right.square", shortcut: "↵", isDestructive: false),
                            ContextualAction(id: "quicklook", title: "快速预览", symbolName: "eye", shortcut: "⌘Y", isDestructive: false),
                            ContextualAction(id: "revealFile", title: "在访达中显示", symbolName: "folder", shortcut: "⌘↵", isDestructive: false),
                            ContextualAction(id: "copyFilePath", title: "复制文件路径", symbolName: "doc.on.doc", shortcut: "⇧⌘C", isDestructive: false)
                        ]
                    case .windowSnap:
                        actions = [
                            ContextualAction(id: "winSnap", title: "应用窗口布局", symbolName: "macwindow", shortcut: "↵", isDestructive: false)
                        ]
                    case .quicklink:
                        actions = [
                            ContextualAction(id: "quicklinkOpen", title: "打开快捷链接", symbolName: "arrow.up.right.square", shortcut: "↵", isDestructive: false),
                            ContextualAction(id: "quicklinkCopyURL", title: "复制解析后链接", symbolName: "doc.on.doc", shortcut: "⌘↵", isDestructive: false)
                        ]
                    case .snippet:
                        actions = [
                            ContextualAction(id: "snippetPaste", title: "粘贴片段内容", symbolName: "doc.on.clipboard", shortcut: "↵", isDestructive: false),
                            ContextualAction(id: "snippetCopy", title: "仅复制展开内容", symbolName: "doc.on.doc", shortcut: "⌘↵", isDestructive: false)
                        ]
                    case .scriptCommand:
                        actions = [
                            ContextualAction(id: "scriptRun", title: "运行脚本命令", symbolName: "play.fill", shortcut: "↵", isDestructive: false),
                            ContextualAction(id: "revealScript", title: "在访达中显示脚本", symbolName: "folder", shortcut: "⌘↵", isDestructive: false),
                            ContextualAction(id: "copyScriptPath", title: "复制脚本路径", symbolName: "doc.on.doc", shortcut: "⇧⌘C", isDestructive: false)
                        ]
                    case .app(let ranked):
                        let item = ranked.item
                        if item.isBuiltIn {
                            actions = [
                                ContextualAction(id: "open", title: "打开", symbolName: "arrow.up.right.square", shortcut: "↵", isDestructive: false)
                            ]
                        } else {
                            actions = [
                                ContextualAction(id: "open", title: "打开", symbolName: "arrow.up.right.square", shortcut: "↵", isDestructive: false),
                                ContextualAction(id: "reveal", title: "在访达中显示", symbolName: "folder", shortcut: "⌘↵", isDestructive: false),
                                ContextualAction(id: "copyPath", title: "复制路径", symbolName: "doc.on.doc", shortcut: "⇧⌘C", isDestructive: false)
                            ]
                            if item.isRunning {
                                if item.bundleIdentifier != nil {
                                    let quickSnaps: [(action: WindowSnapAction, title: String)] = [
                                        (.leftHalf, "窗口：左半屏"),
                                        (.rightHalf, "窗口：右半屏"),
                                        (.maximize, "窗口：最大化"),
                                        (.leftThird, "窗口：左 1/3"),
                                        (.rightThird, "窗口：右 1/3"),
                                        (.center, "窗口：居中"),
                                        (.nextDisplay, "窗口：移至下一显示器"),
                                        (.restorePrevious, "窗口：恢复原尺寸")
                                    ]
                                    for entry in quickSnaps {
                                        let shortcut = effectiveWindowSnapBinding(for: entry.action).compactLabel
                                        actions.append(
                                            ContextualAction(
                                                id: "winApp:\(entry.action.rawValue)",
                                                title: entry.title,
                                                symbolName: entry.action.symbolName,
                                                shortcut: shortcut,
                                                isDestructive: false
                                            )
                                        )
                                    }
                                }
                                actions.append(
                                    ContextualAction(id: "quit", title: "退出应用", symbolName: "xmark.circle", shortcut: "⌘Q", isDestructive: true)
                                )
                                actions.append(
                                    ContextualAction(id: "forceQuit", title: "强制退出", symbolName: "exclamationmark.octagon", shortcut: "⌥⌘Q", isDestructive: true)
                                )
                            }
                        }
                    default:
                        break
                    }
                }
                if isMeetingRecording && !isFinalizingMeeting {
                    actions.append(ContextualAction(id: "stopLiveMeeting", title: "结束会议录音", symbolName: "stop.circle", shortcut: "⌘.", isDestructive: true))
                }
                if (isMeetingRecording || isFinalizingMeeting) && launcherStageMode != .meeting {
                    actions.append(ContextualAction(id: "viewMeetingStage", title: "查看会议录音状态", symbolName: "waveform", shortcut: "⌃⌘M", isDestructive: false))
                }
                return actions
            }

        case .clipboard:
            guard let entry = selectedClipboardEntry else { return [] }
            return [
                ContextualAction(id: "paste", title: "粘贴到当前应用", symbolName: "doc.on.clipboard", shortcut: "↵", isDestructive: false),
                ContextualAction(id: "copyOnly", title: "仅复制到剪贴板", symbolName: "doc.on.doc", shortcut: "⌘↵", isDestructive: false),
                ContextualAction(
                    id: "togglePin",
                    title: entry.isPinned ? "取消固定" : "固定",
                    symbolName: entry.isPinned ? "star.slash" : "star",
                    shortcut: "⌘P",
                    isDestructive: false
                ),
                ContextualAction(id: "delete", title: "删除此条", symbolName: "trash", shortcut: "⌫", isDestructive: true),
                ContextualAction(id: "clearUnpinned", title: "清空未固定历史", symbolName: "trash.slash", shortcut: "⇧⌘⌫", isDestructive: true)
            ]
        }
    }

    func executeContextualAction(_ action: ContextualAction) {
        switch surfaceMode {
        case .launcher:
            isActionsPopoverOpen = false

            // Universal stage, composer, & meeting contextual commands
            switch action.id {
            case "execQuickNote":
                executeQuickNoteCommand()
                return
            case "stopWorker":
                if case .running(let workerID) = launcherStageMode {
                    stopWorkerFromLauncher(workerID: workerID)
                }
                return
            case "openCockpit":
                openCockpitFromLauncher()
                return
            case "backIdle":
                returnToLauncherIdleStage()
                return
            case "stopFast":
                stopInlineAssistantAnswer()
                return
            case "saveFastMemory":
                saveAssistantConclusionToMemory(title: lastFastQuery, markdown: assistantAnswerMarkdown)
                return
            case "copyFast":
                copyInlineAssistantAnswer()
                return
            case "escalateFast":
                dispatchPromptToBackgroundFromLauncher(lastFastQuery)
                return
            case _ where action.id.hasPrefix("openCitation:"):
                if let idx = Int(action.id.dropFirst("openCitation:".count)),
                   assistantSourceCitations.indices.contains(idx)
                {
                    openFileAtPath(assistantSourceCitations[idx].filePath)
                }
                return
            case "approvePending", "ignorePending", "guardrailPending":
                if case .recall(let entryID) = launcherStageMode,
                   let entry = timelineEntries.first(where: { $0.id == entryID }),
                   let pending = firstPendingCockpitAction(for: entry)
                {
                    let res: CockpitActionResolution = {
                        switch action.id {
                        case "approvePending": return .approved
                        case "ignorePending": return .ignored
                        default: return .guardrailed
                        }
                    }()
                    resolveLauncherApproval(entryID: entryID, action: pending, resolution: res)
                }
                return
            case "saveRecallMemory":
                if case .recall(let entryID) = launcherStageMode,
                   let entry = timelineEntries.first(where: { $0.id == entryID })
                {
                    saveAssistantConclusionToMemory(
                        title: Self.launcherTitle(for: entry, in: timelineEntries),
                        markdown: entry.text
                    )
                }
                return
            case "openRecallSource":
                if case .recall(let entryID) = launcherStageMode,
                   let path = timelineEntries.first(where: { $0.id == entryID })?.sourceFilePath,
                   !path.isEmpty
                {
                    openFileAtPath(path)
                }
                return
            case "copyRecall":
                if case .recall(let entryID) = launcherStageMode,
                   let entry = timelineEntries.first(where: { $0.id == entryID })
                {
                    copyMarkdownText(entry.text)
                }
                return
            case "markRead":
                if case .recall(let entryID) = launcherStageMode {
                    markLauncherEntryRead(entryID)
                }
                return
            case "toggleMeeting", "stopLiveMeeting":
                toggleMeetingRecording()
                return
            case "openPrivacy":
                openMeetingPrivacySettings()
                return
            case "viewMeetingStage":
                launcherQuery = ""
                launcherStageMode = .meeting
                return
            case "toggleRoute":
                handleTab(shiftPressed: false)
                return
            case "cycleEngine":
                cyclePreferredHarness()
                return
            case "cycleModel":
                cyclePreferredModel()
                return
            case "cycleEffort":
                cycleReasoningEffort()
                return
            case "expandChip":
                expandLastLauncherPastedChip()
                return
            case "removeChip":
                _ = removeLastLauncherPastedChip()
                return
            default:
                break
            }

            guard let trayItem = selectedLauncherTrayItem else { return }
            switch (trayItem, action.id) {
            case (.calculator, "calcCopy"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.calculator, "calcPaste"):
                activateTrayItem(trayItem, commandModifier: true)
            case (.fileHit, "fileOpen"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.fileHit, "quicklook"):
                toggleQuickLookForSelection()
            case (.fileHit, "revealFile"):
                activateTrayItem(trayItem, commandModifier: true)
            case (.fileHit(let hit), "copyFilePath"):
                PasteService.copyText(hit.url.path, monitor: clipboardMonitor)
                showTransientStatus("已复制文件路径")
            case (.windowSnap, "winSnap"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.quicklink, "quicklinkOpen"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.quicklink, "quicklinkCopyURL"):
                activateTrayItem(trayItem, commandModifier: true)
            case (.snippet, "snippetPaste"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.snippet, "snippetCopy"):
                activateTrayItem(trayItem, commandModifier: true)
            case (.scriptCommand, "scriptRun"):
                activateTrayItem(trayItem, commandModifier: false)
            case (.scriptCommand, "revealScript"):
                activateTrayItem(trayItem, commandModifier: true)
            case (.scriptCommand(let ranked), "copyScriptPath"):
                PasteService.copyText(ranked.command.fileURL.path, monitor: clipboardMonitor)
                showTransientStatus("已复制脚本路径")
            case (.app(let ranked), "open"):
                activateLauncherItem(ranked.item)
            case (.app(let ranked), "reveal"):
                revealLauncherItem(ranked.item)
            case (.app(let ranked), "copyPath"):
                copyLauncherItemPath(ranked.item)
            case (.app(let ranked), "quit"):
                quitLauncherItem(ranked.item, force: false)
            case (.app(let ranked), "forceQuit"):
                quitLauncherItem(ranked.item, force: true)
            case (.app(let ranked), let actionID) where actionID.hasPrefix("winApp:"):
                let rawAction = String(actionID.dropFirst("winApp:".count))
                if let snapAction = WindowSnapAction(rawValue: rawAction),
                   let bundleID = ranked.item.bundleIdentifier
                {
                    snapRunningApp(bundleIdentifier: bundleID, action: snapAction)
                }
            default:
                break
            }
        case .clipboard:
            guard let entry = selectedClipboardEntry else { return }
            switch action.id {
            case "paste": pasteClipboardEntry(entry)
            case "copyOnly": copyClipboardEntryOnly(entry)
            case "togglePin": togglePinClipboardEntry(entry)
            case "delete": deleteClipboardEntry(entry)
            case "clearUnpinned": clearUnpinnedClipboard()
            default: break
            }
        }
    }

    // MARK: - UI Zoom (`⌘+` / `⌘-` / `⌘0`)

    var uiZoomScale: CGFloat {
        CGFloat(CapiPreferences.clampZoomScale(preferences.uiZoomScale))
    }

    var uiZoomPercentage: Int {
        Int((uiZoomScale * 100.0).rounded())
    }

    /// Effective zoom percentage actually applied on screen (clamped by display bounds when available).
    var effectiveUIZoomPercentage: Int {
        let effective = onQueryEffectiveScale?() ?? uiZoomScale
        return Int((effective * 100.0).rounded())
    }

    func setUIZoomScale(_ scale: Double, showToast: Bool = true) {
        let clamped = CapiPreferences.clampZoomScale(scale)
        updatePreferences { $0.uiZoomScale = clamped }
        // PM-04: AppDelegate's `onPreferencesChanged` already resizes both panels on zoom change;
        // only fall back to `notifyDesiredPanelHeight()` when no preference observer is attached.
        if onPreferencesChanged == nil {
            notifyDesiredPanelHeight()
        }
        if showToast {
            showTransientStatus("界面缩放 \(effectiveUIZoomPercentage)%")
        }
    }

    func zoomInUI() {
        let next = CapiPreferences.steppedZoomScale(from: preferences.uiZoomScale, deltaSteps: 1)
        setUIZoomScale(next)
    }

    func zoomOutUI() {
        let next = CapiPreferences.steppedZoomScale(from: preferences.uiZoomScale, deltaSteps: -1)
        setUIZoomScale(next)
    }

    func resetUIZoom() {
        setUIZoomScale(1.0)
    }

    var hasCustomLauncherPosition: Bool {
        preferences.launcherNormalizedMidX != nil && preferences.launcherNormalizedTopY != nil
    }

    func saveLauncherNormalizedPosition(midX: Double, topY: Double) {
        updatePreferences {
            $0.launcherNormalizedMidX = CapiPreferences.clampNormalizedPosition(midX)
            $0.launcherNormalizedTopY = CapiPreferences.clampNormalizedPosition(topY)
        }
    }

    func resetLauncherWindowPosition() {
        updatePreferences {
            $0.launcherNormalizedMidX = nil
            $0.launcherNormalizedTopY = nil
        }
        onResetPanelPosition?()
    }

    // MARK: - Preferences Updates

    func updatePreferences(_ mutate: (inout CapiPreferences) -> Void) {
        var next = preferences
        mutate(&next)
        guard next != preferences else { return }
        preferences = next
        preferencesStore.save(next)
        clipboardStore.maxItems = next.maxClipboardItems
        clipboardStore.privacyFilter = next.clipboardPrivacyFilter
        reminderScheduler.syncToAppleReminders = next.syncTodosToAppleReminders
        recomputeClipboardEntries()
        onPreferencesChanged?(next)
    }

    func refreshSystemPermissions() {
        let wasTrusted = isAccessibilityTrusted
        isAccessibilityTrusted = PasteService.isAccessibilityTrusted
        if !wasTrusted, isAccessibilityTrusted, statusToastStyle == .warning {
            statusMessage = nil
            statusToastStyle = .success
        }
        isLaunchAtLoginEnabled = AppActionService.isLaunchAtLoginEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        _ = AppActionService.setLaunchAtLogin(enabled)
        isLaunchAtLoginEnabled = AppActionService.isLaunchAtLoginEnabled
    }

    // MARK: - Raycast Extensions Management (Quicklinks / Snippets / Scripts)

    func reloadProductivityData() {
        quicklinks = quicklinkStore.items
        snippets = snippetStore.items
        scriptCommands = scriptCommandStore.reload()
        if surfaceMode == .launcher {
            recomputeLauncherResults()
        }
    }

    func addQuicklink(
        title: String,
        keyword: String,
        urlTemplate: String,
        iconSymbol: String = "link"
    ) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanURL = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanURL.isEmpty else { return }
        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = cleanKeyword.isEmpty ? [] : [cleanKeyword]
        quicklinkStore.add(
            QuicklinkItem(
                title: cleanTitle,
                urlTemplate: cleanURL,
                iconSymbol: iconSymbol,
                keywords: keywords
            )
        )
        reloadProductivityData()
        showTransientStatus("已添加快捷链接：\(cleanTitle)")
    }

    func deleteQuicklink(id: UUID) {
        quicklinkStore.delete(id: id)
        reloadProductivityData()
    }

    func addSnippet(title: String, keyword: String, content: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !content.isEmpty else { return }
        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        snippetStore.add(
            SnippetItem(
                title: cleanTitle,
                keyword: cleanKeyword,
                content: content
            )
        )
        reloadProductivityData()
        showTransientStatus("已添加文本片段：\(cleanTitle)")
    }

    func deleteSnippet(id: UUID) {
        snippetStore.delete(id: id)
        reloadProductivityData()
    }

    @discardableResult
    func importRaycastProductivityJSON(from url: URL) -> Bool {
        do {
            let data = try Data(contentsOf: url)
            let summary = try ProductivityImporter.importJSON(
                data: data,
                intoQuicklinks: quicklinkStore,
                intoSnippets: snippetStore
            )
            reloadProductivityData()
            lastProductivityImportMessage = "已导入 \(summary.importedQuicklinks) 条快捷链接、\(summary.importedSnippets) 条片段（跳过 \(summary.skippedDuplicates) 条重复）"
            showTransientStatus("Raycast 配置导入完成")
            return true
        } catch {
            lastProductivityImportMessage = "导入失败：\(error.localizedDescription)"
            return false
        }
    }

    func openScriptsDirectoryInFinder() {
        try? FileManager.default.createDirectory(
            at: scriptCommandStore.scriptsDirectory,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(scriptCommandStore.scriptsDirectory)
    }

    func createSampleScriptCommand() {
        let content = """
        #!/bin/zsh
        # @raycast.schemaVersion 1
        # @raycast.title 系统环境速览
        # @raycast.mode fullOutput
        # @raycast.packageName Kooro 内建示例
        # @raycast.description 查看 macOS 版本与 Swift 工具链信息

        echo "macOS: $(sw_vers -productVersion)"
        echo "Swift: $(swift --version | head -n 1)"
        echo "时间: $(date '+%Y-%m-%d %H:%M:%S')"
        """
        do {
            _ = try scriptCommandStore.saveGeneratedScript(
                fileName: "kooro-system-overview.sh",
                content: content
            )
            reloadProductivityData()
            showTransientStatus("已生成示例脚本：系统环境速览")
        } catch {
            showTransientStatus("生成示例脚本失败")
        }
    }

    // MARK: - Status Toast & Banners

    func showTransientStatus(_ text: String, style: LauncherToastStyle = .success) {
        statusClearTask?.cancel()
        statusClearTask = nil
        statusToastStyle = style
        statusMessage = text
        guard !isSnapshotMode else { return }
        postAccessibilityAnnouncement(text)
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
            self?.statusToastStyle = .success
            self?.statusClearTask = nil
        }
    }

    func showCockpitBanner(
        _ text: String,
        severity: CockpitBannerSeverity = .info,
        duration: Duration = .seconds(4)
    ) {
        cockpitBannerClearTask?.cancel()
        cockpitBannerClearTask = nil
        cockpitStatusBanner = text
        cockpitStatusBannerSeverity = severity
        guard !isSnapshotMode else { return }
        postAccessibilityAnnouncement(text)
        cockpitBannerClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.cockpitStatusBanner = nil
            self?.cockpitBannerClearTask = nil
        }
    }

    private func postAccessibilityAnnouncement(_ text: String) {
        guard !isSnapshotMode, !text.isEmpty, let app = NSApp else { return }
        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
    }

    // MARK: - Zero-Idle-Polling 1s Active Timer

    private var hasVisibleSurfacePanel: Bool {
        guard let app = NSApp else { return false }
        return app.windows.contains { $0.isVisible && ($0 is LauncherPanel) }
    }

    private func updateActiveTickTimer(assumeSurfaceVisible: Bool = false) {
        let surfaceVisible = assumeSurfaceVisible || hasVisibleSurfacePanel
        let needsTick = !isSnapshotMode && (isMeetingRecording || (hasRunningAgentTask && surfaceVisible))
        if needsTick {
            tickerNow = Date()
            guard activeTickTask == nil else { return }
            activeTickTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled, let self else { break }
                    let stillVisible = self.hasVisibleSurfacePanel
                    if !self.isMeetingRecording && (!self.hasRunningAgentTask || !stillVisible) {
                        break
                    }
                    self.tickerNow = Date()
                    if self.isMeetingRecording || stillVisible {
                        self.onStatusBarNeedsUpdate?()
                    }
                }
                self?.activeTickTask = nil
            }
        } else {
            activeTickTask?.cancel()
            activeTickTask = nil
        }
    }

    // MARK: - Private Assistant & Memory Helpers

    private func deliverSystemNotification(
        identifier: String,
        title: String,
        body: String,
        category: String,
        userInfo: [String: String]
    ) {
        guard !isSnapshotMode else { return }
        onDeliverNotification?(identifier, title, body, category, userInfo)
    }

    private func upsertAgentTask(_ record: AgentTaskRecord) {
        if let idx = agentTasks.firstIndex(where: { $0.id == record.id }) {
            agentTasks[idx] = record
        } else {
            agentTasks.insert(record, at: 0)
            if agentTasks.count > 20 {
                agentTasks = Array(agentTasks.prefix(20))
            }
        }
    }

    private func findProposedAction(taskIDString: String, actionIDString: String) -> (Int, ProposedAction)? {
        guard let taskUUID = UUID(uuidString: taskIDString),
              let taskIdx = agentTasks.firstIndex(where: { $0.id == taskUUID }),
              let actionUUID = UUID(uuidString: actionIDString),
              let action = agentTasks[taskIdx].proposedActions.first(where: { $0.id == actionUUID })
        else {
            return nil
        }
        return (taskIdx, action)
    }

    private func removeProposedAction(taskIDString: String, actionID: UUID, fallbackIndex: Int) {
        let taskIdx: Int?
        if let uuid = UUID(uuidString: taskIDString) {
            taskIdx = agentTasks.firstIndex(where: { $0.id == uuid })
        } else if agentTasks.indices.contains(fallbackIndex) {
            taskIdx = fallbackIndex
        } else {
            taskIdx = nil
        }
        guard let idx = taskIdx else { return }
        agentTasks[idx].proposedActions.removeAll { $0.id == actionID }
        for msgIdx in agentTasks[idx].messages.indices {
            agentTasks[idx].messages[msgIdx].proposedActions.removeAll { $0.id == actionID }
        }
        if agentTasks[idx].proposedActions.isEmpty && agentTasks[idx].status == .awaitingApproval {
            agentTasks[idx].status = .completed
        }
    }

    private func selectedOrReadyHarnessKind() -> HarnessKind? {
        let preferred = effectivePreferredHarness
        if let preferredStatus = harnessStatuses.first(where: { $0.kind == preferred }),
           preferredStatus.isReady || preferredStatus.isInstalled
        {
            return preferredStatus.kind
        }
        if let firstReady = harnessStatuses.first(where: { HarnessKind.supportedAgentHarnesses.contains($0.kind) && $0.isReady }) {
            return firstReady.kind
        }
        if let firstInstalled = harnessStatuses.first(where: { HarnessKind.supportedAgentHarnesses.contains($0.kind) && $0.isInstalled }) {
            return firstInstalled.kind
        }
        // Quick synchronous fallback check if async probe hasn't finished yet
        if let adapter = harnessRegistry.adapter(for: preferred),
           adapter.discoverBinary() != nil
        {
            return preferred
        }
        for kind in HarnessKind.supportedAgentHarnesses {
            if let adapter = harnessRegistry.adapter(for: kind), adapter.discoverBinary() != nil {
                return kind
            }
        }
        return nil
    }

    static func launcherTitle(for entry: TimelineEntry, in entries: [TimelineEntry] = []) -> String {
        let lines = entry.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let firstRaw = lines.first, firstRaw.hasPrefix("#") {
            let heading = firstRaw
                .drop(while: { $0 == "#" })
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !heading.isEmpty {
                return String(heading.prefix(48))
            }
        }

        if entry.kind == .assistant, let idx = entries.firstIndex(where: { $0.id == entry.id }) {
            for prev in stride(from: idx - 1, through: 0, by: -1) {
                if entries[prev].kind == .user {
                    let prompt = entries[prev].text
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: " ")
                    if !prompt.isEmpty {
                        return String(prompt.prefix(48))
                    }
                } else if entries[prev].kind == .assistant {
                    break
                }
            }
        }

        if let first = lines.first {
            let clean = first.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return String(clean.prefix(48))
            }
        }
        return entry.engineBadge ?? "Kooro 回复"
    }

    static func launcherRecallSubtitle(for entry: TimelineEntry, now: Date) -> String {
        let badge = entry.engineBadge?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Claude"
        let diff = now.timeIntervalSince(entry.createdAt)
        let timeText: String
        if diff < 90 {
            timeText = "刚刚"
        } else {
            timeText = Self.hourMinuteFormatter.string(from: entry.createdAt)
        }
        if !entry.memoryFootprints.isEmpty {
            return "\(entry.memoryFootprints.count) 项更新 · \(timeText)"
        }
        return "\(badge) · \(timeText)"
    }

    static func shortHarnessName(_ kind: HarnessKind) -> String {
        switch kind {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .agy: return "Antigravity"
        case .gemini: return "Gemini"
        }
    }

    static func harnessKind(fromID id: String) -> HarnessKind? {
        let lower = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let kind = HarnessKind(rawValue: lower) {
            return kind
        }
        if lower == "antigravity" {
            return .agy
        }
        return nil
    }

    private static func compactVersion(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > 12 else { return cleaned }
        if let token = cleaned.split(separator: " ").first(where: { $0.contains(".") }) {
            return String(token.prefix(12))
        }
        return String(cleaned.prefix(12))
    }

    private static func memoryTextPayload(for content: ClipboardContent) -> String? {
        switch content {
        case .text(let value):
            return value
        case .url(let url):
            return url
        case .color(let color):
            return "\(color.originalString) (\(color.hex))"
        case .image, .filePaths:
            return nil
        }
    }

    private static func formatTodoDueLabel(_ dueAt: Date?, now: Date) -> String {
        guard let dueAt else { return "无截止" }
        let diff = dueAt.timeIntervalSince(now)
        if diff < 0 {
            let minutes = max(1, Int((-diff / 60).rounded(.down)))
            if minutes < 60 {
                return "逾期 \(minutes)m"
            }
            let hours = minutes / 60
            if hours < 24 {
                return "逾期 \(hours)h"
            }
            return "逾期 \(hours / 24)d"
        }

        let cal = Calendar.current
        if cal.isDate(dueAt, inSameDayAs: now) {
            return "今天 \(Self.hourMinuteFormatter.string(from: dueAt))"
        }
        if let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
           cal.isDate(dueAt, inSameDayAs: tomorrow)
        {
            return "明天 \(Self.hourMinuteFormatter.string(from: dueAt))"
        }
        return Self.monthDayHourMinuteFormatter.string(from: dueAt)
    }

    private struct LocalRetrievalContext: Sendable {
        let hits: [MemorySearchHit]
        let matchingTodos: [TodoItem]
        let citations: [CockpitNoteCitation]
    }

    private nonisolated static func retrieveLocalContext(
        query: String,
        vault: FileMemoryVault,
        todos: [TodoItem],
        preferMeetings: Bool
    ) -> LocalRetrievalContext {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var hits: [MemorySearchHit] = []
        if !trimmed.isEmpty {
            hits = vault.search(query: trimmed, limit: 6)
        }
        if hits.isEmpty {
            let docs: [MemoryDocument]
            if preferMeetings {
                docs = Array(vault.listDocuments(tier: .meetingSummary).prefix(4))
                    + Array(vault.listDocuments(tier: .episode).prefix(2))
            } else {
                docs = Array(vault.listDocuments(tier: .meetingSummary).prefix(3))
                    + Array(vault.listDocuments(tier: .fact).prefix(3))
            }
            hits = docs.map { doc in
                let preview = String(doc.body.replacingOccurrences(of: "\n", with: " ").prefix(160))
                return MemorySearchHit(
                    id: doc.id,
                    tier: doc.tier,
                    title: doc.title,
                    snippet: preview,
                    score: 1.0,
                    fileURL: doc.fileURL,
                    pinned: doc.pinned,
                    createdAt: doc.createdAt
                )
            }
        }

        let lowered = trimmed.lowercased()
        let matchingTodos: [TodoItem]
        if lowered.isEmpty || lowered.contains("待办") || lowered.contains("todo") || lowered.contains("会议") {
            matchingTodos = Array(todos.filter { !$0.isCompleted }.prefix(5))
        } else {
            let filtered = todos.filter { item in
                !item.isCompleted && (
                    item.title.lowercased().contains(lowered)
                    || (item.sourceQuote?.lowercased().contains(lowered) ?? false)
                    || (item.sourceMeetingID?.lowercased().contains(lowered) ?? false)
                )
            }
            matchingTodos = Array(filtered.prefix(4))
        }

        var citations: [CockpitNoteCitation] = []
        var seenPaths = Set<String>()
        for hit in hits {
            guard let path = hit.fileURL?.path, seenPaths.insert(path).inserted else { continue }
            let dateLabel = hit.createdAt.map { Self.monthDayFormatter.string(from: $0) } ?? hit.tier.displayName
            citations.append(
                CockpitNoteCitation(
                    id: hit.id,
                    title: hit.title,
                    dateLabel: dateLabel,
                    filePath: path
                )
            )
            if citations.count >= 3 { break }
        }

        return LocalRetrievalContext(hits: hits, matchingTodos: matchingTodos, citations: citations)
    }

    private nonisolated static func buildInlineQuickAnswerPrompt(
        query: String,
        guardrails: String,
        hits: [MemorySearchHit],
        todos: [TodoItem],
        contextBlock: String? = nil
    ) -> String {
        var sections: [String] = []
        sections.append("""
        你是 Kooro 启动器内置的私人助手。请基于以下上下文、本地记忆与待办信息，用简洁、信息密度高的中文 Markdown 直接回答用户问题；涉及 URL 或长内容可直接提炼重点。不要编造未出现的事实，不要输出任何 XML 标签。
        """)

        let trimmedGuardrails = guardrails.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedGuardrails.isEmpty {
            sections.append("### 常驻红线\n\(trimmedGuardrails)")
        }

        if let contextBlock = contextBlock?.trimmingCharacters(in: .whitespacesAndNewlines),
           !contextBlock.isEmpty
        {
            sections.append("### 当前对话上下文\n\(String(contextBlock.prefix(4_000)))")
        }

        if !hits.isEmpty {
            let hitLines = hits.enumerated().map { idx, hit in
                "[\(idx + 1)] (\(hit.tier.displayName)) \(hit.title): \(hit.snippet)"
            }.joined(separator: "\n")
            sections.append("### 命中的本地记忆\n\(hitLines)")
        }

        if !todos.isEmpty {
            let todoLines = todos.map { item in
                "- [\(item.owner.rawValue)] \(item.title)"
            }.joined(separator: "\n")
            sections.append("### 相关待办\n\(todoLines)")
        }

        sections.append("### 用户问题\n\(query)")
        return sections.joined(separator: "\n\n")
    }

    private nonisolated static func formatOfflineLocalAnswer(
        query: String,
        hits: [MemorySearchHit],
        todos: [TodoItem],
        preferMeetings: Bool
    ) -> String {
        var lines: [String] = []

        if !hits.isEmpty {
            lines.append(preferMeetings ? "**近期会议与本地记忆**" : "**本地记忆命中**")
            for hit in hits.prefix(4) {
                let cleanSnippet = hit.snippet
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if cleanSnippet.isEmpty {
                    lines.append("- **\(hit.title)**（\(hit.tier.displayName)）")
                } else {
                    lines.append("- **\(hit.title)**：\(String(cleanSnippet.prefix(110)))")
                }
            }
        }

        if !todos.isEmpty {
            if !lines.isEmpty { lines.append("") }
            lines.append("**相关未完成待办**")
            for todo in todos.prefix(4) {
                lines.append("- [\(todo.owner.rawValue)] \(todo.title)")
            }
        }

        if lines.isEmpty {
            if query.isEmpty {
                return "`~/.kooro/memory/` 暂未沉淀记录。输入 `记住：...` 即可快速归档常驻红线或事实。"
            }
            return "暂未找到与「\(query)」直接相关的本地记录。可按 `⌘↵` 派发后台深度排查，或输入 `记住：...` 主动沉淀知识。"
        }

        return lines.joined(separator: "\n")
    }

    private nonisolated static func buildMeetingBriefTimelineMarkdown(
        record: MeetingRecord,
        endedAt: Date,
        summaryMarkdown: String,
        todos: [TodoItem]
    ) -> String {
        let timeRange = "\(Self.hourMinuteFormatter.string(from: record.startedAt)) – \(Self.hourMinuteFormatter.string(from: endedAt))"

        var sections: [String] = ["### \(record.title)（\(timeRange)）"]

        let trimmedSummary = summaryMarkdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedSummary.isEmpty {
            let maxSummaryChars = 900
            if trimmedSummary.count > maxSummaryChars {
                let endIdx = trimmedSummary.index(trimmedSummary.startIndex, offsetBy: maxSummaryChars)
                sections.append(String(trimmedSummary[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…")
            } else {
                sections.append(trimmedSummary)
            }
        }

        if !todos.isEmpty {
            let todoLines = todos.prefix(5).map { item in
                "- **[\(item.displayAssignee)]**：\(item.title)"
            }.joined(separator: "\n")
            let suffix = todos.count > 5 ? "\n- _另有 \(todos.count - 5) 条待办已存入顶栏「待办」抽屉_" : ""
            sections.append("**提取待办（\(todos.count)）**\n\(todoLines)\(suffix)")
        }

        return sections.joined(separator: "\n\n")
    }

    private nonisolated static func buildFallbackMeetingSummary(
        record: MeetingRecord,
        segments: [TranscriptSegment]
    ) -> String {
        let durationLabel = CockpitDurationFormatter.format(seconds: Int(record.durationSeconds.rounded()))
        var lines: [String] = [
            "## 核心结论",
            "- 会议「\(record.title)」已完成本地录制与保存（时长 \(durationLabel)，共捕获 \(segments.count) 条转写片段）。",
            "- 当前未检测到可用的本地 Coding Plan CLI，已生成离线结构化基础纪要。",
            "",
            "## 关键讨论"
        ]
        if segments.isEmpty {
            lines.append("- 本次会议暂无离线语音转写文本，音频与元数据已保存在本地会议目录。")
        } else {
            for seg in segments.prefix(12) {
                lines.append(seg.markdownLine)
            }
            if segments.count > 12 {
                lines.append("- _其余 \(segments.count - 12) 条发言请查阅同目录 `transcript.md`。_")
            }
        }
        lines.append("")
        lines.append("## 待办与跟进")
        lines.append("- 待在配置 Coding Plan CLI 后复盘提炼，或通过 `⌘⌘` 输入 `记住：...` 补充行动项。")
        return lines.joined(separator: "\n")
    }
}
