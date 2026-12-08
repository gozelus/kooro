import AppKit
import CapiCore
import CoreGraphics
import Foundation
import XCTest

final class WindowSwitcherTests: XCTestCase {
    // MARK: - Helpers

    private func makeEntry(
        id: UInt32,
        pid: Int32 = 100,
        bundleID: String = "com.example.app",
        appName: String = "ExampleApp",
        title: String = "Window",
        frame: CGRect = CGRect(x: 0, y: 0, width: 1200, height: 800),
        isMinimized: Bool = false,
        isHidden: Bool = false,
        isOnOtherSpace: Bool = false,
        spaceIndex: Int? = 1,
        screenIndex: Int = 0,
        assignedSlot: WindowSwitcherPlacementSlot? = nil
    ) -> SwitcherWindowEntry {
        SwitcherWindowEntry(
            id: id,
            ownerPID: pid,
            bundleIdentifier: bundleID,
            appName: appName,
            title: title,
            frame: frame,
            isMinimized: isMinimized,
            isHidden: isHidden,
            isOnOtherSpace: isOnOtherSpace,
            spaceIndex: spaceIndex,
            screenIndex: screenIndex,
            assignedSlot: assignedSlot
        )
    }

    // MARK: - Scope & Placement Slots

    func testScopeAllCasesAndCodableRoundTrip() throws {
        XCTAssertEqual(WindowSwitcherScope.allCases, [.allWindows, .activeAppWindows])
        for scope in WindowSwitcherScope.allCases {
            let data = try JSONEncoder().encode(scope)
            let decoded = try JSONDecoder().decode(WindowSwitcherScope.self, from: data)
            XCTAssertEqual(decoded, scope)
        }
    }

    func testPlacementSlotMetadataSymbolsActionsAndCodable() throws {
        XCTAssertEqual(WindowSwitcherPlacementSlot.allCases.count, 8)

        let expected: [(WindowSwitcherPlacementSlot, String, String, String, String, WindowSnapAction)] = [
            (.left, "1", "左", "左半屏（连按切比例）", "rectangle.lefthalf.filled", .leftHalf),
            (.right, "2", "右", "右半屏（连按切比例）", "rectangle.righthalf.filled", .rightHalf),
            (.center, "3", "居中", "居中 70%", "rectangle.center.inset.filled", .center70),
            (.top, "4", "上", "上半屏", "rectangle.tophalf.filled", .topHalf),
            (.bottom, "5", "下", "下半屏", "rectangle.bottomhalf.filled", .bottomHalf),
            (.maximize, "F", "最大化", "最大化", "arrow.up.left.and.arrow.down.right", .maximize),
            (.restore, "R", "还原", "恢复原尺寸", "arrow.uturn.backward", .restorePrevious),
            (.nextDisplay, "D", "换屏", "移至下一显示器", "display.2", .nextDisplay)
        ]

        for (slot, keyLabel, shortTitle, title, symbolName, snapAction) in expected {
            XCTAssertEqual(slot.keyLabel, keyLabel)
            XCTAssertEqual(slot.shortTitle, shortTitle)
            XCTAssertEqual(slot.title, title)
            XCTAssertEqual(slot.symbolName, symbolName)
            XCTAssertEqual(slot.snapAction, snapAction)

            // Verify every SF Symbol exists on macOS.
            XCTAssertNotNil(
                NSImage(systemSymbolName: slot.symbolName, accessibilityDescription: nil),
                "Expected valid SF Symbol for \(slot): \(slot.symbolName)"
            )

            let encoded = try JSONEncoder().encode(slot)
            let decoded = try JSONDecoder().decode(WindowSwitcherPlacementSlot.self, from: encoded)
            XCTAssertEqual(decoded, slot)
        }
    }

    // MARK: - Key Command Resolution

    func testKeyCommandNavigationAndSessionControls() {
        for scope in WindowSwitcherScope.allCases {
            // Tab and Grave cycle forward / backward based on Shift.
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 48, charactersIgnoringModifiers: "\t", shiftPressed: false, scope: scope),
                .cycleNext
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 48, charactersIgnoringModifiers: "\t", shiftPressed: true, scope: scope),
                .cyclePrevious
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 50, charactersIgnoringModifiers: "`", shiftPressed: false, scope: scope),
                .cycleNext
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 50, charactersIgnoringModifiers: "~", shiftPressed: true, scope: scope),
                .cyclePrevious
            )

            // Arrow keys.
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 124, charactersIgnoringModifiers: "", shiftPressed: false, scope: scope),
                .cycleNext
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 125, charactersIgnoringModifiers: "", shiftPressed: false, scope: scope),
                .cycleNext
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 123, charactersIgnoringModifiers: "", shiftPressed: false, scope: scope),
                .cyclePrevious
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 126, charactersIgnoringModifiers: "", shiftPressed: false, scope: scope),
                .cyclePrevious
            )

            // Escape & Return / Keypad Enter.
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 53, charactersIgnoringModifiers: "\u{1B}", shiftPressed: false, scope: scope),
                .cancel
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 36, charactersIgnoringModifiers: "\r", shiftPressed: false, scope: scope),
                .confirmSelection
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(keyCode: 76, charactersIgnoringModifiers: "\u{03}", shiftPressed: false, scope: scope),
                .confirmSelection
            )
        }
    }

    func testKeyCommandPlacementAndWindowActionsByCharAndKeyCode() {
        let charAndKeyCodeCases: [(UInt16, String, WindowSwitcherKeyCommand)] = [
            (18, "1", .place(.left)),
            (19, "2", .place(.right)),
            (20, "3", .place(.center)),
            (21, "4", .place(.top)),
            (23, "5", .place(.bottom)),
            (3, "f", .place(.maximize)),
            (15, "r", .place(.restore)),
            (2, "d", .place(.nextDisplay)),
            (13, "w", .closeWindow),
            (46, "m", .toggleMinimize),
            (4, "h", .hideApp),
            (12, "q", .quitApp)
        ]

        for (keyCode, char, expected) in charAndKeyCodeCases {
            // Matching keyCode + lowercase char.
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(
                    keyCode: keyCode,
                    charactersIgnoringModifiers: char,
                    shiftPressed: false,
                    scope: .allWindows
                ),
                expected
            )

            // Uppercase char with unrelated keyCode (e.g., Shift held or non-QWERTY layout / numpad).
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(
                    keyCode: 99,
                    charactersIgnoringModifiers: char.uppercased(),
                    shiftPressed: true,
                    scope: .activeAppWindows
                ),
                expected
            )

            // Hardware keyCode fallback when IME / Option produces non-ASCII or empty string.
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(
                    keyCode: keyCode,
                    charactersIgnoringModifiers: "ƒ",
                    shiftPressed: false,
                    scope: .allWindows
                ),
                expected
            )
            XCTAssertEqual(
                WindowSwitcherKeyCommand.resolve(
                    keyCode: keyCode,
                    charactersIgnoringModifiers: "",
                    shiftPressed: false,
                    scope: .allWindows
                ),
                expected
            )
        }

        // Unrecognized key returns nil.
        XCTAssertNil(
            WindowSwitcherKeyCommand.resolve(
                keyCode: 0,
                charactersIgnoringModifiers: "a",
                shiftPressed: false,
                scope: .allWindows
            )
        )
        XCTAssertNil(
            WindowSwitcherKeyCommand.resolve(
                keyCode: 49,
                charactersIgnoringModifiers: " ",
                shiftPressed: false,
                scope: .allWindows
            )
        )
    }

    // MARK: - SwitcherWindowEntry

    func testSwitcherWindowEntryDisplayTitleAndHashable() {
        let titled = makeEntry(id: 1, appName: "Xcode", title: "  WindowSwitcherModels.swift  ")
        XCTAssertEqual(titled.displayTitle, "WindowSwitcherModels.swift")

        let blankTitle = makeEntry(id: 2, appName: "Safari", title: "   \n\t ")
        XCTAssertEqual(blankTitle.displayTitle, "Safari")

        let emptyTitle = SwitcherWindowEntry(
            id: 3,
            ownerPID: 42,
            bundleIdentifier: "com.apple.Terminal",
            appName: "Terminal"
        )
        XCTAssertEqual(emptyTitle.displayTitle, "Terminal")
        XCTAssertEqual(emptyTitle.frame, .zero)
        XCTAssertFalse(emptyTitle.isMinimized)
        XCTAssertFalse(emptyTitle.isHidden)
        XCTAssertFalse(emptyTitle.isOnOtherSpace)
        XCTAssertNil(emptyTitle.spaceIndex)
        XCTAssertEqual(emptyTitle.screenIndex, 0)
        XCTAssertNil(emptyTitle.assignedSlot)

        let set: Set<SwitcherWindowEntry> = [titled, blankTitle, titled]
        XCTAssertEqual(set.count, 2)
    }

    // MARK: - WindowSwitcherSessionState

    func testSessionBeginEmptySingleAndMultipleEntries() {
        var state = WindowSwitcherSessionState()
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertNil(state.selectedEntry)

        // Empty list stays inactive.
        state.begin(scope: .allWindows, entries: [], reverse: false, displayDelayMs: 0)
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertNil(state.selectedEntry)

        // Single entry selects index 0 (forward & reverse) and obeys displayDelayMs.
        let e1 = makeEntry(id: 1, title: "One")
        state.begin(scope: .activeAppWindows, entries: [e1], reverse: false, displayDelayMs: 120)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.scope, .activeAppWindows)
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertEqual(state.selectedEntry, e1)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertEqual(state.displayDelayMs, 120)

        state.begin(scope: .activeAppWindows, entries: [e1], reverse: true, displayDelayMs: 0)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertTrue(state.isHUDVisible)

        // Multiple entries: forward selects index 1, reverse selects last index.
        let e2 = makeEntry(id: 2, title: "Two")
        let e3 = makeEntry(id: 3, title: "Three")
        state.begin(scope: .allWindows, entries: [e1, e2, e3], reverse: false, displayDelayMs: 100)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertEqual(state.selectedEntry, e2)
        XCTAssertFalse(state.isHUDVisible)

        state.begin(scope: .allWindows, entries: [e1, e2, e3], reverse: true, displayDelayMs: 100)
        XCTAssertEqual(state.selectedIndex, 2)
        XCTAssertEqual(state.selectedEntry, e3)
        XCTAssertFalse(state.isHUDVisible)
    }

    func testSessionStepSelectIndexAndMarkHUDVisible() {
        var state = WindowSwitcherSessionState()

        // No-ops when inactive.
        state.markHUDVisible()
        state.step(delta: 1)
        state.selectIndex(0)
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)

        let entries = [
            makeEntry(id: 10, title: "A"),
            makeEntry(id: 20, title: "B"),
            makeEntry(id: 30, title: "C")
        ]
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 100)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertFalse(state.isHUDVisible)

        // step reveals HUD and wraps forward & backward.
        state.step(delta: 1)
        XCTAssertTrue(state.isHUDVisible)
        XCTAssertEqual(state.selectedIndex, 2)

        state.step(delta: 1)
        XCTAssertEqual(state.selectedIndex, 0)

        state.step(delta: -1)
        XCTAssertEqual(state.selectedIndex, 2)

        state.step(delta: -4)
        XCTAssertEqual(state.selectedIndex, 1)

        // selectIndex validates bounds.
        state.selectIndex(0)
        XCTAssertEqual(state.selectedIndex, 0)
        state.selectIndex(-1)
        XCTAssertEqual(state.selectedIndex, 0)
        state.selectIndex(99)
        XCTAssertEqual(state.selectedIndex, 0)

        // markHUDVisible reveals delayed HUD.
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 150)
        XCTAssertFalse(state.isHUDVisible)
        state.markHUDVisible()
        XCTAssertTrue(state.isHUDVisible)
    }

    func testSessionRecordPlacementKeepsSelectionAndRestoreClearsSlot() {
        var state = WindowSwitcherSessionState()
        let entries = [
            makeEntry(id: 1, title: "Alpha"),
            makeEntry(id: 2, title: "Beta"),
            makeEntry(id: 3, title: "Gamma")
        ]
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 0)
        XCTAssertEqual(state.selectedIndex, 1)

        state.recordPlacement(.left, forWindowID: 2)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertEqual(state.selectedEntry?.assignedSlot, .left)

        // Repeated left / right updates slot while staying on the same card.
        state.recordPlacement(.left, forWindowID: 2)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertEqual(state.selectedEntry?.assignedSlot, .left)

        state.recordPlacement(.right, forWindowID: 2)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertEqual(state.selectedEntry?.assignedSlot, .right)

        // Restore clears assignedSlot to nil.
        state.recordPlacement(.restore, forWindowID: 2)
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertNil(state.selectedEntry?.assignedSlot)

        // Unknown ID is a safe no-op.
        state.recordPlacement(.maximize, forWindowID: 999)
        XCTAssertNil(state.selectedEntry?.assignedSlot)
    }

    func testSessionRemoveWindowAndRemoveApp() {
        var state = WindowSwitcherSessionState()
        let entries = [
            makeEntry(id: 1, pid: 10, title: "App10-A"),
            makeEntry(id: 2, pid: 20, title: "App20-A"),
            makeEntry(id: 3, pid: 10, title: "App10-B"),
            makeEntry(id: 4, pid: 30, title: "App30-A")
        ]
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 0)
        state.selectIndex(3) // App30-A
        XCTAssertEqual(state.selectedEntry?.id, 4)

        // Removing selected last window clamps to new last window.
        state.removeWindow(id: 4)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.entries.map(\.id), [1, 2, 3])
        XCTAssertEqual(state.selectedIndex, 2)
        XCTAssertEqual(state.selectedEntry?.id, 3)

        // Removing an earlier window keeps selection focused on id 3.
        state.removeWindow(id: 1)
        XCTAssertEqual(state.entries.map(\.id), [2, 3])
        XCTAssertEqual(state.selectedIndex, 1)
        XCTAssertEqual(state.selectedEntry?.id, 3)

        // Removing PID 10 leaves only PID 20 (id 2), clamped to index 0.
        state.removeApp(pid: 10)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.entries.map(\.id), [2])
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertEqual(state.selectedEntry?.id, 2)

        // Removing last remaining app ends the session cleanly.
        state.removeApp(pid: 20)
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertNil(state.selectedEntry)
    }

    func testSessionSetMinimizedSetHiddenCommitAndCancel() {
        var state = WindowSwitcherSessionState()
        let entries = [
            makeEntry(id: 1, pid: 10, title: "W1"),
            makeEntry(id: 2, pid: 10, title: "W2"),
            makeEntry(id: 3, pid: 20, title: "W3")
        ]
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 0)
        state.recordPlacement(.center, forWindowID: 2)

        state.setMinimized(true, forWindowID: 2)
        XCTAssertTrue(state.entries[1].isMinimized)
        XCTAssertEqual(state.entries[1].assignedSlot, .center)
        XCTAssertFalse(state.entries[0].isMinimized)

        state.setHidden(true, forPID: 10)
        XCTAssertTrue(state.entries[0].isHidden)
        XCTAssertTrue(state.entries[1].isHidden)
        XCTAssertEqual(state.entries[1].assignedSlot, .center)
        XCTAssertFalse(state.entries[2].isHidden)

        state.setHidden(false, forPID: 10)
        XCTAssertFalse(state.entries[0].isHidden)
        XCTAssertFalse(state.entries[1].isHidden)

        // Commit returns selected entry and resets state.
        let committed = state.commitSelection()
        XCTAssertEqual(committed?.id, 2)
        XCTAssertTrue(committed?.isMinimized == true)
        XCTAssertEqual(committed?.assignedSlot, .center)
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertNil(state.selectedEntry)
        XCTAssertNil(state.commitSelection())

        // Cancel resets active session without returning anything.
        state.begin(scope: .allWindows, entries: entries, reverse: false, displayDelayMs: 0)
        XCTAssertTrue(state.isActive)
        state.cancel()
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.isHUDVisible)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertNil(state.selectedEntry)
    }

    // MARK: - WindowMRUTracker

    func testMRUTrackerRecordFocusCapacityAndPrune() {
        var tracker = WindowMRUTracker(maxCapacity: 3)
        tracker.recordFocus(windowID: 1)
        tracker.recordFocus(windowID: 2)
        tracker.recordFocus(windowID: 3)
        XCTAssertEqual(tracker.orderedWindowIDs, [3, 2, 1])

        // Re-focusing an existing window promotes it to index 0 without duplication.
        tracker.recordFocus(windowID: 1)
        XCTAssertEqual(tracker.orderedWindowIDs, [1, 3, 2])

        // Exceeding maxCapacity evicts oldest entry (2).
        tracker.recordFocus(windowID: 4)
        XCTAssertEqual(tracker.orderedWindowIDs, [4, 1, 3])

        // Prune drops closed windows while preserving order.
        tracker.prune(keeping: [3, 4, 99])
        XCTAssertEqual(tracker.orderedWindowIDs, [4, 3])
    }

    func testMRUTrackerSortOrderForMRUVisibleAndMinimizedHiddenWindows() {
        var tracker = WindowMRUTracker(maxCapacity: 16)
        // Focus history: 300 (minimized) was focused, then 100 (visible) is most recent.
        tracker.recordFocus(windowID: 300)
        tracker.recordFocus(windowID: 100)

        let entries = [
            makeEntry(id: 200, title: "Unseen Minimized 1", isMinimized: true),
            makeEntry(id: 400, title: "Unseen Visible 1"),
            makeEntry(id: 300, title: "MRU Minimized", isMinimized: true),
            makeEntry(id: 500, title: "Unseen Hidden", isHidden: true),
            makeEntry(id: 600, title: "Unseen Visible 2"),
            makeEntry(id: 100, title: "MRU Most Recent")
        ]

        let sorted = tracker.sort(entries)
        XCTAssertEqual(
            sorted.map(\.id),
            [
                100, // MRU rank 0
                300, // MRU rank 1 (minimized but tracked in MRU)
                400, // Unseen visible #1 (WindowServer Z-order preserved)
                600, // Unseen visible #2
                200, // Unseen minimized #1 (after visible unseen, Z-order preserved)
                500  // Unseen hidden #2
            ]
        )
    }

    // MARK: - CapiPreferences Window Switcher Settings

    func testCapiPreferencesWindowSwitcherDefaultsClampingAndRoundTrip() throws {
        let defaults = CapiPreferences.default
        XCTAssertTrue(defaults.windowSwitcherEnabled)
        XCTAssertTrue(defaults.windowSwitcherSameAppBacktickEnabled)
        XCTAssertFalse(defaults.windowSwitcherTakesOverCmdTab)
        XCTAssertEqual(defaults.windowSwitcherDisplayDelayMs, 0)

        // Clamping helper & initializer bounds (0...400).
        XCTAssertEqual(CapiPreferences.clampWindowSwitcherDisplayDelayMs(-50), 0)
        XCTAssertEqual(CapiPreferences.clampWindowSwitcherDisplayDelayMs(0), 0)
        XCTAssertEqual(CapiPreferences.clampWindowSwitcherDisplayDelayMs(250), 250)
        XCTAssertEqual(CapiPreferences.clampWindowSwitcherDisplayDelayMs(400), 400)
        XCTAssertEqual(CapiPreferences.clampWindowSwitcherDisplayDelayMs(999), 400)

        let custom = CapiPreferences(
            windowSwitcherEnabled: false,
            windowSwitcherSameAppBacktickEnabled: false,
            windowSwitcherTakesOverCmdTab: true,
            windowSwitcherDisplayDelayMs: 999
        )
        XCTAssertFalse(custom.windowSwitcherEnabled)
        XCTAssertFalse(custom.windowSwitcherSameAppBacktickEnabled)
        XCTAssertTrue(custom.windowSwitcherTakesOverCmdTab)
        XCTAssertEqual(custom.windowSwitcherDisplayDelayMs, 400)

        let negativeDelay = CapiPreferences(windowSwitcherDisplayDelayMs: -25)
        XCTAssertEqual(negativeDelay.windowSwitcherDisplayDelayMs, 0)

        // Codable roundtrip.
        let encoded = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(CapiPreferences.self, from: encoded)
        XCTAssertEqual(decoded, custom)

        // PreferencesStore roundtrip.
        let suiteName = "com.kooro.tests.windowSwitcher.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(userDefaults: userDefaults)
        store.save(custom)
        XCTAssertEqual(store.load(), custom)
    }

    func testCapiPreferencesLegacyJSONDecodingAndOutOfRangeDelayClamping() throws {
        // Legacy JSON missing all 4 windowSwitcher* fields must decode cleanly with defaults.
        let legacyJSON = """
        {
          "themeMode": "darkInk",
          "materialStyle": "liquidGlass",
          "autoPasteOnReturn": false
        }
        """
        let decodedLegacy = try JSONDecoder().decode(CapiPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.themeMode, .darkInk)
        XCTAssertFalse(decodedLegacy.autoPasteOnReturn)
        XCTAssertTrue(decodedLegacy.windowSwitcherEnabled)
        XCTAssertTrue(decodedLegacy.windowSwitcherSameAppBacktickEnabled)
        XCTAssertFalse(decodedLegacy.windowSwitcherTakesOverCmdTab)
        XCTAssertEqual(decodedLegacy.windowSwitcherDisplayDelayMs, 0)

        // Out-of-range delay values in persisted JSON are clamped on decode.
        let highDelayJSON = """
        {
          "windowSwitcherDisplayDelayMs": 1200
        }
        """
        let decodedHigh = try JSONDecoder().decode(CapiPreferences.self, from: Data(highDelayJSON.utf8))
        XCTAssertEqual(decodedHigh.windowSwitcherDisplayDelayMs, 400)

        let negativeDelayJSON = """
        {
          "windowSwitcherDisplayDelayMs": -10
        }
        """
        let decodedLow = try JSONDecoder().decode(CapiPreferences.self, from: Data(negativeDelayJSON.utf8))
        XCTAssertEqual(decodedLow.windowSwitcherDisplayDelayMs, 0)
    }

    // MARK: - AltTab-Parity Window Admission, Phantom Filtering & Aspect-Ratio Layout

    func testWindowAdmissionRejectsElectronOffscreenPhantomLikeArckyHelper() {
        // Reproduces real live observation on `arcky`:
        // wid=104075: visible real window (2782x1410, onScreen=true, axPresent=true) -> ADMITTED
        let realArcky = WindowAdmissionCandidate(
            windowID: 104075,
            parentWindowID: 0,
            level: 0,
            alpha: 1.0,
            frame: CGRect(x: 0, y: 30, width: 2782, height: 1410),
            isOrderedIn: true,
            isOnScreen: true,
            axTrusted: true,
            axPresent: true,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            axIsMain: true,
            title: "Kooro — arcky",
            spaceIDs: [1],
            visibleSpaceIDs: [1],
            totalSpaceCount: 1,
            spaceIndexByID: [1: 1]
        )
        let realResult = WindowAdmissionPolicy.evaluate(realArcky)
        XCTAssertTrue(realResult.admitted)
        XCTAssertFalse(realResult.isOnOtherSpace)
        XCTAssertNil(realResult.spaceIndex)

        // wid=104077: offscreen Electron helper (500x500, onScreen=false, orderedIn=false, axPresent=false, title="") -> REJECTED
        let phantomHelper = WindowAdmissionCandidate(
            windowID: 104077,
            parentWindowID: 0,
            level: 0,
            alpha: 1.0,
            frame: CGRect(x: 0, y: 940, width: 500, height: 500),
            isOrderedIn: false,
            isOnScreen: false,
            axTrusted: true,
            axPresent: false,
            axRole: nil,
            axSubrole: nil,
            axIsMain: false,
            title: "",
            spaceIDs: [],
            visibleSpaceIDs: [1],
            totalSpaceCount: 1,
            spaceIndexByID: [1: 1]
        )
        let phantomResult = WindowAdmissionPolicy.evaluate(phantomHelper)
        XCTAssertFalse(phantomResult.admitted, "Offscreen Electron helper window must never leak into switcher")
        XCTAssertFalse(phantomResult.isOnOtherSpace)

        // Even if AX somehow lists an ordered-out show:false window on a single Space -> REJECTED as orderedOutPhantom
        let orderedOutAXPhantom = WindowAdmissionCandidate(
            windowID: 104078,
            parentWindowID: 0,
            level: 0,
            alpha: 1.0,
            frame: CGRect(x: 0, y: 940, width: 500, height: 500),
            isOrderedIn: false,
            isOnScreen: false,
            isMinimized: false,
            isAppHidden: false,
            axTrusted: true,
            axPresent: true,
            axRole: "AXWindow",
            axSubrole: "AXStandardWindow",
            axIsMain: false,
            title: "",
            spaceIDs: [1],
            visibleSpaceIDs: [1],
            totalSpaceCount: 1,
            spaceIndexByID: [1: 1]
        )
        XCTAssertFalse(WindowAdmissionPolicy.evaluate(orderedOutAXPhantom).admitted)
    }

    func testWindowAdmissionRejectsSheetsAlphaZeroAndFloatingAuxiliariesAndAdmitsRealOtherSpace() {
        // Attached sheet (parentWindowID != 0) -> rejected
        let sheet = WindowAdmissionCandidate(
            windowID: 201,
            parentWindowID: 100,
            frame: CGRect(x: 0, y: 0, width: 420, height: 260),
            isOrderedIn: true,
            isOnScreen: true,
            axPresent: true
        )
        XCTAssertFalse(WindowAdmissionPolicy.evaluate(sheet).admitted)

        // Alpha-0 overlay (Outlook reminder phantom) -> rejected even if AX says AXStandardWindow
        let alphaZero = WindowAdmissionCandidate(
            windowID: 202,
            alpha: 0.0,
            frame: CGRect(x: 0, y: 0, width: 420, height: 260),
            isOrderedIn: true,
            isOnScreen: true,
            axPresent: true
        )
        XCTAssertFalse(WindowAdmissionPolicy.evaluate(alphaZero).admitted)

        // Floating auxiliary palette -> rejected
        let palette = WindowAdmissionCandidate(
            windowID: 203,
            frame: CGRect(x: 0, y: 0, width: 260, height: 420),
            isOrderedIn: true,
            isOnScreen: true,
            axPresent: true,
            axSubrole: "AXFloatingWindow"
        )
        XCTAssertFalse(WindowAdmissionPolicy.evaluate(palette).admitted)

        // Genuine minimized window -> admitted, not marked other-space
        let minimized = WindowAdmissionCandidate(
            windowID: 204,
            frame: CGRect(x: 0, y: 0, width: 900, height: 600),
            isOrderedIn: false,
            isOnScreen: false,
            isMinimized: true,
            axPresent: true,
            title: "Draft.md"
        )
        let minResult = WindowAdmissionPolicy.evaluate(minimized)
        XCTAssertTrue(minResult.admitted)
        XCTAssertFalse(minResult.isOnOtherSpace)

        // Genuine titled window on Space 2 (when 2 Spaces exist) -> admitted with spaceIndex = 2
        let otherSpace = WindowAdmissionCandidate(
            windowID: 205,
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            isOrderedIn: false,
            isOnScreen: false,
            axTrusted: true,
            axPresent: false,
            title: "Xcode — Kooro",
            spaceIDs: [42],
            visibleSpaceIDs: [10],
            totalSpaceCount: 2,
            spaceIndexByID: [10: 1, 42: 2]
        )
        let otherResult = WindowAdmissionPolicy.evaluate(otherSpace)
        XCTAssertTrue(otherResult.admitted)
        XCTAssertTrue(otherResult.isOnOtherSpace)
        XCTAssertEqual(otherResult.spaceIndex, 2)
    }

    func testWindowTitleNormalizerFlattensMultiLineTitles() {
        XCTAssertEqual(WindowTitleNormalizer.singleLine("  First line\n   Second line\r\nThird  "), "First line Second line Third")
        XCTAssertEqual(WindowTitleNormalizer.singleLine("Plain Title"), "Plain Title")
        XCTAssertEqual(WindowTitleNormalizer.singleLine("   \n\t  "), "")
    }

    func testAspectRatioTileLayoutPreservesProportionsAndFitsTightly() {
        let wideWindow = makeEntry(id: 1, title: "Wide", frame: CGRect(x: 0, y: 0, width: 2782, height: 1410))
        let portraitWindow = makeEntry(id: 2, title: "Portrait", frame: CGRect(x: 0, y: 0, width: 520, height: 860))

        let wideThumb = WindowSwitcherTileLayout.thumbnailSize(for: wideWindow.frame)
        let portraitThumb = WindowSwitcherTileLayout.thumbnailSize(for: portraitWindow.frame)

        // Wide window gets generous AltTab width (~316pt) without collapsing to a tiny 196x102 box.
        XCTAssertEqual(wideThumb.width, WindowSwitcherTileLayout.maxThumbnailWidth)
        XCTAssertGreaterThan(wideThumb.width, wideThumb.height)

        // Portrait window keeps tall vertical proportions instead of being stretched horizontally.
        XCTAssertGreaterThan(portraitThumb.height, portraitThumb.width)
        XCTAssertEqual(portraitThumb.height, WindowSwitcherTileLayout.maxThumbnailHeight)

        // 2 tiles fit in 1 centered row with tight panel width (zero giant dead margin).
        let layout = WindowSwitcherTileLayout.compute(entries: [wideWindow, portraitWindow], maxScreenWidth: 1728)
        XCTAssertEqual(layout.rows.count, 1)
        XCTAssertEqual(layout.rows[0], [0, 1])
        XCTAssertLessThan(layout.contentSize.width, 700)
        XCTAssertGreaterThan(layout.contentSize.height, 220)
    }
}
