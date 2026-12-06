import AppKit
import CapiCore
import SwiftUI

/// Single-Stream Personal Agent Cockpit (`380pt` wide) hosted inside the floating Liquid Glass shell.
/// Renders the top mascot bar with interactive capsule controls, concentric `14pt` drawers & worker strips,
/// continuous timeline stream (`.user`, `.capi`, `.meetingBrief`), and capsule Search-Well composer.
struct MenuBarCockpitView: View {
    let state: MenuBarCockpitState
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil
    var materialStyle: MaterialStyle = .liquidGlass
    var appliesRootSurface: Bool = true
    var callbacks: MenuBarCockpitCallbacks = MenuBarCockpitCallbacks()
    var isSnapshotMode: Bool = false

    private enum TopDrawer: Equatable {
        case brain
        case todos
        case guardrails
    }

    @State private var activeDrawer: TopDrawer?
    @State private var draftMessage: String = ""
    @State private var draftPastedChips: [ComposerPastedChip] = []
    @State private var draftComposerHeight: CGFloat = 18
    @State private var composerFocusTrigger: Int = 0
    @State private var hoveredTodoID: String?
    @State private var copiedStreamItemID: String?
    @State private var isPinnedToBottom: Bool = true
    @State private var hasUnseenStreamActivity: Bool = false
    @Namespace private var brainDrawerNamespace

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private let streamBottomAnchorID = "capi-single-stream-bottom-anchor"

    private var s: LauncherSurfacePalette {
        let base = surface ?? (palette.isDark ? .smokedDark : .frostedLight)
        return base.resolved(contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
    }

    private var isHighContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var isOpaqueMode: Bool {
        reduceTransparency || isSnapshotMode
    }

    private var resolvedInk: Color { s.ink }
    private var resolvedInk2: Color { s.ink2 }
    private var resolvedInk3: Color { s.ink3 }

    private var resolvedCardBg: Color {
        isOpaqueMode ? s.cardBgOpaque : s.cardBg
    }

    private var resolvedOpaqueBannerBg: Color {
        s.cardBgOpaque
    }

    private var resolvedWellBg: Color {
        isOpaqueMode ? s.contentOpaque : s.wellBg
    }

    private var resolvedUserBubbleBg: Color {
        if isOpaqueMode {
            return s.isDark ? Color(hex: 0x343A37) : Color(hex: 0xE6EAE7)
        }
        return s.pillActiveBg
    }

    private var resolvedCardBorder: Color { s.cardBorder }
    private var resolvedWellBorder: Color { s.wellBorder }
    private var resolvedPillBorder: Color { s.pillBorder }
    private var resolvedHairline: Color { s.hairline }

    private var resolvedStreamEntries: [ResolvedStreamEntry] {
        if !state.streamItems.isEmpty {
            return state.streamItems.map { ResolvedStreamEntry(item: $0, actionTargetID: $0.id) }
        }
        guard !state.tasks.isEmpty else { return [] }
        return synthesizeFallbackEntries(from: state.tasks)
    }

    private var resolvedActiveWorkers: [CockpitActiveWorker] {
        if !state.activeWorkers.isEmpty {
            return state.activeWorkers
        }
        return state.tasks
            .filter { $0.status == .running }
            .map { task in
                CockpitActiveWorker(
                    id: task.id,
                    title: task.promptSummary,
                    harnessName: task.harnessName,
                    elapsedSeconds: task.elapsedSeconds,
                    livePreview: task.liveOutputPreview
                )
            }
    }

    private var streamingInlineWorker: CockpitActiveWorker? {
        guard state.liveStreamingMarkdown != nil else { return nil }
        if let streamingID = state.liveStreamingEntryID,
           let matched = resolvedActiveWorkers.first(where: { $0.id == streamingID })
        {
            return matched
        }
        return resolvedActiveWorkers.last
    }

    /// Background workers not already represented by the inline bottom `liveStreamingCard`.
    /// Prevents rendering two loading cards simultaneously for a single active worker.
    private var backgroundOnlyWorkers: [CockpitActiveWorker] {
        guard let inlineWorker = streamingInlineWorker else {
            return resolvedActiveWorkers
        }
        return resolvedActiveWorkers.filter { $0.id != inlineWorker.id }
    }

    private var openTodoCount: Int {
        state.todos.filter { !$0.isCompleted }.count
    }

    private var hasOverdueTodo: Bool {
        state.todos.contains { $0.isOverdue && !$0.isCompleted }
    }

    private var canSendMessage: Bool {
        !draftPastedChips.isEmpty || !draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var streamRowTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .opacity
        )
    }

    private var isSingleLineComposer: Bool {
        draftPastedChips.isEmpty && draftComposerHeight <= 20
    }

    private struct ResolvedStreamEntry: Identifiable {
        let item: CockpitStreamItem
        let actionTargetID: String
        var id: String { item.id }
    }

    // MARK: - Body

    var body: some View {
        let content = VStack(spacing: 0) {
            topBar

            // Scoped drawer container so drawer transitions do not animate unrelated cockpit subtrees (A-10, M-28).
            VStack(spacing: 0) {
                if let drawer = activeDrawer {
                    drawerContent(drawer)
                        .padding(.horizontal, 8.z(z))
                        .padding(.top, 2.z(z))
                        .padding(.bottom, 4.z(z))
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion), value: activeDrawer)

            // Scoped live meeting strip container (A-18, M-29).
            VStack(spacing: 0) {
                if state.meeting.isRecording || state.meeting.isFinalizing {
                    liveMeetingStrip
                        .padding(.horizontal, 8.z(z))
                        .padding(.bottom, 4.z(z))
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion), value: state.meeting)

            // Scoped background-only workers strip (excludes the inline streaming turn to prevent duplicate loading cards).
            VStack(spacing: 0) {
                if !backgroundOnlyWorkers.isEmpty {
                    activeWorkersStrip
                        .padding(.horizontal, 8.z(z))
                        .padding(.bottom, 4.z(z))
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(
                isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion),
                value: backgroundOnlyWorkers.map(\.id)
            )

            // Scoped status banner container with semantic severity (A-03, M-29, PM-15).
            VStack(spacing: 0) {
                if let banner = state.statusBanner, !banner.isEmpty {
                    statusBannerRow(banner, severity: state.statusBannerSeverity)
                        .padding(.horizontal, 8.z(z))
                        .padding(.bottom, 4.z(z))
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(
                isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion),
                value: state.statusBanner
            )

            timelineStreamArea

            bottomComposerSection
        }
        .frame(width: 380.z(z).rounded())
        .onAppear {
            if !isSnapshotMode {
                composerFocusTrigger += 1
            }
        }

        if appliesRootSurface {
            content
                .capiContainerShape(cornerRadius: CapiRadius.shell.z(z))
                .launcherPanelSurface(
                    surface: s,
                    materialStyle: materialStyle,
                    isSnapshotMode: isSnapshotMode,
                    cornerRadius: CapiRadius.shell.z(z)
                )
                .transaction { transaction in
                    if isSnapshotMode {
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                }
        } else {
            content
        }
    }

    // MARK: - Top Bar (`48pt`)

    private var topBar: some View {
        HStack(spacing: 6.z(z)) {
            HStack(spacing: 6.z(z)) {
                TitaniumMascotView(
                    size: 24,
                    radius: 8.8,
                    rig: resolvedActiveWorkers.isEmpty ? .resting : .thinkingPreview
                )
                .accessibilityHidden(true)

                Text("Kooro")
                    .font(.system(size: 12.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)
            }
            .fixedSize(horizontal: true, vertical: false)

            brainSwitcherCapsule
                .layoutPriority(1)

            Spacer(minLength: 2.z(z))

            HStack(spacing: 4.z(z)) {
                meetingToggleButton
                todosDrawerButton
                guardrailsPeekButton
                settingsButton
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12.z(z))
        .padding(.top, 4.z(z))
        .frame(height: 48.z(z))
    }

    private var brainSwitcherCapsule: some View {
        let config = state.agentConfig
        let isReady = config.selectedHarness?.isAvailable ?? false
        let isOpen = activeDrawer == .brain
        let label = "\(config.selectedHarnessShortName) · \(config.compactModelShortLabel) · \(config.effortShortLabel)"

        return Button {
            toggleDrawer(.brain)
        } label: {
            HStack(spacing: 4.5.z(z)) {
                Circle()
                    .fill(isReady ? s.accentGreen : resolvedInk3)
                    .frame(width: 5.5.z(z), height: 5.5.z(z))
                    .accessibilityHidden(true)

                Text(label)
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.9)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk2)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .animation(
                        isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion),
                        value: isOpen
                    )
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8.z(z))
            .frame(height: 24.z(z))
            .contentShape(Capsule())
        }
        .buttonStyle(
            CockpitPillButtonStyle(
                surface: s,
                isActive: isOpen,
                isSnapshotMode: isSnapshotMode,
                shape: .capsule
            )
        )
        .help("切换 Kooro 大脑引擎、模型与思考强度")
        .accessibilityLabel("切换大脑引擎：\(label)")
    }

    @ViewBuilder
    private var meetingToggleButton: some View {
        if state.meeting.isRecording {
            Button {
                callbacks.onToggleMeetingRecording()
            } label: {
                HStack(spacing: 4.z(z)) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 8.5.z(z), weight: .semibold))
                        .contentTransition(isSnapshotMode || reduceMotion ? .identity : .symbolEffect(.replace))

                    Text("结束")
                        .font(.system(size: 10.5.z(z), weight: .semibold))

                    Text(state.meeting.formattedElapsed)
                        .font(.system(size: 9.5.z(z), weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                        .animation(
                            isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                            value: state.meeting.elapsedSeconds
                        )
                }
            }
            .capiGlassPillButton(
                prominent: true,
                shape: .capsule,
                tintKind: .destructive,
                reduceMotion: reduceMotion,
                isSnapshotMode: isSnapshotMode
            )
            .help("停止双轨会议录制并生成纪要")
            .accessibilityLabel("结束记会，已录制 \(state.meeting.formattedElapsed)")
        } else {
            Button {
                callbacks.onToggleMeetingRecording()
            } label: {
                HStack(spacing: 4.z(z)) {
                    if state.meeting.isFinalizing {
                        Image(systemName: "waveform")
                            .font(.system(size: 9.5.z(z), weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .capiVariableColorEffect(isActive: !isSnapshotMode && !reduceMotion)

                        Text("整理中")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk)
                    } else {
                        Image(systemName: "waveform")
                            .font(.system(size: 9.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                            .contentTransition(isSnapshotMode || reduceMotion ? .identity : .symbolEffect(.replace))

                        Text("记会")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk)
                    }
                }
                .padding(.horizontal, 8.z(z))
                .frame(height: 24.z(z))
                .contentShape(Capsule())
            }
            .buttonStyle(
                CockpitPillButtonStyle(
                    surface: s,
                    isActive: false,
                    isSnapshotMode: isSnapshotMode,
                    shape: .capsule
                )
            )
            .disabled(state.meeting.isFinalizing)
            .help("开始双轨多人会议录制")
            .accessibilityLabel(state.meeting.isFinalizing ? "正在整理会议纪要" : "开始记会")
        }
    }

    private var todosDrawerButton: some View {
        let isOpen = activeDrawer == .todos

        return Button {
            toggleDrawer(.todos)
        } label: {
            HStack(spacing: 3.5.z(z)) {
                if hasOverdueTodo {
                    Circle()
                        .fill(s.accentDanger)
                        .frame(width: 4.5.z(z), height: 4.5.z(z))
                        .accessibilityHidden(true)
                }

                Text("待办")
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedInk)

                Text("\(openTodoCount)")
                    .font(.system(size: 10.z(z), weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(hasOverdueTodo ? s.accentDanger : resolvedInk2)
                    .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                    .animation(
                        isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                        value: openTodoCount
                    )
            }
            .padding(.horizontal, 8.z(z))
            .frame(height: 24.z(z))
            .contentShape(Capsule())
        }
        .buttonStyle(
            CockpitPillButtonStyle(
                surface: s,
                isActive: isOpen,
                isSnapshotMode: isSnapshotMode,
                shape: .capsule
            )
        )
        .help("展开或收起多人待办抽屉")
        .accessibilityLabel("待办，未完成 \(openTodoCount) 项\(hasOverdueTodo ? "，有逾期项" : "")")
    }

    private var guardrailsPeekButton: some View {
        let isOpen = activeDrawer == .guardrails

        return Button {
            toggleDrawer(.guardrails)
        } label: {
            Image(systemName: isOpen ? "shield.fill" : "shield")
                .font(.system(size: 10.5.z(z), weight: .medium))
                .foregroundStyle(isOpen ? resolvedInk : resolvedInk2)
                .contentTransition(isSnapshotMode || reduceMotion ? .identity : .symbolEffect(.replace))
                .animation(
                    isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                    value: isOpen
                )
                .frame(width: 24.z(z), height: 24.z(z))
                .contentShape(Circle())
        }
        .buttonStyle(
            CockpitPillButtonStyle(
                surface: s,
                isActive: isOpen,
                isSnapshotMode: isSnapshotMode,
                shape: .circle
            )
        )
        .help("查看当前红线保护规则（GUARDRAILS.md）")
        .accessibilityLabel("查看红线保护规则")
    }

    private var settingsButton: some View {
        Button {
            callbacks.onOpenSettings()
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(resolvedInk2)
                .frame(width: 24.z(z), height: 24.z(z))
                .contentShape(Circle())
        }
        .buttonStyle(
            CockpitPillButtonStyle(
                surface: s,
                isActive: false,
                isSnapshotMode: isSnapshotMode,
                shape: .circle
            )
        )
        .help("打开 Kooro 设置")
        .accessibilityLabel("打开设置")
    }

    private static func isAudioSourcePath(_ path: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        return ["m4a", "wav", "aac", "mp3", "caf"].contains(ext)
    }

    private func toggleDrawer(_ drawer: TopDrawer) {
        if activeDrawer == drawer {
            activeDrawer = nil
        } else {
            activeDrawer = drawer
        }
    }

    // MARK: - Inline Concentric Top Drawers

    @ViewBuilder
    private func drawerContent(_ drawer: TopDrawer) -> some View {
        switch drawer {
        case .brain:
            brainSwitcherDrawer
        case .todos:
            todosDrawer
        case .guardrails:
            guardrailsDrawer
        }
    }

    private var brainSwitcherDrawer: some View {
        let config = state.agentConfig
        let modelColumns = [GridItem(.adaptive(minimum: 96.z(z)), spacing: 5.z(z))]

        return VStack(alignment: .leading, spacing: 9.z(z)) {
            Text("Kooro 大脑切换")
                .font(.system(size: 11.5.z(z), weight: .semibold))
                .foregroundStyle(resolvedInk)

            VStack(alignment: .leading, spacing: 4.z(z)) {
                HStack(spacing: 6.z(z)) {
                    drawerSubheader("执行引擎")
                    Spacer(minLength: 4.z(z))
                    if let selected = config.selectedHarness, !selected.isAvailable {
                        Text("未检测到 CLI")
                            .font(.system(size: 9.5.z(z), weight: .medium))
                            .foregroundStyle(s.accentAmber)
                    }
                }

                brainSlidingCapsulePicker(
                    options: config.supportedHarnesses,
                    selectedID: config.selectedHarnessID,
                    selectionNamespaceID: "cockpit-brain-harness-selection",
                    title: \.pickerTitle,
                    helpText: { _ in nil },
                    onSelect: callbacks.onSelectHarness
                )
            }

            VStack(alignment: .leading, spacing: 4.z(z)) {
                drawerSubheader("模型（\(config.selectedHarnessShortName)）")
                LazyVGrid(columns: modelColumns, alignment: .leading, spacing: 5.z(z)) {
                    ForEach(config.availableModels) { option in
                        let isSelected = option.id == config.selectedModelID
                        brainModelChip(option: option, isSelected: isSelected)
                    }
                }
                .animation(
                    CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                    value: config.selectedModelID
                )
            }

            VStack(alignment: .leading, spacing: 4.z(z)) {
                drawerSubheader("思考强度")
                brainSlidingCapsulePicker(
                    options: config.effortOptions,
                    selectedID: config.selectedEffortID,
                    selectionNamespaceID: "cockpit-brain-effort-selection",
                    title: \.shortLabel,
                    helpText: { $0.displayName },
                    onSelect: callbacks.onSelectEffort
                )
            }

            HStack {
                Text("跨引擎共享 ~/.kooro/memory/ 记忆")
                    .font(.system(size: 10.5.z(z), weight: .regular))
                    .foregroundStyle(resolvedInk3)

                Spacer(minLength: 4.z(z))

                Button {
                    activeDrawer = nil
                    callbacks.onOpenSettings()
                } label: {
                    HStack(spacing: 3.z(z)) {
                        Text("详细配置")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .font(.system(size: 9.z(z), weight: .semibold))
                    }
                    .foregroundStyle(resolvedInk2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 20.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
            }
        }
        .padding(11.z(z))
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    private func brainSlidingCapsulePicker<Option: Identifiable>(
        options: [Option],
        selectedID: Option.ID,
        selectionNamespaceID: String,
        title: @escaping (Option) -> String,
        helpText: @escaping (Option) -> String?,
        onSelect: @escaping (Option.ID) -> Void
    ) -> some View {
        HStack(spacing: 2.z(z)) {
            ForEach(options) { option in
                let isSelected = option.id == selectedID
                let button = Button {
                    onSelect(option.id)
                } label: {
                    Text(title(option))
                        .font(.system(size: 11.z(z), weight: .medium))
                        .foregroundStyle(isSelected ? resolvedInk : resolvedInk2)
                        .lineLimit(1)
                        .padding(.horizontal, 8.z(z))
                        .frame(maxWidth: .infinity)
                        .frame(height: 22.z(z))
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(s.pillActiveBg)
                                    .overlay {
                                        if isHighContrast {
                                            Capsule(style: .continuous)
                                                .strokeBorder(s.selectedRowStroke, lineWidth: 1)
                                        }
                                    }
                                    .capiMatchedGeometry(
                                        id: selectionNamespaceID,
                                        in: brainDrawerNamespace,
                                        enabled: !reduceMotion && !isSnapshotMode
                                    )
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(
                    CockpitGhostButtonStyle(
                        surface: s,
                        isSnapshotMode: isSnapshotMode,
                        highlightOnHover: false
                    )
                )
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])

                if let tip = helpText(option) {
                    button.help(tip)
                } else {
                    button
                }
            }
        }
        .padding(2.z(z))
        .background {
            Capsule(style: .continuous)
                .fill(s.pillBg)
        }
        .overlay {
            if isHighContrast {
                Capsule(style: .continuous)
                    .strokeBorder(s.pillBorderHC, lineWidth: 1)
            }
        }
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: selectedID
        )
    }

    private func brainModelChip(option: CockpitModelOption, isSelected: Bool) -> some View {
        Button {
            callbacks.onSelectModel(option.id)
        } label: {
            Text(option.title)
                .font(.system(size: 11.z(z), weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .capiGlassPillButton(
            prominent: false,
            shape: .capsule,
            tintKind: isSelected ? .accent : .neutral,
            reduceMotion: reduceMotion,
            isSnapshotMode: isSnapshotMode
        )
        .background {
            if isSelected {
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
                    .capiMatchedGeometry(
                        id: "cockpit-brain-model-selection",
                        in: brainDrawerNamespace,
                        enabled: !reduceMotion && !isSnapshotMode
                    )
            }
        }
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    private var todosDrawer: some View {
        VStack(alignment: .leading, spacing: 8.z(z)) {
            HStack(spacing: 6.z(z)) {
                Text("多人待办")
                    .font(.system(size: 11.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)

                HStack(spacing: 2.z(z)) {
                    Text("\(openTodoCount)")
                        .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                        .animation(
                            isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                            value: openTodoCount
                        )
                    Text("项待办")
                }
                .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(hasOverdueTodo ? s.accentDanger : resolvedInk2)

                Spacer(minLength: 4.z(z))

                Button {
                    callbacks.onOpenMemoryFolder()
                } label: {
                    HStack(spacing: 3.5.z(z)) {
                        Image(systemName: "folder")
                            .font(.system(size: 10.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                        Text("~/.kooro/memory/")
                            .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                            .foregroundStyle(resolvedInk2)
                    }
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 20.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
                .accessibilityLabel("打开记忆目录")
            }

            if state.todos.isEmpty {
                Text("暂无待办 · 记会结束后会自动提取多人行动项")
                    .font(.system(size: 11.5.z(z), weight: .regular))
                    .foregroundStyle(resolvedInk2)
                    .padding(.vertical, 4.z(z))
            } else {
                SnapshotSafeScrollView(isSnapshotMode: isSnapshotMode, showsIndicators: false) {
                    VStack(spacing: 4.z(z)) {
                        ForEach(state.todos) { todo in
                            todoRow(todo)
                        }
                    }
                }
                .frame(maxHeight: isSnapshotMode ? nil : 210.z(z))
            }
        }
        .padding(11.z(z))
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
        .onDisappear {
            hoveredTodoID = nil
        }
    }

    private func todoRow(_ todo: CockpitTodoItem) -> some View {
        let isHovered = hoveredTodoID == todo.id
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 11).z(z)

        return HStack(alignment: .top, spacing: 7.z(z)) {
            Button {
                callbacks.onToggleTodoComplete(todo.id)
            } label: {
                Image(systemName: todo.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14.z(z), weight: .regular))
                    .foregroundStyle(todo.isCompleted ? s.accentGreen : resolvedInk2)
                    .contentTransition(isSnapshotMode || reduceMotion ? .identity : .symbolEffect(.replace))
                    .capiBounceEffect(enabled: !isSnapshotMode && !reduceMotion, value: todo.isCompleted)
                    .frame(width: 20.z(z), height: 20.z(z))
                    .contentShape(Circle())
            }
            .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
            .accessibilityLabel(todo.isCompleted ? "标记未完成：\(todo.title)" : "完成待办：\(todo.title)")

            Button {
                callbacks.onOpenTodoSourceNote(todo)
            } label: {
                VStack(alignment: .leading, spacing: 3.z(z)) {
                    Text(todo.title)
                        .font(.system(size: 12.z(z), weight: .medium))
                        .foregroundStyle(todo.isCompleted ? resolvedInk2 : resolvedInk)
                        .strikethrough(todo.isCompleted)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 5.z(z)) {
                        Text(todo.bracketedAssigneeLabel)
                            .font(.system(size: 10.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                            .padding(.horizontal, 6.z(z))
                            .frame(height: 16.z(z))
                            .background {
                                Capsule()
                                    .fill(s.pillBg)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(resolvedPillBorder, lineWidth: 1)
                            }

                        Text(todo.dueTimeLabel)
                            .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle((todo.isOverdue && !todo.isCompleted) ? s.accentDanger : resolvedInk2)
                            .lineLimit(1)

                        if let noteTitle = todo.sourceNoteTitle, !noteTitle.isEmpty {
                            Text(noteTitle)
                                .font(.system(size: 10.z(z), weight: .regular))
                                .foregroundStyle(resolvedInk3)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode, highlightOnHover: false))

            if !todo.isCompleted {
                Button {
                    callbacks.onSnoozeTodo(todo.id, 30)
                } label: {
                    Text("+30m")
                        .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedInk)
                        .padding(.horizontal, 7.z(z))
                        .frame(height: 20.z(z))
                        .contentShape(Capsule())
                }
                .buttonStyle(
                    CockpitPillButtonStyle(
                        surface: s,
                        isActive: false,
                        isSnapshotMode: isSnapshotMode,
                        shape: .capsule
                    )
                )
                .transition(.opacity)
                .accessibilityLabel("将「\(todo.title)」延后 30 分钟")
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.vertical, 6.z(z))
        .cockpitConcentricNestedSurface(
            fill: isHovered ? s.hoverBg : resolvedWellBg,
            border: resolvedWellBorder,
            fallbackRadius: fallbackRadius,
            zoom: z
        )
        .animation(isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion), value: isHovered)
        .animation(isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion), value: todo.isCompleted)
        .onHover { inside in
            if inside {
                hoveredTodoID = todo.id
            } else if hoveredTodoID == todo.id {
                hoveredTodoID = nil
            }
        }
        .onDisappear {
            if hoveredTodoID == todo.id {
                hoveredTodoID = nil
            }
        }
    }

    private var guardrailsDrawer: some View {
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 11).z(z)

        return VStack(alignment: .leading, spacing: 7.z(z)) {
            HStack(spacing: 6.z(z)) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 11.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)

                Text("红线保护（GUARDRAILS.md）")
                    .font(.system(size: 11.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)

                Spacer(minLength: 4.z(z))

                Button {
                    activeDrawer = nil
                    callbacks.onOpenSettings()
                } label: {
                    HStack(spacing: 3.z(z)) {
                        Text("编辑")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .font(.system(size: 9.z(z), weight: .semibold))
                    }
                    .foregroundStyle(resolvedInk2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 20.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
            }

            if state.guardrailsPreview.isEmpty {
                Text("暂无红线规则 · 在高危操作审批卡中点击「记住：别碰此项」即可自动写入")
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(resolvedInk2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 4.z(z)) {
                    ForEach(Array(state.guardrailsPreview.enumerated()), id: \.offset) { _, rule in
                        HStack(alignment: .firstTextBaseline, spacing: 6.z(z)) {
                            Text("•")
                                .font(.system(size: 11.z(z), weight: .semibold))
                                .foregroundStyle(resolvedInk2)
                            Text(rule)
                                .font(.system(size: 11.5.z(z), weight: .regular))
                                .foregroundStyle(resolvedInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(9.z(z))
                .frame(maxWidth: .infinity, alignment: .leading)
                .cockpitConcentricNestedSurface(
                    fill: resolvedWellBg,
                    border: resolvedWellBorder,
                    fallbackRadius: fallbackRadius,
                    zoom: z
                )
            }
        }
        .padding(11.z(z))
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    private func drawerSubheader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.z(z), weight: .semibold))
            .tracking(0.2 * z)
            .foregroundStyle(resolvedInk3)
    }

    // MARK: - On-Demand Concentric Status Strips

    private var liveMeetingStrip: some View {
        let recordingLabel: String = {
            let trimmed = state.meeting.audioSourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "双轨：麦克风 + 系统声" {
                return "双轨混录中：麦克风 [我] + 系统声 [多人区分]"
            }
            return trimmed
        }()

        return VStack(alignment: .leading, spacing: 4.z(z)) {
            HStack(spacing: 6.z(z)) {
                if state.meeting.isRecording {
                    Image(systemName: "record.circle.fill")
                        .font(.system(size: 11.z(z), weight: .semibold))
                        .foregroundStyle(s.accentDanger)
                        .capiPulseEffect(isActive: state.meeting.isRecording && !isSnapshotMode && !reduceMotion)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: 10.5.z(z), weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .capiVariableColorEffect(isActive: state.meeting.isFinalizing && !isSnapshotMode && !reduceMotion)
                        .accessibilityHidden(true)
                }

                Text(
                    state.meeting.isRecording
                        ? recordingLabel
                        : (state.meeting.finalizingStatusLabel ?? "正在分离说话人并整理会议纪要与待办…")
                )
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(resolvedInk)
                .lineLimit(1)
                .truncationMode(.tail)

                Spacer(minLength: 4.z(z))

                if state.meeting.isRecording {
                    HStack(spacing: 3.z(z)) {
                        Text("REC")
                        Text(state.meeting.formattedElapsed)
                            .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                            .animation(
                                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                                value: state.meeting.elapsedSeconds
                            )
                    }
                    .font(.system(size: 9.5.z(z), weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(s.accentDanger)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 18.z(z))
                    .background {
                        Capsule()
                            .fill(s.accentDanger.opacity(0.14))
                    }
                    .transition(.opacity)
                }
            }

            if state.meeting.isRecording,
               let warning = state.meeting.warningMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
               !warning.isEmpty
            {
                HStack(alignment: .top, spacing: 5.z(z)) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.z(z), weight: .semibold))
                        .foregroundStyle(s.accentDanger)
                        .padding(.top, 1.5.z(z))
                        .accessibilityHidden(true)

                    Text(warning)
                        .font(.system(size: 10.5.z(z), weight: .medium))
                        .foregroundStyle(s.accentDanger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 12.5.z(z))
                .transition(.opacity)
            }

            if state.meeting.isRecording,
               let preview = state.meeting.liveTranscriptPreview?.trimmingCharacters(in: .whitespacesAndNewlines),
               !preview.isEmpty
            {
                Text(preview)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(resolvedInk2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 12.5.z(z))
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 11.z(z))
        .padding(.vertical, 8.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    private var activeWorkersStrip: some View {
        VStack(spacing: 4.z(z)) {
            ForEach(backgroundOnlyWorkers) { worker in
                VStack(alignment: .leading, spacing: 3.z(z)) {
                    HStack(spacing: 6.z(z)) {
                        workerActivityIndicator
                            .accessibilityHidden(true)

                        Text(worker.title)
                            .font(.system(size: 11.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4.z(z))

                        compactTag(worker.harnessName)

                        Text(worker.formattedElapsed)
                            .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(resolvedInk2)
                            .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                            .animation(
                                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                                value: worker.elapsedSeconds
                            )

                        Button {
                            dispatchCancelWorker(worker.id)
                        } label: {
                            Text("取消")
                                .font(.system(size: 10.5.z(z), weight: .medium))
                                .foregroundStyle(s.accentDanger)
                                .padding(.horizontal, 7.z(z))
                                .frame(height: 20.z(z))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(
                            CockpitPillButtonStyle(
                                surface: s,
                                isActive: false,
                                isSnapshotMode: isSnapshotMode,
                                shape: .capsule
                            )
                        )
                        .accessibilityLabel("取消后台分身：\(worker.title)")
                    }

                    if let preview = worker.livePreview?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !preview.isEmpty
                    {
                        Text(preview.replacingOccurrences(of: "\n", with: " "))
                            .font(.system(size: 10.5.z(z), weight: .regular))
                            .foregroundStyle(resolvedInk2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.leading, 18.z(z))
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, 11.z(z))
                .padding(.vertical, 8.z(z))
                .transition(.opacity)
            }
        }
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    @ViewBuilder
    private var workerActivityIndicator: some View {
        if isSnapshotMode || reduceMotion {
            Image(systemName: "ellipsis")
                .font(.system(size: 10.z(z), weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 14.z(z), height: 14.z(z))
        } else {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 14.z(z), height: 14.z(z))
        }
    }

    @ViewBuilder
    private var streamingActivityIndicator: some View {
        if isSnapshotMode || reduceMotion {
            Image(systemName: "ellipsis")
                .font(.system(size: 10.5.z(z), weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 14.z(z), height: 14.z(z))
        } else if #available(macOS 15.0, *) {
            Image(systemName: "ellipsis")
                .font(.system(size: 10.5.z(z), weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: true)
                .frame(width: 14.z(z), height: 14.z(z))
        } else {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 14.z(z), height: 14.z(z))
        }
    }

    private func statusBannerRow(_ message: String, severity: CockpitBannerSeverity) -> some View {
        let symbolName: String
        let iconColor: Color
        switch severity {
        case .info:
            symbolName = "info.circle.fill"
            iconColor = Color.accentColor
        case .success:
            symbolName = "checkmark.circle.fill"
            iconColor = s.accentGreen
        case .warning:
            symbolName = "exclamationmark.triangle.fill"
            iconColor = s.accentAmber
        }

        return HStack(alignment: .center, spacing: 6.z(z)) {
            Image(systemName: symbolName)
                .font(.system(size: 11.z(z), weight: .semibold))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)

            Text(message)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(resolvedInk)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11.z(z))
        .padding(.vertical, 6.z(z))
        .frame(minHeight: 28.z(z))
        .cockpitCardSurface(
            fill: resolvedOpaqueBannerBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    // MARK: - Main Continuous Timeline Stream

    private var timelineStreamArea: some View {
        let entries = resolvedStreamEntries
        let liveText = state.liveStreamingMarkdown
        let liveCardID = state.liveStreamingEntryID ?? "capi-live-streaming-entry"

        let streamContent = VStack(alignment: .leading, spacing: 10.z(z)) {
            if entries.isEmpty && liveText == nil {
                emptyStreamCard
                    .transition(.opacity)
            } else {
                ForEach(entries) { entry in
                    streamEntryView(entry)
                        .transition(streamRowTransition)
                }

                if let liveText {
                    liveStreamingCard(markdown: liveText)
                        .id(liveCardID)
                        .transition(streamRowTransition)
                }
            }

            Color.clear
                .frame(height: 1)
                .id(streamBottomAnchorID)
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 8.z(z))
        .animation(
            isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion),
            value: entries.map(\.id)
        )
        .animation(
            isSnapshotMode ? nil : CapiMotion.standard(reduceMotion: reduceMotion),
            value: liveText != nil
        )

        return Group {
            if isSnapshotMode {
                streamContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            } else {
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottom) {
                        streamScrollView(streamContent)
                            .frame(minHeight: 300.z(z), maxHeight: 420.z(z))
                            .clipped()
                            .onAppear {
                                isPinnedToBottom = true
                                hasUnseenStreamActivity = false
                                scrollToBottom(proxy: proxy, animated: false)
                            }
                            .onChange(of: entries.count) { _, _ in
                                if isPinnedToBottom {
                                    scrollToBottom(proxy: proxy, animated: true)
                                } else {
                                    hasUnseenStreamActivity = true
                                }
                            }
                            .onChange(of: liveText) { _, newValue in
                                guard newValue != nil else { return }
                                if isPinnedToBottom {
                                    scrollToBottom(proxy: proxy, animated: false)
                                } else {
                                    hasUnseenStreamActivity = true
                                }
                            }

                        if !isPinnedToBottom {
                            jumpToLatestButton(proxy: proxy)
                                .padding(.bottom, 10.z(z))
                                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                        }
                    }
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion),
                        value: isPinnedToBottom
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func streamScrollView<Content: View>(_ content: Content) -> some View {
        let baseScroll = ScrollView(.vertical, showsIndicators: false) {
            content
        }
        .defaultScrollAnchor(.bottom)

        if #available(macOS 15.0, *) {
            let tracked = baseScroll
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    let distanceFromBottom = geometry.contentSize.height - (geometry.contentOffset.y + geometry.containerSize.height)
                    return distanceFromBottom <= 28
                } action: { _, nearBottom in
                    if isPinnedToBottom != nearBottom {
                        isPinnedToBottom = nearBottom
                    }
                    if nearBottom && hasUnseenStreamActivity {
                        hasUnseenStreamActivity = false
                    }
                }

            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                tracked
                    .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            } else {
                tracked
            }
            #else
            tracked
            #endif
        } else {
            baseScroll
        }
    }

    @ViewBuilder
    private func jumpToLatestButton(proxy: ScrollViewProxy) -> some View {
        let button = Button {
            isPinnedToBottom = true
            hasUnseenStreamActivity = false
            scrollToBottom(proxy: proxy, animated: true)
        } label: {
            HStack(spacing: 4.z(z)) {
                if hasUnseenStreamActivity {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5.z(z), height: 5.z(z))
                        .accessibilityHidden(true)
                }
                Image(systemName: "arrow.down")
                    .font(.system(size: 10.z(z), weight: .semibold))
                Text("跳到最新")
                    .font(.system(size: 10.5.z(z), weight: .medium))
            }
        }
        .accessibilityLabel("跳到最新消息")

        // Compliant L2 bordered capsule control inside the glass cockpit shell (§3.2 & Gate G-11: no glass on glass).
        button.capiGlassPillButton(
            prominent: false,
            shape: .capsule,
            reduceMotion: reduceMotion,
            isSnapshotMode: isSnapshotMode
        )
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        guard !isSnapshotMode else { return }
        if animated && !reduceMotion {
            withAnimation(CapiMotion.standard(reduceMotion: reduceMotion)) {
                proxy.scrollTo(streamBottomAnchorID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(streamBottomAnchorID, anchor: .bottom)
        }
    }

    private var emptyStreamCard: some View {
        VStack(alignment: .leading, spacing: 10.z(z)) {
            Text("Kooro 单流私人助理")
                .font(.system(size: 13.z(z), weight: .semibold))
                .foregroundStyle(resolvedInk)

            Text("直接在下方发消息，或随时按 \(state.launcherShortcutLabel) 发起提问。切换 Claude / Codex / Antigravity 不会打断上下文，所有会议纪要与红线都会留在同一条时间线里。")
                .font(.system(size: 12.z(z), weight: .regular))
                .foregroundStyle(resolvedInk2)
                .lineSpacing(3.5.z(z))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    @ViewBuilder
    private func streamEntryView(_ entry: ResolvedStreamEntry) -> some View {
        switch entry.item.kind {
        case .user:
            userBubble(entry.item)
        case .capi:
            capiBubble(entry.item, actionTargetID: entry.actionTargetID)
        case .meetingBrief:
            meetingBriefCard(entry.item)
        }
    }

    // MARK: - Stream Bubble: User

    private func userBubble(_ item: CockpitStreamItem) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer(minLength: 38.z(z))

            VStack(alignment: .trailing, spacing: 4.z(z)) {
                if item.viaLauncher || !item.timestampLabel.isEmpty {
                    HStack(spacing: 5.z(z)) {
                        if item.viaLauncher {
                            Text(state.launcherShortcutLabel)
                                .font(.system(size: 9.5.z(z), weight: .semibold, design: .monospaced))
                                .foregroundStyle(resolvedInk2)
                                .padding(.horizontal, 6.z(z))
                                .frame(height: 16.z(z))
                                .background {
                                    Capsule()
                                        .fill(s.pillBg)
                                }
                                .overlay {
                                    Capsule()
                                        .strokeBorder(resolvedPillBorder, lineWidth: 1)
                                }
                        }

                        if !item.timestampLabel.isEmpty {
                            Text(item.timestampLabel)
                                .font(.system(size: 10.z(z), weight: .regular, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(resolvedInk3)
                        }
                    }
                }

                Text(item.markdownBody)
                    .font(.system(size: 12.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedInk)
                    .lineSpacing(3.z(z))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .padding(.horizontal, 11.z(z))
                    .padding(.vertical, 8.z(z))
                    .cockpitCardSurface(
                        fill: resolvedUserBubbleBg,
                        border: resolvedPillBorder,
                        cornerRadius: CapiRadius.inner.z(z)
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: - Stream Bubble: Capi Reply

    private func capiBubble(_ item: CockpitStreamItem, actionTargetID: String) -> some View {
        let isCopied = copiedStreamItemID == item.id

        return VStack(alignment: .leading, spacing: 8.z(z)) {
            HStack(spacing: 6.z(z)) {
                Text("Kooro")
                    .font(.system(size: 11.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)

                if let badge = item.engineBadge, !badge.isEmpty {
                    compactTag(badge)
                }

                if !item.timestampLabel.isEmpty {
                    Text(item.timestampLabel)
                        .font(.system(size: 10.z(z), weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedInk3)
                }

                Spacer(minLength: 4.z(z))

                Button {
                    copyStreamItemMarkdown(itemID: item.id, markdown: item.markdownBody)
                } label: {
                    HStack(spacing: 2.5.z(z)) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.z(z), weight: .medium))
                            .contentTransition(
                                isSnapshotMode || reduceMotion
                                    ? .identity
                                    : .symbolEffect(.replace.downUp)
                            )
                        if isCopied {
                            Text("已复制")
                                .font(.system(size: 9.5.z(z), weight: .medium))
                                .transition(.opacity)
                        }
                    }
                    .foregroundStyle(isCopied ? s.accentGreen : resolvedInk2)
                    .padding(.horizontal, 5.z(z))
                    .frame(height: 20.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
                .animation(
                    isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                    value: isCopied
                )
                .help("复制此条回复的 Markdown 原文")
                .accessibilityLabel("复制回复内容")

                if let sourcePath = item.sourceNotePath, !sourcePath.isEmpty {
                    Button {
                        dispatchOpenSourceFile(sourcePath)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                            .frame(width: 20.z(z), height: 20.z(z))
                            .contentShape(Circle())
                    }
                    .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
                    .help("打开关联本地文档：\(sourcePath)")
                    .accessibilityLabel("打开关联文档")
                }
            }

            if !item.markdownBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                AssistantMarkdownView(
                    markdown: item.markdownBody,
                    palette: palette,
                    surface: s,
                    isSnapshotMode: isSnapshotMode,
                    onCopyCode: { code in
                        dispatchCopyMarkdown(code)
                    }
                )
                .equatable()
            }

            if !item.proposedActions.isEmpty {
                VStack(spacing: 7.z(z)) {
                    ForEach(item.proposedActions) { action in
                        proposedActionBlock(targetID: actionTargetID, action: action)
                    }
                }
                .padding(.top, 2.z(z))
            }

            if !item.memoryFootprints.isEmpty {
                memoryFootprintsStrip(item.memoryFootprints)
            }

            if let sourcePath = item.sourceNotePath,
               !sourcePath.isEmpty,
               Self.isAudioSourcePath(sourcePath)
            {
                let fileName = (sourcePath as NSString).lastPathComponent
                let linkTitle = fileName.isEmpty ? "打开本地录音文件" : "打开本地录音 \(fileName)"
                sourceLinkButton(title: linkTitle, icon: "waveform", path: sourcePath)
            }
        }
        .padding(12.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    // MARK: - Stream Bubble: Meeting Brief

    private func meetingBriefCard(_ item: CockpitStreamItem) -> some View {
        let isCopied = copiedStreamItemID == item.id
        let briefBadgeTitle: String = {
            guard let raw = item.engineBadge?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return "双轨纪要"
            }
            if raw.hasPrefix("双轨 ·") {
                return raw.replacingOccurrences(of: "双轨 ·", with: "双轨纪要 ·")
            }
            if raw == "双轨" {
                return "双轨纪要"
            }
            return raw
        }()

        return VStack(alignment: .leading, spacing: 9.z(z)) {
            HStack(spacing: 6.z(z)) {
                HStack(spacing: 4.z(z)) {
                    Image(systemName: "waveform")
                        .font(.system(size: 9.5.z(z), weight: .semibold))
                    Text(briefBadgeTitle)
                        .font(.system(size: 10.5.z(z), weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(resolvedInk2)
                .padding(.horizontal, 8.z(z))
                .frame(height: 20.z(z))
                .background {
                    Capsule()
                        .fill(s.pillBg)
                }
                .overlay {
                    Capsule()
                        .strokeBorder(resolvedPillBorder, lineWidth: 1)
                }

                if !item.timestampLabel.isEmpty {
                    Text(item.timestampLabel)
                        .font(.system(size: 10.z(z), weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedInk3)
                }

                Spacer(minLength: 4.z(z))

                Button {
                    copyStreamItemMarkdown(itemID: item.id, markdown: item.markdownBody)
                } label: {
                    HStack(spacing: 2.5.z(z)) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.z(z), weight: .medium))
                            .contentTransition(
                                isSnapshotMode || reduceMotion
                                    ? .identity
                                    : .symbolEffect(.replace.downUp)
                            )
                        if isCopied {
                            Text("已复制")
                                .font(.system(size: 9.5.z(z), weight: .medium))
                                .transition(.opacity)
                        }
                    }
                    .foregroundStyle(isCopied ? s.accentGreen : resolvedInk2)
                    .padding(.horizontal, 5.z(z))
                    .frame(height: 20.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
                .animation(
                    isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                    value: isCopied
                )
                .help("复制会议纪要摘要")
                .accessibilityLabel("复制会议纪要")
            }

            AssistantMarkdownView(
                markdown: item.markdownBody,
                palette: palette,
                surface: s,
                isSnapshotMode: isSnapshotMode,
                compact: true,
                onCopyCode: { code in
                    dispatchCopyMarkdown(code)
                }
            )
            .equatable()

            if !item.memoryFootprints.isEmpty {
                memoryFootprintsStrip(item.memoryFootprints)
            }

            if let sourcePath = item.sourceNotePath, !sourcePath.isEmpty {
                let fileName = (sourcePath as NSString).lastPathComponent
                let linkTitle = fileName.isEmpty ? "打开完整 summary.md" : "打开完整 \(fileName)"
                sourceLinkButton(title: linkTitle, icon: "arrow.up.right", path: sourcePath)
            }
        }
        .padding(12.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: resolvedCardBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    private func sourceLinkButton(title: String, icon: String, path: String) -> some View {
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 12).z(z)

        return Button {
            dispatchOpenSourceFile(path)
        } label: {
            HStack(spacing: 6.z(z)) {
                Image(systemName: icon)
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedInk2)
                Text(title)
                    .font(.system(size: 11.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4.z(z))
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .font(.system(size: 10.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk3)
            }
            .padding(.horizontal, 10.z(z))
            .frame(height: 28.z(z))
            .contentShape(Rectangle())
        }
        .buttonStyle(
            CockpitNestedRowButtonStyle(
                surface: s,
                border: resolvedPillBorder,
                fallbackRadius: fallbackRadius,
                isSnapshotMode: isSnapshotMode,
                zoom: z
            )
        )
        .help(path)
        .accessibilityLabel(title)
    }

    // MARK: - Embedded Action Approval Block (Flattened <= 2 Fill Levels, A-02 / A-08 / A-15 / F-12)

    private func proposedActionBlock(targetID: String, action: CockpitProposedAction) -> some View {
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 12).z(z)

        return VStack(alignment: .leading, spacing: 7.z(z)) {
            VStack(alignment: .leading, spacing: 2.z(z)) {
                HStack(alignment: .firstTextBaseline, spacing: 5.z(z)) {
                    Text(action.title)
                        .font(.system(size: 12.z(z), weight: .medium))
                        .foregroundStyle(resolvedInk)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4.z(z))

                    if action.resolution == .pending {
                        let tagColor = action.isDestructive ? s.accentDanger : s.accentAmber
                        Text(action.isDestructive ? "高危确认" : "待确认")
                            .font(.system(size: 9.5.z(z), weight: .semibold))
                            .foregroundStyle(tagColor)
                            .padding(.horizontal, 6.5.z(z))
                            .frame(height: 17.z(z))
                            .background {
                                Capsule()
                                    .fill(tagColor.opacity(0.14))
                            }
                            .transition(.opacity)
                    }
                }

                if let reason = action.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(resolvedInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Flattened command display (no 3rd nested box fill inside approval block, F-12 / §7.7).
            HStack(alignment: .top, spacing: 7.z(z)) {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(resolvedHairline)
                    .frame(width: 2.z(z))

                Text(action.command)
                    .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                    .foregroundStyle(resolvedInk)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 3.z(z))

            Group {
                switch action.resolution {
                case .pending:
                    HStack(spacing: 6.z(z)) {
                        Button {
                            dispatchResolveAction(targetID: targetID, action: action, resolution: .approved)
                        } label: {
                            Text("批准执行")
                                .font(.system(size: 11.z(z), weight: .semibold))
                        }
                        .capiGlassPillButton(
                            prominent: true,
                            shape: .capsule,
                            tintKind: action.isDestructive ? .destructive : .accent,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: isSnapshotMode
                        )

                        Button {
                            dispatchResolveAction(targetID: targetID, action: action, resolution: .ignored)
                        } label: {
                            Text("忽略")
                                .font(.system(size: 11.z(z), weight: .medium))
                        }
                        .capiGlassPillButton(
                            prominent: false,
                            shape: .capsule,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: isSnapshotMode
                        )

                        Spacer(minLength: 2.z(z))

                        Button {
                            dispatchResolveAction(targetID: targetID, action: action, resolution: .guardrailed)
                        } label: {
                            HStack(spacing: 4.z(z)) {
                                Image(systemName: "shield")
                                    .font(.system(size: 10.z(z), weight: .medium))
                                Text("记住：别碰此项")
                                    .font(.system(size: 10.5.z(z), weight: .medium))
                                    .lineLimit(1)
                            }
                        }
                        .capiGlassPillButton(
                            prominent: false,
                            shape: .capsule,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: isSnapshotMode
                        )
                        .help("将「\(action.targetEntity)」写入 GUARDRAILS.md，未来任何引擎都不会再建议触碰")
                    }

                case .approved:
                    settledResolutionBadge(
                        resolution: action.resolution,
                        label: "已批准执行",
                        symbolName: "checkmark.circle.fill",
                        note: action.resolutionNote,
                        accentColor: s.accentGreen
                    )

                case .ignored:
                    settledResolutionBadge(
                        resolution: action.resolution,
                        label: "已忽略",
                        symbolName: "minus.circle",
                        note: action.resolutionNote,
                        accentColor: resolvedInk2
                    )

                case .guardrailed:
                    settledResolutionBadge(
                        resolution: action.resolution,
                        label: "已写入红线保护",
                        symbolName: "shield.fill",
                        note: action.resolutionNote,
                        accentColor: resolvedInk2
                    )
                }
            }
            .id(action.resolution)
            .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
        }
        .padding(9.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitConcentricNestedSurface(
            fill: resolvedWellBg,
            border: resolvedWellBorder,
            fallbackRadius: fallbackRadius,
            zoom: z
        )
        .animation(
            isSnapshotMode ? nil : CapiMotion.emphasized(reduceMotion: reduceMotion),
            value: action.resolution
        )
    }

    private func settledResolutionBadge(
        resolution: CockpitActionResolution,
        label: String,
        symbolName: String,
        note: String?,
        accentColor: Color
    ) -> some View {
        HStack(spacing: 6.z(z)) {
            HStack(spacing: 4.z(z)) {
                Image(systemName: symbolName)
                    .font(.system(size: 9.5.z(z), weight: .semibold))
                    .contentTransition(
                        isSnapshotMode || reduceMotion
                            ? .identity
                            : .symbolEffect(.replace.downUp)
                    )
                    .capiBounceEffect(enabled: !isSnapshotMode && !reduceMotion, value: resolution)

                Text(label)
                    .font(.system(size: 10.5.z(z), weight: .semibold))
            }
            .foregroundStyle(accentColor)
            .padding(.horizontal, 8.z(z))
            .frame(height: 20.z(z))
            .background {
                Capsule()
                    .fill(accentColor.opacity(0.14))
            }

            if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(note)
                    .font(.system(size: 10.5.z(z), weight: .regular))
                    .foregroundStyle(resolvedInk2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Memory Footprints & Live Streaming Card

    private func memoryFootprintsStrip(_ footprints: [String]) -> some View {
        let joined = footprints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let fallbackRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: 12).z(z)

        return Group {
            if !joined.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6.z(z)) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 9.5.z(z), weight: .medium))
                        .foregroundStyle(resolvedInk2)
                    Text("已记入本地记忆 · \(joined)")
                        .font(.system(size: 10.5.z(z), weight: .medium))
                        .foregroundStyle(resolvedInk2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 9.z(z))
                .padding(.vertical, 6.z(z))
                .frame(maxWidth: .infinity, alignment: .leading)
                .cockpitConcentricNestedSurface(
                    fill: resolvedWellBg,
                    border: resolvedWellBorder,
                    fallbackRadius: fallbackRadius,
                    zoom: z
                )
            }
        }
    }

    private func liveStreamingCard(markdown: String) -> some View {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let badge = state.liveStreamingEngineBadge
            ?? "\(state.agentConfig.selectedHarnessShortName) · \(state.agentConfig.compactModelShortLabel)"
        let activeWorker = streamingInlineWorker
        let liveBorder = isHighContrast ? Color.accentColor : Color.accentColor.opacity(0.45)

        return VStack(alignment: .leading, spacing: 7.z(z)) {
            HStack(alignment: .center, spacing: 6.z(z)) {
                streamingActivityIndicator
                    .accessibilityHidden(true)

                Text(trimmed.isEmpty ? "正在思考…" : "正在输出…")
                    .font(.system(size: 11.5.z(z), weight: .semibold))
                    .foregroundStyle(resolvedInk)

                compactTag(badge)

                Spacer(minLength: 4.z(z))

                if let worker = activeWorker {
                    Text(worker.formattedElapsed)
                        .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedInk2)
                        .contentTransition(isSnapshotMode || reduceMotion ? .identity : .numericText())
                        .animation(
                            isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                            value: worker.elapsedSeconds
                        )

                    Button {
                        dispatchCancelWorker(worker.id)
                    } label: {
                        Text("取消")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(s.accentDanger)
                            .padding(.horizontal, 7.z(z))
                            .frame(height: 20.z(z))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(
                        CockpitPillButtonStyle(
                            surface: s,
                            isActive: false,
                            isSnapshotMode: isSnapshotMode,
                            shape: .capsule
                        )
                    )
                    .accessibilityLabel("取消当前任务")
                }
            }

            if !trimmed.isEmpty {
                AssistantMarkdownView(
                    markdown: markdown,
                    palette: palette,
                    surface: s,
                    isSnapshotMode: isSnapshotMode,
                    onCopyCode: { code in
                        dispatchCopyMarkdown(code)
                    }
                )
                .equatable()
            }
        }
        .padding(12.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .cockpitCardSurface(
            fill: resolvedCardBg,
            border: liveBorder,
            cornerRadius: CapiRadius.inner.z(z)
        )
    }

    // MARK: - Bottom Concentric Search-Well Composer

    private var bottomComposerSection: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6.z(z)) {
                if !draftPastedChips.isEmpty {
                    SmartPastedChipStripView(
                        chips: draftPastedChips,
                        surface: s,
                        isSnapshotMode: isSnapshotMode,
                        onExpand: { chip in
                            draftPastedChips.removeAll { $0.id == chip.id }
                            let sep = (draftMessage.isEmpty || draftMessage.hasSuffix(" ") || draftMessage.hasSuffix("\n")) ? "" : " "
                            draftMessage += sep + chip.rawText
                            composerFocusTrigger += 1
                        },
                        onRemove: { id in
                            draftPastedChips.removeAll { $0.id == id }
                        }
                    )
                    .transition(.opacity)
                }

                HStack(alignment: isSingleLineComposer ? .center : .bottom, spacing: 8.z(z)) {
                    ExpandingComposerField(
                        text: $draftMessage,
                        unscaledContentHeight: $draftComposerHeight,
                        placeholder: draftPastedChips.isEmpty
                            ? "跟 Kooro 说点什么，或直接接着追问…"
                            : "补充追问，或直接回车发送…",
                        palette: palette,
                        surfacePalette: s,
                        fontSize: 13,
                        maxLines: 5,
                        minRowHeight: draftPastedChips.isEmpty ? 24 : 20,
                        fieldIdentifier: "cockpit",
                        focusTrigger: composerFocusTrigger,
                        allowsVerticalListNavigation: false,
                        isSnapshotMode: isSnapshotMode,
                        onInterceptPaste: { ComposerPastedChip.evaluatePaste($0) },
                        onApplyPasteExtraction: { extraction in
                            draftPastedChips.append(contentsOf: extraction.chips)
                        },
                        onDeleteBackwardWhenEmpty: {
                            guard !draftPastedChips.isEmpty else { return false }
                            draftPastedChips.removeLast()
                            return true
                        },
                        onMoveUp: {},
                        onMoveDown: {},
                        onReturn: { _ in submitDraftMessage() },
                        onTab: { _ in },
                        onEscape: { callbacks.onCloseCockpit() }
                    )

                    Button {
                        submitDraftMessage()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11.z(z), weight: .bold))
                    }
                    .capiGlassPillButton(
                        prominent: true,
                        shape: .circle,
                        tintKind: .accent,
                        reduceMotion: reduceMotion,
                        isSnapshotMode: isSnapshotMode
                    )
                    .disabled(!canSendMessage)
                    .opacity(isSnapshotMode ? 1.0 : (canSendMessage ? 1.0 : 0.45))
                    .animation(
                        CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                        value: canSendMessage
                    )
                    .accessibilityLabel("发送消息给 Kooro")
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: draftPastedChips.map(\.id)
            )
            .padding(.horizontal, 10.z(z))
            .padding(.vertical, 6.z(z))
            .background {
                if isSingleLineComposer {
                    Capsule()
                        .fill(resolvedWellBg)
                } else {
                    RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
                        .fill(resolvedWellBg)
                }
            }
            .overlay {
                if isSingleLineComposer {
                    Capsule()
                        .strokeBorder(resolvedWellBorder, lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
                        .strokeBorder(resolvedWellBorder, lineWidth: 1)
                }
            }
            .padding(.horizontal, 8.z(z))

            HStack(spacing: 12.z(z)) {
                Button {
                    callbacks.onSummonLauncher()
                } label: {
                    HStack(spacing: 4.z(z)) {
                        Text(state.launcherShortcutLabel)
                            .font(.system(size: 10.z(z), weight: .semibold, design: .monospaced))
                            .foregroundStyle(resolvedInk2)
                            .padding(.horizontal, 6.z(z))
                            .frame(height: 17.z(z))
                            .background {
                                Capsule()
                                    .fill(s.pillBg)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(resolvedPillBorder, lineWidth: 1)
                            }
                        Text("快问")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                    }
                    .padding(.horizontal, 4.z(z))
                    .frame(height: 22.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))

                Button {
                    callbacks.onOpenMemoryFolder()
                } label: {
                    HStack(spacing: 3.5.z(z)) {
                        Image(systemName: "folder")
                            .font(.system(size: 10.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                        Text("记忆目录")
                            .font(.system(size: 10.5.z(z), weight: .medium))
                            .foregroundStyle(resolvedInk2)
                    }
                    .padding(.horizontal, 5.z(z))
                    .frame(height: 22.z(z))
                    .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))

                Spacer(minLength: 4.z(z))

                Button {
                    callbacks.onQuitApp()
                } label: {
                    Text("退出")
                        .font(.system(size: 10.5.z(z), weight: .medium))
                        .foregroundStyle(resolvedInk3)
                        .padding(.horizontal, 6.z(z))
                        .frame(height: 20.z(z))
                        .contentShape(Capsule())
                }
                .buttonStyle(CockpitGhostButtonStyle(surface: s, isSnapshotMode: isSnapshotMode))
                .accessibilityLabel("退出 Kooro")
            }
            .padding(.horizontal, 14.z(z))
            .padding(.vertical, 7.z(z))
        }
    }

    // MARK: - Actions & Callback Dispatch

    private func submitDraftMessage() {
        let composed = ComposerPastedChip.composePrompt(chips: draftPastedChips, text: draftMessage)
        guard !composed.isEmpty else { return }
        draftPastedChips = []
        draftComposerHeight = 18
        draftMessage = ""
        if callbacks.usesCustomSendMessage {
            callbacks.onSendMessage(composed)
        } else if let fallbackTaskID = state.selectedTaskID ?? state.tasks.first?.id {
            callbacks.onSendTaskFollowUp(fallbackTaskID, composed)
        } else {
            callbacks.onSendMessage(composed)
        }
    }

    private func dispatchCancelWorker(_ workerID: String) {
        if callbacks.usesCustomCancelWorker {
            callbacks.onCancelWorker(workerID)
        } else {
            callbacks.onCancelTask(workerID)
        }
    }

    private func dispatchResolveAction(
        targetID: String,
        action: CockpitProposedAction,
        resolution: CockpitActionResolution
    ) {
        if callbacks.usesCustomResolveStreamAction {
            callbacks.onResolveStreamAction(targetID, action, resolution)
            return
        }
        switch resolution {
        case .approved:
            callbacks.onApproveAction(targetID, action)
        case .ignored:
            callbacks.onIgnoreAction(targetID, action)
        case .guardrailed:
            callbacks.onGuardrailAction(targetID, action)
        case .pending:
            break
        }
    }

    private func dispatchOpenSourceFile(_ path: String) {
        if callbacks.usesCustomOpenStreamSourceFile {
            callbacks.onOpenStreamSourceFile(path)
        } else {
            callbacks.onOpenTaskLogFile(path)
        }
    }

    private func dispatchCopyMarkdown(_ markdown: String) {
        if callbacks.usesCustomCopyMarkdownText {
            callbacks.onCopyMarkdownText(markdown)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(markdown, forType: .string)
        }
    }

    private func copyStreamItemMarkdown(itemID: String, markdown: String) {
        dispatchCopyMarkdown(markdown)
        copiedStreamItemID = itemID
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if copiedStreamItemID == itemID {
                copiedStreamItemID = nil
            }
        }
    }

    // MARK: - Pre-Merge Legacy Task Fallback Synthesis

    private func synthesizeFallbackEntries(from tasks: [CockpitTaskItem]) -> [ResolvedStreamEntry] {
        var entries: [ResolvedStreamEntry] = []
        for task in tasks.reversed() {
            if task.status == .running && task.messages.isEmpty {
                continue
            }

            let engineBadge: String = {
                if let model = task.modelLabel, !model.isEmpty {
                    let prefix = task.harnessName + " "
                    let shortModel = model.hasPrefix(prefix)
                        ? String(model.dropFirst(prefix.count))
                        : model
                    return "\(task.harnessName) · \(shortModel)"
                }
                return task.harnessName
            }()

            if !task.messages.isEmpty {
                let lastAssistantID = task.messages.last(where: { !$0.isUser })?.id
                for message in task.messages {
                    if message.isUser {
                        let item = CockpitStreamItem(
                            id: "legacy-\(task.id)-\(message.id)",
                            kind: .user,
                            timestampLabel: message.timestampLabel,
                            viaLauncher: true,
                            markdownBody: message.markdownText
                        )
                        entries.append(ResolvedStreamEntry(item: item, actionTargetID: task.id))
                    } else {
                        let actions = (message.id == lastAssistantID && !task.proposedActions.isEmpty)
                            ? task.proposedActions
                            : message.proposedActions
                        let item = CockpitStreamItem(
                            id: "legacy-\(task.id)-\(message.id)",
                            kind: .capi,
                            timestampLabel: message.timestampLabel,
                            engineBadge: engineBadge,
                            markdownBody: message.markdownText,
                            proposedActions: actions,
                            sourceNotePath: message.id == lastAssistantID ? task.episodeFilePath : nil
                        )
                        entries.append(ResolvedStreamEntry(item: item, actionTargetID: task.id))
                    }
                }
            } else {
                entries.append(
                    ResolvedStreamEntry(
                        item: CockpitStreamItem(
                            id: "legacy-\(task.id)-user",
                            kind: .user,
                            viaLauncher: true,
                            markdownBody: task.promptSummary
                        ),
                        actionTargetID: task.id
                    )
                )
                let replyText = task.status == .failed
                    ? (task.errorMessage ?? "执行失败")
                    : (task.diagnosisSummary ?? "")
                if !replyText.isEmpty || !task.proposedActions.isEmpty {
                    entries.append(
                        ResolvedStreamEntry(
                            item: CockpitStreamItem(
                                id: "legacy-\(task.id)-capi",
                                kind: .capi,
                                engineBadge: engineBadge,
                                markdownBody: replyText,
                                proposedActions: task.proposedActions,
                                sourceNotePath: task.episodeFilePath
                            ),
                            actionTargetID: task.id
                        )
                    )
                }
            }
        }
        return entries
    }

    // MARK: - Shared Micro Subcomponents

    private func compactTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.z(z), weight: .medium))
            .foregroundStyle(resolvedInk2)
            .lineLimit(1)
            .padding(.horizontal, 7.z(z))
            .frame(height: 18.z(z))
            .background {
                Capsule()
                    .fill(s.pillBg)
            }
            .overlay {
                Capsule()
                    .strokeBorder(resolvedPillBorder, lineWidth: 1)
            }
    }
}

// MARK: - Cockpit Interactive Button Styles & Concentric Surface Helpers (A-06, A-15, A-17, G-3)

enum CockpitPillShape {
    case capsule
    case circle
}

struct CockpitPillButtonStyle: ButtonStyle {
    let surface: LauncherSurfacePalette
    var isActive: Bool = false
    var isSnapshotMode: Bool = false
    var shape: CockpitPillShape = .capsule

    func makeBody(configuration: Configuration) -> some View {
        CockpitPillButtonBody(
            configuration: configuration,
            surface: surface,
            isActive: isActive,
            isSnapshotMode: isSnapshotMode,
            shape: shape
        )
    }
}

private struct CockpitPillButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let surface: LauncherSurfacePalette
    let isActive: Bool
    let isSnapshotMode: Bool
    let shape: CockpitPillShape

    @State private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var resolved: LauncherSurfacePalette {
        surface.resolved(contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
    }

    private var fillColor: Color {
        if isActive {
            return resolved.pillActiveBg
        }
        return isHovered ? resolved.hoverBg : resolved.pillBg
    }

    private var borderColor: Color {
        isActive ? resolved.pillActiveBorder : resolved.pillBorder
    }

    var body: some View {
        let scale: CGFloat = (configuration.isPressed && !reduceMotion && !isSnapshotMode) ? 0.97 : 1.0

        configuration.label
            .background {
                if shape == .circle {
                    Circle().fill(fillColor)
                } else {
                    Capsule().fill(fillColor)
                }
            }
            .overlay {
                if shape == .circle {
                    Circle().strokeBorder(borderColor, lineWidth: 1)
                } else {
                    Capsule().strokeBorder(borderColor, lineWidth: 1)
                }
            }
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .scaleEffect(scale)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: isHovered
            )
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: configuration.isPressed
            )
            .onHover { inside in
                isHovered = inside
            }
    }
}

struct CockpitGhostButtonStyle: ButtonStyle {
    let surface: LauncherSurfacePalette
    var isSnapshotMode: Bool = false
    var highlightOnHover: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        CockpitGhostButtonBody(
            configuration: configuration,
            surface: surface,
            isSnapshotMode: isSnapshotMode,
            highlightOnHover: highlightOnHover
        )
    }
}

private struct CockpitGhostButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let surface: LauncherSurfacePalette
    let isSnapshotMode: Bool
    let highlightOnHover: Bool

    @State private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale: CGFloat = (configuration.isPressed && !reduceMotion && !isSnapshotMode) ? 0.97 : 1.0

        configuration.label
            .background {
                if highlightOnHover && isHovered && !isSnapshotMode {
                    Capsule()
                        .fill(surface.hoverBg)
                }
            }
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .scaleEffect(scale)
            .animation(
                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                value: isHovered
            )
            .animation(
                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
            .onHover { inside in
                isHovered = inside
            }
    }
}

private struct CockpitNestedRowButtonStyle: ButtonStyle {
    let surface: LauncherSurfacePalette
    let border: Color
    let fallbackRadius: CGFloat
    let isSnapshotMode: Bool
    let zoom: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        CockpitNestedRowButtonBody(
            configuration: configuration,
            surface: surface,
            border: border,
            fallbackRadius: fallbackRadius,
            isSnapshotMode: isSnapshotMode,
            zoom: zoom
        )
    }
}

private struct CockpitNestedRowButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let surface: LauncherSurfacePalette
    let border: Color
    let fallbackRadius: CGFloat
    let isSnapshotMode: Bool
    let zoom: CGFloat

    @State private var isHovered: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale: CGFloat = (configuration.isPressed && !reduceMotion && !isSnapshotMode) ? 0.985 : 1.0

        configuration.label
            .cockpitConcentricNestedSurface(
                fill: isHovered ? surface.hoverBg : surface.pillBg,
                border: border,
                fallbackRadius: fallbackRadius,
                zoom: zoom
            )
            .opacity(configuration.isPressed ? 0.84 : 1.0)
            .scaleEffect(scale)
            .animation(
                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                value: isHovered
            )
            .animation(
                isSnapshotMode ? nil : CapiMotion.glide(reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
            .onHover { inside in
                isHovered = inside
            }
    }
}

extension View {
    /// Applies a Level-1 card fill (`R = 14pt`) and establishes a concentric `.containerShape` for nested Level-2 blocks.
    func cockpitCardSurface(fill: Color, border: Color, cornerRadius: CGFloat) -> some View {
        self
            .capiContainerShape(cornerRadius: cornerRadius)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            }
    }

    /// Applies a Level-2 nested block fill using `ConcentricRectangle` on macOS 26+ and `CapiRadius.concentric` fallback on macOS 14–15 (A-15, G-1).
    @ViewBuilder
    func cockpitConcentricNestedSurface(
        fill: Color,
        border: Color,
        fallbackRadius: CGFloat,
        zoom: CGFloat
    ) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let shape = ConcentricRectangle(
                corners: .concentric(minimum: .fixed(CapiRadius.minConcentric.z(zoom))),
                isUniform: true
            )
            self
                .background {
                    shape.fill(fill)
                }
                .overlay {
                    shape.stroke(border, lineWidth: 1)
                }
                .clipShape(shape)
        } else {
            self
                .background {
                    RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                        .fill(fill)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                        .strokeBorder(border, lineWidth: 1)
                }
        }
        #else
        self
            .background {
                RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                    .fill(fill)
            }
            .overlay {
                RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            }
        #endif
    }

    @ViewBuilder
    fileprivate func capiPulseEffect(isActive: Bool) -> some View {
        if isActive {
            self.symbolEffect(.pulse, options: .repeating, isActive: true)
        } else {
            self
        }
    }

    @ViewBuilder
    fileprivate func capiVariableColorEffect(isActive: Bool) -> some View {
        if isActive {
            self.symbolEffect(.variableColor.iterative, options: .repeating, isActive: true)
        } else {
            self
        }
    }

    @ViewBuilder
    fileprivate func capiBounceEffect<V: Equatable>(enabled: Bool, value: V) -> some View {
        if enabled {
            self.symbolEffect(.bounce, value: value)
        } else {
            self
        }
    }

    @ViewBuilder
    fileprivate func capiMatchedGeometry<ID: Hashable>(
        id: ID,
        in namespace: Namespace.ID,
        enabled: Bool
    ) -> some View {
        if enabled {
            self.matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}

// MARK: - Live Floating Cockpit Panel Root Wrapper

/// Floating panel wrapper hosting `MenuBarCockpitView` inside the single-layer Liquid Glass shell (`CapiRadius.shell = 22pt`),
/// propagating `@Environment(\.capiZoom)` scaling and intrinsic height measurements.
struct CockpitPanelRootView: View {
    let state: MenuBarCockpitState
    let palette: FlexokiPalette
    let surface: LauncherSurfacePalette
    let materialStyle: MaterialStyle
    var callbacks: MenuBarCockpitCallbacks = MenuBarCockpitCallbacks()
    var isSnapshotMode: Bool = false
    var zoomState: PanelZoomState? = nil
    var onMeasuredHeight: (@MainActor (CGFloat) -> Void)? = nil

    @State private var measuredCardHeight: CGFloat = 468
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        let gutter: CGFloat = isSnapshotMode ? 0 : LauncherPanel.shadowGutter
        let logicalWidth: CGFloat = 380.0 + gutter * 2.0
        let logicalHeight: CGFloat = measuredCardHeight + gutter * 2.0
        let effectiveScale: CGFloat = isSnapshotMode ? 1.0 : (zoomState?.effectiveScale ?? 1.0)
        let scaledGutter = (gutter * effectiveScale).rounded()
        let windowWidth = (logicalWidth * effectiveScale).rounded()
        let windowHeight = (logicalHeight * effectiveScale).rounded()
        let shellCornerRadius = CapiRadius.shell.z(effectiveScale)

        let resolvedSurface = surface.resolved(
            contrast: colorSchemeContrast,
            reduceTransparency: reduceTransparency
        )
        let resolvedPalette = palette.resolved(increaseContrast: colorSchemeContrast == .increased)

        MenuBarCockpitView(
            state: state,
            palette: resolvedPalette,
            surface: resolvedSurface,
            materialStyle: materialStyle,
            appliesRootSurface: false,
            callbacks: callbacks,
            isSnapshotMode: isSnapshotMode
        )
        .fixedSize(horizontal: false, vertical: true)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: CockpitMeasuredHeightKey.self, value: proxy.size.height / max(0.5, effectiveScale))
            }
        }
        .capiContainerShape(cornerRadius: shellCornerRadius)
        .launcherPanelSurface(
            surface: resolvedSurface,
            materialStyle: materialStyle,
            isSnapshotMode: isSnapshotMode,
            cornerRadius: shellCornerRadius,
            hasShadow: gutter > 0
        )
        .padding(scaledGutter)
        .frame(width: windowWidth, height: windowHeight, alignment: .topLeading)
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: measuredCardHeight
        )
        .environment(\.capiZoom, effectiveScale)
        .transaction { transaction in
            if isSnapshotMode {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .onPreferenceChange(CockpitMeasuredHeightKey.self) { measured in
            guard measured > 100 else { return }
            let clamped = min(680.0, max(400.0, measured.rounded(.up)))
            if abs(measuredCardHeight - clamped) > 0.5 {
                measuredCardHeight = clamped
            }
            onMeasuredHeight?(clamped)
        }
    }
}

private struct CockpitMeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > value {
            value = next
        }
    }
}
