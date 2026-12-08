import AppKit
import CapiCore
import CoreGraphics
import Foundation
import os

/// Global `CGEventTap` interceptor modeled directly after AltTab (`lwouis/alt-tab-macos`).
///
/// Requires macOS Accessibility permission (`AXIsProcessTrusted()`). Installs a `.cghidEventTap`
/// (with `.cgSessionEventTap` fallback) so `⌘+\`` and `⌥+Tab` / `⌘+Tab` are intercepted before
/// macOS Symbolic Hotkeys, swallows all keystrokes while a switcher session is active, and detects
/// held-modifier release to commit selection immediately.
@MainActor
final class WindowSwitcherEventTap {
    enum HeldModifier: Equatable, Hashable, Sendable {
        case command
        case option
    }

    private struct TapState: Sendable {
        var isEnabled: Bool = true
        var sameAppBacktickEnabled: Bool = true
        var takesOverCmdTab: Bool = false
        var isPaused: Bool = false
        var isSessionActive: Bool = false
        var activeScope: WindowSwitcherScope = .allWindows
        var heldModifier: HeldModifier? = nil
    }

    private enum TapAction: Sendable {
        case trigger(scope: WindowSwitcherScope, reverse: Bool)
        case keyCommand(WindowSwitcherKeyCommand)
        case modifierReleased
    }

    private struct UncheckedMachPortBox: @unchecked Sendable {
        let port: CFMachPort
    }

    /// Thread-safe context bridged across the C `CGEventTapCallBack` boundary.
    private final class TapContext: Sendable {
        let state: OSAllocatedUnfairLock<TapState>
        let tapPort: OSAllocatedUnfairLock<UncheckedMachPortBox?>
        let dispatchAction: @Sendable (TapAction) -> Void

        init(
            initialState: TapState,
            dispatchAction: @escaping @Sendable (TapAction) -> Void
        ) {
            self.state = OSAllocatedUnfairLock(initialState: initialState)
            self.tapPort = OSAllocatedUnfairLock(initialState: nil)
            self.dispatchAction = dispatchAction
        }

        func setTapPort(_ port: CFMachPort?) {
            let boxed = port.map(UncheckedMachPortBox.init(port:))
            tapPort.withLock { slot in
                slot = boxed
            }
        }

        func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let boxed = tapPort.withLock({ $0 }) {
                    CGEvent.tapEnable(tap: boxed.port, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .flagsChanged {
                let flags = event.flags
                let shouldEmitRelease = state.withLock { st -> Bool in
                    guard st.isEnabled, !st.isPaused, st.isSessionActive, let held = st.heldModifier else {
                        return false
                    }
                    let stillHeld: Bool
                    switch held {
                    case .command:
                        stillHeld = flags.contains(.maskCommand)
                    case .option:
                        stillHeld = flags.contains(.maskAlternate)
                    }
                    guard !stillHeld else {
                        return false
                    }
                    st.isSessionActive = false
                    st.heldModifier = nil
                    return true
                }
                if shouldEmitRelease {
                    dispatchAction(.modifierReleased)
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .keyUp {
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                let flags = event.flags
                let shouldConsumeKeyUp = state.withLock { st -> Bool in
                    guard st.isEnabled, !st.isPaused else { return false }
                    if st.isSessionActive {
                        return true
                    }
                    if st.sameAppBacktickEnabled && (keyCode == 50 || keyCode == 10) && flags.contains(.maskCommand) && !flags.contains(.maskControl) && !flags.contains(.maskAlternate) {
                        return true
                    }
                    if !st.takesOverCmdTab && keyCode == 48 && flags.contains(.maskAlternate) && !flags.contains(.maskCommand) && !flags.contains(.maskControl) {
                        return true
                    }
                    if st.takesOverCmdTab && keyCode == 48 && flags.contains(.maskCommand) && !flags.contains(.maskControl) && !flags.contains(.maskAlternate) {
                        return true
                    }
                    return false
                }
                return shouldConsumeKeyUp ? nil : Unmanaged.passUnretained(event)
            }

            guard type == .keyDown else {
                return Unmanaged.passUnretained(event)
            }

            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            let shiftPressed = flags.contains(.maskShift)

            let isCurrentlyActive = state.withLock { $0.isEnabled && !$0.isPaused && $0.isSessionActive }
            let charactersIgnoringModifiers: String
            if isCurrentlyActive, let nsEvent = NSEvent(cgEvent: event) {
                charactersIgnoringModifiers = nsEvent.charactersIgnoringModifiers ?? ""
            } else {
                charactersIgnoringModifiers = ""
            }

            enum Decision {
                case passThrough
                case consumeOnly
                case trigger(WindowSwitcherScope, Bool)
                case keyCommand(WindowSwitcherKeyCommand)
            }

            let decision: Decision = state.withLock { st in
                guard st.isEnabled, !st.isPaused else {
                    return .passThrough
                }

                if st.isSessionActive {
                    if let command = WindowSwitcherKeyCommand.resolve(
                        keyCode: keyCode,
                        charactersIgnoringModifiers: charactersIgnoringModifiers,
                        shiftPressed: shiftPressed,
                        scope: st.activeScope
                    ) {
                        if command == .cancel || command == .confirmSelection {
                            st.isSessionActive = false
                            st.heldModifier = nil
                        }
                        return .keyCommand(command)
                    }
                    return .consumeOnly
                }

                let hasCommand = flags.contains(.maskCommand)
                let hasOption = flags.contains(.maskAlternate)
                let hasControl = flags.contains(.maskControl)

                // ⌘ + ` (kVK_ANSI_Grave = 50, kVK_ISO_Section = 10): switch windows of the active application.
                if st.sameAppBacktickEnabled,
                   (keyCode == 50 || keyCode == 10),
                   hasCommand,
                   !hasControl,
                   !hasOption
                {
                    st.isSessionActive = true
                    st.activeScope = .activeAppWindows
                    st.heldModifier = .command
                    return .trigger(.activeAppWindows, shiftPressed)
                }

                // ⌥ + Tab (kVK_Tab = 48): switch all windows when Cmd+Tab takeover is off.
                if !st.takesOverCmdTab,
                   keyCode == 48,
                   hasOption,
                   !hasCommand,
                   !hasControl
                {
                    st.isSessionActive = true
                    st.activeScope = .allWindows
                    st.heldModifier = .option
                    return .trigger(.allWindows, shiftPressed)
                }

                // ⌘ + Tab (kVK_Tab = 48): switch all windows when Cmd+Tab takeover is enabled.
                if st.takesOverCmdTab,
                   keyCode == 48,
                   hasCommand,
                   !hasControl,
                   !hasOption
                {
                    st.isSessionActive = true
                    st.activeScope = .allWindows
                    st.heldModifier = .command
                    return .trigger(.allWindows, shiftPressed)
                }

                return .passThrough
            }

            switch decision {
            case .passThrough:
                return Unmanaged.passUnretained(event)
            case .consumeOnly:
                return nil
            case .trigger(let scope, let reverse):
                dispatchAction(.trigger(scope: scope, reverse: reverse))
                return nil
            case .keyCommand(let command):
                dispatchAction(.keyCommand(command))
                return nil
            }
        }
    }

    // MARK: - Public Configuration & State

    var isEnabled: Bool = true {
        didSet { syncConfigToContext() }
    }

    var sameAppBacktickEnabled: Bool = true {
        didSet { syncConfigToContext() }
    }

    var takesOverCmdTab: Bool = false {
        didSet { syncConfigToContext() }
    }

    var isPaused: Bool = false {
        didSet { syncConfigToContext() }
    }

    var isSessionActive: Bool = false {
        didSet {
            guard !isUpdatingSessionFlagInternally else { return }
            let active = isSessionActive
            tapContext?.state.withLock { st in
                st.isSessionActive = active
                if !active {
                    st.heldModifier = nil
                }
            }
        }
    }

    var isRunning: Bool {
        eventTap != nil
    }

    var onTrigger: ((WindowSwitcherScope, Bool) -> Void)?
    var onActiveKeyCommand: ((WindowSwitcherKeyCommand) -> Void)?
    var onModifierReleased: (() -> Void)?

    // MARK: - Private Storage

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapContext: TapContext?
    private var retainedContextPointer: UnsafeMutableRawPointer?
    private var activeScope: WindowSwitcherScope = .allWindows
    private var heldModifier: HeldModifier?
    private var isUpdatingSessionFlagInternally = false

    private static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let context = Unmanaged<TapContext>.fromOpaque(userInfo).takeUnretainedValue()
        return context.handleEvent(type: type, event: event)
    }

    init() {}

    deinit {
        // Explicit `stop()` should be called on MainActor during teardown.
    }

    // MARK: - Lifecycle

    /// Installs and enables the global `CGEventTap` (`.cghidEventTap` preferred, `.cgSessionEventTap` fallback).
    /// Returns `false` if macOS Accessibility permission has not been granted yet.
    @discardableResult
    func start() -> Bool {
        if let existingTap = eventTap {
            syncConfigToContext()
            CGEvent.tapEnable(tap: existingTap, enable: true)
            return true
        }

        let initialState = TapState(
            isEnabled: isEnabled,
            sameAppBacktickEnabled: sameAppBacktickEnabled,
            takesOverCmdTab: takesOverCmdTab,
            isPaused: isPaused,
            isSessionActive: isSessionActive,
            activeScope: activeScope,
            heldModifier: heldModifier
        )

        let context = TapContext(initialState: initialState) { [weak self] action in
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.handleTapAction(action)
                }
            }
        }

        let contextPtr = Unmanaged.passRetained(context).toOpaque()
        let eventMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let createdTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: Self.eventTapCallback,
            userInfo: contextPtr
        ) ?? CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: Self.eventTapCallback,
            userInfo: contextPtr
        )

        guard let tap = createdTap else {
            Unmanaged<TapContext>.fromOpaque(contextPtr).release()
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            Unmanaged<TapContext>.fromOpaque(contextPtr).release()
            return false
        }

        context.setTapPort(tap)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tapContext = context
        self.retainedContextPointer = contextPtr
        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    /// Disables and tears down the global `CGEventTap`, releasing all retained resources cleanly.
    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        tapContext?.setTapPort(nil)
        tapContext = nil

        if let ptr = retainedContextPointer {
            Unmanaged<TapContext>.fromOpaque(ptr).release()
            retainedContextPointer = nil
        }

        heldModifier = nil
        setSessionFlagWithoutLockSync(false)
    }

    /// Synchronizes controller session state (active flag, scope, and held modifier) atomically
    /// into both `@MainActor` state and the lock-protected tap mirror.
    func syncSessionState(
        active: Bool,
        scope: WindowSwitcherScope,
        heldModifier: HeldModifier?
    ) {
        self.activeScope = scope
        self.heldModifier = active ? heldModifier : nil
        setSessionFlagWithoutLockSync(active)

        tapContext?.state.withLock { st in
            st.isSessionActive = active
            st.activeScope = scope
            st.heldModifier = active ? heldModifier : nil
        }
    }

    // MARK: - Internal Synchronization

    private func syncConfigToContext() {
        let enabled = isEnabled
        let backtick = sameAppBacktickEnabled
        let cmdTab = takesOverCmdTab
        let paused = isPaused

        tapContext?.state.withLock { st in
            st.isEnabled = enabled
            st.sameAppBacktickEnabled = backtick
            st.takesOverCmdTab = cmdTab
            st.isPaused = paused
        }
    }

    private func setSessionFlagWithoutLockSync(_ active: Bool) {
        isUpdatingSessionFlagInternally = true
        isSessionActive = active
        isUpdatingSessionFlagInternally = false
    }

    private func handleTapAction(_ action: TapAction) {
        switch action {
        case .trigger(let scope, let reverse):
            activeScope = scope
            heldModifier = (scope == .activeAppWindows || takesOverCmdTab) ? .command : .option
            setSessionFlagWithoutLockSync(true)
            onTrigger?(scope, reverse)
        case .keyCommand(let command):
            if command == .cancel || command == .confirmSelection {
                heldModifier = nil
                setSessionFlagWithoutLockSync(false)
            }
            onActiveKeyCommand?(command)
        case .modifierReleased:
            heldModifier = nil
            setSessionFlagWithoutLockSync(false)
            onModifierReleased?()
        }
    }
}
