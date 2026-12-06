import AppKit
import ApplicationServices
import CapiCore
import Foundation

/// Writes clipboard entries back to `NSPasteboard.general` and optionally synthesizes `⌘V`
/// into the previously active application when Accessibility permission is granted.
@MainActor
enum PasteService {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to display the Accessibility permission dialog for Capi.
    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Copies `entry` onto `NSPasteboard.general` and notifies `monitor` to skip self-capture.
    @discardableResult
    static func writeToPasteboard(
        entry: ClipboardEntry,
        store: ClipboardStore,
        monitor: ClipboardMonitor?
    ) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()

        let success: Bool
        switch entry.content {
        case .text(let value):
            success = pb.setString(value, forType: .string)
        case .url(let value):
            let textOK = pb.setString(value, forType: .string)
            if let url = URL(string: value) {
                pb.setString(url.absoluteString, forType: .URL)
            }
            success = textOK
        case .color(let color):
            success = pb.setString(color.originalString, forType: .string)
        case .image(let metadata):
            let url = store.imageURL(for: metadata)
            if let data = try? Data(contentsOf: url) {
                success = pb.setData(data, forType: .png)
            } else {
                success = false
            }
        case .filePaths(let paths):
            let urls = paths.map { NSURL(fileURLWithPath: $0) }
            success = pb.writeObjects(urls)
        }

        if success {
            monitor?.markSelfWrite()
        }
        return success
    }

    /// Writes plain text onto `NSPasteboard.general` and optionally marks `monitor` to skip self-capture.
    @discardableResult
    static func copyText(
        _ text: String,
        monitor: ClipboardMonitor?,
        skipSelfCapture: Bool = false
    ) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        let ok = pb.setString(text, forType: .string)
        if ok && skipSelfCapture {
            monitor?.markSelfWrite()
        }
        return ok
    }

    /// Copies `text`, dismisses the panel, restores focus to `targetApp`, and synthesizes `⌘V`
    /// if `autoPaste` is enabled and Accessibility permission is granted.
    @discardableResult
    static func pasteText(
        _ text: String,
        monitor: ClipboardMonitor?,
        targetApp: NSRunningApplication?,
        autoPaste: Bool,
        hidePanel: () -> Void
    ) -> Bool {
        guard copyText(text, monitor: monitor, skipSelfCapture: true) else {
            return false
        }
        return dispatchAutoPaste(targetApp: targetApp, autoPaste: autoPaste, hidePanel: hidePanel)
    }

    /// Copies `entry`, dismisses the panel, restores focus to `targetApp`, and synthesizes `⌘V`
    /// if `autoPaste` is enabled and Accessibility permission is granted.
    /// Returns `true` if auto-paste was dispatched, `false` if copy-only.
    @discardableResult
    static func paste(
        entry: ClipboardEntry,
        store: ClipboardStore,
        monitor: ClipboardMonitor?,
        targetApp: NSRunningApplication?,
        autoPaste: Bool,
        hidePanel: () -> Void
    ) -> Bool {
        guard writeToPasteboard(entry: entry, store: store, monitor: monitor) else {
            return false
        }
        return dispatchAutoPaste(targetApp: targetApp, autoPaste: autoPaste, hidePanel: hidePanel)
    }

    private static func dispatchAutoPaste(
        targetApp: NSRunningApplication?,
        autoPaste: Bool,
        hidePanel: () -> Void
    ) -> Bool {
        hidePanel()
        targetApp?.activate(options: [])

        guard autoPaste, isAccessibilityTrusted else {
            return false
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(55))
            synthesizeCommandV()
        }
        return true
    }

    private static func synthesizeCommandV() {
        let vKeyCode: CGKeyCode = 9
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
