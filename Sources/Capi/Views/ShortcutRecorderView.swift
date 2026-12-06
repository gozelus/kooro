import AppKit
import CapiCore
import SwiftUI

/// Interactive macOS hotkey recorder supporting both bare modifier double-tap (`⌘⌘`, `⌥⌥`, `⌃⌃`, `⇧⇧`)
/// and standard modifier+key chords (`⇧⌘V`, etc.), with `Esc` cancel and `⌫`/`×` unbind.
struct ShortcutRecorderView: View {
    let title: String
    @Binding var binding: HotkeyBinding
    let palette: FlexokiPalette
    var isSnapshotMode: Bool = false
    var onRecordingStateChanged: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    @State private var isRecording = false
    @State private var eventMonitor: Any?
    @State private var activeSingleModifier: ModifierTapKey?
    @State private var singleModifierInvalidated = false
    @State private var lastSingleReleaseTime: TimeInterval?
    @State private var lastSingleReleaseKey: ModifierTapKey?

    var body: some View {
        let increaseContrast = (colorSchemeContrast == .increased)
        let resolvedPalette = palette.resolved(increaseContrast: increaseContrast)

        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isRecording {
                            Image(systemName: "record.circle")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color(nsColor: .systemRed))
                                .symbolEffect(
                                    .pulse,
                                    options: .repeating,
                                    isActive: !reduceMotion && !isSnapshotMode
                                )
                                .accessibilityHidden(true)
                        }

                        Text(isRecording ? "按下组合键或连按修饰键…" : binding.displayLabel)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .foregroundStyle(
                                isRecording
                                    ? Color.accentColor
                                    : (binding.isDisabled ? resolvedPalette.textSecondary : resolvedPalette.textPrimary)
                            )
                            .contentTransition(.opacity)
                    }
                    .frame(minWidth: 140, minHeight: 22)
                }
                .capiSystemButton(
                    prominent: false,
                    tintKind: isRecording ? .accent : .neutral,
                    isSnapshotMode: isSnapshotMode
                )
                .accessibilityLabel("录制\(title)快捷键")
                .accessibilityValue(isRecording ? "正在录制快捷键" : binding.displayLabel)

                if !binding.isDisabled && !isRecording {
                    Button {
                        binding = .disabled
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(resolvedPalette.textSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("清除\(title)快捷键")
                    .accessibilityLabel("清除\(title)快捷键")
                    .transition(CapiMotion.popTransition(reduceMotion: reduceMotion, scale: 0.85))
                }
            }
            .animation(
                CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: isRecording
            )
            .animation(
                CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: binding.isDisabled
            )

            if binding.conflictsWithInputSourceSwitch {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .symbolRenderingMode(.multicolor)
                        .symbolEffect(
                            .bounce,
                            value: (reduceMotion || isSnapshotMode) ? false : binding.conflictsWithInputSourceSwitch
                        )
                        .accessibilityHidden(true)
                    Text("可能与 macOS 切换输入法快捷键冲突")
                        .font(.system(size: 11, weight: .regular))
                }
                .foregroundStyle(resolvedPalette.pinned)
                .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .top))
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: binding.conflictsWithInputSourceSwitch
        )
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        activeSingleModifier = nil
        singleModifierInvalidated = false
        lastSingleReleaseTime = nil
        lastSingleReleaseKey = nil
        onRecordingStateChanged?(true)

        if !isSnapshotMode, let app = NSApp {
            NSAccessibility.post(
                element: app,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: "正在录制快捷键，\(title)",
                    .priority: NSAccessibilityPriorityLevel.high.rawValue
                ]
            )
        }

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handleRecordedEvent(event)
        }
    }

    private func stopRecording() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        if isRecording {
            isRecording = false
            onRecordingStateChanged?(false)
        }
    }

    private func handleRecordedEvent(_ event: NSEvent) -> NSEvent? {
        guard isRecording else { return event }

        if event.type == .keyDown {
            let keyCode = UInt32(event.keyCode)
            let mods = convertModifiers(event.modifierFlags)

            // Esc cancels recording without modifying binding
            if keyCode == VirtualKeyCode.escape && mods.isEmpty {
                stopRecording()
                return nil
            }
            // Bare Backspace/Delete unbinds
            if (keyCode == VirtualKeyCode.delete || keyCode == 117) && mods.isEmpty {
                binding = .disabled
                stopRecording()
                return nil
            }
            // Standard chord requires at least one modifier (or a Function key F1–F12)
            let isFunctionKey = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111].contains(keyCode)
            if !mods.isEmpty || isFunctionKey {
                binding = .keyChord(keyCode: keyCode, modifiers: mods)
                stopRecording()
                return nil
            }
            return nil
        }

        if event.type == .flagsChanged {
            let tracked = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let now = ProcessInfo.processInfo.systemUptime

            if let single = singleModifierKey(from: tracked) {
                if activeSingleModifier == nil && !singleModifierInvalidated {
                    activeSingleModifier = single
                } else if activeSingleModifier != single {
                    singleModifierInvalidated = true
                }
            } else if tracked.isEmpty {
                defer {
                    activeSingleModifier = nil
                    singleModifierInvalidated = false
                }
                guard let released = activeSingleModifier, !singleModifierInvalidated else {
                    lastSingleReleaseTime = nil
                    lastSingleReleaseKey = nil
                    return nil
                }

                if let prevTime = lastSingleReleaseTime,
                   lastSingleReleaseKey == released,
                   (now - prevTime) <= 0.45
                {
                    binding = .doubleModifier(released)
                    stopRecording()
                } else {
                    lastSingleReleaseTime = now
                    lastSingleReleaseKey = released
                }
            } else {
                activeSingleModifier = nil
                singleModifierInvalidated = true
                lastSingleReleaseTime = nil
                lastSingleReleaseKey = nil
            }
            return nil
        }

        return event
    }

    private func convertModifiers(_ flags: NSEvent.ModifierFlags) -> HotkeyModifiers {
        var result: HotkeyModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }

    private func singleModifierKey(from flags: NSEvent.ModifierFlags) -> ModifierTapKey? {
        switch flags {
        case .command: return .command
        case .option: return .option
        case .control: return .control
        case .shift: return .shift
        default: return nil
        }
    }
}
