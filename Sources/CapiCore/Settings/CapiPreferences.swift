import Foundation
import os

/// Appearance theme mode for Capi's Flexoki ink-and-paper surfaces.
public enum ThemeMode: String, CaseIterable, Codable, Hashable, Sendable {
    case system
    case darkInk
    case lightPaper

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .darkInk: return "烟熏深色"
        case .lightPaper: return "冰雾浅色"
        }
    }
}

/// Panel surface material style.
public enum MaterialStyle: String, CaseIterable, Codable, Hashable, Sendable {
    case solidInkPaper
    case liquidGlass

    public var displayName: String {
        switch self {
        case .solidInkPaper:
            return "纯色纸墨"
        case .liquidGlass:
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                return "液态玻璃"
            }
            #endif
            return "毛玻璃"
        }
    }

    /// Resolves the effective material style when macOS Reduce Transparency is enabled.
    public func effective(reduceTransparency: Bool) -> MaterialStyle {
        reduceTransparency ? .solidInkPaper : self
    }
}

/// Complete user preference model for Capi.
public struct CapiPreferences: Codable, Equatable, Hashable, Sendable {
    public static let minUIZoomScale: Double = 0.85
    public static let maxUIZoomScale: Double = 1.60
    public static let uiZoomStep: Double = 0.10

    public static func clampZoomScale(_ raw: Double) -> Double {
        let clamped = min(maxUIZoomScale, max(minUIZoomScale, raw))
        return (clamped * 100.0).rounded() / 100.0
    }

    /// Snaps a zoom scale cleanly onto the `uiZoomStep` grid (preserving exact `minUIZoomScale`)
    /// so values never drift off the 10% step grid (e.g. `0.85 -> 0.90 -> 1.00 -> 1.10`).
    public static func snapZoomScaleToGrid(_ raw: Double) -> Double {
        let clamped = clampZoomScale(raw)
        if abs(clamped - minUIZoomScale) < 1e-6 {
            return minUIZoomScale
        }
        let snapped = (clamped / uiZoomStep).rounded() * uiZoomStep
        return clampZoomScale(snapped)
    }

    /// Steps a zoom scale up or down onto the next clean `uiZoomStep` grid point without drift.
    public static func steppedZoomScale(from current: Double, deltaSteps: Int) -> Double {
        let step = uiZoomStep
        let base = clampZoomScale(current)
        let target: Double
        if deltaSteps > 0 {
            let nextIndex = floor((base / step) + 1e-6) + Double(deltaSteps)
            target = nextIndex * step
        } else if deltaSteps < 0 {
            let prevIndex = ceil((base / step) - 1e-6) + Double(deltaSteps)
            target = prevIndex * step
        } else {
            target = (base / step).rounded() * step
        }
        return clampZoomScale(target)
    }

    public static func clampNormalizedPosition(_ raw: Double?) -> Double? {
        guard let raw, raw.isFinite else { return nil }
        let clamped = min(0.98, max(0.02, raw))
        return (clamped * 100_000.0).rounded() / 100_000.0
    }

    public static let minWindowSwitcherDisplayDelayMs: Int = 0
    public static let maxWindowSwitcherDisplayDelayMs: Int = 400

    public static func clampWindowSwitcherDisplayDelayMs(_ raw: Int) -> Int {
        min(maxWindowSwitcherDisplayDelayMs, max(minWindowSwitcherDisplayDelayMs, raw))
    }

    public var launcherHotkey: HotkeyBinding
    public var clipboardHotkey: HotkeyBinding
    public var windowSnapHotkeys: [String: HotkeyBinding]
    public var windowSnapHotkeysCustomized: Bool
    public var themeMode: ThemeMode
    public var materialStyle: MaterialStyle
    public var uiZoomScale: Double
    public var launcherNormalizedMidX: Double?
    public var launcherNormalizedTopY: Double?
    public var autoPasteOnReturn: Bool
    public var ignoreConcealedAndPasswordApps: Bool
    public var excludedBundleIDs: [String]
    public var maxClipboardItems: Int
    public var preferredHarness: HarnessKind
    public var preferredModelsByHarness: [String: String]
    public var reasoningEffort: ReasoningEffort
    public var audioRetentionDays: Int
    public var transcriptRetentionDays: Int
    public var syncTodosToAppleReminders: Bool
    public var enableSmartAssistantFallback: Bool
    public var automaticallyChecksForUpdates: Bool
    public var automaticallyDownloadsUpdates: Bool
    public var windowSwitcherEnabled: Bool
    public var windowSwitcherSameAppBacktickEnabled: Bool
    public var windowSwitcherTakesOverCmdTab: Bool
    public var windowSwitcherDisplayDelayMs: Int

    public static let `default` = CapiPreferences()

    /// Rectangle-compatible non-conflicting `⌃⌥` global window-snapping preset.
    public static let classicWindowSnapPreset: [String: HotkeyBinding] = {
        let ctrlOpt: HotkeyModifiers = [.control, .option]
        let ctrlOptShift: HotkeyModifiers = [.control, .option, .shift]
        return [
            WindowSnapAction.leftHalf.rawValue: .keyChord(keyCode: VirtualKeyCode.leftArrow, modifiers: ctrlOpt),
            WindowSnapAction.rightHalf.rawValue: .keyChord(keyCode: VirtualKeyCode.rightArrow, modifiers: ctrlOpt),
            WindowSnapAction.topHalf.rawValue: .keyChord(keyCode: VirtualKeyCode.upArrow, modifiers: ctrlOpt),
            WindowSnapAction.bottomHalf.rawValue: .keyChord(keyCode: VirtualKeyCode.downArrow, modifiers: ctrlOpt),
            WindowSnapAction.maximize.rawValue: .keyChord(keyCode: VirtualKeyCode.returnKey, modifiers: ctrlOpt),
            WindowSnapAction.almostMaximize.rawValue: .keyChord(keyCode: VirtualKeyCode.a, modifiers: ctrlOpt),
            WindowSnapAction.center.rawValue: .keyChord(keyCode: VirtualKeyCode.c, modifiers: ctrlOpt),
            WindowSnapAction.restorePrevious.rawValue: .keyChord(keyCode: VirtualKeyCode.delete, modifiers: ctrlOpt),
            WindowSnapAction.leftThird.rawValue: .keyChord(keyCode: VirtualKeyCode.d, modifiers: ctrlOpt),
            WindowSnapAction.centerThird.rawValue: .keyChord(keyCode: VirtualKeyCode.f, modifiers: ctrlOpt),
            WindowSnapAction.rightThird.rawValue: .keyChord(keyCode: VirtualKeyCode.g, modifiers: ctrlOpt),
            WindowSnapAction.leftTwoThirds.rawValue: .keyChord(keyCode: VirtualKeyCode.e, modifiers: ctrlOpt),
            WindowSnapAction.rightTwoThirds.rawValue: .keyChord(keyCode: VirtualKeyCode.t, modifiers: ctrlOpt),
            WindowSnapAction.nextDisplay.rawValue: .keyChord(keyCode: VirtualKeyCode.tab, modifiers: ctrlOpt),
            WindowSnapAction.previousDisplay.rawValue: .keyChord(keyCode: VirtualKeyCode.tab, modifiers: ctrlOptShift)
        ]
    }()

    public init(
        launcherHotkey: HotkeyBinding = .defaultLauncher,
        clipboardHotkey: HotkeyBinding = .defaultClipboard,
        windowSnapHotkeys: [String: HotkeyBinding] = CapiPreferences.classicWindowSnapPreset,
        windowSnapHotkeysCustomized: Bool = false,
        themeMode: ThemeMode = .system,
        materialStyle: MaterialStyle = .liquidGlass,
        autoPasteOnReturn: Bool = true,
        ignoreConcealedAndPasswordApps: Bool = true,
        excludedBundleIDs: [String] = [],
        maxClipboardItems: Int = 200,
        preferredHarness: HarnessKind = .claude,
        preferredModelsByHarness: [String: String] = [:],
        reasoningEffort: ReasoningEffort = .medium,
        audioRetentionDays: Int = 7,
        transcriptRetentionDays: Int = 30,
        syncTodosToAppleReminders: Bool = false,
        enableSmartAssistantFallback: Bool = true,
        automaticallyChecksForUpdates: Bool = true,
        automaticallyDownloadsUpdates: Bool = true,
        uiZoomScale: Double = 1.0,
        launcherNormalizedMidX: Double? = nil,
        launcherNormalizedTopY: Double? = nil,
        windowSwitcherEnabled: Bool = true,
        windowSwitcherSameAppBacktickEnabled: Bool = true,
        windowSwitcherTakesOverCmdTab: Bool = false,
        windowSwitcherDisplayDelayMs: Int = 0
    ) {
        self.launcherHotkey = launcherHotkey
        self.clipboardHotkey = clipboardHotkey
        self.windowSnapHotkeys = windowSnapHotkeys.filter { !$0.value.isDisabled }
        self.windowSnapHotkeysCustomized = windowSnapHotkeysCustomized
        self.themeMode = themeMode
        self.materialStyle = materialStyle
        self.uiZoomScale = Self.clampZoomScale(uiZoomScale)
        self.launcherNormalizedMidX = Self.clampNormalizedPosition(launcherNormalizedMidX)
        self.launcherNormalizedTopY = Self.clampNormalizedPosition(launcherNormalizedTopY)
        self.autoPasteOnReturn = autoPasteOnReturn
        self.ignoreConcealedAndPasswordApps = ignoreConcealedAndPasswordApps
        self.excludedBundleIDs = excludedBundleIDs
        self.maxClipboardItems = max(1, maxClipboardItems)
        self.preferredHarness = preferredHarness
        self.preferredModelsByHarness = preferredModelsByHarness
        self.reasoningEffort = reasoningEffort
        self.audioRetentionDays = max(0, audioRetentionDays)
        self.transcriptRetentionDays = max(0, transcriptRetentionDays)
        self.syncTodosToAppleReminders = syncTodosToAppleReminders
        self.enableSmartAssistantFallback = enableSmartAssistantFallback
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = automaticallyDownloadsUpdates
        self.windowSwitcherEnabled = windowSwitcherEnabled
        self.windowSwitcherSameAppBacktickEnabled = windowSwitcherSameAppBacktickEnabled
        self.windowSwitcherTakesOverCmdTab = windowSwitcherTakesOverCmdTab
        self.windowSwitcherDisplayDelayMs = Self.clampWindowSwitcherDisplayDelayMs(windowSwitcherDisplayDelayMs)
    }

    private enum CodingKeys: String, CodingKey {
        case launcherHotkey
        case clipboardHotkey
        case windowSnapHotkeys
        case windowSnapHotkeysCustomized
        case themeMode
        case materialStyle
        case uiZoomScale
        case launcherNormalizedMidX
        case launcherNormalizedTopY
        case autoPasteOnReturn
        case ignoreConcealedAndPasswordApps
        case excludedBundleIDs
        case maxClipboardItems
        case preferredHarness
        case preferredModelsByHarness
        case reasoningEffort
        case audioRetentionDays
        case transcriptRetentionDays
        case syncTodosToAppleReminders
        case enableSmartAssistantFallback
        case automaticallyChecksForUpdates
        case automaticallyDownloadsUpdates
        case windowSwitcherEnabled
        case windowSwitcherSameAppBacktickEnabled
        case windowSwitcherTakesOverCmdTab
        case windowSwitcherDisplayDelayMs
    }

    /// Backward-compatible decoder supporting migration from `v0.1.0` preference payloads without losing user hotkeys.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CapiPreferences.default

        self.launcherHotkey = try container.decodeIfPresent(HotkeyBinding.self, forKey: .launcherHotkey)
            ?? defaults.launcherHotkey
        self.clipboardHotkey = try container.decodeIfPresent(HotkeyBinding.self, forKey: .clipboardHotkey)
            ?? defaults.clipboardHotkey
        if container.contains(.windowSnapHotkeysCustomized) {
            let customized = try container.decode(Bool.self, forKey: .windowSnapHotkeysCustomized)
            let decodedWindowHotkeys = try container.decodeIfPresent([String: HotkeyBinding].self, forKey: .windowSnapHotkeys) ?? [:]
            self.windowSnapHotkeys = decodedWindowHotkeys.filter { !$0.value.isDisabled }
            self.windowSnapHotkeysCustomized = customized
        } else {
            let rawHotkeys = (try container.decodeIfPresent([String: HotkeyBinding].self, forKey: .windowSnapHotkeys) ?? [:])
                .filter { !$0.value.isDisabled }
            if rawHotkeys.isEmpty {
                self.windowSnapHotkeys = Self.classicWindowSnapPreset
                self.windowSnapHotkeysCustomized = false
            } else {
                self.windowSnapHotkeys = rawHotkeys
                self.windowSnapHotkeysCustomized = true
            }
        }
        self.themeMode = try container.decodeIfPresent(ThemeMode.self, forKey: .themeMode)
            ?? defaults.themeMode
        self.materialStyle = try container.decodeIfPresent(MaterialStyle.self, forKey: .materialStyle)
            ?? defaults.materialStyle
        let decodedZoomScale = try container.decodeIfPresent(Double.self, forKey: .uiZoomScale)
            ?? defaults.uiZoomScale
        self.uiZoomScale = Self.clampZoomScale(decodedZoomScale)
        self.launcherNormalizedMidX = Self.clampNormalizedPosition(
            try container.decodeIfPresent(Double.self, forKey: .launcherNormalizedMidX)
        )
        self.launcherNormalizedTopY = Self.clampNormalizedPosition(
            try container.decodeIfPresent(Double.self, forKey: .launcherNormalizedTopY)
        )
        self.autoPasteOnReturn = try container.decodeIfPresent(Bool.self, forKey: .autoPasteOnReturn)
            ?? defaults.autoPasteOnReturn
        self.ignoreConcealedAndPasswordApps = try container.decodeIfPresent(Bool.self, forKey: .ignoreConcealedAndPasswordApps)
            ?? defaults.ignoreConcealedAndPasswordApps
        self.excludedBundleIDs = try container.decodeIfPresent([String].self, forKey: .excludedBundleIDs)
            ?? defaults.excludedBundleIDs
        let decodedMaxItems = try container.decodeIfPresent(Int.self, forKey: .maxClipboardItems)
            ?? defaults.maxClipboardItems
        self.maxClipboardItems = max(1, decodedMaxItems)

        let decodedHarness = try container.decodeIfPresent(HarnessKind.self, forKey: .preferredHarness)
            ?? defaults.preferredHarness
        self.preferredHarness = (decodedHarness == .gemini) ? .claude : decodedHarness
        self.preferredModelsByHarness = try container.decodeIfPresent([String: String].self, forKey: .preferredModelsByHarness)
            ?? defaults.preferredModelsByHarness
        self.reasoningEffort = try container.decodeIfPresent(ReasoningEffort.self, forKey: .reasoningEffort)
            ?? defaults.reasoningEffort
        let decodedAudioDays = try container.decodeIfPresent(Int.self, forKey: .audioRetentionDays)
            ?? defaults.audioRetentionDays
        self.audioRetentionDays = max(0, decodedAudioDays)
        let decodedTranscriptDays = try container.decodeIfPresent(Int.self, forKey: .transcriptRetentionDays)
            ?? defaults.transcriptRetentionDays
        self.transcriptRetentionDays = max(0, decodedTranscriptDays)
        self.syncTodosToAppleReminders = try container.decodeIfPresent(Bool.self, forKey: .syncTodosToAppleReminders)
            ?? defaults.syncTodosToAppleReminders
        self.enableSmartAssistantFallback = try container.decodeIfPresent(Bool.self, forKey: .enableSmartAssistantFallback)
            ?? defaults.enableSmartAssistantFallback
        self.automaticallyChecksForUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyChecksForUpdates)
            ?? defaults.automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = try container.decodeIfPresent(Bool.self, forKey: .automaticallyDownloadsUpdates)
            ?? defaults.automaticallyDownloadsUpdates
        self.windowSwitcherEnabled = try container.decodeIfPresent(Bool.self, forKey: .windowSwitcherEnabled)
            ?? defaults.windowSwitcherEnabled
        self.windowSwitcherSameAppBacktickEnabled = try container.decodeIfPresent(Bool.self, forKey: .windowSwitcherSameAppBacktickEnabled)
            ?? defaults.windowSwitcherSameAppBacktickEnabled
        self.windowSwitcherTakesOverCmdTab = try container.decodeIfPresent(Bool.self, forKey: .windowSwitcherTakesOverCmdTab)
            ?? defaults.windowSwitcherTakesOverCmdTab
        let decodedWindowSwitcherDelay = try container.decodeIfPresent(Int.self, forKey: .windowSwitcherDisplayDelayMs)
            ?? defaults.windowSwitcherDisplayDelayMs
        self.windowSwitcherDisplayDelayMs = Self.clampWindowSwitcherDisplayDelayMs(decodedWindowSwitcherDelay)
    }

    /// Returns the configured global hotkey binding for a window-snapping action (`.disabled` if unbound).
    public func windowSnapHotkey(for action: WindowSnapAction) -> HotkeyBinding {
        windowSnapHotkeys[action.rawValue] ?? .disabled
    }

    /// Sets or removes the global hotkey binding for a window-snapping action.
    public mutating func setWindowSnapHotkey(_ binding: HotkeyBinding, for action: WindowSnapAction) {
        windowSnapHotkeysCustomized = true
        if binding.isDisabled {
            windowSnapHotkeys.removeValue(forKey: action.rawValue)
        } else {
            windowSnapHotkeys[action.rawValue] = binding
        }
    }

    /// Restores the out-of-the-box classic `⌃⌥` window-snapping preset.
    public mutating func applyClassicWindowSnapPreset() {
        windowSnapHotkeys = Self.classicWindowSnapPreset
        windowSnapHotkeysCustomized = true
    }

    /// Explicitly clears all global window-snapping shortcuts and preserves empty choice across upgrades.
    public mutating func clearWindowSnapHotkeys() {
        windowSnapHotkeys = [:]
        windowSnapHotkeysCustomized = true
    }

    /// Resolves the effective panel material taking macOS Reduce Transparency into account.
    public func effectiveMaterialStyle(reduceTransparency: Bool) -> MaterialStyle {
        materialStyle.effective(reduceTransparency: reduceTransparency)
    }

    /// Derives an active `ClipboardPrivacyFilter` from these preferences.
    public var clipboardPrivacyFilter: ClipboardPrivacyFilter {
        ClipboardPrivacyFilter(
            ignoreConcealedAndPasswordApps: ignoreConcealedAndPasswordApps,
            excludedBundleIDs: Set(excludedBundleIDs)
        )
    }

    /// Derives a `RetentionPolicy` for `FileMemoryVault` reaping.
    public var retentionPolicy: RetentionPolicy {
        RetentionPolicy(
            audioRetentionDays: audioRetentionDays,
            transcriptRetentionDays: transcriptRetentionDays
        )
    }

    /// Returns the selected model identifier for `kind` (falling back to `"default"`).
    public func selectedModelID(for kind: HarnessKind) -> String {
        let effectiveKind = (kind == .gemini) ? .claude : kind
        let raw = preferredModelsByHarness[effectiveKind.rawValue]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? HarnessModelCatalog.defaultModelID : raw
    }

    /// Persists the preferred model identifier for `kind` (`"default"` removes the override).
    public mutating func setSelectedModelID(_ modelID: String, for kind: HarnessKind) {
        let effectiveKind = (kind == .gemini) ? .claude : kind
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == HarnessModelCatalog.defaultModelID {
            preferredModelsByHarness.removeValue(forKey: effectiveKind.rawValue)
        } else {
            preferredModelsByHarness[effectiveKind.rawValue] = trimmed
        }
    }
}

/// Thread-safe `UserDefaults` persistence helper for `CapiPreferences` with injectable suite support for testing.
public final class PreferencesStore: @unchecked Sendable {
    public static let defaultStorageKey = "com.kooro.preferences.v1"
    private static let legacyStorageKey = "com.capi.preferences.v1"
    private static let legacyMigrationDoneKey = "com.kooro.preferences.migrated.v1"

    private let lock = OSAllocatedUnfairLock()
    private let userDefaults: UserDefaults
    private let isStandardDefaultKey: Bool
    public let storageKey: String

    public init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = PreferencesStore.defaultStorageKey
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.isStandardDefaultKey = (userDefaults === UserDefaults.standard) && (storageKey == Self.defaultStorageKey)
    }

    /// Convenience initializer targeting a named `UserDefaults` suite (ideal for isolated unit tests).
    public convenience init?(
        suiteName: String,
        storageKey: String = PreferencesStore.defaultStorageKey
    ) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
        self.init(userDefaults: defaults, storageKey: storageKey)
    }

    public func load() -> CapiPreferences {
        lock.withLock {
            if isStandardDefaultKey,
               userDefaults.data(forKey: storageKey) == nil,
               !userDefaults.bool(forKey: Self.legacyMigrationDoneKey)
            {
                if let legacy = userDefaults.data(forKey: Self.legacyStorageKey)
                    ?? UserDefaults(suiteName: "com.capi.app")?.data(forKey: Self.legacyStorageKey)
                {
                    userDefaults.set(legacy, forKey: storageKey)
                }
                userDefaults.set(true, forKey: Self.legacyMigrationDoneKey)
            }

            guard let data = userDefaults.data(forKey: storageKey),
                  let decoded = try? JSONDecoder().decode(CapiPreferences.self, from: data)
            else {
                return .default
            }
            return decoded
        }
    }

    public func save(_ preferences: CapiPreferences) {
        lock.withLock {
            guard let data = try? JSONEncoder().encode(preferences) else { return }
            userDefaults.set(data, forKey: storageKey)
            if isStandardDefaultKey {
                userDefaults.set(true, forKey: Self.legacyMigrationDoneKey)
            }
        }
    }

    public func reset() {
        lock.withLock {
            userDefaults.removeObject(forKey: storageKey)
            userDefaults.removeObject(forKey: Self.legacyStorageKey)
            if isStandardDefaultKey {
                userDefaults.set(true, forKey: Self.legacyMigrationDoneKey)
            }
        }
    }
}
