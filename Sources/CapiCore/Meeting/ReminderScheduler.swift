@preconcurrency import EventKit
import Foundation
@preconcurrency import UserNotifications

/// Lightweight `@MainActor` proactive reminder scheduler that polls `TodoStore` every 30s
/// (with 5s timer tolerance), fires macOS notifications for items due within 15 minutes
/// (or overdue and unreminded), and optionally performs one-way sync to Apple Reminders.
///
/// Headless safety: NEVER touches `UNUserNotificationCenter.current()` unless running inside
/// a real `.app` bundle (`Bundle.main.bundleURL.pathExtension == "app"`), preventing crashes
/// inside `swift test` and CLI targets.
@MainActor
public final class ReminderScheduler: ObservableObject {
    nonisolated public static let categoryIdentifier = "CAPI_TODO_REMINDER"
    nonisolated public static let completeActionIdentifier = "COMPLETE_TODO"
    nonisolated public static let snooze30MinutesActionIdentifier = "SNOOZE_30M"
    nonisolated public static let todoIDUserInfoKey = "capi.todo.id"

    nonisolated public static let defaultCheckInterval: TimeInterval = 30
    nonisolated public static let defaultTimerTolerance: TimeInterval = 5
    nonisolated public static let defaultLeadTime: TimeInterval = 15 * 60
    nonisolated public static let defaultSnoozeInterval: TimeInterval = 30 * 60

    public let todoStore: TodoStore
    public let checkInterval: TimeInterval
    public let timerTolerance: TimeInterval
    public let leadTime: TimeInterval

    /// When enabled and Apple Reminders access is authorized, newly synced todos are also created
    /// one-way in the user's default Apple Reminders list.
    @Published public var syncToAppleReminders: Bool
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var lastEvaluatedAt: Date?

    /// When true, prevents posting legacy macOS UNUserNotificationCenter alerts so the app can render
    /// its own Titanium Smoked/Frosted Glass Notification HUD while preserving callback logic.
    public var suppressSystemBanner: Bool = false

    /// Optional callback fired whenever a reminder is triggered (useful for UI toasts and unit tests).
    public var onReminderTriggered: ((TodoItem) -> Void)?
    /// Optional callback fired after a todo notification action (`COMPLETE_TODO` / `SNOOZE_30M`) mutates `todoStore`.
    public var onNotificationActionHandled: ((TodoItem) -> Void)?
    /// Optional callback fired when a non-todo Capi notification is clicked by the user.
    public var onCustomNotificationActivated: ((_ categoryIdentifier: String, _ actionIdentifier: String, _ userInfo: [String: String]) -> Void)?

    private let timerBox = MainRunLoopTimerBox()
    private var notificationDelegateProxy: NotificationDelegateProxy?

    /// Returns `true` only when the current process is launched from a `.app` bundle,
    /// guarding `UNUserNotificationCenter.current()` against crashing in headless/CLI/xctest binaries.
    public static var isUserNotificationsAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public init(
        todoStore: TodoStore,
        checkInterval: TimeInterval = ReminderScheduler.defaultCheckInterval,
        timerTolerance: TimeInterval = ReminderScheduler.defaultTimerTolerance,
        leadTime: TimeInterval = ReminderScheduler.defaultLeadTime,
        syncToAppleReminders: Bool = false
    ) {
        self.todoStore = todoStore
        self.checkInterval = max(1, checkInterval)
        self.timerTolerance = max(0, timerTolerance)
        self.leadTime = max(0, leadTime)
        self.syncToAppleReminders = syncToAppleReminders

        configureNotificationCenterIfAvailable()
    }

    deinit {
        timerBox.invalidate()
    }

    // MARK: - Lifecycle

    /// Starts the periodic 30s (`tolerance: 5s`) timer and immediately evaluates due reminders once.
    public func start() {
        guard !isRunning else { return }
        isRunning = true

        configureNotificationCenterIfAvailable()
        _ = evaluateDueReminders(now: Date())

        let timer = Timer(
            timeInterval: checkInterval,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                _ = self.evaluateDueReminders(now: Date())
            }
        }
        timer.tolerance = timerTolerance
        RunLoop.main.add(timer, forMode: .common)
        timerBox.replace(with: timer)
    }

    /// Stops the periodic reminder timer.
    public func stop() {
        timerBox.invalidate()
        isRunning = false
    }

    // MARK: - Evaluation & Delivery

    /// Evaluates `todoStore` for incomplete, unreminded items due within `leadTime` (or already overdue),
    /// marks them reminded, delivers macOS notifications when running inside a `.app` bundle, and
    /// optionally performs one-way Apple Reminders creation.
    @discardableResult
    public func evaluateDueReminders(now: Date = Date()) -> [TodoItem] {
        lastEvaluatedAt = now
        let dueItems = todoStore.dueItems(within: leadTime, now: now, includeAlreadyReminded: false)
        var triggered: [TodoItem] = []

        for item in dueItems {
            let reminded = todoStore.markReminded(id: item.id, at: now) ?? item
            triggered.append(reminded)

            deliverLocalNotificationIfAvailable(for: reminded, now: now)

            if syncToAppleReminders, reminded.appleReminderIdentifier == nil {
                _ = syncTodoToAppleReminders(reminded)
            }

            onReminderTriggered?(reminded)
        }

        return triggered
    }

    /// Handles a notification action (`COMPLETE_TODO` or `SNOOZE_30M`) for the given todo ID.
    @discardableResult
    public func handleNotificationAction(
        identifier: String,
        todoID: UUID,
        now: Date = Date()
    ) -> TodoItem? {
        let updated: TodoItem?
        switch identifier {
        case Self.completeActionIdentifier:
            updated = todoStore.setCompleted(id: todoID, isCompleted: true)
        case Self.snooze30MinutesActionIdentifier:
            updated = todoStore.snooze(id: todoID, by: Self.defaultSnoozeInterval, from: now)
        default:
            updated = nil
        }
        if let updated {
            onNotificationActionHandled?(updated)
        }
        return updated
    }

    // MARK: - UserNotifications Setup (Headless-Safe)

    /// Requests macOS local notification authorization. Returns `false` safely in headless/CLI runs.
    public func requestNotificationAuthorization() async -> Bool {
        guard Self.isUserNotificationsAvailable else {
            return false
        }
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    private func configureNotificationCenterIfAvailable() {
        guard Self.isUserNotificationsAvailable else { return }

        let center = UNUserNotificationCenter.current()
        let completeAction = UNNotificationAction(
            identifier: Self.completeActionIdentifier,
            title: "标记完成",
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snooze30MinutesActionIdentifier,
            title: "延后 30 分钟",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [completeAction, snoozeAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])

        if notificationDelegateProxy == nil {
            let proxy = NotificationDelegateProxy(scheduler: self)
            self.notificationDelegateProxy = proxy
            center.delegate = proxy
        }
    }

    private func deliverLocalNotificationIfAvailable(for item: TodoItem, now: Date) {
        guard Self.isUserNotificationsAvailable, !suppressSystemBanner else { return }

        let content = UNMutableNotificationContent()
        content.categoryIdentifier = Self.categoryIdentifier
        content.sound = .default
        content.userInfo = [Self.todoIDUserInfoKey: item.id.uuidString]

        let isOverdue = (item.dueAt ?? now) <= now
        content.title = isOverdue ? "待办已到期 [\(item.displayAssignee)]" : "待办即将到期 [\(item.displayAssignee)]"
        content.body = item.title
        if let quote = item.sourceQuote, !quote.isEmpty {
            content.subtitle = quote
        }

        let request = UNNotificationRequest(
            identifier: "capi.todo.\(item.id.uuidString)",
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { _ in }
    }

    // MARK: - Optional Apple Reminders One-Way Sync (EventKit)

    /// Returns `true` when macOS EventKit Reminders write/full access is currently granted.
    public static var isAppleRemindersAuthorized: Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        return status == .fullAccess || status == .writeOnly
    }

    /// Requests full access to Apple Reminders via EventKit (macOS 14+ API).
    public static func requestAppleRemindersAccess() async -> Bool {
        await requestAppleRemindersAccessNonisolated()
    }

    private nonisolated static func requestAppleRemindersAccessNonisolated() async -> Bool {
        let store = EKEventStore()
        do {
            return try await store.requestFullAccessToReminders()
        } catch {
            return false
        }
    }

    /// Creates a one-way `EKReminder` in the user's default Reminders list if `syncToAppleReminders`
    /// is enabled and EventKit access is already authorized, returning the created identifier.
    @discardableResult
    public func syncTodoToAppleReminders(_ item: TodoItem) -> String? {
        guard syncToAppleReminders else { return nil }
        guard item.appleReminderIdentifier == nil else { return item.appleReminderIdentifier }
        guard Self.isAppleRemindersAuthorized else { return nil }

        let store = EKEventStore()
        guard let calendar = store.defaultCalendarForNewReminders() else {
            return nil
        }

        let reminder = EKReminder(eventStore: store)
        reminder.calendar = calendar
        reminder.title = "[\(item.displayAssignee)] \(item.title)"

        var notesParts: [String] = []
        if let meetingID = item.sourceMeetingID, !meetingID.isEmpty {
            notesParts.append("来源会议: \(meetingID)")
        }
        if let quote = item.sourceQuote, !quote.isEmpty {
            notesParts.append("原话: \(quote)")
        }
        if !notesParts.isEmpty {
            reminder.notes = notesParts.joined(separator: "\n")
        }

        if let dueAt = item.dueAt {
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: dueAt
            )
            reminder.dueDateComponents = components
            reminder.addAlarm(EKAlarm(absoluteDate: dueAt))
        }

        do {
            try store.save(reminder, commit: true)
            let identifier = reminder.calendarItemIdentifier
            _ = todoStore.setAppleReminderIdentifier(id: item.id, identifier: identifier)
            return identifier
        } catch {
            return nil
        }
    }
}

// MARK: - Internal Helpers

/// Lock-protected wrapper so `ReminderScheduler.deinit` can invalidate its main-runloop `Timer`
/// safely under Swift 6 strict concurrency.
private final class MainRunLoopTimerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var timer: Timer?

    func replace(with newTimer: Timer) {
        lock.lock()
        let old = timer
        timer = newTimer
        lock.unlock()
        old?.invalidate()
    }

    func invalidate() {
        lock.lock()
        let old = timer
        timer = nil
        lock.unlock()
        guard let old else { return }
        if Thread.isMainThread {
            old.invalidate()
        } else {
            DispatchQueue.main.async {
                old.invalidate()
            }
        }
    }
}

/// Bridges `UNUserNotificationCenterDelegate` callbacks back to `@MainActor` `ReminderScheduler`.
private final class NotificationDelegateProxy: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    private weak var scheduler: ReminderScheduler?

    init(scheduler: ReminderScheduler) {
        self.scheduler = scheduler
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let content = response.notification.request.content
        let categoryID = content.categoryIdentifier
        let userInfo = content.userInfo

        if let rawTodoID = userInfo[ReminderScheduler.todoIDUserInfoKey] as? String,
           let todoID = UUID(uuidString: rawTodoID)
        {
            await MainActor.run { [weak scheduler] in
                _ = scheduler?.handleNotificationAction(identifier: actionID, todoID: todoID, now: Date())
            }
            return
        }

        var stringInfo: [String: String] = [:]
        for (key, value) in userInfo {
            if let k = key as? String, let v = value as? String {
                stringInfo[k] = v
            }
        }
        let capturedInfo = stringInfo
        await MainActor.run { [weak scheduler] in
            scheduler?.onCustomNotificationActivated?(categoryID, actionID, capturedInfo)
        }
    }
}
