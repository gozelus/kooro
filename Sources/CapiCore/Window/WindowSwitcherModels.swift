import CoreGraphics
import Foundation

/// Scope of windows presented by the Kooro keyboard-first Window Switcher.
public enum WindowSwitcherScope: String, CaseIterable, Codable, Hashable, Sendable {
    case allWindows
    case activeAppWindows
}

/// Quick placement slots reachable directly while the Window Switcher HUD is active.
public enum WindowSwitcherPlacementSlot: String, CaseIterable, Codable, Hashable, Sendable {
    case left
    case right
    case center
    case top
    case bottom
    case maximize
    case restore
    case nextDisplay

    public var keyLabel: String {
        switch self {
        case .left:
            return "1"
        case .right:
            return "2"
        case .center:
            return "3"
        case .top:
            return "4"
        case .bottom:
            return "5"
        case .maximize:
            return "F"
        case .restore:
            return "R"
        case .nextDisplay:
            return "D"
        }
    }

    public var shortTitle: String {
        switch self {
        case .left:
            return "左"
        case .right:
            return "右"
        case .center:
            return "居中"
        case .top:
            return "上"
        case .bottom:
            return "下"
        case .maximize:
            return "最大化"
        case .restore:
            return "还原"
        case .nextDisplay:
            return "换屏"
        }
    }

    public var title: String {
        switch self {
        case .left:
            return "左半屏（连按切比例）"
        case .right:
            return "右半屏（连按切比例）"
        case .center:
            return "居中 70%"
        case .top:
            return "上半屏"
        case .bottom:
            return "下半屏"
        case .maximize:
            return "最大化"
        case .restore:
            return "恢复原尺寸"
        case .nextDisplay:
            return "移至下一显示器"
        }
    }

    public var symbolName: String {
        switch self {
        case .left:
            return "rectangle.lefthalf.filled"
        case .right:
            return "rectangle.righthalf.filled"
        case .center:
            return "rectangle.center.inset.filled"
        case .top:
            return "rectangle.tophalf.filled"
        case .bottom:
            return "rectangle.bottomhalf.filled"
        case .maximize:
            return "arrow.up.left.and.arrow.down.right"
        case .restore:
            return "arrow.uturn.backward"
        case .nextDisplay:
            return "display.2"
        }
    }

    public var snapAction: WindowSnapAction {
        switch self {
        case .left:
            return .leftHalf
        case .right:
            return .rightHalf
        case .center:
            return .center70
        case .top:
            return .topHalf
        case .bottom:
            return .bottomHalf
        case .maximize:
            return .maximize
        case .restore:
            return .restorePrevious
        case .nextDisplay:
            return .nextDisplay
        }
    }
}

/// Logical keyboard commands handled while a Window Switcher session is active.
public enum WindowSwitcherKeyCommand: Equatable, Hashable, Sendable {
    case cycleNext
    case cyclePrevious
    case confirmSelection
    case cancel
    case place(WindowSwitcherPlacementSlot)
    case closeWindow
    case toggleMinimize
    case hideApp
    case quitApp

    /// Resolves a macOS hardware key event into a `WindowSwitcherKeyCommand`.
    public static func resolve(
        keyCode: UInt16,
        charactersIgnoringModifiers: String,
        shiftPressed: Bool,
        scope: WindowSwitcherScope
    ) -> WindowSwitcherKeyCommand? {
        _ = scope

        // 1. Navigation & session control keys (authoritative by hardware keyCode).
        switch keyCode {
        case 48, 50, 10: // kVK_Tab, kVK_ANSI_Grave, kVK_ISO_Section
            return shiftPressed ? .cyclePrevious : .cycleNext
        case 124, 125: // kVK_RightArrow, kVK_DownArrow
            return .cycleNext
        case 123, 126: // kVK_LeftArrow, kVK_UpArrow
            return .cyclePrevious
        case 53: // kVK_Escape
            return .cancel
        case 36, 76: // kVK_Return, kVK_ANSI_KeypadEnter
            return .confirmSelection
        default:
            break
        }

        // 2. Character-based resolution for digits & letter actions (supports alternative keyboard layouts & numpad).
        switch charactersIgnoringModifiers.lowercased() {
        case "1":
            return .place(.left)
        case "2":
            return .place(.right)
        case "3":
            return .place(.center)
        case "4":
            return .place(.top)
        case "5":
            return .place(.bottom)
        case "f":
            return .place(.maximize)
        case "r":
            return .place(.restore)
        case "d":
            return .place(.nextDisplay)
        case "w":
            return .closeWindow
        case "m":
            return .toggleMinimize
        case "h":
            return .hideApp
        case "q":
            return .quitApp
        default:
            break
        }

        // 3. ANSI hardware keyCode fallback (works even when non-Latin IME or Option-shifted characters are active).
        switch keyCode {
        case 18:
            return .place(.left)
        case 19:
            return .place(.right)
        case 20:
            return .place(.center)
        case 21:
            return .place(.top)
        case 23:
            return .place(.bottom)
        case 3:
            return .place(.maximize)
        case 15:
            return .place(.restore)
        case 2:
            return .place(.nextDisplay)
        case 13:
            return .closeWindow
        case 46:
            return .toggleMinimize
        case 4:
            return .hideApp
        case 12:
            return .quitApp
        default:
            return nil
        }
    }
}

/// Snapshot metadata for a single window card shown in the Window Switcher.
public struct SwitcherWindowEntry: Identifiable, Equatable, Hashable, Sendable {
    public let id: UInt32
    public let ownerPID: Int32
    public let bundleIdentifier: String
    public let appName: String
    public let title: String
    public let frame: CGRect
    public let isMinimized: Bool
    public let isHidden: Bool
    public let isOnOtherSpace: Bool
    public let spaceIndex: Int?
    public let screenIndex: Int
    public var assignedSlot: WindowSwitcherPlacementSlot?

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }

    public init(
        id: UInt32,
        ownerPID: Int32,
        bundleIdentifier: String,
        appName: String,
        title: String = "",
        frame: CGRect = .zero,
        isMinimized: Bool = false,
        isHidden: Bool = false,
        isOnOtherSpace: Bool = false,
        spaceIndex: Int? = nil,
        screenIndex: Int = 0,
        assignedSlot: WindowSwitcherPlacementSlot? = nil
    ) {
        self.id = id
        self.ownerPID = ownerPID
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.title = title
        self.frame = frame
        self.isMinimized = isMinimized
        self.isHidden = isHidden
        self.isOnOtherSpace = isOnOtherSpace
        self.spaceIndex = spaceIndex
        self.screenIndex = screenIndex
        self.assignedSlot = assignedSlot
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(ownerPID)
        hasher.combine(bundleIdentifier)
        hasher.combine(appName)
        hasher.combine(title)
        hasher.combine(frame.origin.x)
        hasher.combine(frame.origin.y)
        hasher.combine(frame.size.width)
        hasher.combine(frame.size.height)
        hasher.combine(isMinimized)
        hasher.combine(isHidden)
        hasher.combine(isOnOtherSpace)
        hasher.combine(spaceIndex)
        hasher.combine(screenIndex)
        hasher.combine(assignedSlot)
    }

    fileprivate func updating(isMinimized: Bool? = nil, isHidden: Bool? = nil) -> SwitcherWindowEntry {
        SwitcherWindowEntry(
            id: id,
            ownerPID: ownerPID,
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            title: title,
            frame: frame,
            isMinimized: isMinimized ?? self.isMinimized,
            isHidden: isHidden ?? self.isHidden,
            isOnOtherSpace: isOnOtherSpace,
            spaceIndex: spaceIndex,
            screenIndex: screenIndex,
            assignedSlot: assignedSlot
        )
    }
}

/// Pure, deterministic state machine governing a single Window Switcher session.
public struct WindowSwitcherSessionState: Equatable, Sendable {
    public private(set) var isActive: Bool = false
    public private(set) var isHUDVisible: Bool = false
    public private(set) var scope: WindowSwitcherScope = .allWindows
    public private(set) var entries: [SwitcherWindowEntry] = []
    public private(set) var selectedIndex: Int = 0
    public private(set) var displayDelayMs: Int = 0

    public init() {}

    public var selectedEntry: SwitcherWindowEntry? {
        guard isActive, entries.indices.contains(selectedIndex) else {
            return nil
        }
        return entries[selectedIndex]
    }

    /// Starts a new switcher session. If `entries` is empty, the session remains inactive.
    public mutating func begin(
        scope: WindowSwitcherScope,
        entries: [SwitcherWindowEntry],
        reverse: Bool = false,
        displayDelayMs: Int = 0
    ) {
        self.scope = scope
        self.displayDelayMs = max(0, displayDelayMs)

        guard !entries.isEmpty else {
            self.isActive = false
            self.isHUDVisible = false
            self.entries = []
            self.selectedIndex = 0
            return
        }

        self.entries = entries
        self.isActive = true
        if entries.count >= 2 {
            self.selectedIndex = reverse ? (entries.count - 1) : 1
        } else {
            self.selectedIndex = 0
        }
        self.isHUDVisible = (displayDelayMs <= 0)
    }

    /// Advances selection by `delta` with wrap-around and reveals the HUD.
    public mutating func step(delta: Int) {
        guard isActive, !entries.isEmpty else { return }
        let count = entries.count
        selectedIndex = ((selectedIndex + delta) % count + count) % count
        isHUDVisible = true
    }

    /// Selects a specific entry index if valid.
    public mutating func selectIndex(_ index: Int) {
        guard isActive, entries.indices.contains(index) else { return }
        selectedIndex = index
    }

    /// Marks the HUD visible (for example when the initial display delay elapses).
    public mutating func markHUDVisible() {
        guard isActive else { return }
        isHUDVisible = true
    }

    /// Records a placement slot applied to a window while keeping `selectedIndex` unchanged
    /// so repeated `1` / `2` presses cycle ratios cleanly on the current card.
    public mutating func recordPlacement(_ slot: WindowSwitcherPlacementSlot, forWindowID id: UInt32) {
        guard isActive, let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].assignedSlot = (slot == .restore) ? nil : slot
    }

    /// Removes a closed window, clamping `selectedIndex` and ending the session if no windows remain.
    public mutating func removeWindow(id: UInt32) {
        guard isActive else { return }
        let removedBeforeSelection = entries.enumerated().reduce(into: 0) { count, item in
            if item.offset < selectedIndex && item.element.id == id {
                count += 1
            }
        }
        entries.removeAll { $0.id == id }
        reconcileSelectionAfterRemoval(removedBeforeSelection: removedBeforeSelection)
    }

    /// Removes all windows belonging to a quit application, clamping `selectedIndex` and ending the session if empty.
    public mutating func removeApp(pid: Int32) {
        guard isActive else { return }
        let removedBeforeSelection = entries.enumerated().reduce(into: 0) { count, item in
            if item.offset < selectedIndex && item.element.ownerPID == pid {
                count += 1
            }
        }
        entries.removeAll { $0.ownerPID == pid }
        reconcileSelectionAfterRemoval(removedBeforeSelection: removedBeforeSelection)
    }

    /// Updates the minimized state of a single window entry.
    public mutating func setMinimized(_ minimized: Bool, forWindowID id: UInt32) {
        guard isActive else { return }
        for index in entries.indices where entries[index].id == id {
            entries[index] = entries[index].updating(isMinimized: minimized)
        }
    }

    /// Updates the hidden state of all window entries belonging to `pid`.
    public mutating func setHidden(_ hidden: Bool, forPID pid: Int32) {
        guard isActive else { return }
        for index in entries.indices where entries[index].ownerPID == pid {
            entries[index] = entries[index].updating(isHidden: hidden)
        }
    }

    /// Commits the current selection, resets session state, and returns the chosen window entry.
    public mutating func commitSelection() -> SwitcherWindowEntry? {
        let chosen = selectedEntry
        isActive = false
        isHUDVisible = false
        entries = []
        selectedIndex = 0
        return chosen
    }

    /// Cancels the active session and clears all transient state.
    public mutating func cancel() {
        isActive = false
        isHUDVisible = false
        entries = []
        selectedIndex = 0
    }

    private mutating func reconcileSelectionAfterRemoval(removedBeforeSelection: Int) {
        guard !entries.isEmpty else {
            isActive = false
            isHUDVisible = false
            selectedIndex = 0
            return
        }
        let adjusted = max(0, selectedIndex - removedBeforeSelection)
        selectedIndex = min(adjusted, entries.count - 1)
    }
}

/// Bounded MRU (most-recently-used) focus history tracker for deterministic Window Switcher ordering.
public struct WindowMRUTracker: Equatable, Sendable {
    public let maxCapacity: Int
    public private(set) var orderedWindowIDs: [UInt32] = []

    public init(maxCapacity: Int = 128) {
        self.maxCapacity = max(1, maxCapacity)
    }

    /// Promotes `windowID` to the most-recently-focused position, enforcing `maxCapacity`.
    public mutating func recordFocus(windowID: UInt32) {
        orderedWindowIDs.removeAll { $0 == windowID }
        orderedWindowIDs.insert(windowID, at: 0)
        if orderedWindowIDs.count > maxCapacity {
            orderedWindowIDs.removeLast(orderedWindowIDs.count - maxCapacity)
        }
    }

    /// Discards tracked window IDs that are no longer present in `validIDs`.
    public mutating func prune(keeping validIDs: Set<UInt32>) {
        orderedWindowIDs.removeAll { !validIDs.contains($0) }
    }

    /// Sorts `entries` with tracked MRU entries first in MRU order, followed by unseen visible
    /// windows in original WindowServer Z-order, and finally unseen minimized/hidden windows
    /// in original Z-order.
    public func sort(_ entries: [SwitcherWindowEntry]) -> [SwitcherWindowEntry] {
        var rankByID: [UInt32: Int] = [:]
        rankByID.reserveCapacity(orderedWindowIDs.count)
        for (rank, id) in orderedWindowIDs.enumerated() {
            rankByID[id] = rank
        }

        let indexed = entries.enumerated().map { (originalIndex: $0.offset, entry: $0.element) }
        return indexed.sorted { lhs, rhs in
            let lhsKey = sortKey(for: lhs.entry, originalIndex: lhs.originalIndex, rankByID: rankByID)
            let rhsKey = sortKey(for: rhs.entry, originalIndex: rhs.originalIndex, rankByID: rankByID)
            return lhsKey < rhsKey
        }.map(\.entry)
    }

    private func sortKey(
        for entry: SwitcherWindowEntry,
        originalIndex: Int,
        rankByID: [UInt32: Int]
    ) -> (Int, Int, Int) {
        if let mruRank = rankByID[entry.id] {
            return (0, mruRank, originalIndex)
        }
        let isDemoted = entry.isMinimized || entry.isHidden
        return (isDemoted ? 2 : 1, originalIndex, originalIndex)
    }
}

// MARK: - AltTab-Parity Title Normalization, Window Admission & Aspect-Ratio Tile Layout

/// Flattens multi-line window titles (e.g. Telegram/Warp) into a single clean display line,
/// matching AltTab's `WindowTitle.singleLine`.
public enum WindowTitleNormalizer {
    public static func singleLine(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard trimmed.unicodeScalars.contains(where: isLineBreak) else { return trimmed }
        var out = String.UnicodeScalarView()
        out.reserveCapacity(trimmed.unicodeScalars.count)
        var pendingSeparator = false
        for scalar in trimmed.unicodeScalars {
            if isLineBreak(scalar) {
                while let last = out.last, last == " " || last == "\t" {
                    out.removeLast()
                }
                pendingSeparator = !out.isEmpty
                continue
            }
            if pendingSeparator {
                if scalar == " " || scalar == "\t" { continue }
                out.append(" ")
                pendingSeparator = false
            }
            out.append(scalar)
        }
        return String(out)
    }

    private static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A...0x0D, 0x85, 0x2028, 0x2029:
            return true
        default:
            return false
        }
    }
}

/// Pure WindowServer + Accessibility facts describing a candidate window for AltTab-grade
/// admission and phantom filtering (eliminates Electron `orderOut:` / `show:false` helpers,
/// alpha=0 overlays, attached sheets, and false `"其他桌面"` tags).
public struct WindowAdmissionCandidate: Equatable, Sendable {
    public let windowID: UInt32
    public let parentWindowID: UInt32
    public let level: Int32
    public let alpha: Double
    public let frame: CGRect
    public let isOrderedIn: Bool
    public let isOnScreen: Bool
    public let isMinimized: Bool
    public let isAppHidden: Bool
    public let isFullscreen: Bool
    public let axTrusted: Bool
    public let axPresent: Bool
    public let axRole: String?
    public let axSubrole: String?
    public let axIsMain: Bool
    public let title: String
    public let spaceIDs: [UInt64]
    public let visibleSpaceIDs: Set<UInt64>
    public let totalSpaceCount: Int
    public let spaceIndexByID: [UInt64: Int]

    public init(
        windowID: UInt32,
        parentWindowID: UInt32 = 0,
        level: Int32 = 0,
        alpha: Double = 1.0,
        frame: CGRect,
        isOrderedIn: Bool,
        isOnScreen: Bool,
        isMinimized: Bool = false,
        isAppHidden: Bool = false,
        isFullscreen: Bool = false,
        axTrusted: Bool = true,
        axPresent: Bool,
        axRole: String? = "AXWindow",
        axSubrole: String? = "AXStandardWindow",
        axIsMain: Bool = false,
        title: String = "",
        spaceIDs: [UInt64] = [],
        visibleSpaceIDs: Set<UInt64> = [],
        totalSpaceCount: Int = 1,
        spaceIndexByID: [UInt64: Int] = [:]
    ) {
        self.windowID = windowID
        self.parentWindowID = parentWindowID
        self.level = level
        self.alpha = alpha
        self.frame = frame
        self.isOrderedIn = isOrderedIn
        self.isOnScreen = isOnScreen
        self.isMinimized = isMinimized
        self.isAppHidden = isAppHidden
        self.isFullscreen = isFullscreen
        self.axTrusted = axTrusted
        self.axPresent = axPresent
        self.axRole = axRole
        self.axSubrole = axSubrole
        self.axIsMain = axIsMain
        self.title = title
        self.spaceIDs = spaceIDs
        self.visibleSpaceIDs = visibleSpaceIDs
        self.totalSpaceCount = totalSpaceCount
        self.spaceIndexByID = spaceIndexByID
    }
}

public struct WindowAdmissionResult: Equatable, Sendable {
    public let admitted: Bool
    public let isOnOtherSpace: Bool
    public let spaceIndex: Int?
    public let reason: String

    public init(admitted: Bool, isOnOtherSpace: Bool = false, spaceIndex: Int? = nil, reason: String) {
        self.admitted = admitted
        self.isOnOtherSpace = isOnOtherSpace
        self.spaceIndex = spaceIndex
        self.reason = reason
    }
}

/// Pure AltTab-modeled window admission & phantom detector (`WindowAdmissionResolver` + `PhantomWindowDetector`).
public enum WindowAdmissionPolicy {
    public static let minimumWidth: CGFloat = 100
    public static let minimumHeight: CGFloat = 50

    public static func evaluate(_ c: WindowAdmissionCandidate) -> WindowAdmissionResult {
        guard c.windowID != 0 else {
            return WindowAdmissionResult(admitted: false, reason: "invalidWindowID")
        }
        // Attached sheets, popovers, and child windows are never standalone switch destinations.
        guard c.parentWindowID == 0 else {
            return WindowAdmissionResult(admitted: false, reason: "attachedChildSurface")
        }
        // Alpha-0 overlays (e.g. Outlook reminders, invisible Electron backdrops) are phantoms.
        guard c.alpha > 0.01 else {
            return WindowAdmissionResult(admitted: false, reason: "alphaZeroPhantom")
        }
        // Desktop-layer replacements (< 0) are never switch targets.
        guard c.level >= 0 else {
            return WindowAdmissionResult(admitted: false, reason: "belowNormalLevel")
        }
        // Above normal window level (> 0) is only admissible for fullscreen or AX-confirmed main windows.
        if c.level > 0 && !(c.isFullscreen || (c.axPresent && c.axIsMain)) {
            return WindowAdmissionResult(admitted: false, reason: "aboveNormalAuxiliary")
        }
        // Reject undersized toolbars / titlebar strips / invisible 1px anchors.
        guard c.frame.width >= minimumWidth, c.frame.height >= minimumHeight else {
            return WindowAdmissionResult(admitted: false, reason: "undersizedSurface")
        }

        // Auxiliary AX subroles (floating inspector palettes, system dialogs) are never switch targets.
        if let subrole = c.axSubrole,
           subrole == "AXFloatingWindow" || subrole == "AXSystemDialog"
        {
            return WindowAdmissionResult(admitted: false, reason: "auxiliarySubrole")
        }

        let hasTitle = !c.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasValidOtherSpace = c.totalSpaceCount > 1
            && !c.visibleSpaceIDs.isEmpty
            && !c.spaceIDs.isEmpty
            && c.spaceIDs.allSatisfy { !c.visibleSpaceIDs.contains($0) }

        // Phantom filter (AltTab `PhantomWindowDetector`):
        // An ordered-out window that is NOT minimized, NOT app-hidden, NOT on screen, and NOT
        // genuinely parked on another Space is an `orderOut:` / `show:false` helper window.
        let isLegitimatelyOffScreen = c.isMinimized || c.isAppHidden || hasValidOtherSpace
        if !c.isOrderedIn && !c.isOnScreen && !isLegitimatelyOffScreen {
            return WindowAdmissionResult(admitted: false, reason: "orderedOutPhantom")
        }

        // Semantic AX admission (AltTab `WindowAdmissionResolver`).
        if c.axTrusted {
            if c.axPresent {
                let role = c.axRole ?? ""
                let subrole = c.axSubrole ?? ""
                let isWindowRole = role.isEmpty || role == "AXWindow"
                let admittedByAX: Bool = {
                    if isWindowRole && c.axIsMain { return true }
                    if subrole == "AXStandardWindow" { return true }
                    if subrole == "AXDialog" { return hasTitle }
                    if isWindowRole && (subrole.isEmpty || hasTitle) {
                        return hasTitle || c.isOrderedIn || c.isOnScreen || c.isMinimized || c.isAppHidden
                    }
                    return false
                }()
                guard admittedByAX else {
                    return WindowAdmissionResult(admitted: false, reason: "rejectedAXSemantics")
                }
            } else {
                // AX is trusted, yet AX did NOT report this window in `kAXWindows` / `kAXFocusedWindow` / `kAXMainWindow`.
                // macOS sometimes omits genuine windows on OTHER Spaces from `kAXWindows`; allow ONLY
                // genuine titled or fullscreen other-Space windows (never untitled offscreen helpers like 500×500 Electron phantoms).
                guard hasValidOtherSpace && (hasTitle || c.isFullscreen) else {
                    return WindowAdmissionResult(admitted: false, reason: "unconfirmedNonAXHelper")
                }
            }
        }

        // Space badge status: NEVER label single-Space or visible/minimized/hidden windows as `"其他桌面"`.
        let isOnOtherSpace = hasValidOtherSpace && !c.isMinimized && !c.isAppHidden && !c.isOnScreen && !c.isOrderedIn
        let spaceIndex: Int? = {
            guard isOnOtherSpace else { return nil }
            return c.spaceIDs.compactMap { c.spaceIndexByID[$0] }.first
        }()

        return WindowAdmissionResult(
            admitted: true,
            isOnOtherSpace: isOnOtherSpace,
            spaceIndex: spaceIndex,
            reason: c.axPresent ? "axConfirmedWindow" : "otherSpaceWindow"
        )
    }
}

/// AltTab-grade aspect-ratio-preserving tile sizing and centered multi-row layout geometry.
public struct WindowSwitcherTileLayout: Equatable, Sendable {
    public struct TileMetrics: Equatable, Sendable {
        public let entryID: UInt32
        public let thumbnailSize: CGSize
        public let tileWidth: CGFloat
        public let tileHeight: CGFloat

        public init(entryID: UInt32, thumbnailSize: CGSize, tileWidth: CGFloat, tileHeight: CGFloat) {
            self.entryID = entryID
            self.thumbnailSize = thumbnailSize
            self.tileWidth = tileWidth
            self.tileHeight = tileHeight
        }
    }

    public let rows: [[Int]]
    public let tiles: [TileMetrics]
    public let contentSize: CGSize
    public let tileHeight: CGFloat

    public static let maxThumbnailWidth: CGFloat = 316
    public static let maxThumbnailHeight: CGFloat = 180
    public static let minThumbnailWidth: CGFloat = 148
    public static let minThumbnailHeight: CGFloat = 104
    public static let tileHeaderHeight: CGFloat = 24
    public static let tileHeaderToThumbGap: CGFloat = 7
    public static let tileInset: CGFloat = 10
    public static let interTileSpacing: CGFloat = 10
    public static let panelHorizontalPadding: CGFloat = 16
    public static let panelTopPadding: CGFloat = 14
    public static let gridToFooterGap: CGFloat = 10
    public static let footerHeight: CGFloat = 30
    public static let panelBottomPadding: CGFloat = 10
    public static let minPanelWidth: CGFloat = 460
    public static let maxPanelWidthCap: CGFloat = 1320
    public static let maxVisibleRows: Int = 2

    /// Computes an aspect-ratio-preserving thumbnail size from the real window frame (fallback `16:10`).
    public static func thumbnailSize(for windowFrame: CGRect) -> CGSize {
        let srcW = windowFrame.width > 10 ? windowFrame.width : 1440
        let srcH = windowFrame.height > 10 ? windowFrame.height : 900
        let ratio = min(max(srcW / srcH, 0.55), 2.35)

        var w = maxThumbnailHeight * ratio
        var h = maxThumbnailHeight
        if w > maxThumbnailWidth {
            w = maxThumbnailWidth
            h = w / ratio
        }
        if w < minThumbnailWidth {
            w = minThumbnailWidth
            h = min(maxThumbnailHeight, max(minThumbnailHeight, w / ratio))
        }
        if h < minThumbnailHeight {
            h = minThumbnailHeight
        }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    public static func compute(
        entries: [SwitcherWindowEntry],
        maxScreenWidth: CGFloat
    ) -> WindowSwitcherTileLayout {
        let allowedPanelWidth = min(
            max(minPanelWidth, (maxScreenWidth * 0.84).rounded()),
            maxPanelWidthCap
        )
        let usableRowWidth = max(240, allowedPanelWidth - panelHorizontalPadding * 2.0)

        let uniformThumbHeight: CGFloat = {
            guard !entries.isEmpty else { return maxThumbnailHeight }
            let computedHeights = entries.map { thumbnailSize(for: $0.frame).height }
            return (computedHeights.max() ?? maxThumbnailHeight).rounded()
        }()
        let tileHeight = (tileInset * 2.0 + tileHeaderHeight + tileHeaderToThumbGap + uniformThumbHeight).rounded()

        guard !entries.isEmpty else {
            let emptyHeight = (panelTopPadding + 132 + gridToFooterGap + footerHeight + panelBottomPadding).rounded()
            return WindowSwitcherTileLayout(
                rows: [],
                tiles: [],
                contentSize: CGSize(width: minPanelWidth, height: emptyHeight),
                tileHeight: tileHeight
            )
        }

        let tiles: [TileMetrics] = entries.map { entry in
            let thumb = thumbnailSize(for: entry.frame)
            let width = max(minThumbnailWidth + tileInset * 2.0, (thumb.width + tileInset * 2.0).rounded())
            return TileMetrics(
                entryID: entry.id,
                thumbnailSize: thumb,
                tileWidth: width,
                tileHeight: tileHeight
            )
        }

        // Pack tiles into rows respecting `usableRowWidth` (exact AltTab `TileGridLayout` packing).
        var rows: [[Int]] = [[]]
        var currentRowWidth: CGFloat = 0
        var widestRowWidth: CGFloat = 0

        for (index, tile) in tiles.enumerated() {
            let candidateWidth = rows[rows.count - 1].isEmpty
                ? tile.tileWidth
                : currentRowWidth + interTileSpacing + tile.tileWidth

            if !rows[rows.count - 1].isEmpty && candidateWidth > usableRowWidth {
                widestRowWidth = max(widestRowWidth, currentRowWidth)
                rows.append([index])
                currentRowWidth = tile.tileWidth
            } else {
                rows[rows.count - 1].append(index)
                currentRowWidth = candidateWidth
            }
        }
        widestRowWidth = max(widestRowWidth, currentRowWidth)

        let panelWidth = min(
            allowedPanelWidth,
            max(minPanelWidth, (widestRowWidth + panelHorizontalPadding * 2.0).rounded())
        )
        let visibleRowCount = min(maxVisibleRows, max(1, rows.count))
        let gridHeight = CGFloat(visibleRowCount) * tileHeight
            + CGFloat(max(0, visibleRowCount - 1)) * interTileSpacing
        let totalHeight = (
            panelTopPadding
            + gridHeight
            + gridToFooterGap
            + footerHeight
            + panelBottomPadding
        ).rounded()

        return WindowSwitcherTileLayout(
            rows: rows,
            tiles: tiles,
            contentSize: CGSize(width: panelWidth, height: totalHeight),
            tileHeight: tileHeight
        )
    }
}
