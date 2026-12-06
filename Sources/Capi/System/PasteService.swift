import AppKit
import ApplicationServices
import CapiCore
import Foundation

/// Writes clipboard entries back to `NSPasteboard.general` and optionally synthesizes `⌘V`
/// into the previously active application when Accessibility permission is granted.
@MainActor
enum PasteService {
    private static var didPurgeStaleAccessibilityEntryThisLaunch = false

    static var isRunningUnderAutomatedTest: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil {
            return true
        }
        let args = Set(CommandLine.arguments)
        return !args.isDisjoint(with: [
            "--smoke-test",
            "--verify-uiux-gates",
            "--render-snapshots",
            "--verify-live-panel",
            "--test-live-panel"
        ])
    }

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Runs `tccutil reset Accessibility <bundleID>` on live interactive sessions to clear stale ad-hoc CDHash ghost toggles.
    static func runTCCReset(bundleIdentifier: String) {
        guard !isRunningUnderAutomatedTest, !bundleIdentifier.isEmpty else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", bundleIdentifier]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // Non-fatal if tccutil is unavailable.
        }
    }

    /// Prompts macOS to display the Accessibility permission dialog for Kooro.
    /// When untrusted, clears stale ad-hoc CDHash ghost entries at most once per process launch before prompting.
    @discardableResult
    static func requestAccessibilityPermission(cleaningStaleEntryOnce: Bool = true) -> Bool {
        if AXIsProcessTrusted() {
            return true
        }
        if cleaningStaleEntryOnce && !didPurgeStaleAccessibilityEntryThisLaunch {
            didPurgeStaleAccessibilityEntryThisLaunch = true
            runTCCReset(bundleIdentifier: "com.capi.app")
            runTCCReset(bundleIdentifier: "com.kooro.app")
        }
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Explicitly purges stale TCC entries, re-prompts macOS, and opens Privacy -> Accessibility.
    static func repairAndRequestAccessibilityPermission() {
        didPurgeStaleAccessibilityEntryThisLaunch = true
        runTCCReset(bundleIdentifier: "com.capi.app")
        runTCCReset(bundleIdentifier: "com.kooro.app")
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openAccessibilitySettings()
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
