import AppKit
import ApplicationServices
import CapiCore
import Darwin
import Foundation

/// Outcome of attempting to snap or move an application's window via Accessibility APIs.
enum WindowSnapOutcome: Equatable, Sendable {
    case applied(String)
    case accessibilityPermissionRequired
    case noFocusableWindow
    case failed(String)
}

typealias WindowSnapExecutionResult = WindowSnapOutcome

/// Manages macOS window snapping, multi-display movement, and pre-snap frame restoration
/// using public Accessibility (`AXUIElement`) APIs.
@MainActor
final class WindowManagerService {
    static let shared = WindowManagerService()

    private typealias AXUIElementGetWindowFn = @convention(c) (
        AXUIElement,
        UnsafeMutablePointer<CGWindowID>
    ) -> AXError

    /// Runtime-resolved `_AXUIElementGetWindow` (avoids private framework link-time dependencies).
    private static let axUIElementGetWindowFn: AXUIElementGetWindowFn? = {
        // Darwin `RTLD_DEFAULT` is `((void *) -2)`.
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "_AXUIElementGetWindow") else {
            return nil
        }
        return unsafeBitCast(symbol, to: AXUIElementGetWindowFn.self)
    }()

    private let maxCachedFrames: Int
    private let messagingTimeout: Float = 0.15
    private var previousFrames: [String: CGRect] = [:]
    private var previousFrameOrder: [String] = []

    init(maxCachedFrames: Int = 64) {
        self.maxCachedFrames = max(1, maxCachedFrames)
    }

    /// Snaps the frontmost (focused/main) window of a running application identified by `bundleID`.
    @discardableResult
    func snapFrontWindow(
        ofBundleIdentifier bundleID: String,
        action: WindowSnapAction
    ) -> WindowSnapExecutionResult {
        guard !bundleID.isEmpty else {
            return .noFocusableWindow
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated })
        guard let targetApp = running else {
            return .noFocusableWindow
        }
        return perform(action, on: targetApp)
    }

    /// Locates the `AXUIElement` corresponding to `windowID` for the process `pid`.
    func findWindowElement(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        guard AXIsProcessTrusted(), pid > 0, windowID != 0 else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)

        if let windows = copyElementArrayAttribute(kAXWindowsAttribute as CFString, from: appElement) {
            for window in windows {
                AXUIElementSetMessagingTimeout(window, messagingTimeout)
                if self.windowID(for: window) == windowID {
                    return window
                }
            }
        }

        for attribute in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
            if let window = copyElementAttribute(attribute, from: appElement) {
                AXUIElementSetMessagingTimeout(window, messagingTimeout)
                if self.windowID(for: window) == windowID {
                    return window
                }
            }
        }

        return nil
    }

    /// Performs `action` on the focused (or main) window of `targetApp`.
    @discardableResult
    func perform(
        _ action: WindowSnapAction,
        on targetApp: NSRunningApplication?
    ) -> WindowSnapOutcome {
        guard AXIsProcessTrusted() else {
            return .accessibilityPermissionRequired
        }

        guard let app = resolveTargetApplication(from: targetApp) else {
            return .noFocusableWindow
        }

        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeout)

        guard let windowElement = resolveTargetWindow(for: appElement) else {
            return .noFocusableWindow
        }

        return perform(action, onWindowElement: windowElement, pid: pid)
    }

    /// Performs `action` on a specific window identified by `windowID` and owning `pid`.
    @discardableResult
    func perform(
        _ action: WindowSnapAction,
        onWindowID windowID: CGWindowID,
        pid: pid_t
    ) -> WindowSnapOutcome {
        guard AXIsProcessTrusted() else {
            return .accessibilityPermissionRequired
        }

        guard let windowElement = findWindowElement(pid: pid, windowID: windowID) else {
            return .noFocusableWindow
        }

        return perform(action, onWindowElement: windowElement, pid: pid)
    }

    /// Performs `action` directly on a resolved `AXUIElement` window, unminimizing first if needed.
    @discardableResult
    func perform(
        _ action: WindowSnapAction,
        onWindowElement windowElement: AXUIElement,
        pid: pid_t
    ) -> WindowSnapOutcome {
        guard AXIsProcessTrusted() else {
            return .accessibilityPermissionRequired
        }

        AXUIElementSetMessagingTimeout(windowElement, messagingTimeout)

        if copyBoolAttribute(kAXMinimizedAttribute as CFString, from: windowElement) == true {
            _ = AXUIElementSetAttributeValue(
                windowElement,
                kAXMinimizedAttribute as CFString,
                kCFBooleanFalse
            )
        }

        guard let currentAXFrame = readFrame(of: windowElement) else {
            return .noFocusableWindow
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty,
              let primaryScreen = screens.first(where: { $0.frame.origin == .zero }) ?? screens.first
        else {
            return .failed("未检测到可用显示器")
        }

        let primaryScreenHeight = primaryScreen.frame.height
        let currentAppKitFrame = WindowSnapGeometry.accessibilityToAppKit(
            currentAXFrame,
            primaryScreenFrameHeight: primaryScreenHeight
        )

        let sortedVisibleFrames = WindowSnapGeometry.sortedScreenFrames(screens.map(\.visibleFrame))
        let currentScreenIndex = WindowSnapGeometry.screenIndex(
            for: currentAppKitFrame,
            in: sortedVisibleFrames
        ) ?? 0
        let currentScreenVisibleFrame = sortedVisibleFrames[currentScreenIndex]

        let cacheKey = makeCacheKey(pid: pid, window: windowElement)
        let storedPreviousFrame = previousFrames[cacheKey]

        if action == .restorePrevious, storedPreviousFrame == nil {
            return .failed("没有可恢复的窗口历史尺寸")
        }
        if (action == .nextDisplay || action == .previousDisplay), sortedVisibleFrames.count <= 1 {
            return .failed("当前仅连接单个显示器")
        }

        // Rectangle-style repeated-action cycling (1/2 -> 2/3 -> 1/3 -> 1/2) on consecutive side snaps.
        let isSideCycleContinuation = WindowSnapGeometry.isWindowInSideCycle(
            for: action,
            currentFrame: currentAppKitFrame,
            currentScreenVisibleFrame: currentScreenVisibleFrame,
            tolerance: 8
        )
        let effectiveAction = WindowSnapGeometry.resolvedActionForCycling(
            action,
            currentFrame: currentAppKitFrame,
            currentScreenVisibleFrame: currentScreenVisibleFrame,
            tolerance: 8
        )

        guard let targetAppKitFrame = WindowSnapGeometry.targetFrame(
            for: effectiveAction,
            currentFrame: currentAppKitFrame,
            currentScreenVisibleFrame: currentScreenVisibleFrame,
            allScreenVisibleFrames: sortedVisibleFrames,
            previousFrame: storedPreviousFrame
        ) else {
            return .failed("无法计算目标窗口尺寸")
        }

        // Persist the pre-snap frame BEFORE applying a snap preset so `restorePrevious` can undo it.
        // When continuing a side cycle (1/2 -> 2/3 -> 1/3), preserve the original pre-snap frame.
        let priorCachedFrame = storedPreviousFrame
        let shouldPersistPreSnap = (effectiveAction != .restorePrevious)
            && !(isSideCycleContinuation && storedPreviousFrame != nil)
        if shouldPersistPreSnap {
            storePreviousFrame(currentAppKitFrame, forKey: cacheKey)
        }

        let targetAXFrame = WindowSnapGeometry.appKitToAccessibility(
            targetAppKitFrame,
            primaryScreenFrameHeight: primaryScreenHeight
        )

        switch applyFrame(targetAXFrame, to: windowElement) {
        case .success:
            if effectiveAction == .restorePrevious {
                removePreviousFrame(forKey: cacheKey)
            }
            return .applied("已执行\(effectiveAction.displayName)")
        case .failure(let message):
            if shouldPersistPreSnap {
                if let priorCachedFrame {
                    storePreviousFrame(priorCachedFrame, forKey: cacheKey)
                } else {
                    removePreviousFrame(forKey: cacheKey)
                }
            }
            return .failed(message)
        }
    }

    // MARK: - Previous Frame Cache

    private func storePreviousFrame(_ frame: CGRect, forKey key: String) {
        previousFrames[key] = frame
        previousFrameOrder.removeAll { $0 == key }
        previousFrameOrder.append(key)

        while previousFrameOrder.count > maxCachedFrames {
            let evictedKey = previousFrameOrder.removeFirst()
            previousFrames.removeValue(forKey: evictedKey)
        }
    }

    private func removePreviousFrame(forKey key: String) {
        previousFrames.removeValue(forKey: key)
        previousFrameOrder.removeAll { $0 == key }
    }

    private func makeCacheKey(pid: pid_t, window: AXUIElement) -> String {
        if let wid = windowID(for: window) {
            return "\(pid):wid:\(wid)"
        }
        let hashToken = String(CFHash(window))
        if let identifier = copyStringAttribute(kAXIdentifierAttribute as CFString, from: window),
           !identifier.isEmpty
        {
            return "\(pid):\(identifier)-\(hashToken)"
        }
        return "\(pid):\(hashToken)"
    }

    // MARK: - Accessibility Resolution

    private func windowID(for element: AXUIElement) -> CGWindowID? {
        guard let fn = Self.axUIElementGetWindowFn else {
            return nil
        }
        var wid: CGWindowID = 0
        let error = fn(element, &wid)
        guard error == .success, wid != 0 else {
            return nil
        }
        return wid
    }

    private func resolveTargetApplication(from targetApp: NSRunningApplication?) -> NSRunningApplication? {
        if let targetApp, !targetApp.isTerminated {
            return targetApp
        }
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            return frontmost
        }
        return nil
    }

    private func resolveTargetWindow(
        for appElement: AXUIElement
    ) -> AXUIElement? {
        if let focused = copyElementAttribute(kAXFocusedWindowAttribute as CFString, from: appElement) {
            AXUIElementSetMessagingTimeout(focused, messagingTimeout)
            if readFrame(of: focused) != nil {
                return focused
            }
        }

        if let main = copyElementAttribute(kAXMainWindowAttribute as CFString, from: appElement) {
            AXUIElementSetMessagingTimeout(main, messagingTimeout)
            if readFrame(of: main) != nil {
                return main
            }
        }

        if let windows = copyElementArrayAttribute(kAXWindowsAttribute as CFString, from: appElement) {
            for window in windows {
                AXUIElementSetMessagingTimeout(window, messagingTimeout)
                if readFrame(of: window) != nil {
                    return window
                }
            }
        }

        return nil
    }

    // MARK: - Accessibility Attribute Helpers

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

    private enum FrameApplyResult {
        case success
        case failure(String)
    }

    private func applyFrame(_ targetAXFrame: CGRect, to window: AXUIElement) -> FrameApplyResult {
        // Resize -> move -> resize handles cross-display transitions cleanly even when
        // moving between screens of different resolutions.
        let firstSizeError = writeSize(targetAXFrame.size, to: window)
        let positionError = writePosition(targetAXFrame.origin, to: window)
        let secondSizeError = writeSize(targetAXFrame.size, to: window)

        if positionError == .success || secondSizeError == .success || firstSizeError == .success {
            return .success
        }

        return .failure(
            "无法调整目标窗口位置或尺寸（AXError: position=\(positionError.rawValue), size=\(secondSizeError.rawValue)）"
        )
    }

    private func writePosition(_ point: CGPoint, to window: AXUIElement) -> AXError {
        var mutablePoint = point
        guard let axValue = AXValueCreate(.cgPoint, &mutablePoint) else {
            return .failure
        }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, axValue)
    }

    private func writeSize(_ size: CGSize, to window: AXUIElement) -> AXError {
        var mutableSize = size
        guard let axValue = AXValueCreate(.cgSize, &mutableSize) else {
            return .failure
        }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, axValue)
    }
}
