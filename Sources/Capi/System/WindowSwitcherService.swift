import AppKit
import ApplicationServices
import CapiCore
import Darwin
import Foundation
import notify
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

// MARK: - Runtime-Safe Private SkyLight / CGS / TCC Bridge

/// Runtime-resolved private macOS windowing bridge modeled after AltTab (`lwouis/alt-tab-macos`).
/// Uses `dlsym` + optional `dlopen` of `SkyLight.framework` / `TCC.framework` so there are zero
/// link-time private framework dependencies and zero deprecated Carbon header warnings under Swift 6.
enum AltTabPrivateBridge {
    /// Binary-compatible 8-byte layout of Carbon `ProcessSerialNumber` without importing deprecated symbols.
    typealias RawProcessSerialNumber = (high: UInt32, low: UInt32)

    struct SpaceSnapshot: Sendable {
        let currentSpaceIDs: Set<UInt64>
        let spaceIndexByID: [UInt64: Int]
        let totalSpaceCount: Int
        let isAvailable: Bool

        static let unavailable = SpaceSnapshot(
            currentSpaceIDs: [],
            spaceIndexByID: [:],
            totalSpaceCount: 0,
            isAvailable: false
        )
    }

    /// Batched WindowServer facts from a single `SLSWindowQueryWindows` IPC (matching AltTab `WsRawWindow`).
    struct WindowServerRecord: Sendable {
        let wid: CGWindowID
        let pid: pid_t
        let parentWid: CGWindowID
        let level: Int32
        let alpha: Double
        let bounds: CGRect
        let attributes: UInt64
        let tags: UInt64
        let spaceTypeMask: UInt64
        let title: String

        /// `attributes & 0x2 != 0`: WindowServer ordered-in / on-screen bit (AltTab `WsWindowState.visibleAttribute`).
        var isOrderedIn: Bool { (attributes & 0x2) != 0 }
        /// `tags & (1 << 60) != 0`: WindowServer minimized tag (AltTab `WsWindowState.minimizedTag`).
        var isMinimized: Bool { (tags & (UInt64(1) << 60)) != 0 }
        /// `tags & (1 << 39) != 0`: WindowServer app-hidden tag (AltTab `WsWindowState.hiddenTag`).
        var isAppHidden: Bool { (tags & (UInt64(1) << 39)) != 0 }
        /// `spaceTypeMask & 0x20 != 0`: fullscreen Space bit (AltTab `WsWindowState.fullscreenSpaceMask`).
        var isFullscreen: Bool { (spaceTypeMask & 0x20) != 0 }
    }

    private typealias CGSConnectionID = UInt32
    private typealias AXUIElementGetWindowFn = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError
    private typealias CGSMainConnectionIDFn = @convention(c) () -> CGSConnectionID
    private typealias CGSCopySpacesForWindowsFn = @convention(c) (
        CGSConnectionID,
        Int32,
        CFArray
    ) -> Unmanaged<CFArray>?
    private typealias CGSCopyActiveMenuBarDisplayIdentifierFn = @convention(c) (
        CGSConnectionID
    ) -> Unmanaged<CFString>?
    private typealias CGSManagedDisplayGetCurrentSpaceFn = @convention(c) (
        CGSConnectionID,
        CFString
    ) -> UInt64
    private typealias CGSCopyManagedDisplaySpacesFn = @convention(c) (
        CGSConnectionID
    ) -> Unmanaged<CFArray>?
    private typealias GetProcessForPIDFn = @convention(c) (
        pid_t,
        UnsafeMutableRawPointer
    ) -> OSStatus
    private typealias SLPSSetFrontProcessWithOptionsFn = @convention(c) (
        UnsafeMutableRawPointer,
        CGWindowID,
        UInt32
    ) -> CGError
    private typealias SLPSPostEventRecordToFn = @convention(c) (
        UnsafeMutableRawPointer,
        UnsafeMutablePointer<UInt8>
    ) -> CGError
    private typealias CGSHWCaptureWindowListFn = @convention(c) (
        CGSConnectionID,
        UnsafeMutablePointer<CGWindowID>,
        UInt32,
        UInt32
    ) -> Unmanaged<CFArray>?
    private typealias SLSWindowQueryWindowsFn = @convention(c) (
        CGSConnectionID,
        CFArray,
        Int32
    ) -> Unmanaged<CFTypeRef>?
    private typealias SLSWindowQueryResultCopyWindowsFn = @convention(c) (
        CFTypeRef
    ) -> Unmanaged<CFTypeRef>?
    private typealias SLSWindowIteratorAdvanceFn = @convention(c) (CFTypeRef) -> Bool
    private typealias SLSWindowIteratorGetUInt32Fn = @convention(c) (CFTypeRef) -> UInt32
    private typealias SLSWindowIteratorGetInt32Fn = @convention(c) (CFTypeRef) -> Int32
    private typealias SLSWindowIteratorGetFloatFn = @convention(c) (CFTypeRef) -> Float
    private typealias SLSWindowIteratorGetUInt64Fn = @convention(c) (CFTypeRef) -> UInt64
    private typealias SLSWindowIteratorGetBoundsFn = @convention(c) (UnsafeRawPointer) -> CGRect
    private typealias SLSWindowIteratorCopyTitleFn = @convention(c) (CFTypeRef) -> Unmanaged<CFString>?
    private typealias TCCAccessPreflightFn = @convention(c) (CFString, CFDictionary?) -> Int32

    private struct ResolvedSymbols: Sendable {
        let axUIElementGetWindow: AXUIElementGetWindowFn?
        let mainConnectionID: CGSMainConnectionIDFn?
        let copySpacesForWindows: CGSCopySpacesForWindowsFn?
        let copyActiveMenuBarDisplayIdentifier: CGSCopyActiveMenuBarDisplayIdentifierFn?
        let managedDisplayGetCurrentSpace: CGSManagedDisplayGetCurrentSpaceFn?
        let copyManagedDisplaySpaces: CGSCopyManagedDisplaySpacesFn?
        let getProcessForPID: GetProcessForPIDFn?
        let setFrontProcessWithOptions: SLPSSetFrontProcessWithOptionsFn?
        let postEventRecordTo: SLPSPostEventRecordToFn?
        let hwCaptureWindowList: CGSHWCaptureWindowListFn?
        let slsQueryWindows: SLSWindowQueryWindowsFn?
        let slsQueryResultCopyWindows: SLSWindowQueryResultCopyWindowsFn?
        let slsIteratorAdvance: SLSWindowIteratorAdvanceFn?
        let slsIteratorGetWindowID: SLSWindowIteratorGetUInt32Fn?
        let slsIteratorGetParentID: SLSWindowIteratorGetUInt32Fn?
        let slsIteratorGetPID: SLSWindowIteratorGetInt32Fn?
        let slsIteratorGetLevel: SLSWindowIteratorGetInt32Fn?
        let slsIteratorGetAlpha: SLSWindowIteratorGetFloatFn?
        let slsIteratorGetAttributes: SLSWindowIteratorGetUInt64Fn?
        let slsIteratorGetTags: SLSWindowIteratorGetUInt64Fn?
        let slsIteratorGetSpaceTypeMask: SLSWindowIteratorGetUInt64Fn?
        let slsIteratorGetBounds: SLSWindowIteratorGetBoundsFn?
        let slsIteratorCopyTitle: SLSWindowIteratorCopyTitleFn?
        let tccAccessPreflight: TCCAccessPreflightFn?
    }

    private static let symbols: ResolvedSymbols = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        let skyLightHandle = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
            RTLD_LAZY
        )
        let tccHandle = dlopen(
            "/System/Library/PrivateFrameworks/TCC.framework/TCC",
            RTLD_LAZY
        )

        func resolve<T>(_ names: [String], as type: T.Type, extraHandle: UnsafeMutableRawPointer? = nil) -> T? {
            for name in names {
                if let sym = dlsym(rtldDefault, name) {
                    return unsafeBitCast(sym, to: type)
                }
                if let extraHandle, let sym = dlsym(extraHandle, name) {
                    return unsafeBitCast(sym, to: type)
                }
                if let skyLightHandle, let sym = dlsym(skyLightHandle, name) {
                    return unsafeBitCast(sym, to: type)
                }
            }
            return nil
        }

        return ResolvedSymbols(
            axUIElementGetWindow: resolve(["_AXUIElementGetWindow"], as: AXUIElementGetWindowFn.self),
            mainConnectionID: resolve(["CGSMainConnectionID", "SLSMainConnectionID"], as: CGSMainConnectionIDFn.self),
            copySpacesForWindows: resolve(["CGSCopySpacesForWindows", "SLSCopySpacesForWindows"], as: CGSCopySpacesForWindowsFn.self),
            copyActiveMenuBarDisplayIdentifier: resolve(
                ["CGSCopyActiveMenuBarDisplayIdentifier", "SLSCopyActiveMenuBarDisplayIdentifier"],
                as: CGSCopyActiveMenuBarDisplayIdentifierFn.self
            ),
            managedDisplayGetCurrentSpace: resolve(
                ["CGSManagedDisplayGetCurrentSpace", "SLSManagedDisplayGetCurrentSpace"],
                as: CGSManagedDisplayGetCurrentSpaceFn.self
            ),
            copyManagedDisplaySpaces: resolve(
                ["CGSCopyManagedDisplaySpaces", "SLSCopyManagedDisplaySpaces"],
                as: CGSCopyManagedDisplaySpacesFn.self
            ),
            getProcessForPID: resolve(["GetProcessForPID"], as: GetProcessForPIDFn.self),
            setFrontProcessWithOptions: resolve(["_SLPSSetFrontProcessWithOptions"], as: SLPSSetFrontProcessWithOptionsFn.self),
            postEventRecordTo: resolve(["SLPSPostEventRecordTo"], as: SLPSPostEventRecordToFn.self),
            hwCaptureWindowList: resolve(["CGSHWCaptureWindowList", "SLSHWCaptureWindowList"], as: CGSHWCaptureWindowListFn.self),
            slsQueryWindows: resolve(["SLSWindowQueryWindows"], as: SLSWindowQueryWindowsFn.self),
            slsQueryResultCopyWindows: resolve(["SLSWindowQueryResultCopyWindows"], as: SLSWindowQueryResultCopyWindowsFn.self),
            slsIteratorAdvance: resolve(["SLSWindowIteratorAdvance"], as: SLSWindowIteratorAdvanceFn.self),
            slsIteratorGetWindowID: resolve(["SLSWindowIteratorGetWindowID"], as: SLSWindowIteratorGetUInt32Fn.self),
            slsIteratorGetParentID: resolve(["SLSWindowIteratorGetParentID"], as: SLSWindowIteratorGetUInt32Fn.self),
            slsIteratorGetPID: resolve(["SLSWindowIteratorGetPID"], as: SLSWindowIteratorGetInt32Fn.self),
            slsIteratorGetLevel: resolve(["SLSWindowIteratorGetLevel"], as: SLSWindowIteratorGetInt32Fn.self),
            slsIteratorGetAlpha: resolve(["SLSWindowIteratorGetAlpha"], as: SLSWindowIteratorGetFloatFn.self),
            slsIteratorGetAttributes: resolve(["SLSWindowIteratorGetAttributes"], as: SLSWindowIteratorGetUInt64Fn.self),
            slsIteratorGetTags: resolve(["SLSWindowIteratorGetTags"], as: SLSWindowIteratorGetUInt64Fn.self),
            slsIteratorGetSpaceTypeMask: resolve(["SLSWindowIteratorGetSpaceTypeMask"], as: SLSWindowIteratorGetUInt64Fn.self),
            slsIteratorGetBounds: resolve(["SLSWindowIteratorGetBounds"], as: SLSWindowIteratorGetBoundsFn.self),
            slsIteratorCopyTitle: resolve(["SLSWindowIteratorCopyTitle"], as: SLSWindowIteratorCopyTitleFn.self),
            tccAccessPreflight: resolve(["TCCAccessPreflight"], as: TCCAccessPreflightFn.self, extraHandle: tccHandle)
        )
    }()

    /// Resolves the `CGWindowID` backing an `AXUIElement` window.
    static func windowID(for element: AXUIElement) -> CGWindowID? {
        guard let fn = symbols.axUIElementGetWindow else { return nil }
        var wid: CGWindowID = 0
        let err = fn(element, &wid)
        guard err == .success, wid != 0 else { return nil }
        return wid
    }

    /// Returns `true` when Kooro has no TCC entry yet for `service` (`TCCAccessPreflight == 2`),
    /// matching AltTab `SystemPermissions.hasNoEntry`.
    static func tccHasNoEntry(_ service: String) -> Bool? {
        guard let fn = symbols.tccAccessPreflight else { return nil }
        return fn(service as CFString, nil) == 2
    }

    /// Runs a single batched `SLSWindowQueryWindows` IPC to inspect parent relationship, ordered-in
    /// bit, minimized/hidden tags, alpha, fullscreen Space mask, and WindowServer title for `wids`.
    static func queryWindowServer(wids: [CGWindowID]) -> [CGWindowID: WindowServerRecord] {
        guard !wids.isEmpty,
              let mainConn = symbols.mainConnectionID,
              let queryWindows = symbols.slsQueryWindows,
              let copyWindows = symbols.slsQueryResultCopyWindows,
              let advance = symbols.slsIteratorAdvance,
              let getWindowID = symbols.slsIteratorGetWindowID,
              let getPID = symbols.slsIteratorGetPID,
              let getLevel = symbols.slsIteratorGetLevel,
              let getAlpha = symbols.slsIteratorGetAlpha,
              let getAttributes = symbols.slsIteratorGetAttributes
        else {
            return [:]
        }

        let cid = mainConn()
        guard cid != 0 else { return [:] }

        let uniqueWids = Array(Set(wids))
        let requested = Set(uniqueWids)
        let cfWids = uniqueWids.map { NSNumber(value: $0) } as CFArray
        // Bit 0 (`1 << 0`) requests WindowServer titles (AltTab `SLSWindowQueryOptions.titles`).
        guard let queryResultRef = queryWindows(cid, cfWids, 1 << 0),
              let iteratorRef = copyWindows(queryResultRef.takeRetainedValue())
        else {
            return [:]
        }
        let iterator = iteratorRef.takeRetainedValue()
        let iteratorOpaque = Unmanaged.passUnretained(iterator).toOpaque()

        var out: [CGWindowID: WindowServerRecord] = [:]
        out.reserveCapacity(uniqueWids.count)
        var rowsRead = 0

        while rowsRead < uniqueWids.count && advance(iterator) {
            rowsRead += 1
            let wid = getWindowID(iterator)
            guard requested.contains(wid), out[wid] == nil else { continue }

            let pid = pid_t(getPID(iterator))
            let parentWid = symbols.slsIteratorGetParentID?(iterator) ?? 0
            let level = getLevel(iterator)
            let alpha = Double(getAlpha(iterator))
            let attributes = getAttributes(iterator)
            let tags = symbols.slsIteratorGetTags?(iterator) ?? 0
            let spaceTypeMask = symbols.slsIteratorGetSpaceTypeMask?(iterator) ?? 0
            let bounds = symbols.slsIteratorGetBounds?(iteratorOpaque) ?? .zero
            let title = (symbols.slsIteratorCopyTitle?(iterator)?.takeRetainedValue() as String?) ?? ""

            out[wid] = WindowServerRecord(
                wid: wid,
                pid: pid,
                parentWid: parentWid,
                level: level,
                alpha: alpha,
                bounds: bounds,
                attributes: attributes,
                tags: tags,
                spaceTypeMask: spaceTypeMask,
                title: title
            )
        }
        return out
    }

    /// Captures a single window via `CGSHWCaptureWindowList` (works even for minimized & other-Space
    /// windows when `SCScreenshotManager` cannot capture them).
    static func captureWindowHW(_ windowID: CGWindowID) -> CGImage? {
        guard windowID != 0,
              let mainConn = symbols.mainConnectionID,
              let captureFn = symbols.hwCaptureWindowList
        else {
            return nil
        }
        let cid = mainConn()
        guard cid != 0 else { return nil }

        var wid = windowID
        // ignoreGlobalClipShape (1<<11) | bestResolution (1<<8) | fullSize (1<<19)
        let options: UInt32 = (1 << 11) | (1 << 8) | (1 << 19)
        guard let resultRef = captureFn(cid, &wid, 1, options) else { return nil }
        let array = resultRef.takeRetainedValue() as NSArray
        for item in array {
            if CFGetTypeID(item as CFTypeRef) == CGImage.typeID {
                return (item as! CGImage)
            }
        }
        return nil
    }

    /// Captures the active Space IDs across displays and a 1-based Space index lookup map.
    static func currentSpaceSnapshot() -> SpaceSnapshot {
        guard let mainConn = symbols.mainConnectionID else {
            return .unavailable
        }
        let cid = mainConn()
        guard cid != 0 else { return .unavailable }

        var currentIDs: Set<UInt64> = []
        var indexByID: [UInt64: Int] = [:]

        if let copyActiveDisplay = symbols.copyActiveMenuBarDisplayIdentifier,
           let getCurrentSpace = symbols.managedDisplayGetCurrentSpace,
           let displayIDRef = copyActiveDisplay(cid)
        {
            let displayID = displayIDRef.takeRetainedValue()
            let activeSpaceID = getCurrentSpace(cid, displayID)
            if activeSpaceID != 0 {
                currentIDs.insert(activeSpaceID)
            }
        }

        if let copyDisplaySpaces = symbols.copyManagedDisplaySpaces,
           let displaySpacesRef = copyDisplaySpaces(cid)
        {
            let rawArray = displaySpacesRef.takeRetainedValue() as NSArray
            var runningIndex = 1
            for item in rawArray {
                guard let displayDict = item as? [String: Any] else { continue }
                if let currentDict = displayDict["Current Space"] as? [String: Any],
                   let spaceID = extractSpaceID(from: currentDict)
                {
                    currentIDs.insert(spaceID)
                }
                if let spaces = displayDict["Spaces"] as? [[String: Any]] {
                    for spaceDict in spaces {
                        guard let spaceID = extractSpaceID(from: spaceDict) else { continue }
                        if indexByID[spaceID] == nil {
                            indexByID[spaceID] = runningIndex
                            runningIndex += 1
                        }
                    }
                }
            }
        }

        return SpaceSnapshot(
            currentSpaceIDs: currentIDs,
            spaceIndexByID: indexByID,
            totalSpaceCount: max(indexByID.count, currentIDs.count),
            isAvailable: !currentIDs.isEmpty
        )
    }

    /// Queries the Space IDs that `windowID` belongs to (`kCGSAllSpacesMask = 0x7`).
    static func spaceIDs(for windowID: CGWindowID) -> [UInt64] {
        guard windowID != 0,
              let mainConn = symbols.mainConnectionID,
              let copySpaces = symbols.copySpacesForWindows
        else {
            return []
        }
        let cid = mainConn()
        guard cid != 0 else { return [] }

        let windowArray = [NSNumber(value: windowID)] as CFArray
        guard let resultRef = copySpaces(cid, 0x7, windowArray) else {
            return []
        }
        let spaces = resultRef.takeRetainedValue() as NSArray
        var ids: [UInt64] = []
        ids.reserveCapacity(spaces.count)
        for item in spaces {
            if let num = item as? NSNumber {
                let value = num.uint64Value
                if value != 0 {
                    ids.append(value)
                }
            }
        }
        return ids
    }

    /// Brings a specific window of `pid` to front using AltTab's `_SLPSSetFrontProcessWithOptions`
    /// (`userGenerated = 0x200`) + `SLPSPostEventRecordTo` (`makeKeyWindow`) sequence.
    @discardableResult
    static func focusSingleWindow(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard pid > 0,
              windowID != 0,
              let getProcessForPID = symbols.getProcessForPID,
              let setFrontProcess = symbols.setFrontProcessWithOptions
        else {
            return false
        }

        var psn: RawProcessSerialNumber = (0, 0)
        return withUnsafeMutableBytes(of: &psn) { rawPSN in
            guard let baseAddress = rawPSN.baseAddress else { return false }
            guard getProcessForPID(pid, baseAddress) == noErr else {
                return false
            }

            let frontResult = setFrontProcess(baseAddress, windowID, 0x200)
            makeKeyWindow(psnPointer: baseAddress, windowID: windowID)
            return frontResult == .success
        }
    }

    private static func makeKeyWindow(psnPointer: UnsafeMutableRawPointer, windowID: CGWindowID) {
        guard let postEventRecord = symbols.postEventRecordTo else { return }

        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        var wid = windowID
        withUnsafeBytes(of: &wid) { raw in
            for idx in 0..<min(raw.count, 4) {
                bytes[0x3c + idx] = raw[idx]
            }
        }
        for idx in 0x20..<0x30 {
            bytes[idx] = 0xff
        }

        bytes[0x08] = 0x01
        _ = postEventRecord(psnPointer, &bytes)
        bytes[0x08] = 0x02
        _ = postEventRecord(psnPointer, &bytes)
    }

    private static func extractSpaceID(from dictionary: [String: Any]) -> UInt64? {
        if let managed = dictionary["ManagedSpaceID"] as? NSNumber, managed.uint64Value != 0 {
            return managed.uint64Value
        }
        if let id64 = dictionary["id64"] as? NSNumber, id64.uint64Value != 0 {
            return id64.uint64Value
        }
        return nil
    }
}

// MARK: - Live Screen Recording Permission Detection (AltTab Pattern)

/// Detects Screen Recording permission reliably even after a **mid-session grant** without app restart.
/// Mirrors AltTab's `ScreenRecordingPermission.detect()`: `CGPreflightScreenCaptureAccess()` freezes at
/// `false` for the lifetime of a process granted mid-session, whereas WindowServer immediately exposes
/// other apps' layer-0 `kCGWindowName` titles and allows `SCShareableContent` the moment the toggle flips.
@MainActor
enum WindowScreenRecordingAccess {
    private static var verifiedLiveGrant: Bool? = nil
    private static var didPurgeStaleEntryThisLaunch = false
    private static var notifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private static var tccChangeHandlers: [@MainActor () -> Void] = []

    /// Registers a callback fired ~30ms after any TCC database write (`com.apple.tcc.access.changed`).
    static func observeTCCChanges(_ handler: @escaping @MainActor () -> Void) {
        tccChangeHandlers.append(handler)
        guard notifyToken == NOTIFY_TOKEN_INVALID else { return }
        _ = notify_register_dispatch("com.apple.tcc.access.changed", &notifyToken, DispatchQueue.main) { _ in
            Task { @MainActor in
                verifiedLiveGrant = nil
                for callback in tccChangeHandlers {
                    callback()
                }
            }
        }
    }

    /// Fast, non-prompting check that detects both launch-time grants AND mid-session grants.
    static func isGranted() -> Bool {
        guard ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1" else {
            return false
        }
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        if otherAppsWindowTitlesAreVisible() {
            verifiedLiveGrant = true
            return true
        }
        if let verifiedLiveGrant {
            return verifiedLiveGrant
        }
        return false
    }

    /// Returns `true` when Kooro already has an entry in the Screen Recording TCC list (so calling
    /// `SCShareableContent` will NOT pop an unwanted system alert, and can verify a mid-session grant
    /// even when no other app has a titled on-screen window).
    static func hasTCCEntry() -> Bool {
        AltTabPrivateBridge.tccHasNoEntry("kTCCServiceScreenCapture") == false
    }

    /// Records the live outcome of an `SCShareableContent` call (called after capture attempts).
    static func recordLiveProbeResult(_ granted: Bool) {
        verifiedLiveGrant = granted
    }

    /// Raises ONLY the native macOS Screen Recording permission prompt (`“Kooro”想要录制此电脑的屏幕和音频`)
    /// without yanking System Settings open uninvited or running `tccutil reset` behind the user's back.
    static func triggerSystemPermissionPrompt() {
        guard ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1" else { return }
        guard !isGranted() else { return }
        _ = CGRequestScreenCaptureAccess()
        #if canImport(ScreenCaptureKit)
        if #available(macOS 14.0, *) {
            Task.detached(priority: .userInitiated) {
                _ = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            }
        }
        #endif
    }

    /// Explicit Settings-button action ("前往授权"): resets any stale ad-hoc CDHash row once,
    /// prompts macOS, and opens Privacy → Screen Recording only when the user explicitly clicked the button.
    static func requestOrOpenSettings() {
        guard ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1" else { return }
        guard !isGranted() else { return }
        if !PasteService.isRunningUnderAutomatedTest && !didPurgeStaleEntryThisLaunch {
            didPurgeStaleEntryThisLaunch = true
            runScreenCaptureTCCReset(bundleIdentifier: "com.capi.app")
            runScreenCaptureTCCReset(bundleIdentifier: "com.kooro.app")
        }
        triggerSystemPermissionPrompt()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Runs `tccutil reset ScreenCapture <bundleID>` to clear stale ad-hoc CDHash ghost switches.
    static func runScreenCaptureTCCReset(bundleIdentifier: String) {
        guard !PasteService.isRunningUnderAutomatedTest, !bundleIdentifier.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "ScreenCapture", bundleIdentifier]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // Non-fatal if tccutil is unavailable.
        }
    }

    /// Without Screen Recording permission, macOS WindowServer blanks `kCGWindowName` for every
    /// layer-0 window owned by another PID. As soon as the user grants permission (even mid-session
    /// without restarting Kooro), WindowServer immediately exposes non-empty titles.
    static func otherAppsWindowTitlesAreVisible() -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return list.contains { info in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownPID,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0,
                  let title = info[kCGWindowName as String] as? String
            else {
                return false
            }
            return !title.isEmpty
        }
    }
}

// MARK: - Swift 6 Isolated ScreenCaptureKit + SkyLight Capture Actor

/// Isolates non-`Sendable` `SCWindow` caching and bounded thumbnail capture off the main actor.
private actor WindowCaptureEngine {
    static let shared = WindowCaptureEngine()

    #if canImport(ScreenCaptureKit)
    private var cachedWindowsByID: [CGWindowID: SCWindow] = [:]
    private var cacheRefreshedAt: Date = .distantPast
    #endif

    func clearCache() {
        #if canImport(ScreenCaptureKit)
        cachedWindowsByID.removeAll()
        cacheRefreshedAt = .distantPast
        #endif
    }

    /// Captures a crisp Retina thumbnail for `windowID`, reusing cached `SCWindow` discovery for 12s.
    func captureThumbnail(
        windowID: CGWindowID,
        maxW: CGFloat,
        maxH: CGFloat,
        allowShareableRefresh: Bool
    ) async -> (image: CGImage?, shareableSucceeded: Bool) {
        guard !Task.isCancelled else { return (nil, false) }

        #if canImport(ScreenCaptureKit)
        if #available(macOS 14.0, *) {
            var shareableOK = false
            let scWindow = await resolveSCWindow(
                for: windowID,
                allowRefresh: allowShareableRefresh,
                didSucceed: &shareableOK
            )

            if let scWindow {
                let sourceW = max(1.0, scWindow.frame.width)
                let sourceH = max(1.0, scWindow.frame.height)
                let scale = min(maxW / sourceW, maxH / sourceH)
                let pixelW = max(2, min(Int(maxW), Int((sourceW * scale).rounded())))
                let pixelH = max(2, min(Int(maxH), Int((sourceH * scale).rounded())))
                let filter = SCContentFilter(desktopIndependentWindow: scWindow)

                // Use macOS 14+ `SCScreenshotManager.captureImage` so the binary stays 100% dyld-safe
                // across macOS 14, 15, and 26 (avoids hard-linking macOS-26-only `SCScreenshotConfiguration`).
                let streamConfig = SCStreamConfiguration()
                streamConfig.width = pixelW
                streamConfig.height = pixelH
                streamConfig.showsCursor = false
                streamConfig.scalesToFit = true
                if let cgImage = try? await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: streamConfig
                ) {
                    return (cgImage, true)
                }
            }

            // Tertiary SkyLight fallback (captures minimized & other-Space windows cleanly).
            let hwImage = AltTabPrivateBridge.captureWindowHW(windowID)
            return (hwImage, shareableOK || hwImage != nil)
        }
        #endif

        let hwImage = AltTabPrivateBridge.captureWindowHW(windowID)
        return (hwImage, hwImage != nil)
    }

    #if canImport(ScreenCaptureKit)
    @available(macOS 14.0, *)
    private func resolveSCWindow(
        for windowID: CGWindowID,
        allowRefresh: Bool,
        didSucceed: inout Bool
    ) async -> SCWindow? {
        let now = Date()
        let isFresh = now.timeIntervalSince(cacheRefreshedAt) < 12.0
        if isFresh, let cached = cachedWindowsByID[windowID] {
            didSucceed = true
            return cached
        }
        guard allowRefresh else {
            return cachedWindowsByID[windowID]
        }
        do {
            let shareable = try await SCShareableContent.excludingDesktopWindows(
                true,
                onScreenWindowsOnly: false
            )
            var map: [CGWindowID: SCWindow] = [:]
            map.reserveCapacity(shareable.windows.count)
            for scWindow in shareable.windows {
                map[scWindow.windowID] = scWindow
            }
            cachedWindowsByID = map
            cacheRefreshedAt = Date()
            didSucceed = true
            return map[windowID]
        } catch {
            return cachedWindowsByID[windowID]
        }
    }
    #endif
}

// MARK: - Async AltTab-Grade Live Thumbnail Cache

/// Bounded LRU cache, background pre-warmer, and dual-path Retina thumbnail capturer
/// (`SCScreenshotManager.captureScreenshot` on macOS 26+ + `CGSHWCaptureWindowList` fallback).
@MainActor
final class WindowThumbnailCache {
    static let shared = WindowThumbnailCache()

    private let maxEntries: Int
    /// Crisp 2× Retina pixel budget (matches 316×180pt max card size at 2x scale).
    private let maxPixelWidth: CGFloat = 680
    private let maxPixelHeight: CGFloat = 420
    private var cache: [CGWindowID: NSImage] = [:]
    private var lruOrder: [CGWindowID] = []
    private var lastPrewarmAt: [CGWindowID: Date] = [:]
    private var activeTask: Task<Void, Never>?
    private var prewarmTask: Task<Void, Never>?

    init(maxEntries: Int = 48) {
        self.maxEntries = max(1, maxEntries)
    }

    /// Returns a cached thumbnail immediately if available, refreshing its LRU position.
    func cachedThumbnail(for windowID: CGWindowID) -> NSImage? {
        guard let image = cache[windowID] else { return nil }
        touchLRU(windowID)
        return image
    }

    /// Cancels any in-flight switcher batch capture.
    func cancelPendingLoads() {
        activeTask?.cancel()
        activeTask = nil
    }

    /// Evicts all cached window thumbnails.
    func clear() {
        cancelPendingLoads()
        prewarmTask?.cancel()
        prewarmTask = nil
        cache.removeAll()
        lruOrder.removeAll()
        lastPrewarmAt.removeAll()
        Task {
            await WindowCaptureEngine.shared.clearCache()
        }
    }

    /// Silently pre-warms thumbnails in the background (e.g. on app focus change or startup) so that
    /// pressing `⌘ + \`` or `⌥ + Tab` renders real crisp window screenshots on Frame 0 (`0ms`).
    /// Strictly gated on `WindowScreenRecordingAccess.isGranted()` so background focus changes NEVER
    /// trigger repeated macOS Screen Recording dialogs when permission is missing or stale.
    func prewarmWindows(_ windowIDs: [CGWindowID]) {
        guard !windowIDs.isEmpty,
              ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1",
              WindowScreenRecordingAccess.isGranted()
        else {
            return
        }

        let now = Date()
        let dueIDs = windowIDs.filter { wid in
            guard wid != 0 else { return false }
            if let last = lastPrewarmAt[wid], now.timeIntervalSince(last) < 1.2 {
                return false
            }
            return true
        }
        guard !dueIDs.isEmpty else { return }
        for wid in dueIDs {
            lastPrewarmAt[wid] = now
        }

        prewarmTask?.cancel()
        let maxW = maxPixelWidth
        let maxH = maxPixelHeight
        let targets = Array(dueIDs.prefix(12))

        prewarmTask = Task.detached(priority: .utility) { [weak self] in
            for (index, wid) in targets.enumerated() {
                guard !Task.isCancelled else { return }
                let outcome = await WindowCaptureEngine.shared.captureThumbnail(
                    windowID: wid,
                    maxW: maxW,
                    maxH: maxH,
                    allowShareableRefresh: index == 0
                )
                guard !Task.isCancelled else { return }
                if let cgImage = outcome.image {
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        WindowScreenRecordingAccess.recordLiveProbeResult(true)
                        self.store(Self.makeRetinaImage(from: cgImage), for: wid)
                    }
                }
            }
        }
    }

    /// Delivers cached thumbnails immediately on Frame 0 and captures fresh high-res thumbnails in
    /// bounded parallel waves (prioritizing the selected window and visible neighbors).
    func loadThumbnails(
        for windowIDs: [CGWindowID],
        prioritizedIDs: [CGWindowID] = [],
        onImage: @escaping @MainActor (CGWindowID, NSImage) -> Void
    ) {
        cancelPendingLoads()
        guard !windowIDs.isEmpty else { return }

        // Paint cached thumbnails synchronously on Frame 0.
        for wid in windowIDs {
            if let cached = cachedThumbnail(for: wid) {
                onImage(wid, cached)
            }
        }

        guard ProcessInfo.processInfo.environment["CAPI_DISABLE_SC_CAPTURE"] != "1" else {
            return
        }

        // Strictly require confirmed live Screen Recording grant before calling SCShareableContent.
        // Never gate on `hasTCCEntry()` — a stale ad-hoc CDHash row returns hasTCCEntry()==true while
        // macOS denies capture and pops the system Screen Recording alert on every single call.
        guard WindowScreenRecordingAccess.isGranted() else {
            return
        }

        let prioritySet = Set(prioritizedIDs)
        let orderedTargets = windowIDs.sorted { lhs, rhs in
            let lPri = prioritySet.contains(lhs)
            let rPri = prioritySet.contains(rhs)
            if lPri != rPri { return lPri }
            return false
        }
        let maxW = maxPixelWidth
        let maxH = maxPixelHeight

        activeTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }

            // Prime the first (highest-priority) window first so SCShareableContent refreshes at most once.
            guard let firstWid = orderedTargets.first else { return }
            let firstOutcome = await WindowCaptureEngine.shared.captureThumbnail(
                windowID: firstWid,
                maxW: maxW,
                maxH: maxH,
                allowShareableRefresh: true
            )
            if !Task.isCancelled, let cgImage = firstOutcome.image {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    WindowScreenRecordingAccess.recordLiveProbeResult(true)
                    let nsImage = Self.makeRetinaImage(from: cgImage)
                    self.store(nsImage, for: firstWid)
                    onImage(firstWid, nsImage)
                }
            }

            let remaining = Array(orderedTargets.dropFirst())
            guard !remaining.isEmpty, !Task.isCancelled else { return }

            // Bounded concurrency = 3 (keeps replayd fast & responsive without bursting, matching AltTab #5861).
            let maxConcurrent = 3
            await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
                var nextIndex = 0
                let initialCount = min(maxConcurrent, remaining.count)
                for _ in 0..<initialCount {
                    let wid = remaining[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        let res = await WindowCaptureEngine.shared.captureThumbnail(
                            windowID: wid,
                            maxW: maxW,
                            maxH: maxH,
                            allowShareableRefresh: true
                        )
                        return (wid, res.image)
                    }
                }

                for await (wid, cgImage) in group {
                    if !Task.isCancelled, let cgImage {
                        await MainActor.run { [weak self] in
                            guard let self else { return }
                            WindowScreenRecordingAccess.recordLiveProbeResult(true)
                            let nsImage = Self.makeRetinaImage(from: cgImage)
                            self.store(nsImage, for: wid)
                            onImage(wid, nsImage)
                        }
                    }

                    if !Task.isCancelled, nextIndex < remaining.count {
                        let nextWid = remaining[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            let res = await WindowCaptureEngine.shared.captureThumbnail(
                                windowID: nextWid,
                                maxW: maxW,
                                maxH: maxH,
                                allowShareableRefresh: true
                            )
                            return (nextWid, res.image)
                        }
                    }
                }
            }
        }
    }

    private static func makeRetinaImage(from cgImage: CGImage) -> NSImage {
        let pointSize = NSSize(
            width: max(1, CGFloat(cgImage.width) / 2.0),
            height: max(1, CGFloat(cgImage.height) / 2.0)
        )
        return NSImage(cgImage: cgImage, size: pointSize)
    }

    private func store(_ image: NSImage, for windowID: CGWindowID) {
        cache[windowID] = image
        touchLRU(windowID)
        while lruOrder.count > maxEntries {
            let evicted = lruOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }

    private func touchLRU(_ windowID: CGWindowID) {
        lruOrder.removeAll { $0 == windowID }
        lruOrder.append(windowID)
    }
}

// MARK: - Window Switcher Service

/// AltTab-grade native macOS window discovery, phantom filtering, single-window focus/raising,
/// lifecycle management, per-window snapping, and live thumbnail coordination.
@MainActor
final class WindowSwitcherService {
    static let shared = WindowSwitcherService()

    let thumbnailCache: WindowThumbnailCache

    private let axMessagingTimeout: Float = 0.08

    init(thumbnailCache: WindowThumbnailCache = .shared) {
        self.thumbnailCache = thumbnailCache
    }

    // MARK: - Discovery & MRU Tracking

    /// Enumerates eligible user windows across `CGWindowList`, batched `SLSWindowQueryWindows`, and
    /// `AXUIElement`, filtering out Electron/AppKit phantom helpers via `WindowAdmissionPolicy`.
    func discoverWindows(
        scope: WindowSwitcherScope,
        frontmostPID: pid_t?,
        mru: WindowMRUTracker
    ) -> [SwitcherWindowEntry] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let targetPID: pid_t? = {
            guard scope == .activeAppWindows else { return nil }
            let resolved = frontmostPID ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard let resolved, resolved != ownPID else { return nil }
            return resolved
        }()
        if scope == .activeAppWindows, targetPID == nil {
            return []
        }

        // Index running `.regular` applications (excludes background daemons, agents, and Kooro itself).
        var regularAppsByPID: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard !app.isTerminated,
                  pid != ownPID,
                  app.activationPolicy == .regular
            else {
                continue
            }
            if let targetPID, pid != targetPID {
                continue
            }
            regularAppsByPID[pid] = app
        }

        guard !regularAppsByPID.isEmpty else { return [] }

        let screens = NSScreen.screens
        let primaryScreenHeight = (screens.first(where: { $0.frame.origin == .zero }) ?? screens.first)?
            .frame.height ?? 0
        let sortedVisibleFrames = WindowSnapGeometry.sortedScreenFrames(screens.map(\.visibleFrame))
        let onScreenWindowIDs = fetchOnScreenWindowIDs()

        // 1. Enumerate windows in WindowServer Z-order via CGWindowList.
        struct CGWindowRecord {
            let id: CGWindowID
            let ownerPID: pid_t
            let ownerName: String
            let title: String
            let bounds: CGRect
            let level: Int32
            let alpha: Double
            let isOnScreen: Bool
        }

        var cgRecordsByID: [CGWindowID: CGWindowRecord] = [:]
        var cgOrderedIDs: [CGWindowID] = []

        if let rawList = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] {
            for info in rawList {
                guard let widNumber = info[kCGWindowNumber as String] as? NSNumber,
                      let pidNumber = info[kCGWindowOwnerPID as String] as? NSNumber,
                      let layerNumber = info[kCGWindowLayer as String] as? NSNumber
                else {
                    continue
                }

                let wid = CGWindowID(widNumber.uint32Value)
                let pid = pid_t(pidNumber.int32Value)
                let layer = layerNumber.int32Value

                guard wid != 0,
                      layer >= 0,
                      regularAppsByPID[pid] != nil
                else {
                    continue
                }

                guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict),
                      bounds.width >= WindowAdmissionPolicy.minimumWidth,
                      bounds.height >= WindowAdmissionPolicy.minimumHeight
                else {
                    continue
                }

                let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
                let cgTitle = WindowTitleNormalizer.singleLine(info[kCGWindowName as String] as? String ?? "")
                let ownerName = (info[kCGWindowOwnerName as String] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue
                    ?? onScreenWindowIDs.contains(wid)

                cgRecordsByID[wid] = CGWindowRecord(
                    id: wid,
                    ownerPID: pid,
                    ownerName: ownerName,
                    title: cgTitle,
                    bounds: bounds,
                    level: layer,
                    alpha: alpha,
                    isOnScreen: isOnScreen
                )
                cgOrderedIDs.append(wid)
            }
        }

        // 2. Cross-reference running `.regular` apps via AXUIElement (`kAXWindows`, `kAXFocusedWindow`,
        //    `kAXMainWindow`) to obtain semantic roles/subroles, `kAXMain`, minimized state, and AX titles.
        struct AXWindowRecord {
            let id: CGWindowID
            let ownerPID: pid_t
            let role: String?
            let subrole: String?
            let isMain: Bool
            let title: String
            let frame: CGRect?
            let isMinimized: Bool
        }

        let axTrusted = AXIsProcessTrusted()
        var axRecordsByID: [CGWindowID: AXWindowRecord] = [:]
        var axOnlyOrderedIDs: [CGWindowID] = []

        if axTrusted {
            let sortedPIDs = regularAppsByPID.keys.sorted()
            for pid in sortedPIDs {
                let appElement = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

                var candidateElements: [AXUIElement] = []
                if let windows = copyElementArrayAttribute(kAXWindowsAttribute as CFString, from: appElement) {
                    candidateElements.append(contentsOf: windows)
                }
                for attr in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
                    if let extra = copyElementAttribute(attr, from: appElement) {
                        candidateElements.append(extra)
                    }
                }

                var seenForApp: Set<CGWindowID> = []
                for windowElement in candidateElements {
                    AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
                    guard let wid = AltTabPrivateBridge.windowID(for: windowElement),
                          seenForApp.insert(wid).inserted
                    else {
                        continue
                    }

                    let role = copyStringAttribute(kAXRoleAttribute as CFString, from: windowElement)
                    let subrole = copyStringAttribute(kAXSubroleAttribute as CFString, from: windowElement)
                    let isMain = copyBoolAttribute(kAXMainAttribute as CFString, from: windowElement) ?? false
                    let axFrame = readFrame(of: windowElement)
                    let axTitle = WindowTitleNormalizer.singleLine(
                        copyStringAttribute(kAXTitleAttribute as CFString, from: windowElement) ?? ""
                    )
                    let isMinimized = copyBoolAttribute(kAXMinimizedAttribute as CFString, from: windowElement) ?? false

                    axRecordsByID[wid] = AXWindowRecord(
                        id: wid,
                        ownerPID: pid,
                        role: role,
                        subrole: subrole,
                        isMain: isMain,
                        title: axTitle,
                        frame: axFrame,
                        isMinimized: isMinimized
                    )
                    if cgRecordsByID[wid] == nil {
                        axOnlyOrderedIDs.append(wid)
                    }
                }
            }
        }

        // 3. Batch-query SkyLight `SLSWindowQueryWindows` once for all candidates to get authoritative
        //    parentWid, ordered-in bit, minimized/hidden tags, alpha, fullscreen Space bit, and WS title.
        let orderedCandidateIDs = cgOrderedIDs + axOnlyOrderedIDs
        let wsRecordsByID = AltTabPrivateBridge.queryWindowServer(wids: orderedCandidateIDs)
        let spaceSnapshot = AltTabPrivateBridge.currentSpaceSnapshot()

        var entries: [SwitcherWindowEntry] = []
        entries.reserveCapacity(orderedCandidateIDs.count)
        var emittedIDs: Set<CGWindowID> = []

        for wid in orderedCandidateIDs {
            guard emittedIDs.insert(wid).inserted else { continue }

            let cgRecord = cgRecordsByID[wid]
            let axRecord = axRecordsByID[wid]
            let wsRecord = wsRecordsByID[wid]

            guard let pid = axRecord?.ownerPID ?? cgRecord?.ownerPID ?? wsRecord?.pid,
                  let app = regularAppsByPID[pid]
            else {
                continue
            }

            let frame: CGRect = {
                if let f = axRecord?.frame, f.width > 0, f.height > 0 { return f }
                if let f = wsRecord?.bounds, f.width > 0, f.height > 0 { return f }
                return cgRecord?.bounds ?? .zero
            }()

            let resolvedTitle: String = {
                if let axTitle = axRecord?.title, !axTitle.isEmpty { return axTitle }
                if let wsTitle = wsRecord?.title {
                    let clean = WindowTitleNormalizer.singleLine(wsTitle)
                    if !clean.isEmpty { return clean }
                }
                if let cgTitle = cgRecord?.title, !cgTitle.isEmpty { return cgTitle }
                return ""
            }()

            let isMinimized = (axRecord?.isMinimized ?? false) || (wsRecord?.isMinimized ?? false)
            let isAppHidden = app.isHidden || (wsRecord?.isAppHidden ?? false)
            let isOnScreen = cgRecord?.isOnScreen ?? onScreenWindowIDs.contains(wid)
            let isOrderedIn = wsRecord?.isOrderedIn ?? isOnScreen
            let isFullscreen = wsRecord?.isFullscreen ?? false
            let level = wsRecord?.level ?? cgRecord?.level ?? 0
            let alpha = wsRecord?.alpha ?? cgRecord?.alpha ?? 1.0
            let parentWid = wsRecord?.parentWid ?? 0

            // Query Space membership only when multiple Spaces exist (fast & avoids unnecessary IPC on single-Space setups).
            let spaceIDs: [UInt64] = spaceSnapshot.totalSpaceCount > 1
                ? AltTabPrivateBridge.spaceIDs(for: wid)
                : []

            let candidate = WindowAdmissionCandidate(
                windowID: UInt32(wid),
                parentWindowID: UInt32(parentWid),
                level: level,
                alpha: alpha,
                frame: frame,
                isOrderedIn: isOrderedIn,
                isOnScreen: isOnScreen,
                isMinimized: isMinimized,
                isAppHidden: isAppHidden,
                isFullscreen: isFullscreen,
                axTrusted: axTrusted,
                axPresent: axRecord != nil,
                axRole: axRecord?.role,
                axSubrole: axRecord?.subrole,
                axIsMain: axRecord?.isMain ?? false,
                title: resolvedTitle,
                spaceIDs: spaceIDs,
                visibleSpaceIDs: spaceSnapshot.currentSpaceIDs,
                totalSpaceCount: spaceSnapshot.totalSpaceCount,
                spaceIndexByID: spaceSnapshot.spaceIndexByID
            )

            let decision = WindowAdmissionPolicy.evaluate(candidate)
            guard decision.admitted else { continue }

            let appName = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? (cgRecord?.ownerName.isEmpty == false ? cgRecord!.ownerName : "App")
            let screenIndex = resolveScreenIndex(
                forAXFrame: frame,
                primaryScreenHeight: primaryScreenHeight,
                sortedVisibleFrames: sortedVisibleFrames
            )

            entries.append(
                SwitcherWindowEntry(
                    id: UInt32(wid),
                    ownerPID: Int32(pid),
                    bundleIdentifier: app.bundleIdentifier ?? "",
                    appName: appName,
                    title: resolvedTitle,
                    frame: frame,
                    isMinimized: isMinimized,
                    isHidden: isAppHidden,
                    isOnOtherSpace: decision.isOnOtherSpace,
                    spaceIndex: decision.spaceIndex,
                    screenIndex: screenIndex,
                    assignedSlot: nil
                )
            )
        }

        return mru.sort(entries)
    }

    /// Reads the currently focused (or main) `CGWindowID` for `pid` so `AppDelegate` can record live MRU focus changes.
    func frontmostWindowID(for pid: pid_t) -> CGWindowID? {
        guard AXIsProcessTrusted(), pid > 0 else { return nil }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

        for attribute in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
            if let window = copyElementAttribute(attribute, from: appElement) {
                AXUIElementSetMessagingTimeout(window, axMessagingTimeout)
                if let wid = AltTabPrivateBridge.windowID(for: window) {
                    return wid
                }
            }
        }
        return nil
    }

    // MARK: - Window Actions

    /// Focuses and raises a single specific window using AltTab's SkyLight sequence + public AX/AppKit fallback.
    func focusWindow(_ entry: SwitcherWindowEntry) {
        let pid = pid_t(entry.ownerPID)
        let wid = CGWindowID(entry.id)
        let app = NSRunningApplication(processIdentifier: pid)

        if let app, app.isHidden {
            app.unhide()
        }

        let windowElement = WindowManagerService.shared.findWindowElement(pid: pid, windowID: wid)
        if let windowElement {
            AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
            if entry.isMinimized || copyBoolAttribute(kAXMinimizedAttribute as CFString, from: windowElement) == true {
                _ = AXUIElementSetAttributeValue(
                    windowElement,
                    kAXMinimizedAttribute as CFString,
                    kCFBooleanFalse
                )
            }
        }

        let skyLightFocused = AltTabPrivateBridge.focusSingleWindow(pid: pid, windowID: wid)

        if let windowElement {
            _ = AXUIElementPerformAction(windowElement, kAXRaiseAction as CFString)
            _ = AXUIElementSetAttributeValue(windowElement, kAXMainAttribute as CFString, kCFBooleanTrue)
        }

        if let app, !app.isTerminated {
            if !skyLightFocused || !app.isActive {
                app.activate(options: [])
            }
        }
    }

    /// Closes the specified window by pressing its `kAXCloseButtonAttribute`.
    @discardableResult
    func closeWindow(_ entry: SwitcherWindowEntry) -> Bool {
        guard AXIsProcessTrusted(),
              let windowElement = WindowManagerService.shared.findWindowElement(
                  pid: pid_t(entry.ownerPID),
                  windowID: CGWindowID(entry.id)
              )
        else {
            return false
        }

        AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
        guard let closeButton = copyElementAttribute(kAXCloseButtonAttribute as CFString, from: windowElement) else {
            return false
        }
        AXUIElementSetMessagingTimeout(closeButton, axMessagingTimeout)
        return AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success
    }

    /// Toggles `kAXMinimizedAttribute` on `entry` and returns the resulting minimized state.
    @discardableResult
    func toggleMinimize(_ entry: SwitcherWindowEntry) -> Bool {
        let pid = pid_t(entry.ownerPID)
        let wid = CGWindowID(entry.id)
        guard AXIsProcessTrusted(),
              let windowElement = WindowManagerService.shared.findWindowElement(pid: pid, windowID: wid)
        else {
            return entry.isMinimized
        }

        AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
        let currentlyMinimized = copyBoolAttribute(kAXMinimizedAttribute as CFString, from: windowElement)
            ?? entry.isMinimized
        let nextMinimized = !currentlyMinimized

        if !nextMinimized, let app = NSRunningApplication(processIdentifier: pid), app.isHidden {
            app.unhide()
        }

        let err = AXUIElementSetAttributeValue(
            windowElement,
            kAXMinimizedAttribute as CFString,
            nextMinimized ? kCFBooleanTrue : kCFBooleanFalse
        )
        return err == .success ? nextMinimized : currentlyMinimized
    }

    /// Hides the application owning `entry`.
    @discardableResult
    func hideApp(_ entry: SwitcherWindowEntry) -> Bool {
        NSRunningApplication(processIdentifier: pid_t(entry.ownerPID))?.hide() ?? false
    }

    /// Requests graceful termination of the application owning `entry`.
    @discardableResult
    func quitApp(_ entry: SwitcherWindowEntry) -> Bool {
        NSRunningApplication(processIdentifier: pid_t(entry.ownerPID))?.terminate() ?? false
    }

    /// Snaps `entry` into `slot` via `WindowManagerService` and raises that window immediately
    /// so the user sees it move into place behind the translucent Liquid Glass switcher HUD.
    @discardableResult
    func placeWindow(_ entry: SwitcherWindowEntry, slot: WindowSwitcherPlacementSlot) -> WindowSnapOutcome {
        let pid = pid_t(entry.ownerPID)
        let wid = CGWindowID(entry.id)

        if let app = NSRunningApplication(processIdentifier: pid), app.isHidden {
            app.unhide()
        }

        let outcome = WindowManagerService.shared.perform(
            slot.snapAction,
            onWindowID: wid,
            pid: pid
        )

        if case .applied = outcome,
           let windowElement = WindowManagerService.shared.findWindowElement(pid: pid, windowID: wid)
        {
            AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeout)
            _ = AXUIElementPerformAction(windowElement, kAXRaiseAction as CFString)
        }

        return outcome
    }

    // MARK: - Private Helpers

    private func fetchOnScreenWindowIDs() -> Set<CGWindowID> {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var ids: Set<CGWindowID> = []
        ids.reserveCapacity(rawList.count)
        for info in rawList {
            if let num = info[kCGWindowNumber as String] as? NSNumber {
                let wid = CGWindowID(num.uint32Value)
                if wid != 0 {
                    ids.insert(wid)
                }
            }
        }
        return ids
    }

    private func resolveScreenIndex(
        forAXFrame axFrame: CGRect,
        primaryScreenHeight: CGFloat,
        sortedVisibleFrames: [CGRect]
    ) -> Int {
        guard primaryScreenHeight > 0, !sortedVisibleFrames.isEmpty else {
            return 0
        }
        let appKitFrame = WindowSnapGeometry.accessibilityToAppKit(
            axFrame,
            primaryScreenFrameHeight: primaryScreenHeight
        )
        return WindowSnapGeometry.screenIndex(for: appKitFrame, in: sortedVisibleFrames) ?? 0
    }

    private func copyElementAttribute(
        _ attribute: CFString,
        from element: AXUIElement
    ) -> AXUIElement? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(valueRef, to: AXUIElement.self)
    }

    private func copyElementArrayAttribute(
        _ attribute: CFString,
        from element: AXUIElement
    ) -> [AXUIElement]? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == CFArrayGetTypeID() else {
            return nil
        }
        let array = unsafeDowncast(valueRef, to: CFArray.self)
        let count = CFArrayGetCount(array)
        var elements: [AXUIElement] = []
        elements.reserveCapacity(count)
        for index in 0..<count {
            guard let rawPointer = CFArrayGetValueAtIndex(array, index) else { continue }
            let item = Unmanaged<AnyObject>.fromOpaque(rawPointer).takeUnretainedValue()
            if CFGetTypeID(item) == AXUIElementGetTypeID() {
                elements.append(unsafeDowncast(item, to: AXUIElement.self))
            }
        }
        return elements
    }

    private func copyStringAttribute(
        _ attribute: CFString,
        from element: AXUIElement
    ) -> String? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == CFStringGetTypeID() else {
            return nil
        }
        return unsafeDowncast(valueRef, to: CFString.self) as String
    }

    private func copyBoolAttribute(
        _ attribute: CFString,
        from element: AXUIElement
    ) -> Bool? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == CFBooleanGetTypeID() else {
            return nil
        }
        return CFBooleanGetValue(unsafeDowncast(valueRef, to: CFBoolean.self))
    }

    private func readFrame(of window: AXUIElement) -> CGRect? {
        guard let origin = readPosition(of: window),
              let size = readSize(of: window),
              size.width > 0,
              size.height > 0
        else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private func readPosition(of window: AXUIElement) -> CGPoint? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeDowncast(valueRef, to: AXValue.self)
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else {
            return nil
        }
        return point
    }

    private func readSize(of window: AXUIElement) -> CGSize? {
        var valueRef: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &valueRef)
        guard error == .success, let valueRef, CFGetTypeID(valueRef) == AXValueGetTypeID() else {
            return nil
        }
        let axValue = unsafeDowncast(valueRef, to: AXValue.self)
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else {
            return nil
        }
        return size
    }
}
