import AppKit
import ApplicationServices
import CapiCore
import SwiftUI

/// Orchestrates Kooro's AltTab-grade Window Switcher (`⌥Tab` global / `⌘\`` active app)
/// with instant keyboard screen-placement (`1..5`, `F`, `R`, `D`), MRU window tracking,
/// live TCC observation, background thumbnail pre-warming, and the Liquid Glass HUD panel.
@MainActor
final class WindowSwitcherController {
    let eventTap = WindowSwitcherEventTap()

    private let service = WindowSwitcherService.shared
    private var state = WindowSwitcherSessionState()
    private var mru = WindowMRUTracker()
    private let viewModel = WindowSwitcherViewModel()
    private var panel: WindowSwitcherPanel?
    private var showDelayTask: Task<Void, Never>?
    private var statusClearTask: Task<Void, Never>?
    private var thumbnailRefreshTask: Task<Void, Never>?
    private var accessibilityWatchTask: Task<Void, Never>?
    private var modifierWatchTask: Task<Void, Never>?
    private var startupPrewarmTask: Task<Void, Never>?
    private var lastScreenRecordingPromptAt: Date = .distantPast
    private var didPromptPermissionsThisLaunch = false
    private var didRegisterTCCObserver = false
    private var currentPreferences: CapiPreferences = .default

    var isActive: Bool {
        state.isActive
    }

    init() {
        eventTap.onTrigger = { [weak self] scope, reverse in
            self?.handleTrigger(scope: scope, reverse: reverse)
        }
        eventTap.onActiveKeyCommand = { [weak self] command in
            self?.handleActiveKeyCommand(command)
        }
        eventTap.onModifierReleased = { [weak self] in
            self?.commitCurrentSelection()
        }

        viewModel.onSelectIndex = { [weak self] index in
            guard let self, self.state.isActive else { return }
            self.state.selectIndex(index)
            self.viewModel.selectedIndex = self.state.selectedIndex
        }
        viewModel.onCommitIndex = { [weak self] index in
            guard let self, self.state.isActive else { return }
            self.state.selectIndex(index)
            self.viewModel.selectedIndex = self.state.selectedIndex
            self.commitCurrentSelection()
        }
    }

    // MARK: - Lifecycle & Configuration

    func configure(preferences: CapiPreferences) {
        currentPreferences = preferences
        eventTap.isEnabled = preferences.windowSwitcherEnabled
        eventTap.sameAppBacktickEnabled = preferences.windowSwitcherSameAppBacktickEnabled
        eventTap.takesOverCmdTab = preferences.windowSwitcherTakesOverCmdTab
        viewModel.themeMode = preferences.themeMode
        viewModel.surfaceStyle = preferences.materialStyle

        registerTCCObserverIfNeeded()

        if preferences.windowSwitcherEnabled {
            if AXIsProcessTrusted(), eventTap.start() {
                accessibilityWatchTask?.cancel()
                accessibilityWatchTask = nil
                promptMissingScreenRecordingIfNeeded()
                scheduleInitialThumbnailPrewarm()
            } else {
                promptMissingPermissionsIfNeeded()
                startAccessibilityWatchIfNeeded()
            }
        } else {
            accessibilityWatchTask?.cancel()
            accessibilityWatchTask = nil
            startupPrewarmTask?.cancel()
            startupPrewarmTask = nil
            cancelSession()
            eventTap.stop()
        }
    }

    func setPaused(_ paused: Bool) {
        eventTap.isPaused = paused
        if paused, state.isActive {
            cancelSession()
        }
    }

    func retryStartIfTrusted() {
        guard currentPreferences.windowSwitcherEnabled else { return }
        if !eventTap.isRunning, AXIsProcessTrusted(), eventTap.start() {
            accessibilityWatchTask?.cancel()
            accessibilityWatchTask = nil
            promptMissingScreenRecordingIfNeeded()
            scheduleInitialThumbnailPrewarm()
            return
        }
        if eventTap.isRunning {
            accessibilityWatchTask?.cancel()
            accessibilityWatchTask = nil
            if WindowScreenRecordingAccess.isGranted() {
                scheduleInitialThumbnailPrewarm()
            }
            return
        }
        startAccessibilityWatchIfNeeded()
    }

    /// Observes `com.apple.tcc.access.changed` (AltTab pattern) so granting Accessibility or
    /// Screen Recording in System Settings immediately activates the event tap & live thumbnails
    /// without requiring Kooro to be manually restarted.
    private func registerTCCObserverIfNeeded() {
        guard !didRegisterTCCObserver, !PasteService.isRunningUnderAutomatedTest else { return }
        didRegisterTCCObserver = true
        WindowScreenRecordingAccess.observeTCCChanges { [weak self] in
            guard let self else { return }
            self.retryStartIfTrusted()
            if WindowScreenRecordingAccess.isGranted() {
                self.viewModel.isScreenRecordingGranted = true
                self.scheduleInitialThumbnailPrewarm()
            }
        }
    }

    /// Explicitly prompts macOS for Accessibility and Screen Recording permissions (Permission-First
    /// Policy, AGENTS.md §0.5) when Kooro runs interactively as a real `.app` bundle.
    private func promptMissingPermissionsIfNeeded() {
        guard !didPromptPermissionsThisLaunch, !PasteService.isRunningUnderAutomatedTest else {
            return
        }
        didPromptPermissionsThisLaunch = true

        if !AXIsProcessTrusted() {
            _ = PasteService.requestAccessibilityPermission(cleaningStaleEntryOnce: true)
        }
        if !WindowScreenRecordingAccess.isGranted(),
           !WindowScreenRecordingAccess.hasTCCEntry(),
           ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1"
        {
            _ = CGRequestScreenCaptureAccess()
        }
    }

    private func promptMissingScreenRecordingIfNeeded() {
        guard !didPromptPermissionsThisLaunch, !PasteService.isRunningUnderAutomatedTest else {
            return
        }
        didPromptPermissionsThisLaunch = true

        if !WindowScreenRecordingAccess.isGranted(),
           !WindowScreenRecordingAccess.hasTCCEntry(),
           ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1"
        {
            _ = CGRequestScreenCaptureAccess()
        }
    }

    private func scheduleInitialThumbnailPrewarm() {
        guard !PasteService.isRunningUnderAutomatedTest,
              WindowScreenRecordingAccess.isGranted()
        else {
            return
        }
        startupPrewarmTask?.cancel()
        startupPrewarmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, !Task.isCancelled, !self.state.isActive else { return }
            let entries = self.service.discoverWindows(
                scope: .allWindows,
                frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                mru: self.mru
            )
            let topIDs = Array(entries.prefix(12).map(\.id))
            self.service.thumbnailCache.prewarmWindows(topIDs)
        }
    }

    private func startAccessibilityWatchIfNeeded() {
        guard currentPreferences.windowSwitcherEnabled,
              !eventTap.isRunning,
              accessibilityWatchTask == nil
        else {
            return
        }
        accessibilityWatchTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, self.currentPreferences.windowSwitcherEnabled else { break }
                if self.eventTap.isRunning {
                    break
                }
                if AXIsProcessTrusted(), self.eventTap.start() {
                    self.scheduleInitialThumbnailPrewarm()
                    break
                }
            }
            self?.accessibilityWatchTask = nil
        }
    }

    func recordFocusedApplication(_ app: NSRunningApplication?) {
        guard let app,
              !app.isTerminated,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            return
        }
        if let wid = service.frontmostWindowID(for: app.processIdentifier) {
            mru.recordFocus(windowID: wid)
            if !state.isActive {
                service.thumbnailCache.prewarmWindows([wid])
            }
        }
    }

    func isPointInsidePanel(_ screenPoint: NSPoint) -> Bool {
        guard let panel, panel.isVisible else { return false }
        let gutter = WindowSwitcherPanel.shadowGutter * max(0.5, panel.currentEffectiveScale)
        let cardFrame = panel.frame.insetBy(dx: gutter, dy: gutter)
        return cardFrame.contains(screenPoint)
    }

    func cancelIfActive() {
        if state.isActive {
            cancelSession()
        }
    }

    func teardown() {
        accessibilityWatchTask?.cancel()
        accessibilityWatchTask = nil
        startupPrewarmTask?.cancel()
        startupPrewarmTask = nil
        cancelSession()
        eventTap.stop()
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: - Session Flow

    private func handleTrigger(scope: WindowSwitcherScope, reverse: Bool) {
        // Permission-First Policy (AGENTS.md §0.5): when Screen Recording is missing,
        // immediately raise macOS's native permission alert and perform NO other action
        // (no icon-only fallback HUD, no uninvited System Settings window hijack).
        if !PasteService.isRunningUnderAutomatedTest && !WindowScreenRecordingAccess.isGranted() {
            eventTap.syncSessionState(active: false, scope: scope, heldModifier: nil)
            let now = Date()
            if now.timeIntervalSince(lastScreenRecordingPromptAt) >= 2.5 {
                lastScreenRecordingPromptAt = now
                WindowScreenRecordingAccess.triggerSystemPermissionPrompt()
            }
            return
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontPID: pid_t? = (frontApp != nil && frontApp?.processIdentifier != ownPID)
            ? frontApp?.processIdentifier
            : nil

        // Ensure the currently focused window sits at index 0 before discovering so quick-tap
        // immediately jumps to index 1 (previous window) just like AltTab.
        if let frontPID, let currentWID = service.frontmostWindowID(for: frontPID) {
            mru.recordFocus(windowID: currentWID)
        }

        let entries = service.discoverWindows(
            scope: scope,
            frontmostPID: frontPID,
            mru: mru
        )
        if scope == .allWindows {
            mru.prune(keeping: Set(entries.map(\.id)))
        }

        guard !entries.isEmpty else {
            eventTap.syncSessionState(active: false, scope: scope, heldModifier: nil)
            return
        }

        let delayMs = currentPreferences.windowSwitcherDisplayDelayMs
        state.begin(
            scope: scope,
            entries: entries,
            reverse: reverse,
            displayDelayMs: delayMs
        )

        syncViewModelFromState(clearStatus: true)
        populateAppIcons(for: entries)
        loadThumbnails(for: entries)
        startModifierReleaseWatchdog(scope: scope)

        showDelayTask?.cancel()
        if state.isHUDVisible {
            presentPanelNow()
        } else {
            let sleepNs = UInt64(max(0, delayMs)) * 1_000_000
            showDelayTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: sleepNs)
                guard let self, !Task.isCancelled, self.state.isActive else { return }
                self.state.markHUDVisible()
                self.presentPanelNow()
            }
        }
    }

    private func handleActiveKeyCommand(_ command: WindowSwitcherKeyCommand) {
        guard state.isActive else { return }

        switch command {
        case .cycleNext:
            state.step(delta: 1)
            viewModel.selectedIndex = state.selectedIndex
            presentPanelIfNeeded()

        case .cyclePrevious:
            state.step(delta: -1)
            viewModel.selectedIndex = state.selectedIndex
            presentPanelIfNeeded()

        case .confirmSelection:
            commitCurrentSelection()

        case .cancel:
            cancelSession()

        case .place(let slot):
            state.markHUDVisible()
            presentPanelIfNeeded()
            performPlacement(slot)

        case .closeWindow:
            state.markHUDVisible()
            presentPanelIfNeeded()
            performCloseSelectedWindow()

        case .toggleMinimize:
            state.markHUDVisible()
            presentPanelIfNeeded()
            performToggleMinimizeSelectedWindow()

        case .hideApp:
            state.markHUDVisible()
            presentPanelIfNeeded()
            performHideSelectedApp()

        case .quitApp:
            state.markHUDVisible()
            presentPanelIfNeeded()
            performQuitSelectedApp()
        }
    }

    private func performPlacement(_ slot: WindowSwitcherPlacementSlot) {
        guard let entry = state.selectedEntry else { return }
        let outcome = service.placeWindow(entry, slot: slot)
        switch outcome {
        case .applied(let message):
            state.recordPlacement(slot, forWindowID: entry.id)
            if entry.isMinimized {
                state.setMinimized(false, forWindowID: entry.id)
            }
            if entry.isHidden {
                state.setHidden(false, forPID: entry.ownerPID)
            }
            viewModel.entries = state.entries
            showTransientStatus(message)

            // Refresh live thumbnail briefly after AX resize so preview reflects the new frame.
            let targetID = entry.id
            thumbnailRefreshTask?.cancel()
            thumbnailRefreshTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard let self, !Task.isCancelled, self.state.isActive else { return }
                self.service.thumbnailCache.loadThumbnails(
                    for: [targetID],
                    prioritizedIDs: [targetID]
                ) { [weak self] wid, image in
                    guard let self, self.state.isActive else { return }
                    self.viewModel.thumbnails[wid] = image
                    self.viewModel.isScreenRecordingGranted = true
                }
            }

        case .accessibilityPermissionRequired:
            showTransientStatus("需要辅助功能权限")

        case .noFocusableWindow:
            showTransientStatus("该窗口无法调整位置")

        case .failed(let reason):
            showTransientStatus(reason)
        }
    }

    private func performCloseSelectedWindow() {
        guard let entry = state.selectedEntry else { return }
        if service.closeWindow(entry) {
            state.removeWindow(id: entry.id)
            handleStateAfterMutation(status: "已关闭 \(entry.appName) 窗口")
        } else {
            showTransientStatus("该窗口不支持关闭")
        }
    }

    private func performToggleMinimizeSelectedWindow() {
        guard let entry = state.selectedEntry else { return }
        let nowMinimized = service.toggleMinimize(entry)
        state.setMinimized(nowMinimized, forWindowID: entry.id)
        viewModel.entries = state.entries
        showTransientStatus(nowMinimized ? "已最小化" : "已恢复窗口")
    }

    private func performHideSelectedApp() {
        guard let entry = state.selectedEntry else { return }
        if service.hideApp(entry) {
            state.setHidden(true, forPID: entry.ownerPID)
            viewModel.entries = state.entries
            showTransientStatus("已隐藏 \(entry.appName)")
        }
    }

    private func performQuitSelectedApp() {
        guard let entry = state.selectedEntry else { return }
        if service.quitApp(entry) {
            state.removeApp(pid: entry.ownerPID)
            handleStateAfterMutation(status: "已退出 \(entry.appName)")
        }
    }

    private func handleStateAfterMutation(status: String) {
        if !state.isActive || state.entries.isEmpty {
            cancelSession()
            return
        }
        syncViewModelFromState(clearStatus: false)
        showTransientStatus(status)
        if panel?.isVisible == true {
            presentPanelNow()
        }
    }

    private func startModifierReleaseWatchdog(scope: WindowSwitcherScope) {
        modifierWatchTask?.cancel()
        let expectsCommand = (scope == .activeAppWindows || currentPreferences.windowSwitcherTakesOverCmdTab)
        modifierWatchTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, self.state.isActive {
                try? await Task.sleep(nanoseconds: 55_000_000)
                guard !Task.isCancelled, self.state.isActive else { break }
                let flags = CGEventSource.flagsState(.combinedSessionState)
                let stillHeld = expectsCommand ? flags.contains(.maskCommand) : flags.contains(.maskAlternate)
                if !stillHeld {
                    self.commitCurrentSelection()
                    break
                }
            }
            self?.modifierWatchTask = nil
        }
    }

    private func commitCurrentSelection() {
        showDelayTask?.cancel()
        showDelayTask = nil
        modifierWatchTask?.cancel()
        modifierWatchTask = nil
        statusClearTask?.cancel()
        statusClearTask = nil
        thumbnailRefreshTask?.cancel()
        thumbnailRefreshTask = nil
        service.thumbnailCache.cancelPendingLoads()

        let activeScope = state.scope
        panel?.dismissImmediately()
        eventTap.syncSessionState(active: false, scope: activeScope, heldModifier: nil)

        if let target = state.commitSelection() {
            mru.recordFocus(windowID: target.id)
            service.focusWindow(target)
        }
        viewModel.statusMessage = nil
    }

    private func cancelSession() {
        showDelayTask?.cancel()
        showDelayTask = nil
        modifierWatchTask?.cancel()
        modifierWatchTask = nil
        statusClearTask?.cancel()
        statusClearTask = nil
        thumbnailRefreshTask?.cancel()
        thumbnailRefreshTask = nil
        service.thumbnailCache.cancelPendingLoads()

        let activeScope = state.scope
        panel?.dismissImmediately()
        eventTap.syncSessionState(active: false, scope: activeScope, heldModifier: nil)
        state.cancel()
        viewModel.statusMessage = nil
    }

    // MARK: - Panel & Asset Helpers

    private func ensurePanel() -> WindowSwitcherPanel {
        if let existing = panel {
            return existing
        }
        let zoomState = PanelZoomState(effectiveScale: CGFloat(currentPreferences.uiZoomScale))
        let rootView = WindowSwitcherView(
            viewModel: viewModel,
            zoomState: zoomState,
            isSnapshotMode: false
        )
        let hostingView = NSHostingView(rootView: rootView)
        let created = WindowSwitcherPanel(contentView: hostingView, zoomState: zoomState)
        self.panel = created
        return created
    }

    private func presentPanelIfNeeded() {
        guard state.isActive else { return }
        showDelayTask?.cancel()
        showDelayTask = nil
        state.markHUDVisible()
        if panel?.isVisible != true {
            presentPanelNow()
        }
    }

    private func presentPanelNow() {
        guard state.isActive, !state.entries.isEmpty else { return }
        let targetPanel = ensurePanel()
        let activeScreen = resolveActiveScreen()
        let maxScreenWidth = activeScreen?.visibleFrame.width ?? 1440
        viewModel.maxScreenWidth = maxScreenWidth
        let contentSize = WindowSwitcherView.computeContentSize(
            entries: state.entries,
            maxScreenWidth: maxScreenWidth
        )
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        targetPanel.presentCentered(
            on: activeScreen,
            contentSize: contentSize,
            zoomScale: CGFloat(currentPreferences.uiZoomScale),
            reduceMotion: reduceMotion
        )
    }

    private func resolveActiveScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let cursorScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) {
            return cursorScreen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func syncViewModelFromState(clearStatus: Bool) {
        viewModel.scope = state.scope
        viewModel.entries = state.entries
        viewModel.selectedIndex = state.selectedIndex
        viewModel.hasMultipleDisplays = NSScreen.screens.count > 1
        viewModel.isScreenRecordingGranted = WindowScreenRecordingAccess.isGranted()
        if clearStatus {
            viewModel.statusMessage = nil
        }
    }

    private func populateAppIcons(for entries: [SwitcherWindowEntry]) {
        var icons = viewModel.appIcons
        for entry in entries {
            let key = entry.bundleIdentifier
            guard !key.isEmpty, icons[key] == nil else { continue }
            if let running = NSRunningApplication(processIdentifier: entry.ownerPID),
               let icon = running.icon
            {
                icons[key] = icon
            } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: key) {
                icons[key] = NSWorkspace.shared.icon(forFile: appURL.path)
            }
        }
        viewModel.appIcons = icons
    }

    private func loadThumbnails(for entries: [SwitcherWindowEntry]) {
        var initialThumbs: [UInt32: NSImage] = [:]
        for entry in entries {
            if let cached = service.thumbnailCache.cachedThumbnail(for: entry.id) {
                initialThumbs[entry.id] = cached
            }
        }
        viewModel.thumbnails = initialThumbs
        if !initialThumbs.isEmpty {
            viewModel.isScreenRecordingGranted = true
        }

        let ids = entries.map(\.id)
        var prioritized: [UInt32] = []
        if let selectedID = state.selectedEntry?.id {
            prioritized.append(selectedID)
        }
        for entry in entries.prefix(4) where !prioritized.contains(entry.id) {
            prioritized.append(entry.id)
        }

        service.thumbnailCache.loadThumbnails(
            for: ids,
            prioritizedIDs: prioritized
        ) { [weak self] wid, image in
            guard let self, self.state.isActive else { return }
            self.viewModel.thumbnails[wid] = image
            self.viewModel.isScreenRecordingGranted = true
        }
    }

    private func showTransientStatus(_ text: String) {
        statusClearTask?.cancel()
        viewModel.statusMessage = text
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.viewModel.statusMessage = nil
        }
    }
}
