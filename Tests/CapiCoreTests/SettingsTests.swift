import CapiCore
import XCTest

final class SettingsTests: XCTestCase {
    func testDefaultHotkeyBindingsAndFormatting() {
        let prefs = CapiPreferences.default
        XCTAssertEqual(prefs.launcherHotkey, .doubleModifier(.command))
        XCTAssertEqual(prefs.launcherHotkey.displayLabel, "⌘⌘ 双击")
        XCTAssertEqual(prefs.launcherHotkey.compactLabel, "⌘⌘")

        XCTAssertEqual(prefs.clipboardHotkey, .keyChord(keyCode: 9, modifiers: [.shift, .command]))
        XCTAssertEqual(prefs.clipboardHotkey.displayLabel, "⇧ ⌘ V")
        XCTAssertEqual(prefs.clipboardHotkey.compactLabel, "⇧⌘V")

        XCTAssertEqual(HotkeyBinding.doubleModifier(.option).displayLabel, "⌥⌥ 双击")
        XCTAssertEqual(HotkeyBinding.doubleModifier(.option).compactLabel, "⌥⌥")
        XCTAssertEqual(HotkeyBinding.doubleModifier(.control).displayLabel, "⌃⌃ 双击")
        XCTAssertEqual(HotkeyBinding.doubleModifier(.shift).displayLabel, "⇧⇧ 双击")

        XCTAssertEqual(HotkeyBinding.disabled.displayLabel, "未绑定")
        XCTAssertEqual(HotkeyBinding.disabled.compactLabel, "")
        XCTAssertTrue(HotkeyBinding.disabled.isDisabled)
    }

    func testInputSourceSwitchConflictDetection() {
        let optionSpace = HotkeyBinding.keyChord(keyCode: 49, modifiers: [.option])
        let controlSpace = HotkeyBinding.keyChord(keyCode: 49, modifiers: [.control])
        let commandSpace = HotkeyBinding.keyChord(keyCode: 49, modifiers: [.command])
        let shiftCommandV = HotkeyBinding.keyChord(keyCode: 9, modifiers: [.shift, .command])

        XCTAssertTrue(optionSpace.conflictsWithInputSourceSwitch)
        XCTAssertTrue(controlSpace.conflictsWithInputSourceSwitch)
        XCTAssertFalse(commandSpace.conflictsWithInputSourceSwitch)
        XCTAssertFalse(shiftCommandV.conflictsWithInputSourceSwitch)
        XCTAssertFalse(HotkeyBinding.doubleModifier(.command).conflictsWithInputSourceSwitch)
        XCTAssertFalse(HotkeyBinding.disabled.conflictsWithInputSourceSwitch)
    }

    func testPreferencesCodableAndUserDefaultsRoundTrip() throws {
        let custom = CapiPreferences(
            launcherHotkey: .keyChord(keyCode: 49, modifiers: [.option]),
            clipboardHotkey: .doubleModifier(.shift),
            themeMode: .darkInk,
            materialStyle: .liquidGlass,
            autoPasteOnReturn: false,
            ignoreConcealedAndPasswordApps: true,
            excludedBundleIDs: ["com.example.private"],
            maxClipboardItems: 500
        )

        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: data)
        XCTAssertEqual(decoded, custom)

        let suiteName = "com.capi.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(store.load(), .default)

        store.save(custom)
        XCTAssertEqual(store.load(), custom)

        store.reset()
        XCTAssertEqual(store.load(), .default)
    }

    func testUIZoomScaleClampingAndBackwardCompatibility() throws {
        XCTAssertEqual(CapiPreferences.default.uiZoomScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(CapiPreferences.clampZoomScale(0.50), CapiPreferences.minUIZoomScale, accuracy: 0.0001)
        XCTAssertEqual(CapiPreferences.clampZoomScale(2.50), CapiPreferences.maxUIZoomScale, accuracy: 0.0001)
        XCTAssertEqual(CapiPreferences.clampZoomScale(1.10000000001), 1.10, accuracy: 0.0001)

        let clampedPrefs = CapiPreferences(uiZoomScale: 9.9)
        XCTAssertEqual(clampedPrefs.uiZoomScale, 1.60, accuracy: 0.0001)

        let legacyJSON = """
        {
          "themeMode": "darkInk",
          "materialStyle": "liquidGlass",
          "autoPasteOnReturn": true,
          "ignoreConcealedAndPasswordApps": true,
          "excludedBundleIDs": [],
          "maxClipboardItems": 200
        }
        """
        let data = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: data)
        XCTAssertEqual(decoded.uiZoomScale, 1.0, accuracy: 0.0001)
        XCTAssertNil(decoded.launcherNormalizedMidX)
        XCTAssertNil(decoded.launcherNormalizedTopY)

        let positioned = CapiPreferences(
            uiZoomScale: 1.4,
            launcherNormalizedMidX: 0.62,
            launcherNormalizedTopY: 1.5
        )
        let posData = try JSONEncoder().encode(positioned)
        let posDecoded = try JSONDecoder().decode(CapiPreferences.self, from: posData)
        XCTAssertEqual(posDecoded.launcherNormalizedMidX ?? -1, 0.62, accuracy: 0.0001)
        XCTAssertEqual(posDecoded.launcherNormalizedTopY ?? -1, 0.98, accuracy: 0.0001)
        XCTAssertEqual(decoded.windowSnapHotkeys, CapiPreferences.classicWindowSnapPreset)
        XCTAssertFalse(decoded.windowSnapHotkeysCustomized)
    }

    func testWindowSnapHotkeysClassicPresetAndCodableRoundTrip() throws {
        let preset = CapiPreferences.classicWindowSnapPreset
        XCTAssertEqual(preset.count, 15)
        XCTAssertEqual(preset[WindowSnapAction.leftHalf.rawValue]?.compactLabel, "⌃⌥←")
        XCTAssertEqual(preset[WindowSnapAction.rightHalf.rawValue]?.compactLabel, "⌃⌥→")
        XCTAssertEqual(preset[WindowSnapAction.topHalf.rawValue]?.compactLabel, "⌃⌥↑")
        XCTAssertEqual(preset[WindowSnapAction.bottomHalf.rawValue]?.compactLabel, "⌃⌥↓")
        XCTAssertEqual(preset[WindowSnapAction.maximize.rawValue]?.compactLabel, "⌃⌥↵")
        XCTAssertEqual(preset[WindowSnapAction.almostMaximize.rawValue]?.compactLabel, "⌃⌥A")
        XCTAssertEqual(preset[WindowSnapAction.center.rawValue]?.compactLabel, "⌃⌥C")
        XCTAssertEqual(preset[WindowSnapAction.restorePrevious.rawValue]?.compactLabel, "⌃⌥⌫")
        XCTAssertEqual(preset[WindowSnapAction.leftThird.rawValue]?.compactLabel, "⌃⌥D")
        XCTAssertEqual(preset[WindowSnapAction.centerThird.rawValue]?.compactLabel, "⌃⌥F")
        XCTAssertEqual(preset[WindowSnapAction.rightThird.rawValue]?.compactLabel, "⌃⌥G")
        XCTAssertEqual(preset[WindowSnapAction.leftTwoThirds.rawValue]?.compactLabel, "⌃⌥E")
        XCTAssertEqual(preset[WindowSnapAction.rightTwoThirds.rawValue]?.compactLabel, "⌃⌥T")
        XCTAssertEqual(preset[WindowSnapAction.nextDisplay.rawValue]?.compactLabel, "⌃⌥⇥")
        XCTAssertEqual(preset[WindowSnapAction.previousDisplay.rawValue]?.compactLabel, "⌃⌥⇧⇥")

        for binding in preset.values {
            XCTAssertFalse(binding.isDisabled)
            XCTAssertFalse(binding.conflictsWithInputSourceSwitch)
        }

        var prefs = CapiPreferences.default
        XCTAssertEqual(prefs.windowSnapHotkeys, preset)
        XCTAssertEqual(prefs.windowSnapHotkey(for: .leftHalf).compactLabel, "⌃⌥←")

        // Legacy payload from PR #4 that saved empty windowSnapHotkeys: {} without windowSnapHotkeysCustomized migrates to classic preset
        let legacyEmptySnapJSON = """
        {
          "themeMode": "system",
          "materialStyle": "liquidGlass",
          "windowSnapHotkeys": {}
        }
        """
        let migrated = try JSONDecoder().decode(CapiPreferences.self, from: XCTUnwrap(legacyEmptySnapJSON.data(using: .utf8)))
        XCTAssertEqual(migrated.windowSnapHotkeys, preset)
        XCTAssertFalse(migrated.windowSnapHotkeysCustomized)

        prefs.setWindowSnapHotkey(.disabled, for: .leftHalf)
        XCTAssertTrue(prefs.windowSnapHotkeysCustomized)
        XCTAssertEqual(prefs.windowSnapHotkey(for: .leftHalf), .disabled)
        XCTAssertNil(prefs.windowSnapHotkeys[WindowSnapAction.leftHalf.rawValue])

        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: data)
        XCTAssertEqual(decoded, prefs)

        // Explicit clear persists as empty across Codable round-trips
        prefs.clearWindowSnapHotkeys()
        XCTAssertTrue(prefs.windowSnapHotkeys.isEmpty)
        XCTAssertTrue(prefs.windowSnapHotkeysCustomized)
        let clearedData = try JSONEncoder().encode(prefs)
        let clearedDecoded = try JSONDecoder().decode(CapiPreferences.self, from: clearedData)
        XCTAssertEqual(clearedDecoded, prefs)
        XCTAssertTrue(clearedDecoded.windowSnapHotkeys.isEmpty)
        XCTAssertTrue(clearedDecoded.windowSnapHotkeysCustomized)
    }

    func testDoubleModifierTapTrackerCleanDoubleTapAndReset() {
        var tracker = DoubleModifierTapTracker(targetKey: .command)

        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 10.00, secondsSinceLastKeyDown: 1.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 10.07, secondsSinceLastKeyDown: 1.07))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 10.16, secondsSinceLastKeyDown: 1.16))
        XCTAssertTrue(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 10.23, secondsSinceLastKeyDown: 1.23))

        // Immediately tapping once more after trigger must not re-trigger without a full pair.
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 10.30, secondsSinceLastKeyDown: 1.30))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 10.36, secondsSinceLastKeyDown: 1.36))
    }

    func testDoubleModifierTapTrackerDeduplicatesGlobalAndLocalMonitors() {
        var tracker = DoubleModifierTapTracker(targetKey: .command)

        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 20.0000, secondsSinceLastKeyDown: 2.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 20.0001, secondsSinceLastKeyDown: 2.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 20.0700, secondsSinceLastKeyDown: 2.07))
        // Duplicate release delivery at nearly identical timestamp must not count as a second tap.
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 20.0702, secondsSinceLastKeyDown: 2.07))
    }

    func testDoubleModifierTapTrackerRejectsChordsAndMultiModifierHolds() {
        var tracker = DoubleModifierTapTracker(targetKey: .command)

        // ⌘+C typed twice (via CGEventSource keyDown timing during hold)
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 30.00, secondsSinceLastKeyDown: 5.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 30.08, secondsSinceLastKeyDown: 0.04))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 30.16, secondsSinceLastKeyDown: 0.12))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 30.24, secondsSinceLastKeyDown: 0.03))

        // ⌘+⇧ multi-modifier chord
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 31.00, secondsSinceLastKeyDown: 1.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command, .shift], eventTimestamp: 31.04, secondsSinceLastKeyDown: 1.04))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 31.08, secondsSinceLastKeyDown: 1.08))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 31.12, secondsSinceLastKeyDown: 1.12))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 31.20, secondsSinceLastKeyDown: 1.20))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 31.26, secondsSinceLastKeyDown: 1.26))
    }

    func testDoubleModifierTapTrackerAllowsPreTapTypingAndRejectsKeyBetweenTaps() {
        var tracker = DoubleModifierTapTracker(targetKey: .command)

        // Key typed just 10ms before first ⌘ down must NOT break ⌘⌘!
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 40.010, secondsSinceLastKeyDown: 0.010))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 40.080, secondsSinceLastKeyDown: 0.080))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 40.150, secondsSinceLastKeyDown: 0.150))
        XCTAssertTrue(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 40.220, secondsSinceLastKeyDown: 0.220))

        // Typing a key BETWEEN tap 1 and tap 2 prevents trigger on tap 2, but tap 3 still completes a valid pair.
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 50.00, secondsSinceLastKeyDown: 5.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 50.06, secondsSinceLastKeyDown: 5.06))
        tracker.noteKeyDown(timestamp: 50.12)
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 50.18, secondsSinceLastKeyDown: 0.06))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 50.24, secondsSinceLastKeyDown: 0.12))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 50.32, secondsSinceLastKeyDown: 0.20))
        XCTAssertTrue(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 50.38, secondsSinceLastKeyDown: 0.26))
    }

    func testDoubleModifierTapTrackerRejectsLongHold() {
        var tracker = DoubleModifierTapTracker(targetKey: .command)

        // Tap 1 held 0.45s (> 0.35s maxBareTapDuration) -> invalid, so tap 2 becomes fresh tap 1
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 60.00, secondsSinceLastKeyDown: 2.00))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 60.45, secondsSinceLastKeyDown: 2.45))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [.command], eventTimestamp: 60.55, secondsSinceLastKeyDown: 2.55))
        XCTAssertFalse(tracker.processFlagsChanged(activeModifiers: [], eventTimestamp: 60.62, secondsSinceLastKeyDown: 2.62))
    }
}
