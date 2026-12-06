import Foundation

/// Modifier keys supported for bare double-tap global activation (e.g. `⌘⌘`).
public enum ModifierTapKey: String, CaseIterable, Codable, Hashable, Sendable {
    case command
    case option
    case control
    case shift

    public var symbol: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }

    public var displayLabel: String {
        "\(symbol)\(symbol) 双击"
    }

    public var compactLabel: String {
        "\(symbol)\(symbol)"
    }

    public var hotkeyModifier: HotkeyModifiers {
        switch self {
        case .command: return .command
        case .option: return .option
        case .control: return .control
        case .shift: return .shift
        }
    }
}

/// Pure, testable state machine for bare modifier double-tap detection (e.g. `⌘⌘`).
/// Uses event timestamps (rather than callback uptime) and tracks key-down timings across
/// press/release boundaries so neither pre-tap typing nor MainActor scheduling jitter drops valid taps.
public struct DoubleModifierTapTracker: Sendable, Equatable {
    public let targetKey: ModifierTapKey
    public let maxBareTapDuration: TimeInterval
    public let maxDoubleTapGap: TimeInterval

    private var activePressTimestamp: TimeInterval?
    private var keyDownAgeAtPress: TimeInterval = .infinity
    private var pressInvalidated = false
    private var lastValidReleaseTimestamp: TimeInterval?
    private var lastHandledEventTimestamp: TimeInterval = -1
    private var lastObservedKeyDownTimestamp: TimeInterval = -Double.infinity

    public init(
        targetKey: ModifierTapKey,
        maxBareTapDuration: TimeInterval = 0.35,
        maxDoubleTapGap: TimeInterval = 0.42
    ) {
        self.targetKey = targetKey
        self.maxBareTapDuration = maxBareTapDuration
        self.maxDoubleTapGap = maxDoubleTapGap
    }

    /// Resets any in-flight tap state (for example while shortcut recording pauses global hotkeys).
    public mutating func reset() {
        activePressTimestamp = nil
        keyDownAgeAtPress = .infinity
        pressInvalidated = false
        lastValidReleaseTimestamp = nil
    }

    /// Records a regular (non-modifier) key press so chords (`⌘+`, `⌘C`) or typed text between
    /// modifier taps invalidate any accidental double-tap match.
    public mutating func noteKeyDown(timestamp: TimeInterval) {
        if timestamp > lastObservedKeyDownTimestamp {
            lastObservedKeyDownTimestamp = timestamp
        }
        if activePressTimestamp != nil {
            pressInvalidated = true
            activePressTimestamp = nil
            keyDownAgeAtPress = .infinity
        }
        lastValidReleaseTimestamp = nil
    }

    /// Processes a modifier `flagsChanged` event anchored at `eventTimestamp`.
    /// Returns `true` when two valid bare taps complete within `maxDoubleTapGap`.
    public mutating func processFlagsChanged(
        activeModifiers: HotkeyModifiers,
        eventTimestamp: TimeInterval,
        secondsSinceLastKeyDown: TimeInterval
    ) -> Bool {
        // Deduplicate identical global + local monitor delivery of the same hardware NSEvent.
        if lastHandledEventTimestamp >= 0, abs(eventTimestamp - lastHandledEventTimestamp) < 0.0005 {
            return false
        }
        lastHandledEventTimestamp = eventTimestamp

        let targetFlag = targetKey.hotkeyModifier
        let clampedKeyDownAge = max(0, secondsSinceLastKeyDown)

        if activeModifiers == targetFlag {
            if activePressTimestamp == nil && !pressInvalidated {
                activePressTimestamp = eventTimestamp
                keyDownAgeAtPress = clampedKeyDownAge
            }
            return false
        }

        if activeModifiers.isEmpty {
            defer {
                activePressTimestamp = nil
                keyDownAgeAtPress = .infinity
                pressInvalidated = false
            }
            guard let pressStart = activePressTimestamp, !pressInvalidated else {
                lastValidReleaseTimestamp = nil
                return false
            }

            let heldDuration = max(0, eventTimestamp - pressStart)
            guard heldDuration <= maxBareTapDuration else {
                lastValidReleaseTimestamp = nil
                return false
            }

            let keyPressedDuringHold = lastObservedKeyDownTimestamp > (pressStart + 0.001)
                || clampedKeyDownAge < max(0, heldDuration - 0.005)
                || (keyDownAgeAtPress.isFinite && clampedKeyDownAge < max(0, keyDownAgeAtPress + heldDuration - 0.03))
            if keyPressedDuringHold {
                lastValidReleaseTimestamp = nil
                return false
            }

            if let prevRelease = lastValidReleaseTimestamp {
                let gap = eventTimestamp - prevRelease
                let keyPressedBetweenTaps = lastObservedKeyDownTimestamp > (prevRelease + 0.001)
                    || clampedKeyDownAge < max(0, gap - 0.005)
                if gap <= maxDoubleTapGap && !keyPressedBetweenTaps {
                    lastValidReleaseTimestamp = nil
                    return true
                }
            }

            // Treat this clean bare tap as the first tap of a new potential pair.
            lastValidReleaseTimestamp = eventTimestamp
            return false
        }

        // Another tracked modifier is down alongside the target -> modifier chord, not a bare tap.
        activePressTimestamp = nil
        keyDownAgeAtPress = .infinity
        pressInvalidated = true
        lastValidReleaseTimestamp = nil
        return false
    }
}

/// Modifier flag bitmask for standard key-chord shortcuts.
public struct HotkeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)

    /// Canonical macOS HIG modifier symbol order: `⌃`, `⌥`, `⇧`, `⌘`.
    public var symbols: [String] {
        var result: [String] = []
        if contains(.control) { result.append("⌃") }
        if contains(.option) { result.append("⌥") }
        if contains(.shift) { result.append("⇧") }
        if contains(.command) { result.append("⌘") }
        return result
    }

    /// Carbon `RegisterEventHotKey` modifier bitmask (`controlKey`, `optionKey`, `shiftKey`, `cmdKey`).
    public var carbonModifierFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.command) { flags |= 0x0100 }
        if contains(.shift) { flags |= 0x0200 }
        if contains(.option) { flags |= 0x0800 }
        if contains(.control) { flags |= 0x1000 }
        return flags
    }
}

/// macOS virtual key code lookup table (ANSI hardware key codes -> human-readable symbols/names).
public enum VirtualKeyCode {
    public static let a: UInt32 = 0
    public static let d: UInt32 = 2
    public static let f: UInt32 = 3
    public static let g: UInt32 = 5
    public static let c: UInt32 = 8
    public static let v: UInt32 = 9
    public static let e: UInt32 = 14
    public static let t: UInt32 = 17
    public static let u: UInt32 = 32
    public static let i: UInt32 = 34
    public static let p: UInt32 = 35
    public static let returnKey: UInt32 = 36
    public static let j: UInt32 = 38
    public static let k: UInt32 = 40
    public static let m: UInt32 = 46
    public static let tab: UInt32 = 48
    public static let space: UInt32 = 49
    public static let delete: UInt32 = 51
    public static let escape: UInt32 = 53
    public static let leftArrow: UInt32 = 123
    public static let rightArrow: UInt32 = 124
    public static let downArrow: UInt32 = 125
    public static let upArrow: UInt32 = 126

    private static let keyNames: [UInt32: String] = [
        // Letters
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        31: "O", 32: "U", 34: "I", 35: "P",
        37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
        // Digits & punctuation
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 33: "[", 39: "'", 41: ";", 42: "\\", 43: ",", 44: "/", 47: ".", 50: "`",
        // Control & whitespace keys
        36: "↵",
        48: "⇥",
        49: "Space",
        51: "⌫",
        53: "Esc",
        76: "⌤",
        // Function keys
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        // Navigation & arrows
        115: "Home", 116: "PgUp", 117: "⌦", 119: "End", 121: "PgDn",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]

    public static func displayName(for keyCode: UInt32) -> String {
        keyNames[keyCode] ?? "Key(\(keyCode))"
    }
}

/// User-configurable global hotkey binding supporting modifier double-tap, standard key chords, or unbound.
public enum HotkeyBinding: Codable, Equatable, Hashable, Sendable {
    case doubleModifier(ModifierTapKey)
    case keyChord(keyCode: UInt32, modifiers: HotkeyModifiers)
    case disabled

    /// Default Launcher trigger: `⌘⌘` Double Command.
    public static let defaultLauncher: HotkeyBinding = .doubleModifier(.command)

    /// Default Clipboard History trigger: `⇧⌘V`.
    public static let defaultClipboard: HotkeyBinding = .keyChord(
        keyCode: VirtualKeyCode.v,
        modifiers: [.shift, .command]
    )

    /// Spacious badge label for Settings (e.g. `"⌘⌘ 双击"`, `"⇧ ⌘ V"`, `"未绑定"`).
    public var displayLabel: String {
        switch self {
        case .doubleModifier(let key):
            return key.displayLabel
        case .keyChord(let keyCode, let modifiers):
            let parts = modifiers.symbols + [VirtualKeyCode.displayName(for: keyCode)]
            return parts.joined(separator: " ")
        case .disabled:
            return "未绑定"
        }
    }

    /// Compact inline keycap label for search-bar pills (e.g. `"⌘⌘"`, `"⇧⌘V"`, `""`).
    public var compactLabel: String {
        switch self {
        case .doubleModifier(let key):
            return key.compactLabel
        case .keyChord(let keyCode, let modifiers):
            let keyName = VirtualKeyCode.displayName(for: keyCode)
            let mods = modifiers.symbols.joined()
            if keyName.count > 1 && !mods.isEmpty {
                return "\(mods)\(keyName)"
            }
            return "\(mods)\(keyName)"
        case .disabled:
            return ""
        }
    }

    public var isDisabled: Bool {
        if case .disabled = self { return true }
        return false
    }

    /// Returns `true` when the chord overlaps macOS default input-source switching (`⌃Space` or `⌥Space`).
    public var conflictsWithInputSourceSwitch: Bool {
        guard case .keyChord(let keyCode, let modifiers) = self else {
            return false
        }
        guard keyCode == VirtualKeyCode.space else {
            return false
        }
        return modifiers == [.control] || modifiers == [.option]
    }
}
