import AppKit
import CapiCore
import SwiftUI

/// Single-sheet Spotlight Launcher Header sitting directly on the primary Liquid Glass shell
/// without inner box-in-box borders, housing the 3D Titanium Silver Mascot, multiline composer,
/// clipboard shortcut pill, and progressive Row 2 soft-capsule Agent controls.
struct LauncherSearchWellView: View {
    @Bindable var model: CapiAppModel
    let palette: FlexokiPalette
    let surface: LauncherSurfacePalette

    @Namespace private var routeNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private enum TrailingWellAction: Equatable {
        case clipboard
        case send
        case none
    }

    private var trimmedQuery: String {
        model.launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isInDetailStage: Bool {
        model.launcherStageMode != .idle
    }

    private var placeholderText: String {
        switch model.launcherStageMode {
        case .idle:
            return "搜索…"
        case .running:
            return "补充说明…"
        case .fast, .recall:
            return "追问…"
        case .meeting:
            return "会议中进行…"
        }
    }

    private var isLiveMeetingTrayRowVisible: Bool {
        !isInDetailStage
            && !model.isQuickNoteCommand
            && !model.isAgentComposeIntent
            && trimmedQuery.isEmpty
    }

    private var shouldShowWellMeetingPill: Bool {
        (model.isMeetingRecording || model.isFinalizingMeeting)
            && model.launcherStageMode != .meeting
            && !isLiveMeetingTrayRowVisible
    }

    private var trailingWellAction: TrailingWellAction {
        if !isInDetailStage
            && trimmedQuery.isEmpty
            && model.launcherPastedChips.isEmpty
            && !model.preferences.clipboardHotkey.isDisabled
        {
            return .clipboard
        }
        if isInDetailStage && (!trimmedQuery.isEmpty || !model.launcherPastedChips.isEmpty) {
            return .send
        }
        return .none
    }

    private var showsBottomHairline: Bool {
        !model.isAgentComposeIntent || isInDetailStage || model.quickNotePayload != nil
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        VStack(spacing: 0) {
            VStack(spacing: 0) {
                rowOne(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                    .frame(minHeight: 30.z(z))

                if model.isAgentComposeIntent {
                    agentBar(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                        .padding(.top, 9.z(z))
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                }
            }
            .padding(.horizontal, 18.z(z))
            .padding(.top, 10.z(z))
            .padding(.bottom, 10.z(z))

            if showsBottomHairline {
                Rectangle()
                    .fill(increaseContrast ? resolvedSurface.hairlineHC : resolvedSurface.hairline)
                    .frame(height: 1)
                    .padding(.horizontal, 14.z(z))
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.isAgentComposeIntent
        )
        .onChange(of: model.launcherAgentRoute) { _, newRoute in
            guard !model.isSnapshotMode else { return }
            switch newRoute {
            case .background:
                model.mascot.impulse(squash: 0.93, nodPitch: 0.22)
            case .fastAnswer:
                model.mascot.impulse(hopVy: -28, roll: 0.12, wideMs: 400)
            }
        }
    }

    // MARK: - Row 1

    private func rowOne(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let composerHeightBinding = Binding<CGFloat>(
            get: { model.launcherComposerHeight },
            set: { model.updateLauncherComposerHeight($0) }
        )
        let activePlaceholder = !model.launcherPastedChips.isEmpty && trimmedQuery.isEmpty
            ? "补充指令，或直接回车处理…"
            : placeholderText

        return HStack(alignment: .top, spacing: 0) {
            if isInDetailStage {
                Button {
                    model.returnToLauncherIdleStage()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.ink2)
                        .frame(width: 24.z(z), height: 24.z(z))
                        .background {
                            Circle()
                                .fill(resolvedSurface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Circle()
                                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                .padding(.top, 3.z(z))
                .padding(.trailing, 8.z(z))
                .accessibilityLabel("返回")
                .capiKeyboardBinding("Esc")
                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
            }

            MascotLeadingAccessoryView(
                mascot: model.mascot,
                isInDetailStage: isInDetailStage,
                isSnapshotMode: model.isSnapshotMode,
                reduceMotion: reduceMotion,
                surface: resolvedSurface
            ) {
                model.returnToLauncherIdleStage()
            }

            VStack(alignment: .leading, spacing: 6.z(z)) {
                if !model.launcherPastedChips.isEmpty {
                    SmartPastedChipStripView(
                        chips: model.launcherPastedChips,
                        surface: resolvedSurface,
                        isSnapshotMode: model.isSnapshotMode,
                        onExpand: { chip in model.expandLauncherPastedChip(chip) },
                        onRemove: { id in model.removeLauncherPastedChip(id: id) }
                    )
                    .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                }

                ExpandingComposerField(
                    text: $model.launcherQuery,
                    unscaledContentHeight: composerHeightBinding,
                    placeholder: activePlaceholder,
                    palette: palette,
                    surfacePalette: resolvedSurface,
                    fontSize: 15.5,
                    maxLines: 5,
                    minRowHeight: model.launcherPastedChips.isEmpty ? 30 : 24,
                    fieldIdentifier: "launcher",
                    focusTrigger: model.searchFocusTrigger,
                    allowsVerticalListNavigation: !model.isAgentComposeIntent && model.launcherStageMode == .idle,
                    isSnapshotMode: model.isSnapshotMode,
                    onInterceptPaste: { ComposerPastedChip.evaluatePaste($0) },
                    onApplyPasteExtraction: { extraction in
                        model.appendLauncherPastedChips(extraction.chips)
                    },
                    onDeleteBackwardWhenEmpty: {
                        model.removeLastLauncherPastedChip()
                    },
                    onMoveUp: { model.moveSelection(delta: -1) },
                    onMoveDown: { model.moveSelection(delta: 1) },
                    onReturn: { cmd in model.handleReturn(commandModifier: cmd) },
                    onTab: { shift in model.handleTab(shiftPressed: shift) },
                    onEscape: { model.handleEscape() }
                )
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: activePlaceholder
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(
                CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.launcherPastedChips.isEmpty
            )

            if shouldShowWellMeetingPill {
                Button {
                    model.launcherQuery = ""
                    model.launcherStageMode = .meeting
                } label: {
                    HStack(spacing: 5.z(z)) {
                        if model.isMeetingRecording {
                            Image(systemName: "record.circle.fill")
                                .font(.system(size: 10.z(z), weight: .semibold))
                                .foregroundStyle(resolvedSurface.accentDanger)
                                .symbolEffect(
                                    .pulse,
                                    options: .repeating,
                                    isActive: !reduceMotion && !model.isSnapshotMode
                                )
                                .accessibilityHidden(true)

                            HStack(spacing: 3.z(z)) {
                                Text("REC")
                                    .font(.system(size: 10.z(z), weight: .semibold, design: .monospaced))
                                Text(CockpitDurationFormatter.format(seconds: model.currentMeetingElapsedSeconds))
                                    .font(.system(size: 10.5.z(z), weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .contentTransition(
                                        reduceMotion || model.isSnapshotMode
                                            ? .opacity
                                            : .numericText(countsDown: false)
                                    )
                                    .animation(
                                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                                        value: model.currentMeetingElapsedSeconds
                                    )
                            }
                            .foregroundStyle(resolvedSurface.ink)
                        } else {
                            Image(systemName: "waveform")
                                .font(.system(size: 10.z(z), weight: .semibold))
                                .foregroundStyle(resolvedSurface.accentSky)
                                .symbolEffect(
                                    .variableColor.iterative,
                                    options: .repeating,
                                    isActive: !reduceMotion && !model.isSnapshotMode
                                )
                                .accessibilityHidden(true)
                            Text("整理纪要…")
                                .font(.system(size: 10.5.z(z), weight: .semibold))
                                .foregroundStyle(resolvedSurface.ink2)
                        }
                    }
                    .padding(.horizontal, 8.z(z))
                    .frame(height: 26.z(z))
                    .background {
                        Capsule()
                            .fill(resolvedSurface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                        }
                    }
                }
                .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                .padding(.top, 2.z(z))
                .padding(.leading, 6.z(z))
                .accessibilityLabel(model.isMeetingRecording ? "查看进行中的会议录音" : "查看会议纪要生成进度")
                .capiKeyboardBinding("⌃⌘M")
                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
            }

            Group {
                switch trailingWellAction {
                case .clipboard:
                    Button {
                        model.enterClipboardHistory()
                    } label: {
                        HStack(spacing: 6.z(z)) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 10.5.z(z), weight: .medium))
                                .foregroundStyle(resolvedSurface.ink2)
                                .accessibilityHidden(true)
                            Text("剪贴板")
                                .font(.system(size: 11.z(z), weight: .medium))
                                .foregroundStyle(resolvedSurface.ink2)
                            Text(model.preferences.clipboardHotkey.compactLabel)
                                .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(resolvedSurface.ink3)
                        }
                        .padding(.horizontal, 9.z(z))
                        .frame(height: 26.z(z))
                        .background {
                            Capsule()
                                .fill(resolvedSurface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Capsule()
                                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                            }
                        }
                    }
                    .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                    .padding(.top, 2.z(z))
                    .padding(.leading, 8.z(z))
                    .accessibilityLabel("打开剪贴板历史")
                    .capiKeyboardBinding("⇧⌘V")
                    .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))

                case .send:
                    sendProminentButton(accessibilityLabel: "发送")
                        .padding(.top, 3.z(z))
                        .padding(.leading, 8.z(z))
                        .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))

                case .none:
                    EmptyView()
                }
            }
            .animation(
                CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: trailingWellAction
            )
        }
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: isInDetailStage
        )
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: shouldShowWellMeetingPill
        )
    }

    // MARK: - Row 2: Progressive Agent Composer Bar

    private func agentBar(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let config = model.cockpitAgentConfig
        let effortShort = config.selectedEffortID == "medium" ? "Auto" : config.effortShortLabel
        let engineText: String = {
            if config.selectedModelID == "default" || config.selectedModelID.isEmpty {
                return config.selectedHarnessShortName
            }
            return "\(config.selectedHarnessShortName) · \(config.compactModelShortLabel)"
        }()

        return HStack(spacing: 8.z(z)) {
            routeSelectorGroup(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)

            Spacer(minLength: 8.z(z))

            HStack(spacing: 6.z(z)) {
                Button {
                    guard !model.isSnapshotMode else { return }
                    presentEngineAndModelMenu(config: config)
                } label: {
                    spotlightMenuPill(
                        text: engineText,
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    )
                }
                .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                .fixedSize()
                .accessibilityLabel("切换执行引擎与模型")
                .capiKeyboardBinding("⇧⌘E")

                Button {
                    guard !model.isSnapshotMode else { return }
                    presentEffortMenu(config: config)
                } label: {
                    spotlightMenuPill(
                        text: effortShort,
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    )
                }
                .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                .fixedSize()
                .accessibilityLabel("调整思考强度")
                .capiKeyboardBinding("⇧⌘T")

                sendProminentButton(accessibilityLabel: "发送任务")
            }
        }
        .frame(height: 26.z(z))
    }

    private func sendProminentButton(accessibilityLabel: String) -> some View {
        Button {
            model.handleReturn(commandModifier: false)
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 11.z(z), weight: .bold))
                .frame(width: 18.z(z), height: 18.z(z))
        }
        .capiGlassPillButton(
            prominent: true,
            shape: .circle,
            tintKind: .accent,
            reduceMotion: reduceMotion,
            isSnapshotMode: model.isSnapshotMode
        )
        .accessibilityLabel(accessibilityLabel)
        .capiKeyboardBinding("↵")
    }

    private func spotlightMenuPill(
        text: String,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        HStack(spacing: 4.z(z)) {
            Text(text)
                .font(.system(size: 11.5.z(z), weight: .medium))
                .foregroundStyle(resolvedSurface.ink2)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8.5.z(z), weight: .semibold))
                .foregroundStyle(resolvedSurface.ink3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 9.z(z))
        .frame(height: 26.z(z))
        .background {
            Capsule(style: .continuous)
                .fill(resolvedSurface.pillBg)
        }
        .overlay {
            if increaseContrast {
                Capsule(style: .continuous)
                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
            }
        }
        .contentShape(Capsule(style: .continuous))
    }

    private func routeSelectorGroup(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        HStack(spacing: 2.z(z)) {
            routeOptionButton(
                title: "后台",
                symbol: "desktopcomputer",
                route: .background,
                resolvedSurface: resolvedSurface,
                increaseContrast: increaseContrast
            )
            routeOptionButton(
                title: "快答",
                symbol: "bolt",
                route: .fastAnswer,
                resolvedSurface: resolvedSurface,
                increaseContrast: increaseContrast
            )
        }
        .padding(2.z(z))
        .background {
            Capsule(style: .continuous)
                .fill(resolvedSurface.pillBg)
        }
        .overlay {
            if increaseContrast {
                Capsule(style: .continuous)
                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
            }
        }
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.launcherAgentRoute
        )
    }

    private func routeOptionButton(
        title: String,
        symbol: String,
        route: LauncherAgentRoute,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let isActive = (model.launcherAgentRoute == route)
        return Button {
            model.launcherAgentRoute = route
        } label: {
            HStack(spacing: 4.5.z(z)) {
                Image(systemName: symbol)
                    .font(.system(size: 10.z(z), weight: .medium))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 11.5.z(z), weight: .medium))
            }
            .foregroundStyle(isActive ? resolvedSurface.ink : resolvedSurface.ink2)
            .padding(.horizontal, 10.z(z))
            .frame(height: 22.z(z))
            .background {
                if isActive {
                    let pill = Capsule(style: .continuous)
                        .fill(resolvedSurface.pillActiveBg)
                        .overlay {
                            if increaseContrast {
                                Capsule(style: .continuous)
                                    .strokeBorder(resolvedSurface.selectedRowStroke, lineWidth: 1)
                            }
                        }
                    if !reduceMotion && !model.isSnapshotMode {
                        pill.matchedGeometryEffect(id: "route", in: routeNS)
                    } else {
                        pill
                    }
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(WellControlButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : [.isButton])
        .capiKeyboardBinding("Tab")
    }

    // MARK: - Native AppKit Menu Popups (preserves custom Spotlight pill chrome in live views)

    @MainActor
    private func makeMenuItem(
        title: String,
        isSelected: Bool,
        boxes: inout [LauncherMenuActionBox],
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let box = LauncherMenuActionBox(action)
        boxes.append(box)
        let item = NSMenuItem(
            title: title,
            action: #selector(LauncherMenuActionBox.invoke(_:)),
            keyEquivalent: ""
        )
        item.target = box
        item.isEnabled = true
        item.state = isSelected ? .on : .off
        return item
    }

    @MainActor
    private func menuPopupScreenAnchor(fallbackRightOffset: CGFloat) -> NSPoint {
        if let ev = NSApp.currentEvent,
           [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp].contains(ev.type),
           let win = ev.window
        {
            let winPt = ev.locationInWindow
            return win.convertPoint(toScreen: NSPoint(x: winPt.x - 16, y: winPt.y - 12))
        }
        if let win = NSApp.keyWindow {
            return NSPoint(x: win.frame.maxX - fallbackRightOffset, y: win.frame.maxY - 96)
        }
        return NSEvent.mouseLocation
    }

    @MainActor
    private func presentEngineAndModelMenu(config: CockpitAgentConfig) {
        let menu = NSMenu(title: "执行引擎与模型")
        menu.autoenablesItems = false
        var boxes: [LauncherMenuActionBox] = []

        menu.addItem(.sectionHeader(title: "执行引擎"))
        for harness in config.supportedHarnesses {
            let suffix = harness.isAvailable ? "" : "（\(harness.statusText)）"
            menu.addItem(
                makeMenuItem(
                    title: "\(harness.name)\(suffix)",
                    isSelected: harness.id == config.selectedHarnessID,
                    boxes: &boxes
                ) { [model] in
                    model.selectPreferredHarness(id: harness.id)
                    model.mascot.impulse(squash: 0.93, roll: 0.11)
                }
            )
        }

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "\(config.selectedHarnessShortName) 模型"))
        for option in config.availableModels {
            menu.addItem(
                makeMenuItem(
                    title: option.title,
                    isSelected: option.id == config.selectedModelID,
                    boxes: &boxes
                ) { [model] in
                    model.selectPreferredModel(id: option.id)
                    model.mascot.impulse(squash: 0.93, roll: 0.11)
                }
            )
        }

        let anchor = menuPopupScreenAnchor(fallbackRightOffset: 200)
        withExtendedLifetime(boxes) {
            _ = menu.popUp(positioning: nil, at: anchor, in: nil)
        }
    }

    @MainActor
    private func presentEffortMenu(config: CockpitAgentConfig) {
        let menu = NSMenu(title: "思考强度")
        menu.autoenablesItems = false
        var boxes: [LauncherMenuActionBox] = []

        for opt in config.effortOptions {
            let label = opt.id == "medium" ? "Auto · 均衡" : opt.displayName
            menu.addItem(
                makeMenuItem(
                    title: label,
                    isSelected: opt.id == config.selectedEffortID,
                    boxes: &boxes
                ) { [model] in
                    model.selectReasoningEffort(id: opt.id)
                    model.mascot.impulse(squash: 0.94, nodPitch: 0.18)
                }
            )
        }

        let anchor = menuPopupScreenAnchor(fallbackRightOffset: 120)
        withExtendedLifetime(boxes) {
            _ = menu.popUp(positioning: nil, at: anchor, in: nil)
        }
    }
}

@MainActor
private final class LauncherMenuActionBox: NSObject {
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

private struct WellControlButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    let isSnapshotMode: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.80 : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion && !isSnapshotMode ? 0.97 : 1.0)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: configuration.isPressed
            )
    }
}

/// Isolates 60fps `MascotController.rig` observations so animation ticks never invalidate
/// `LauncherSearchWellView` or trigger `SearchTextField.updateNSView` during active typing / IME composition.
private struct MascotLeadingAccessoryView: View {
    let mascot: MascotController
    let isInDetailStage: Bool
    let isSnapshotMode: Bool
    let reduceMotion: Bool
    let surface: LauncherSurfacePalette
    let onReturnIdle: () -> Void
    @Environment(\.capiZoom) private var z

    var body: some View {
        HStack(spacing: 0) {
            Button {
                if isInDetailStage {
                    onReturnIdle()
                } else {
                    mascot.impulse(hopVy: -48, squash: 0.85, roll: -0.14, happyMs: 1100)
                }
            } label: {
                ZStack {
                    TitaniumMascotView(
                        size: 36,
                        radius: 12.8,
                        rig: mascot.rig
                    )
                }
                .frame(width: 30.z(z).rounded(), height: 30.z(z).rounded())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .shadow(
                color: surface.isDark ? .black.opacity(0.26) : Color(hex: 0x121614, alpha: 0.18),
                radius: (surface.isDark ? 3.0 : 2.0).z(z),
                x: 0,
                y: 1.5.z(z)
            )
            .padding(.trailing, 10.z(z))
            .onHover { hovering in
                mascot.setHovering(hovering)
            }
            .accessibilityLabel("Kooro 形象")
            .capiKeyboardBinding("Esc")

            if mascot.isThinkingPhase {
                ThinkingDotsView(
                    color: surface.accentSky,
                    isAnimating: !isSnapshotMode && !reduceMotion
                )
                .padding(.trailing, 7.z(z))
                .transition(.opacity)
            }
        }
        .animation(
            CapiMotion.microFade(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: mascot.isThinkingPhase
        )
    }
}

/// Native SF Symbol variable-color thinking indicator displayed beside the mascot during active analysis (`isThinkingPhase`).
private struct ThinkingDotsView: View {
    let color: Color
    let isAnimating: Bool
    @Environment(\.capiZoom) private var z

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 12.z(z), weight: .bold))
            .foregroundStyle(color)
            .symbolEffect(
                .variableColor.iterative,
                options: .repeating,
                isActive: isAnimating
            )
            .accessibilityHidden(true)
    }
}
