import AppKit
import CapiCore
import Carbon.HIToolbox
import Foundation

/// Registers user-configured global hotkeys using Carbon `RegisterEventHotKey` for chords
/// and bare-tap `flagsChanged` monitors with `DoubleModifierTapTracker` for modifier double-taps.
@MainActor
final class GlobalHotkeyManager {
    enum Action: Hashable {
        case launcher
        case clipboard
        case windowSnap(WindowSnapAction)
    }

    private var carbonIDToAction: [UInt32: Action] = [:]
    private var nextCarbonID: UInt32 = 100

    private final class DoubleModifierDetector {
        let action: Action
        let onTrigger: @MainActor () -> Void
        private var tracker: DoubleModifierTapTracker

        init(targetKey: ModifierTapKey, action: Action, onTrigger: @escaping @MainActor () -> Void) {
            self.action = action
            self.onTrigger = onTrigger
            self.tracker = DoubleModifierTapTracker(targetKey: targetKey)
        }

        @MainActor
        func reset() {
            tracker.reset()
        }

        @MainActor
        func noteKeyDown(timestamp: TimeInterval) {
            tracker.noteKeyDown(timestamp: timestamp)
        }

        @MainActor
        func handleFlagsChanged(_ event: NSEvent) {
            let activeModifiers = Self.hotkeyModifiers(from: event.modifierFlags)
            let now = ProcessInfo.processInfo.systemUptime
            let dispatchDelay = max(0, now - event.timestamp)
            let rawSecondsSinceKeyDown = CGEventSource.secondsSinceLastEventType(
                .combinedSessionState,
                eventType: .keyDown
            )
            let anchoredSecondsSinceKeyDown = max(0, rawSecondsSinceKeyDown - dispatchDelay)

            if tracker.processFlagsChanged(
                activeModifiers: activeModifiers,
                eventTimestamp: event.timestamp,
                secondsSinceLastKeyDown: anchoredSecondsSinceKeyDown
            ) {
                onTrigger()
            }
        }

        private static func hotkeyModifiers(from flags: NSEvent.ModifierFlags) -> HotkeyModifiers {
            var result: HotkeyModifiers = []
            if flags.contains(.command) { result.insert(.command) }
            if flags.contains(.option) { result.insert(.option) }
            if flags.contains(.control) { result.insert(.control) }
            if flags.contains(.shift) { result.insert(.shift) }
            return result
        }
    }

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [Action: EventHotKeyRef] = [:]
    private var doubleTapDetectors: [DoubleModifierDetector] = []
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var localKeyDownMonitor: Any?

    private var onLauncherTriggered: (@MainActor () -> Void)?
    private var onClipboardTriggered: (@MainActor () -> Void)?
    private var onWindowSnapTriggered: (@MainActor (WindowSnapAction) -> Void)?
    private var isPaused = false

    private static let hotKeySignature: OSType = 0x4341_5049 // 'CAPI'

    init() {
        installCarbonHandler()
    }

    deinit {
        // Explicit unregister is invoked during app termination on MainActor.
    }

    func configure(
        launcher: HotkeyBinding,
        clipboard: HotkeyBinding,
        windowSnapHotkeys: [String: HotkeyBinding] = [:],
        onLauncher: @escaping @MainActor () -> Void,
        onClipboard: @escaping @MainActor () -> Void,
        onWindowSnap: (@MainActor (WindowSnapAction) -> Void)? = nil
    ) {
        self.onLauncherTriggered = onLauncher
        self.onClipboardTriggered = onClipboard
        self.onWindowSnapTriggered = onWindowSnap
        applyBindings(
            launcher: launcher,
            clipboard: clipboard,
            windowSnapHotkeys: windowSnapHotkeys
        )
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            for detector in doubleTapDetectors {
                detector.reset()
            }
        }
    }

    func teardown() {
        clearAllBindings()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func applyBindings(
        launcher: HotkeyBinding,
        clipboard: HotkeyBinding,
        windowSnapHotkeys: [String: HotkeyBinding]
    ) {
        clearAllBindings()
        register(binding: launcher, for: .launcher)
        register(binding: clipboard, for: .clipboard)
        for snapAction in WindowSnapAction.allCases {
            if let binding = windowSnapHotkeys[snapAction.rawValue], !binding.isDisabled {
                register(binding: binding, for: .windowSnap(snapAction))
            }
        }
        installFlagsMonitorsIfNeeded()
    }

    private func clearAllBindings() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        carbonIDToAction.removeAll()
        nextCarbonID = 100
        doubleTapDetectors.removeAll()
        removeFlagsMonitors()
    }

    private func register(binding: HotkeyBinding, for action: Action) {
        switch binding {
        case .disabled:
            return
        case .keyChord(let keyCode, let modifiers):
            let numericID: UInt32
            switch action {
            case .launcher:
                numericID = 1
            case .clipboard:
                numericID = 2
            case .windowSnap:
                numericID = nextCarbonID
                nextCarbonID += 1
            }
            let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: numericID)
            var hotKeyRef: EventHotKeyRef?
            let status = RegisterEventHotKey(
                keyCode,
                modifiers.carbonModifierFlags,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let ref = hotKeyRef {
                hotKeyRefs[action] = ref
                carbonIDToAction[numericID] = action
            }
        case .doubleModifier(let tapKey):
            let detector = DoubleModifierDetector(targetKey: tapKey, action: action) { [weak self] in
                guard let self, !self.isPaused else { return }
                self.dispatch(action: action)
            }
            doubleTapDetectors.append(detector)
        }
    }

    private func installFlagsMonitorsIfNeeded() {
        guard !doubleTapDetectors.isEmpty else { return }

        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleFlagsChanged(event)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleFlagsChanged(event)
            }
            return event
        }
        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleLocalKeyDown(event)
            }
            return event
        }
    }

    private func removeFlagsMonitors() {
        if let monitor = globalFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            globalFlagsMonitor = nil
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localFlagsMonitor = nil
        }
        if let monitor = localKeyDownMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyDownMonitor = nil
        }
    }

    private func handleLocalKeyDown(_ event: NSEvent) {
        guard !isPaused else { return }
        for detector in doubleTapDetectors {
            detector.noteKeyDown(timestamp: event.timestamp)
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard !isPaused else { return }
        for detector in doubleTapDetectors {
            detector.handleFlagsChanged(event)
        }
    }

    private func dispatch(action: Action) {
        switch action {
        case .launcher:
            onLauncherTriggered?()
        case .clipboard:
            onClipboardTriggered?()
        case .windowSnap(let snapAction):
            onWindowSnapTriggered?(snapAction)
        }
    }

    private func installCarbonHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPointer = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == GlobalHotkeyManager.hotKeySignature else {
                return noErr
            }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            let rawID = hotKeyID.id
            MainActor.assumeIsolated {
                guard !manager.isPaused, let action = manager.carbonIDToAction[rawID] else { return }
                manager.dispatch(action: action)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )
    }
}
