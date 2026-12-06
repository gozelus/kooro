import SwiftUI

/// Settings tab (`助理与记忆`) matching `SettingsView.swift`'s native macOS grouped style.
/// Surfaces the single-engine `Capi Agent` configurator (Harness + Model + Reasoning Effort),
/// permanent `GUARDRAILS.md` editor, and deterministic disk retention policy.
/// Supports both live interactive `Form` mode and headless `isSnapshotMode` rendering.
struct AssistantSettingsTabView: View {
    let state: AssistantSettingsState
    let palette: FlexokiPalette
    var callbacks: AssistantSettingsCallbacks = AssistantSettingsCallbacks()
    var isSnapshotMode: Bool = false

    @State private var draftGuardrails: String = ""
    @State private var harnessRefreshTick: Int = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    init(
        state: AssistantSettingsState,
        palette: FlexokiPalette,
        callbacks: AssistantSettingsCallbacks = AssistantSettingsCallbacks(),
        isSnapshotMode: Bool = false
    ) {
        self.state = state
        self.palette = palette
        self.callbacks = callbacks
        self.isSnapshotMode = isSnapshotMode
        _draftGuardrails = State(initialValue: state.guardrailsMarkdown)
    }

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var resolvedPalette: FlexokiPalette {
        palette.resolved(increaseContrast: increaseContrast)
    }

    var body: some View {
        Group {
            if isSnapshotMode {
                snapshotBody
            } else {
                interactiveFormBody
            }
        }
        .onChange(of: state.guardrailsMarkdown) { _, updated in
            if updated != draftGuardrails {
                draftGuardrails = updated
            }
        }
    }

    // MARK: - Interactive Mode (Native Grouped Form)

    private var interactiveFormBody: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("执行引擎（Harness）", selection: Binding(
                        get: { state.agentConfig.selectedHarnessID },
                        set: { callbacks.onSelectHarness($0) }
                    )) {
                        ForEach(state.agentConfig.supportedHarnesses) { harness in
                            Text(harness.pickerTitle).tag(harness.id)
                        }
                    }

                    selectedHarnessStatusStrip
                }

                Picker("模型（Model）", selection: Binding(
                    get: { state.agentConfig.selectedModelID },
                    set: { callbacks.onSelectModel($0) }
                )) {
                    ForEach(state.agentConfig.availableModels) { option in
                        Text(option.title).tag(option.id)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Picker("思考强度", selection: Binding(
                        get: { state.agentConfig.selectedEffortID },
                        set: { callbacks.onSelectEffort($0) }
                    )) {
                        ForEach(state.agentConfig.effortOptions) { effort in
                            Text(effort.shortLabel).tag(effort.id)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("日常问答与排查建议选「低」或「中」，响应速度更快。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Kooro Agent")
            }

            Section {
                guardrailsContent(editable: true)
            } header: {
                Text("常驻红线记忆（GUARDRAILS.md）")
            }

            Section {
                Picker("会议录音 .m4a 自动销毁周期", selection: Binding(
                    get: { state.audioRetentionDays },
                    set: { callbacks.onChangeAudioRetentionDays($0) }
                )) {
                    ForEach(MemoryRetentionPresets.audioDays, id: \.self) { days in
                        Text(MemoryRetentionPresets.audioLabel(for: days)).tag(days)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Picker("原始逐字稿与任务日志自动销毁周期", selection: Binding(
                        get: { state.transcriptRetentionDays },
                        set: { callbacks.onChangeTranscriptRetentionDays($0) }
                    )) {
                        ForEach(MemoryRetentionPresets.transcriptDays, id: \.self) { days in
                            Text(MemoryRetentionPresets.transcriptLabel(for: days)).tag(days)
                        }
                    }

                    Text("注：已固定项与常驻红线永久保留，不受自动回收影响。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: Binding(
                    get: { state.syncTodosToReminders },
                    set: { callbacks.onToggleSyncReminders($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("同步会议待办至 macOS「提醒事项」")
                        Text("记会结束后自动将标为「我」的行动项同步至系统提醒事项")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                storageFootprintRow
            } header: {
                Text("极简空间回收策略（自动销毁，绝不臃肿）")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Snapshot Mode (ImageRenderer-Safe Grouped Cards)

    private var snapshotBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            snapshotGroupedCard(title: "Kooro Agent") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("执行引擎（Harness）")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(resolvedPalette.textPrimary)
                        Spacer()
                        snapshotValuePill(state.agentConfig.selectedHarness?.pickerTitle ?? "Claude Code")
                    }

                    selectedHarnessStatusStrip
                }

                Divider().overlay(resolvedPalette.border)

                HStack {
                    Text("模型（Model）")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(resolvedPalette.textPrimary)
                    Spacer()
                    snapshotValuePill(state.agentConfig.selectedModelTitle)
                }

                Divider().overlay(resolvedPalette.border)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("思考强度")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(resolvedPalette.textPrimary)
                        Spacer()
                        snapshotEffortSegmentedControl
                    }

                    Text("日常问答与排查建议选「低」或「中」，响应速度更快。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(resolvedPalette.textSecondary)
                }
            }

            snapshotGroupedCard(title: "常驻红线记忆（GUARDRAILS.md）") {
                guardrailsContent(editable: false)
            }

            snapshotGroupedCard(title: "极简空间回收策略（自动销毁，绝不臃肿）") {
                HStack {
                    Text("会议录音 .m4a 自动销毁周期")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(resolvedPalette.textPrimary)
                    Spacer()
                    snapshotValuePill(MemoryRetentionPresets.audioLabel(for: state.audioRetentionDays))
                }
                Divider().overlay(resolvedPalette.border)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("原始逐字稿与任务日志自动销毁周期")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(resolvedPalette.textPrimary)
                        Spacer()
                        snapshotValuePill(MemoryRetentionPresets.transcriptLabel(for: state.transcriptRetentionDays))
                    }
                    Text("注：已固定项与常驻红线永久保留，不受自动回收影响。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(resolvedPalette.textSecondary)
                }
                Divider().overlay(resolvedPalette.border)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("同步会议待办至 macOS「提醒事项」")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(resolvedPalette.textPrimary)
                        Text("记会结束后自动将标为「我」的行动项同步至系统提醒事项")
                            .font(.system(size: 11.5))
                            .foregroundStyle(resolvedPalette.textSecondary)
                    }
                    Spacer()
                    snapshotSwitchPill(isOn: state.syncTodosToReminders)
                }
                Divider().overlay(resolvedPalette.border)
                storageFootprintRow
            }

            Spacer(minLength: 0)
        }
        .padding(16)
    }

    // MARK: - Section 1 Subcomponents: Single Selected Engine Status Strip

    private var selectedHarnessStatusStrip: some View {
        let harness = state.agentConfig.selectedHarness
        let isAvailable = harness?.isAvailable ?? false
        let commandName = harness?.commandName ?? "claude"
        let statusLine: String = {
            if let path = harness?.executablePath, !path.isEmpty {
                return path
            }
            return "未在 PATH 中检测到 `\(commandName)`（\(harness?.statusText ?? "未安装")）"
        }()
        let stripRadius: CGFloat = 12

        return HStack(spacing: 8) {
            Image(systemName: isAvailable ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isAvailable ? resolvedPalette.running : resolvedPalette.textSecondary)
                .contentTransition(
                    reduceMotion || isSnapshotMode
                        ? .opacity
                        : .symbolEffect(.replace)
                )
                .accessibilityHidden(true)

            Text(harness?.statusText ?? "未检测")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(
                    isAvailable
                        ? (isSnapshotMode ? resolvedPalette.textPrimary : .primary)
                        : (isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                )
                .contentTransition(.opacity)

            Text("·")
                .font(.system(size: 11))
                .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)

            Text(statusLine)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.opacity)

            Spacer(minLength: 6)

            Text(state.agentConfig.permissionModeLabel)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .frame(height: 20)
                .background {
                    Capsule(style: .continuous)
                        .fill(Color.accentColor.opacity(0.10))
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            Color.accentColor.opacity(increaseContrast ? 0.65 : 0.38),
                            lineWidth: 1
                        )
                }

            harnessRefreshButton
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .capiContainerShape(cornerRadius: stripRadius)
        .background {
            concentricInnerShape(minimum: 6, fallbackRadius: stripRadius)
                .fill(isSnapshotMode ? resolvedPalette.ground : Color(nsColor: .quaternarySystemFill))
        }
        .overlay {
            concentricInnerShape(minimum: 6, fallbackRadius: stripRadius)
                .stroke(
                    increaseContrast ? resolvedPalette.borderStrong : resolvedPalette.border,
                    lineWidth: 1
                )
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: state.agentConfig.selectedHarnessID
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: isAvailable
        )
    }

    @ViewBuilder
    private var harnessRefreshButton: some View {
        let icon = Image(systemName: "arrow.clockwise")
            .font(.system(size: 11, weight: .medium))

        Button {
            harnessRefreshTick += 1
            callbacks.onRefreshHarnesses()
        } label: {
            if #available(macOS 15.0, *) {
                icon
                    .symbolEffect(
                        .rotate,
                        value: (reduceMotion || isSnapshotMode) ? 0 : harnessRefreshTick
                    )
            } else {
                icon
            }
        }
        .capiSystemButton(isSnapshotMode: isSnapshotMode)
        .help("重新检测本地 CLI 可执行文件")
        .accessibilityLabel("刷新检测本地 CLI")
    }

    private var snapshotEffortSegmentedControl: some View {
        HStack(spacing: 2) {
            ForEach(state.agentConfig.effortOptions) { effort in
                let isSelected = effort.id == state.agentConfig.selectedEffortID
                Text(effort.shortLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : resolvedPalette.textSecondary)
                    .padding(.horizontal, 12)
                    .frame(height: 22)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(resolvedPalette.elevated)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(
                                            Color.accentColor.opacity(increaseContrast ? 0.72 : 0.50),
                                            lineWidth: 1
                                        )
                                }
                        }
                    }
            }
        }
        .padding(2)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(resolvedPalette.ground)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(resolvedPalette.borderStrong, lineWidth: 1)
        }
    }

    // MARK: - Section 2: Permanent Guardrails Editor

    private func guardrailsContent(editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("每次派单必注入，换任何模型都永久遵守——例如“严禁停止 Docker / OrbStack 容器”")
                .font(.system(size: 11.5))
                .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                .fixedSize(horizontal: false, vertical: true)

            Group {
                if editable {
                    TextEditor(text: Binding(
                        get: { draftGuardrails },
                        set: { updated in
                            draftGuardrails = updated
                            callbacks.onUpdateGuardrails(updated)
                        }
                    ))
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 96, maxHeight: 132)
                } else {
                    Text(draftGuardrails.isEmpty ? "# 尚未配置红线规则" : draftGuardrails)
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .foregroundStyle(resolvedPalette.textPrimary)
                        .lineSpacing(3)
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                }
            }
            .background {
                concentricInnerShape(minimum: 4, fallbackRadius: 8)
                    .fill(isSnapshotMode ? resolvedPalette.ground : Color(nsColor: .textBackgroundColor))
            }
            .overlay {
                concentricInnerShape(minimum: 4, fallbackRadius: 8)
                    .stroke(
                        increaseContrast ? Color(nsColor: .separatorColor) : resolvedPalette.borderStrong,
                        lineWidth: 1
                    )
            }

            HStack(spacing: 8) {
                Text("\(state.footprint.memoryDirectoryPath)/GUARDRAILS.md")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 8)

                Button {
                    callbacks.onOpenMemoryFolder()
                } label: {
                    Label("在访达中打开", systemImage: "folder")
                }
                .capiSystemButton(isSnapshotMode: isSnapshotMode)
            }
        }
    }

    // MARK: - Section 3: Storage Footprint & Cleanup Row

    private var storageFootprintRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("当前占用")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textPrimary : .primary)
                        Text(state.footprint.totalFormatted)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textPrimary : .primary)
                            .contentTransition(reduceMotion || isSnapshotMode ? .opacity : .numericText())
                        Text("· 录音")
                            .font(.system(size: 12))
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                        Text(state.footprint.audioFormatted)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                            .contentTransition(reduceMotion || isSnapshotMode ? .opacity : .numericText())
                        Text("· 记忆文本")
                            .font(.system(size: 12))
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                        Text(state.footprint.memoryTextFormatted)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                            .contentTransition(reduceMotion || isSnapshotMode ? .opacity : .numericText())
                    }
                    .lineLimit(1)
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                        value: state.footprint.totalFormatted
                    )

                    Group {
                        if let summary = state.lastCleanupSummary, !summary.isEmpty {
                            Text(summary)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(resolvedPalette.running)
                                .transition(.opacity)
                        } else if state.footprint.expiredFileCount > 0 {
                            Text("检测到 \(state.footprint.expiredFileCount) 个已过期文件（约 \(state.footprint.expiredFormatted)）可立即回收")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                                .transition(.opacity)
                        } else {
                            Text("当前无过期文件待清理")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSnapshotMode ? resolvedPalette.textSecondary : .secondary)
                                .transition(.opacity)
                        }
                    }
                    .contentTransition(.opacity)
                }

                Spacer(minLength: 8)

                Button {
                    callbacks.onCleanExpiredFiles()
                } label: {
                    HStack(spacing: 5) {
                        if state.isCleaningUp && !isSnapshotMode {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text(state.isCleaningUp ? "清理中…" : "立即清理过期文件")
                            .contentTransition(.opacity)
                    }
                }
                .capiSystemButton(isSnapshotMode: isSnapshotMode)
                .disabled(state.isCleaningUp)
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: state.isCleaningUp
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: state.lastCleanupSummary
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: state.footprint.expiredFileCount
        )
    }

    // MARK: - Concentric & Snapshot Helpers (Mirrors SettingsView.swift)

    private func concentricInnerShape(minimum: CGFloat, fallbackRadius: CGFloat) -> AnyShape {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return AnyShape(
                ConcentricRectangle(
                    corners: .concentric(minimum: .fixed(minimum)),
                    isUniform: true
                )
            )
        }
        #endif
        return AnyShape(RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous))
    }

    private func snapshotGroupedCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let cardRadius: CGFloat = 12
        return VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(resolvedPalette.textSecondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(12)
            .capiContainerShape(cornerRadius: cardRadius)
            .background {
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .fill(resolvedPalette.elevated)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .strokeBorder(
                        increaseContrast ? resolvedPalette.borderStrong : resolvedPalette.border,
                        lineWidth: 1
                    )
            }
        }
    }

    private func snapshotValuePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(resolvedPalette.textPrimary)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background {
                concentricInnerShape(minimum: 4, fallbackRadius: 6)
                    .fill(resolvedPalette.ground)
            }
            .overlay {
                concentricInnerShape(minimum: 4, fallbackRadius: 6)
                    .stroke(resolvedPalette.borderStrong, lineWidth: 1)
            }
    }

    private func snapshotSwitchPill(isOn: Bool) -> some View {
        Capsule(style: .continuous)
            .fill(isOn ? Color.accentColor : resolvedPalette.borderStrong)
            .frame(width: 32, height: 18)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .padding(2)
            }
    }
}
