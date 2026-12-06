import AppKit
import CapiCore
import SwiftUI
@preconcurrency import UserNotifications

/// Owns the application lifecycle, `LauncherPanel`, native Settings `NSTabViewController` window,
/// `NSStatusItem` with floating Liquid Glass Cockpit panel (left-click) + concise context `NSMenu`
/// (right-click), main Edit menu, `GlobalHotkeyManager`, `ClipboardMonitor`, bundle-guarded
/// notifications, and local keyboard dispatch (`P-12`, `P-13`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = CapiAppModel()
    private var panel: LauncherPanel?
    private var settingsWindow: NSWindow?
    private var settingsTabController: CapiSettingsTabViewController?
    private var statusItem: NSStatusItem?
    private var cockpitPanel: LauncherPanel?
    private var cockpitMeasuredHeight: CGFloat = 468
    private lazy var notificationBannerController = CapiNotificationBannerController()
    private let hotkeyManager = GlobalHotkeyManager()
    private var clipboardMonitor: ClipboardMonitor?
    private var localKeyMonitor: Any?
    private var globalMouseMonitor: Any?
    private var panelSummonGraceUntilUptime: TimeInterval = 0
    private var cockpitSummonGraceUntilUptime: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let appIcon = NSImage(named: "AppIcon") {
            NSApp.applicationIconImage = appIcon
        }
        model.reminderScheduler.suppressSystemBanner = true

        setupMainMenu()
        setupStatusBarItem()
        setupCockpitPanel()
        setupPanel()
        setupClipboardMonitor()
        wireModelCallbacks()

        // Discover installed macOS apps
        model.scanApplications()

        // Start v0.2 assistant services (TTL reaper, async CLI probe, proactive reminders)
        model.startAssistantServices()

        // Request local notification permission safely (strictly guarded by `.app` bundle check)
        if ReminderScheduler.isUserNotificationsAvailable {
            Task { @MainActor [weak self] in
                _ = await self?.model.reminderScheduler.requestNotificationAuthorization()
            }
        }

        // Register user-configured global hotkeys (zero hardcoded bindings)
        applyHotkeys(from: model.preferences)
        installLocalKeyMonitor()
        installGlobalOutsideClickMonitor()
        observeWorkspaceNotifications()
        updateStatusBarAppearance()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stopAssistantServices()
        hotkeyManager.teardown()
        clipboardMonitor?.stop()
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }

    // MARK: - Panel Summon / Dismiss

    func togglePanel(mode: SurfaceMode) {
        guard let panel else { return }
        if panel.isEffectivelyVisible && model.surfaceMode == mode {
            dismissPanel(restorePreviousApp: true)
            return
        }
        showPanel(mode: mode)
    }

    func showPanel(mode: SurfaceMode) {
        guard let panel else { return }
        cockpitSummonGraceUntilUptime = 0
        panelSummonGraceUntilUptime = ProcessInfo.processInfo.systemUptime + 0.16
        closeCockpitPopover()
        let currentFrontmost = NSWorkspace.shared.frontmostApplication
        let targetApp = (currentFrontmost?.bundleIdentifier == Bundle.main.bundleIdentifier)
            ? model.previousFrontmostApp
            : currentFrontmost

        model.prepareForSummon(mode: mode, previousApp: targetApp)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let targetFieldID = (mode == .clipboard) ? "clipboard" : "launcher"
        panel.presentAtCursorScreen(
            width: model.desiredPanelWidth,
            height: model.desiredPanelHeight,
            zoomScale: model.uiZoomScale,
            normalizedMidX: model.preferences.launcherNormalizedMidX,
            normalizedTopY: model.preferences.launcherNormalizedTopY,
            reduceMotion: reduceMotion,
            preferredFocusIdentifier: targetFieldID
        )
        NSApp.activate()
        if !panel.isKeyWindow {
            panel.makeKey()
        }
        panel.focusPrimaryTextField(preferredIdentifier: targetFieldID)
        if mode == .launcher {
            model.mascot.setPanelVisible(true, isSnapshotMode: model.isSnapshotMode, reduceMotion: reduceMotion)
        } else {
            model.mascot.setPanelVisible(false, isSnapshotMode: model.isSnapshotMode, reduceMotion: reduceMotion)
        }
    }

    func dismissPanel(restorePreviousApp: Bool = false) {
        panelSummonGraceUntilUptime = 0
        QuickLookPreviewController.shared.closeIfVisible()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        model.mascot.setPanelVisible(false, isSnapshotMode: model.isSnapshotMode, reduceMotion: reduceMotion)
        panel?.dismiss(animated: true, reduceMotion: reduceMotion)
        if restorePreviousApp,
           let previous = model.previousFrontmostApp,
           !previous.isTerminated
        {
            previous.activate(options: [])
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let keyWindow = notification.object as? NSWindow else { return }
        if keyWindow === panel {
            if !(panel?.firstResponder is NSTextView) {
                panel?.focusPrimaryTextField()
            }
        } else if keyWindow === cockpitPanel {
            if !(cockpitPanel?.firstResponder is NSTextView) {
                cockpitPanel?.focusPrimaryTextField()
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if let panel, panel.isVisible {
            if !panel.isKeyWindow {
                panel.makeKey()
            }
            if !(panel.firstResponder is NSTextView) {
                panel.focusPrimaryTextField()
            }
        } else if let cockpitPanel, cockpitPanel.isVisible {
            if !cockpitPanel.isKeyWindow {
                cockpitPanel.makeKey()
            }
            if !(cockpitPanel.firstResponder is NSTextView) {
                cockpitPanel.focusPrimaryTextField()
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let resignedWindow = notification.object as? NSWindow else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if resignedWindow === panel {
            if now < panelSummonGraceUntilUptime,
               cockpitPanel?.isKeyWindow != true,
               settingsWindow?.isKeyWindow != true
            {
                Task { @MainActor [weak self] in
                    guard let self,
                          let panel = self.panel,
                          panel.isVisible,
                          ProcessInfo.processInfo.systemUptime < self.panelSummonGraceUntilUptime
                    else { return }
                    NSApp.activate()
                    if !panel.isKeyWindow {
                        panel.makeKey()
                    }
                    if !(panel.firstResponder is NSTextView) {
                        panel.focusPrimaryTextField()
                    }
                }
                return
            }
            dismissPanel(restorePreviousApp: false)
        } else if resignedWindow === cockpitPanel {
            if now < cockpitSummonGraceUntilUptime,
               panel?.isKeyWindow != true,
               settingsWindow?.isKeyWindow != true
            {
                Task { @MainActor [weak self] in
                    guard let self,
                          let cockpitPanel = self.cockpitPanel,
                          cockpitPanel.isVisible,
                          ProcessInfo.processInfo.systemUptime < self.cockpitSummonGraceUntilUptime
                    else { return }
                    NSApp.activate()
                    if !cockpitPanel.isKeyWindow {
                        cockpitPanel.makeKey()
                    }
                    if !(cockpitPanel.firstResponder is NSTextView) {
                        cockpitPanel.focusPrimaryTextField()
                    }
                }
                return
            }
            closeCockpitPopover()
        }
    }

    // MARK: - Menu Bar Cockpit Floating Panel (`380pt` wide, Liquid Glass shell, P-12)

    private func setupCockpitPanel() {
        let cockpitZoomState = PanelZoomState()
        let hostView = CockpitPanelHostView(model: model, zoomState: cockpitZoomState) { [weak self] measuredHeight in
            guard let self else { return }
            self.cockpitMeasuredHeight = measuredHeight
            if let cockpitPanel = self.cockpitPanel, cockpitPanel.isEffectivelyVisible {
                let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                cockpitPanel.updateSizeKeepingTopCenter(
                    width: 380,
                    height: measuredHeight,
                    zoomScale: self.model.uiZoomScale,
                    reduceMotion: reduceMotion
                )
            }
        }
        let hostingView = NSHostingView(rootView: hostView)
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        let floatingCockpit = LauncherPanel(contentView: hostingView, zoomState: cockpitZoomState)
        floatingCockpit.delegate = self
        floatingCockpit.allowsBodyBackgroundDrag = { false }
        self.cockpitPanel = floatingCockpit
    }

    func toggleCockpitPopover() {
        if cockpitPanel?.isEffectivelyVisible == true {
            closeCockpitPopover()
        } else {
            showCockpitPopover()
        }
    }

    func showCockpitPopover() {
        guard let cockpitPanel else { return }
        panelSummonGraceUntilUptime = 0
        cockpitSummonGraceUntilUptime = ProcessInfo.processInfo.systemUptime + 0.16
        dismissPanel(restorePreviousApp: false)
        model.refreshAssistantSettingsData()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        cockpitPanel.presentAnchoredBelowStatusItem(
            statusButton: statusItem?.button,
            width: 380,
            height: cockpitMeasuredHeight,
            zoomScale: model.uiZoomScale,
            reduceMotion: reduceMotion
        )
        NSApp.activate()
        if !cockpitPanel.isKeyWindow {
            cockpitPanel.makeKey()
        }
        cockpitPanel.focusPrimaryTextField()
    }

    func closeCockpitPopover() {
        cockpitSummonGraceUntilUptime = 0
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        cockpitPanel?.dismiss(animated: true, reduceMotion: reduceMotion)
    }

    // MARK: - Native Settings Window (`NSTabViewController` `.toolbar` + `.preference` toolbarStyle, P-13)

    @objc func openSettings() {
        dismissPanel()
        closeCockpitPopover()

        if let existing = settingsWindow {
            NSApp.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let tabController = CapiSettingsTabViewController(
            model: model,
            reduceMotion: reduceMotion,
            onRecordingHotkey: { [weak self] isRecording in
                self?.hotkeyManager.setPaused(isRecording)
            }
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.toolbarStyle = .preference
        window.minSize = NSSize(width: 600, height: 480)
        window.contentViewController = tabController
        window.title = SettingsTab.generalAndHotkeys.title
        window.setContentSize(NSSize(width: 660, height: 560))
        window.center()
        window.isReleasedWhenClosed = false
        self.settingsTabController = tabController
        self.settingsWindow = window

        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Setup Helpers

    private func setupPanel() {
        let panelZoomState = PanelZoomState()
        let rootView = CapiPanelRootView(model: model, zoomState: panelZoomState)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        let launcherPanel = LauncherPanel(contentView: hostingView, zoomState: panelZoomState)
        launcherPanel.delegate = self
        launcherPanel.allowsBodyBackgroundDrag = { [weak self] in
            guard let self else { return true }
            if self.model.surfaceMode == .clipboard {
                return false
            }
            switch self.model.launcherStageMode {
            case .fast, .recall:
                return false
            case .idle, .running, .meeting:
                return true
            }
        }
        launcherPanel.onUserDraggedCardAnchor = { [weak self] midX, topY in
            self?.model.saveLauncherNormalizedPosition(midX: midX, topY: topY)
        }
        self.panel = launcherPanel
    }

    private func setupClipboardMonitor() {
        let monitor = ClipboardMonitor(store: model.clipboardStore) { [weak self] in
            self?.model.recomputeClipboardEntries()
        }
        model.clipboardMonitor = monitor
        self.clipboardMonitor = monitor
        monitor.start()
    }

    private func wireModelCallbacks() {
        model.onDismissPanel = { [weak self] in
            self?.dismissPanel(restorePreviousApp: false)
        }
        model.onDismissPanelRestoringFocus = { [weak self] in
            self?.dismissPanel(restorePreviousApp: true)
        }
        model.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        model.onOpenCockpit = { [weak self] in
            self?.showCockpitPopover()
        }
        model.onCloseCockpit = { [weak self] in
            self?.closeCockpitPopover()
        }
        model.onSummonLauncher = { [weak self] in
            self?.closeCockpitPopover()
            self?.showPanel(mode: .launcher)
        }
        model.onPreferencesChanged = { [weak self] prefs in
            guard let self else { return }
            self.applyHotkeys(from: prefs)
            self.updateStatusBarAppearance()
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            if let panel = self.panel, panel.isEffectivelyVisible {
                panel.updateSizeKeepingTopCenter(
                    width: self.model.desiredPanelWidth,
                    height: self.model.desiredPanelHeight,
                    zoomScale: CGFloat(prefs.uiZoomScale),
                    reduceMotion: reduceMotion
                )
            }
            if let cockpitPanel = self.cockpitPanel, cockpitPanel.isEffectivelyVisible {
                cockpitPanel.updateSizeKeepingTopCenter(
                    width: 380,
                    height: self.cockpitMeasuredHeight,
                    zoomScale: CGFloat(prefs.uiZoomScale),
                    reduceMotion: reduceMotion
                )
            }
        }
        model.onPanelHeightNeeded = { [weak self] newHeight in
            guard let self, let panel = self.panel, panel.isEffectivelyVisible else { return }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            panel.updateHeightKeepingTopEdge(
                newHeight,
                zoomScale: self.model.uiZoomScale,
                reduceMotion: reduceMotion
            )
        }
        model.onPanelSizeNeeded = { [weak self] newWidth, newHeight in
            guard let self, let panel = self.panel, panel.isEffectivelyVisible else { return }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let targetFieldID = (self.model.surfaceMode == .clipboard) ? "clipboard" : "launcher"
            panel.syncPreferredFocusIdentifier(targetFieldID)
            panel.updateSizeKeepingTopCenter(
                width: newWidth,
                height: newHeight,
                zoomScale: self.model.uiZoomScale,
                reduceMotion: reduceMotion
            )
        }
        model.onResetPanelPosition = { [weak self] in
            guard let self, let panel = self.panel, panel.isVisible else { return }
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            let targetFieldID = (self.model.surfaceMode == .clipboard) ? "clipboard" : "launcher"
            panel.presentAtCursorScreen(
                width: self.model.desiredPanelWidth,
                height: self.model.desiredPanelHeight,
                zoomScale: self.model.uiZoomScale,
                normalizedMidX: nil,
                normalizedTopY: nil,
                reduceMotion: reduceMotion,
                preferredFocusIdentifier: targetFieldID
            )
        }
        model.onStatusBarNeedsUpdate = { [weak self] in
            self?.updateStatusBarAppearance()
        }
        model.onDeliverNotification = { [weak self] identifier, title, body, category, userInfo in
            self?.deliverLocalNotificationIfSupported(
                identifier: identifier,
                title: title,
                body: body,
                category: category,
                userInfo: userInfo
            )
        }
        model.reminderScheduler.onCustomNotificationActivated = { [weak self] categoryIdentifier, _, userInfo in
            guard let self else { return }
            if categoryIdentifier == "CAPI_AGENT_DONE"
                || categoryIdentifier == "CAPI_AGENT_APPROVAL"
                || categoryIdentifier == "CAPI_MEETING_READY"
                || userInfo["openCockpit"] == "true"
            {
                if let taskID = userInfo["taskID"], !taskID.isEmpty {
                    self.model.selectedCockpitTaskID = taskID
                }
                self.showCockpitPopover()
            } else if let filePath = userInfo["filePath"], !filePath.isEmpty {
                self.model.openFileAtPath(filePath)
            }
        }
    }

    private func applyHotkeys(from prefs: CapiPreferences) {
        hotkeyManager.configure(
            launcher: prefs.launcherHotkey,
            clipboard: prefs.clipboardHotkey,
            onLauncher: { [weak self] in
                self?.togglePanel(mode: .launcher)
            },
            onClipboard: { [weak self] in
                self?.togglePanel(mode: .clipboard)
            }
        )
    }

    // MARK: - Titanium Smoked/Frosted Glass Notification HUD

    private func deliverLocalNotificationIfSupported(
        identifier: String,
        title: String,
        body: String,
        category: String,
        userInfo: [String: String]
    ) {
        let spec: (kind: CapiBannerNotification.Kind, primary: String, secondary: String?) = {
            switch category {
            case "CAPI_AGENT_DONE":
                return (.agentDone, "查看", nil)
            case "CAPI_AGENT_APPROVAL":
                return (.agentApproval, "确认", nil)
            case "CAPI_AGENT_ERROR":
                return (.agentApproval, "查看", nil)
            case "CAPI_MEETING_READY":
                return (.meetingReady, "查看纪要", nil)
            case ReminderScheduler.categoryIdentifier:
                return (.todoReminder, "完成", "+30m")
            case "CAPI_UPDATE_READY":
                return (.updateReady, "重启更新", nil)
            default:
                return (.info, "查看", nil)
            }
        }()

        let banner = CapiBannerNotification(
            id: identifier,
            title: title,
            body: body,
            kind: spec.kind,
            categoryIdentifier: category,
            primaryActionTitle: spec.primary,
            secondaryActionTitle: spec.secondary,
            userInfo: userInfo
        )

        notificationBannerController.present(
            notification: banner,
            themeMode: model.preferences.themeMode,
            materialStyle: model.preferences.materialStyle,
            zoomScale: model.uiZoomScale
        ) { [weak self] activatedCategory, isSecondary, info in
            self?.handleBannerNotificationAction(
                categoryIdentifier: activatedCategory,
                isSecondary: isSecondary,
                userInfo: info
            )
        }
    }

    private func handleBannerNotificationAction(
        categoryIdentifier: String,
        isSecondary: Bool,
        userInfo: [String: String]
    ) {
        switch categoryIdentifier {
        case "CAPI_AGENT_DONE", "CAPI_AGENT_APPROVAL":
            if let rawID = userInfo["entryID"],
               let entryUUID = UUID(uuidString: rawID),
               model.timelineEntries.contains(where: { $0.id == entryUUID })
            {
                showPanel(mode: .launcher)
                model.launcherStageMode = .recall(entryID: entryUUID)
            } else {
                showCockpitPopover()
            }

        case "CAPI_AGENT_ERROR":
            showCockpitPopover()

        case "CAPI_MEETING_READY":
            showCockpitPopover()

        case ReminderScheduler.categoryIdentifier:
            if let rawTodoID = userInfo[ReminderScheduler.todoIDUserInfoKey],
               let todoID = UUID(uuidString: rawTodoID)
            {
                let actionID = isSecondary
                    ? ReminderScheduler.snooze30MinutesActionIdentifier
                    : ReminderScheduler.completeActionIdentifier
                _ = model.reminderScheduler.handleNotificationAction(
                    identifier: actionID,
                    todoID: todoID,
                    now: Date()
                )
            } else {
                showCockpitPopover()
            }

        case "CAPI_UPDATE_READY":
            model.installReadyUpdateAndRelaunch()

        default:
            if let filePath = userInfo["filePath"], !filePath.isEmpty {
                model.openFileAtPath(filePath)
            } else {
                showCockpitPopover()
            }
        }
    }

    // MARK: - AppKit Main Menu (enables standard ⌘A / ⌘C / ⌘V / ⌘X / Undo / Redo inside NSTextField)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Kooro")
        appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(withTitle: "检查更新…", action: #selector(menuCheckOrInstallUpdates), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Kooro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit menu (critical so ⌘A / ⌘C / ⌘V / ⌘X / ⌘Z work natively in borderless NSPanel text fields)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // View menu (⌘+ / ⌘- / ⌘0 UI Zoom)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "视图")
        viewMenu.addItem(withTitle: "放大界面", action: #selector(menuZoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "缩小界面", action: #selector(menuZoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "实际大小", action: #selector(menuResetZoom), keyEquivalent: "0")
        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // Window menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        // Help menu
        let helpMenuItem = NSMenuItem()
        let helpMenu = NSMenu(title: "帮助")
        helpMenuItem.submenu = helpMenu
        mainMenu.addItem(helpMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar `NSStatusItem` (Left-Click Floating Cockpit / Right-Click Context Menu)

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.toolTip = "Kooro 私人助理驾驶舱"
        }
        self.statusItem = item
        updateStatusBarAppearance()
    }

    private func updateStatusBarAppearance() {
        guard let statusItem, let button = statusItem.button else { return }

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13.0, weight: .semibold)
        let monoFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

        let mascotImage: NSImage? = {
            let rig: MascotRig = (model.activeWorkerCount > 0 || model.hasRunningAgentTask || model.isFinalizingMeeting)
                ? .thinkingPreview
                : .resting
            return MascotRenderer.renderMenuBarImage(pointSize: 16, radius: 6.4, rig: rig)
        }()

        if model.isMeetingRecording {
            // Reserve a stable width while recording so the menu bar never jitters per second (M-50).
            let elapsed = model.currentMeetingElapsedSeconds
            let reservedLength: CGFloat = elapsed >= 3600 ? 78 : 64
            if abs(statusItem.length - reservedLength) > 0.5 {
                statusItem.length = reservedLength
            }
            let image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Kooro 会议录音中")?
                .withSymbolConfiguration(symbolConfig)
            image?.isTemplate = true
            button.image = image
            button.attributedTitle = NSAttributedString(
                string: " \(CockpitDurationFormatter.format(seconds: elapsed))",
                attributes: [.font: monoFont]
            )
            button.toolTip = "Kooro — 正在双轨记会（左键打开驾驶舱，右键快捷菜单）"
        } else if model.activeWorkerCount > 0 || model.hasRunningAgentTask || model.isFinalizingMeeting {
            if statusItem.length != NSStatusItem.variableLength {
                statusItem.length = NSStatusItem.variableLength
            }
            let fallback = NSImage(systemSymbolName: "command.square.fill", accessibilityDescription: "Kooro 后台任务运行中")?
                .withSymbolConfiguration(symbolConfig)
            fallback?.isTemplate = true
            button.image = mascotImage ?? fallback

            let badge: String
            if let firstWorker = model.activeWorkers.first {
                let elapsed = max(0, Int(model.tickerNow.timeIntervalSince(firstWorker.startedAt).rounded(.down)))
                let timeLabel = CockpitDurationFormatter.format(seconds: elapsed)
                let pending = model.pendingApprovalCount
                badge = pending > 0 ? " \(timeLabel) · \(pending)" : " \(timeLabel)"
            } else {
                let workerCount = model.activeWorkerCount
                badge = workerCount > 1 ? " \(workerCount)…" : " …"
            }
            button.attributedTitle = NSAttributedString(
                string: badge,
                attributes: [.font: monoFont]
            )
            if model.isFinalizingMeeting {
                button.toolTip = "Kooro — 正在生成双轨会议纪要与待办"
            } else if model.activeWorkerCount > 1 {
                button.toolTip = "Kooro — \(model.activeWorkerCount) 个后台 Agent 分身并行处理中"
            } else {
                button.toolTip = "Kooro — 后台 Agent 正在排查"
            }
        } else if model.hasAwaitingApprovalTask {
            if statusItem.length != NSStatusItem.variableLength {
                statusItem.length = NSStatusItem.variableLength
            }
            let fallback = NSImage(systemSymbolName: "command.square.fill", accessibilityDescription: "Kooro 有待确认操作")?
                .withSymbolConfiguration(symbolConfig)
            fallback?.isTemplate = true
            button.image = mascotImage ?? fallback
            let pendingCount = model.pendingApprovalCount
            let badgeText = pendingCount > 1 ? " •\(pendingCount)" : " •"
            button.attributedTitle = NSAttributedString(
                string: badgeText,
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .bold)]
            )
            button.toolTip = "Kooro — 有 \(pendingCount) 项待确认的操作建议（点击查看单流驾驶舱）"
        } else {
            // Keep variableLength instead of toggling to squareLength to avoid menu-bar jumps (M-50).
            if statusItem.length != NSStatusItem.variableLength {
                statusItem.length = NSStatusItem.variableLength
            }
            let fallback = NSImage(systemSymbolName: "command.square.fill", accessibilityDescription: "Kooro")?
                .withSymbolConfiguration(symbolConfig)
            fallback?.isTemplate = true
            button.image = mascotImage ?? fallback
            button.title = ""
            button.toolTip = "Kooro（左键打开驾驶舱，右键快捷菜单）"
        }
    }

    @objc private func handleStatusBarClick(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) == true)

        if isRightClick {
            closeCockpitPopover()
            showStatusBarContextMenu()
        } else {
            toggleCockpitPopover()
        }
    }

    private func showStatusBarContextMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()

        let launcherLabel = model.preferences.launcherHotkey.isDisabled
            ? "打开搜索"
            : "打开搜索 (\(model.preferences.launcherHotkey.compactLabel))"
        let openLauncher = NSMenuItem(title: launcherLabel, action: #selector(menuShowLauncher), keyEquivalent: "")
        openLauncher.target = self
        menu.addItem(openLauncher)

        let meetingTitle = model.isMeetingRecording
            ? "结束记会 (\(CockpitDurationFormatter.format(seconds: model.currentMeetingElapsedSeconds)))"
            : "开始记会"
        let meetingItem = NSMenuItem(title: meetingTitle, action: #selector(menuToggleMeeting), keyEquivalent: "")
        meetingItem.target = self
        meetingItem.isEnabled = !model.isFinalizingMeeting
        menu.addItem(meetingItem)

        let clipboardLabel = model.preferences.clipboardHotkey.isDisabled
            ? "剪贴板历史"
            : "剪贴板历史 (\(model.preferences.clipboardHotkey.compactLabel))"
        let openClipboard = NSMenuItem(title: clipboardLabel, action: #selector(menuShowClipboard), keyEquivalent: "")
        openClipboard.target = self
        menu.addItem(openClipboard)

        menu.addItem(.separator())

        let updateTitle: String = {
            switch model.updateStatus {
            case .readyToInstall(let info, _):
                return "重启并更新至 \(info.tagName)"
            case .updateAvailable(let info):
                return "发现更新 \(info.tagName)…"
            case .checking:
                return "正在检查更新…"
            case .downloading(let info, let progress):
                return "正在下载 \(info.tagName) (\(Int((progress * 100).rounded()))%)…"
            default:
                return "检查更新…"
            }
        }()
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(menuCheckOrInstallUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "退出 Kooro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuShowLauncher() {
        showPanel(mode: .launcher)
    }

    @objc private func menuToggleMeeting() {
        model.toggleMeetingRecording()
    }

    @objc private func menuShowClipboard() {
        showPanel(mode: .clipboard)
    }

    @objc private func menuCheckOrInstallUpdates() {
        if case .readyToInstall = model.updateStatus {
            model.installReadyUpdateAndRelaunch()
            return
        }
        openSettings()
        switch model.updateStatus {
        case .idle, .upToDate, .failed:
            Task { @MainActor [weak self] in
                await self?.model.checkForAppUpdates(userInitiated: true)
            }
        default:
            break
        }
    }

    @objc private func menuZoomIn() {
        model.zoomInUI()
    }

    @objc private func menuZoomOut() {
        model.zoomOutUI()
    }

    @objc private func menuResetZoom() {
        model.resetUIZoom()
    }

    // MARK: - Panel Local Keyboard Shortcuts (`⌘1–9`, `⌘K`, `⌘P`, `⌘,`, `⌘+`/`⌘-`/`⌘0`, `⌃P/⌃N`, `⌘↵`, `⌘Q`, `⌥⌘Q`, `⇧⌘C`, `⇧⌘⌫`, `⌘⌫`)

    private func installLocalKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.handleLocalKeyDown(event)
            }
            return consumed ? nil : event
        }
    }

    /// Returns `true` when the key event was handled and should not propagate further (prevents `NSBeep()`).
    private func handleLocalKeyDown(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        let isPanelKey = (panel?.isVisible == true && panel?.isKeyWindow == true)
        let isCockpitKey = (cockpitPanel?.isVisible == true && cockpitPanel?.isKeyWindow == true)

        if isPanelKey || isCockpitKey {
            let isZoomIn = (mods == .command && (chars == "=" || chars == "+" || event.keyCode == 24 || event.keyCode == 69))
                || (mods == [.command, .shift] && (chars == "+" || chars == "=" || event.keyCode == 24))
            if isZoomIn {
                model.zoomInUI()
                return true
            }
            if mods == .command && (chars == "-" || event.keyCode == 27 || event.keyCode == 78) {
                model.zoomOutUI()
                return true
            }
            if mods == .command && (chars == "0" || event.keyCode == 29 || event.keyCode == 82) {
                model.resetUIZoom()
                return true
            }
        }

        if isCockpitKey && mods.isEmpty && event.keyCode == 53 && (cockpitPanel?.firstResponder as? NSTextView) == nil {
            closeCockpitPopover()
            return true
        }

        guard let panel,
              panel.isVisible,
              panel.isKeyWindow || QuickLookPreviewController.shared.isVisible
        else {
            return false
        }

        // ⌃P / ⌃N navigation parity
        if mods == .control {
            if chars == "p" {
                model.moveSelection(delta: -1)
                return true
            }
            if chars == "n" {
                model.moveSelection(delta: 1)
                return true
            }
        }

        // ⌘↵ (Inline Quick Answer in Assistant Card / Reveal in Finder in Launcher / Copy-only in Clipboard)
        // Intercept here because macOS treats ⌘+Return as a key equivalent rather than routing to doCommandBy.
        if mods == .command && (event.keyCode == 36 || event.keyCode == 76) {
            model.handleReturn(commandModifier: true)
            return true
        }

        // Fallback navigation keys when focus is not inside an active NSTextView field editor (e.g. after clicking a card)
        let isEditingText = (panel.firstResponder as? NSTextView) != nil
        if !isEditingText && mods.isEmpty {
            switch event.keyCode {
            case 126: // Up arrow
                model.moveSelection(delta: -1)
                return true
            case 125: // Down arrow
                model.moveSelection(delta: 1)
                return true
            case 36, 76: // Return / Keypad Enter
                model.handleReturn(commandModifier: false)
                return true
            case 48: // Tab
                model.handleTab(shiftPressed: false)
                return true
            case 53: // Escape
                model.handleEscape()
                return true
            default:
                break
            }
        } else if !isEditingText && mods == .shift && event.keyCode == 48 {
            model.handleTab(shiftPressed: true)
            return true
        }

        // ⌘, opens Settings
        if mods == .command && chars == "," {
            openSettings()
            return true
        }

        // ⌘K toggles Contextual Actions Popover
        if mods == .command && chars == "k" {
            model.toggleActionsPopover()
            return true
        }

        // Launcher-specific shortcuts
        if model.surfaceMode == .launcher {
            // ⌘1–⌘9 quick select
            if mods == .command, let digit = Int(chars), (1...9).contains(digit) {
                model.triggerQuickSelect(digit: digit)
                return true
            }
            // ⌘Y or ⌥Space toggles QuickLook for selected local file
            if (mods == .command && chars == "y") || (mods == .option && event.keyCode == 49) {
                if model.selectedFileHitURL != nil {
                    model.toggleQuickLookForSelection()
                    return true
                }
            }
            if !isEditingText && mods.isEmpty && event.keyCode == 49 && QuickLookPreviewController.shared.isVisible {
                model.toggleQuickLookForSelection()
                return true
            }
            // ⇧⌘C copy app path, file path, script path, calculator result, or inline assistant answer
            if mods == [.command, .shift] && chars == "c" {
                if model.assistantInlineMode == .answered {
                    model.copyInlineAssistantAnswer()
                    return true
                }
                if let fileURL = model.selectedFileHitURL {
                    PasteService.copyText(fileURL.path, monitor: model.clipboardMonitor)
                    model.showTransientStatus("已复制文件路径")
                    return true
                }
                if case .calculator(let calc) = model.selectedLauncherTrayItem {
                    PasteService.copyText(calc.copyValue, monitor: model.clipboardMonitor)
                    model.showTransientStatus("已复制结果：\(calc.copyValue)")
                    return true
                }
                if case .scriptCommand(let ranked) = model.selectedLauncherTrayItem {
                    PasteService.copyText(ranked.command.fileURL.path, monitor: model.clipboardMonitor)
                    model.showTransientStatus("已复制脚本路径")
                    return true
                }
                if let selected = model.selectedLauncherItem?.item, !selected.isBuiltIn {
                    model.copyLauncherItemPath(selected)
                    return true
                }
            }
            // ⌘Q quit running app (never quits Capi itself while panel is focused on a running app)
            if mods == .command && chars == "q", let selected = model.selectedLauncherItem?.item, !selected.isBuiltIn, selected.isRunning {
                model.quitLauncherItem(selected, force: false)
                return true
            }
            // ⌥⌘Q force quit running app
            if mods == [.command, .option] && chars == "q", let selected = model.selectedLauncherItem?.item, !selected.isBuiltIn, selected.isRunning {
                model.quitLauncherItem(selected, force: true)
                return true
            }
        }

        // Clipboard-specific shortcuts
        if model.surfaceMode == .clipboard {
            // ⌘P pin / unpin selected entry (syncs text items to permanent memory)
            if mods == .command && chars == "p" {
                model.togglePinSelectedClipboard()
                return true
            }
            // ⇧⌘⌫ clear unpinned history
            if mods == [.command, .shift] && event.keyCode == UInt16(VirtualKeyCode.delete) {
                model.clearUnpinnedClipboard()
                return true
            }
            // ⌘⌫ delete selected entry (or bare ⌫ when search query is empty)
            if event.keyCode == UInt16(VirtualKeyCode.delete) {
                if mods == .command || (mods.isEmpty && model.clipboardQuery.isEmpty) {
                    model.deleteSelectedClipboard()
                    return true
                }
            }
        }

        return false
    }

    private func installGlobalOutsideClickMonitor() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.panel?.isVisible == true, now >= self.panelSummonGraceUntilUptime {
                    self.dismissPanel(restorePreviousApp: false)
                }
                if self.cockpitPanel?.isVisible == true, now >= self.cockpitSummonGraceUntilUptime {
                    self.closeCockpitPopover()
                }
            }
        }
    }

    private func observeWorkspaceNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let activatedBundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self,
                      let activatedBundleID,
                      activatedBundleID != Bundle.main.bundleIdentifier
                else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.panel?.isVisible == true, now >= self.panelSummonGraceUntilUptime {
                    self.dismissPanel(restorePreviousApp: false)
                }
                if self.cockpitPanel?.isVisible == true, now >= self.cockpitSummonGraceUntilUptime {
                    self.closeCockpitPopover()
                }
            }
        }
        nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.model.refreshRunningStatus()
            }
        }
        nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.model.refreshRunningStatus()
            }
        }
        // Live accessibility changes (Reduce Motion / Reduce Transparency / Increase Contrast, F-11, M-35, Gate G-9)
        nc.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.model.refreshAccessibilityPreferences()
                self.panel?.syncReduceMotionPreference(reduceMotion)
                self.cockpitPanel?.syncReduceMotionPreference(reduceMotion)
                self.settingsTabController?.syncReduceMotionPreference(reduceMotion)
                self.updateStatusBarAppearance()
            }
        }
    }
}

/// Native macOS preference-style `NSTabViewController` hosting each `SettingsTab` pane in a system
/// toolbar tab strip (`P-13`, `F-8`, `M-31`, HIG-Settings / WWDC25-310).
@MainActor
private final class CapiSettingsTabViewController: NSTabViewController {
    init(
        model: CapiAppModel,
        reduceMotion: Bool,
        onRecordingHotkey: @escaping (Bool) -> Void
    ) {
        super.init(nibName: nil, bundle: nil)
        self.tabStyle = .toolbar
        self.canPropagateSelectedChildViewControllerTitle = true
        self.transitionOptions = reduceMotion ? [] : [.crossfade, .allowUserInteraction]

        for tab in SettingsTab.allCases {
            let paneView = SettingsView(
                model: model,
                onRecordingHotkey: onRecordingHotkey,
                initialTab: tab,
                rendersSinglePaneOnly: true
            )
            let hosting = NSHostingController(rootView: paneView)
            hosting.title = tab.title
            let item = NSTabViewItem(viewController: hosting)
            item.label = tab.title
            item.identifier = tab.rawValue
            item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)
            addTabViewItem(item)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func syncReduceMotionPreference(_ reduceMotion: Bool) {
        transitionOptions = reduceMotion ? [] : [.crossfade, .allowUserInteraction]
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        if let label = tabViewItem?.label, !label.isEmpty {
            view.window?.title = label
        }
    }
}

/// Reactive SwiftUI wrapper hosting `CockpitPanelRootView` inside the floating `LauncherPanel`.
private struct CockpitPanelHostView: View {
    @Bindable var model: CapiAppModel
    var zoomState: PanelZoomState? = nil
    var onMeasuredHeight: (@MainActor (CGFloat) -> Void)? = nil
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var explicitPreferredColorScheme: ColorScheme? {
        switch model.preferences.themeMode {
        case .darkInk: return .dark
        case .lightPaper: return .light
        case .system: return nil
        }
    }

    private var effectiveColorScheme: ColorScheme {
        explicitPreferredColorScheme ?? systemColorScheme
    }

    private var palette: FlexokiPalette {
        let base: FlexokiPalette = (effectiveColorScheme == .dark) ? .dark : .light
        return base.resolved(increaseContrast: contrast == .increased)
    }

    private var surface: LauncherSurfacePalette {
        let base: LauncherSurfacePalette = (effectiveColorScheme == .dark) ? .smokedDark : .frostedLight
        return base.resolved(
            increaseContrast: contrast == .increased,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        CockpitPanelRootView(
            state: model.cockpitState,
            palette: palette,
            surface: surface,
            materialStyle: model.preferences.materialStyle,
            callbacks: model.cockpitCallbacks,
            isSnapshotMode: false,
            zoomState: zoomState,
            onMeasuredHeight: onMeasuredHeight
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: false),
            value: model.preferences.themeMode
        )
        .preferredColorScheme(explicitPreferredColorScheme)
    }
}
