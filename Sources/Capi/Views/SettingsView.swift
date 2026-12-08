import AppKit
import CapiCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case generalAndHotkeys
    case appearance
    case clipboardAndPrivacy
    case extensions
    case assistant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generalAndHotkeys: return "通用与快捷键"
        case .appearance: return "外观材质"
        case .clipboardAndPrivacy: return "剪贴板与隐私"
        case .extensions: return "效率扩展"
        case .assistant: return "助理与记忆"
        }
    }

    var symbolName: String {
        switch self {
        case .generalAndHotkeys: return "command"
        case .appearance: return "paintbrush"
        case .clipboardAndPrivacy: return "lock.shield"
        case .extensions: return "square.grid.2x2"
        case .assistant: return "cpu"
        }
    }
}

/// Native macOS Settings window (`620 × 540pt` default, resizable) using `.formStyle(.grouped)`.
/// Supports single-pane hosting inside `NSTabViewController` (`rendersSinglePaneOnly == true`),
/// native SwiftUI `TabView` standalone mode, and deterministic `isSnapshotMode` rendering.
struct SettingsView: View {
    @Bindable var model: CapiAppModel
    var onRecordingHotkey: ((Bool) -> Void)?
    var forcedColorScheme: ColorScheme?
    var assistantStateOverride: AssistantSettingsState?
    let rendersSinglePaneOnly: Bool

    @State private var selectedTab: SettingsTab
    @State private var permissionRefreshTick: Int = 0
    @State private var newExcludedBundleID: String = ""
    @State private var newQuicklinkTitle: String = ""
    @State private var newQuicklinkKeyword: String = ""
    @State private var newQuicklinkURL: String = ""
    @State private var newSnippetTitle: String = ""
    @State private var newSnippetKeyword: String = ""
    @State private var newSnippetContent: String = ""

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    init(
        model: CapiAppModel,
        onRecordingHotkey: ((Bool) -> Void)? = nil,
        forcedColorScheme: ColorScheme? = nil,
        initialTab: SettingsTab = .generalAndHotkeys,
        assistantStateOverride: AssistantSettingsState? = nil,
        rendersSinglePaneOnly: Bool = false
    ) {
        self.model = model
        self.onRecordingHotkey = onRecordingHotkey
        self.forcedColorScheme = forcedColorScheme
        self.assistantStateOverride = assistantStateOverride
        self.rendersSinglePaneOnly = rendersSinglePaneOnly
        _selectedTab = State(initialValue: initialTab)
    }

    private var effectiveColorScheme: ColorScheme {
        if let forcedColorScheme { return forcedColorScheme }
        switch model.preferences.themeMode {
        case .darkInk: return .dark
        case .lightPaper: return .light
        case .system: return systemColorScheme
        }
    }

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    private var palette: FlexokiPalette {
        let base: FlexokiPalette = (effectiveColorScheme == .dark) ? .dark : .light
        return base.resolved(increaseContrast: increaseContrast)
    }

    var body: some View {
        Group {
            if rendersSinglePaneOnly {
                paneContent(for: selectedTab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(model.isSnapshotMode ? palette.ground : Color.clear)
            } else if model.isSnapshotMode {
                VStack(spacing: 0) {
                    snapshotTabStrip

                    Rectangle()
                        .fill(palette.border)
                        .frame(height: 1)

                    paneContent(for: selectedTab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(palette.ground)
                .frame(minWidth: 620, idealWidth: 660, minHeight: 480, idealHeight: 560)
            } else {
                TabView(selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        paneContent(for: tab)
                            .tabItem {
                                Label(tab.title, systemImage: tab.symbolName)
                            }
                            .tag(tab)
                    }
                }
                .frame(minWidth: 620, idealWidth: 660, minHeight: 480, idealHeight: 560)
            }
        }
        .environment(\.colorScheme, effectiveColorScheme)
        .preferredColorScheme(effectiveColorScheme)
        .transaction { transaction in
            if model.isSnapshotMode {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .onAppear {
            model.refreshSystemPermissions()
            model.refreshAssistantSettingsData()
        }
    }

    @ViewBuilder
    private func paneContent(for tab: SettingsTab) -> some View {
        switch tab {
        case .generalAndHotkeys:
            generalAndHotkeysTab
        case .appearance:
            appearanceTab
        case .clipboardAndPrivacy:
            clipboardAndPrivacyTab
        case .extensions:
            extensionsTab
        case .assistant:
            AssistantSettingsTabView(
                state: assistantStateOverride ?? model.assistantSettingsState,
                palette: palette,
                callbacks: model.assistantSettingsCallbacks,
                isSnapshotMode: model.isSnapshotMode
            )
        }
    }

    /// Clean single-line snapshot tab strip matching native preference toolbar proportions (no brand chip, no wrap).
    private var snapshotTabStrip: some View {
        HStack(spacing: 6) {
            ForEach(SettingsTab.allCases) { tab in
                let isActive = selectedTab == tab
                HStack(spacing: 5) {
                    Image(systemName: tab.symbolName)
                        .font(.system(size: 12, weight: .medium))
                    Text(tab.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(isActive ? Color.accentColor : palette.textSecondary)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background {
                    if isActive {
                        Capsule(style: .continuous)
                            .fill(palette.elevated)
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        increaseContrast ? palette.borderStrong : palette.border,
                                        lineWidth: 1
                                    )
                            }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.ground)
    }

    // MARK: - Tab 1: 通用与快捷键

    @ViewBuilder
    private var generalAndHotkeysTab: some View {
        if model.isSnapshotMode {
            VStack(alignment: .leading, spacing: 14) {
                snapshotGroupedCard(title: "全局快捷键") {
                    launcherHotkeyRow
                    Divider().overlay(palette.border)
                    clipboardHotkeyRow
                }

                snapshotGroupedCard(title: "窗口切换与快速分屏") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用窗口切换器（⌥Tab 全局 / ⌘` 同应用）")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text("按住预览实时窗口，按 1/2/3/4/5/F/R/D 实时分配占屏，W/M/H/Q 管理窗口")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.windowSwitcherEnabled)
                    }
                    Divider().overlay(palette.border)
                    HStack {
                        Text("⌘` 切换并预览当前应用全部窗口")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.windowSwitcherSameAppBacktickEnabled)
                    }
                    Divider().overlay(palette.border)
                    HStack {
                        Text("接管 ⌘Tab 作为全局窗口级切换")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.windowSwitcherTakesOverCmdTab)
                    }
                }

                snapshotGroupedCard(title: "行为与系统权限") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("按 ↵ 自动粘贴到当前应用")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text("关闭时仅写入系统剪贴板（按 ⌘↵ 始终仅复制）")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.autoPasteOnReturn)
                    }
                    Divider().overlay(palette.border)
                    HStack {
                        Text("登录 macOS 时自动启动 Kooro")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        snapshotSwitchPill(isOn: model.isLaunchAtLoginEnabled)
                    }
                    Divider().overlay(palette.border)
                    accessibilityRow
                }

                snapshotGroupedCard(title: "软件更新") {
                    updateSummaryRow
                    Divider().overlay(palette.border)
                    HStack {
                        Text("自动检查 GitHub Releases 新版本")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.automaticallyChecksForUpdates)
                    }
                    Divider().overlay(palette.border)
                    HStack {
                        Text("后台自动下载并校验更新包")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        snapshotSwitchPill(isOn: model.preferences.automaticallyDownloadsUpdates)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        } else {
            Form {
                Section("全局快捷键") {
                    launcherHotkeyRow
                    clipboardHotkeyRow

                    HStack {
                        Spacer()
                        Button("恢复默认快捷键") {
                            model.updatePreferences {
                                $0.launcherHotkey = .defaultLauncher
                                $0.clipboardHotkey = .defaultClipboard
                            }
                        }
                        .capiSystemButton(isSnapshotMode: model.isSnapshotMode)
                    }
                }

                Section("窗口切换与快速分屏") {
                    Toggle(isOn: Binding(
                        get: { model.preferences.windowSwitcherEnabled },
                        set: { value in model.updatePreferences { $0.windowSwitcherEnabled = value } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用窗口切换器（⌥Tab 全局 / ⌘` 同应用）")
                            Text("按住预览实时窗口，按 1/2/3/4/5/F/R/D 实时分配占屏，W/M/H/Q 管理窗口")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { model.preferences.windowSwitcherSameAppBacktickEnabled },
                        set: { value in model.updatePreferences { $0.windowSwitcherSameAppBacktickEnabled = value } }
                    )) {
                        Text("⌘` 切换并预览当前应用全部窗口")
                    }
                    .disabled(!model.preferences.windowSwitcherEnabled)

                    Toggle(isOn: Binding(
                        get: { model.preferences.windowSwitcherTakesOverCmdTab },
                        set: { value in model.updatePreferences { $0.windowSwitcherTakesOverCmdTab = value } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("接管 ⌘Tab 作为全局窗口级切换")
                            Text("默认使用 ⌥Tab 保留系统原生 ⌘Tab 应用切换")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(!model.preferences.windowSwitcherEnabled)

                    HStack(spacing: 10) {
                        let screenRecordingGranted = WindowScreenRecordingAccess.isGranted()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("屏幕录制权限（窗口实时缩略图）")
                            Text(screenRecordingGranted ? "已授权，切换器实时显示窗口预览" : "未授权，请开启后查看窗口缩略图")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !screenRecordingGranted {
                            Button("前往授权") {
                                WindowScreenRecordingAccess.requestOrOpenSettings()
                            }
                            .capiSystemButton(isSnapshotMode: model.isSnapshotMode)
                        }
                    }
                }

                Section("行为与系统权限") {
                    Toggle(isOn: Binding(
                        get: { model.preferences.autoPasteOnReturn },
                        set: { value in model.updatePreferences { $0.autoPasteOnReturn = value } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("按 ↵ 自动粘贴到当前应用")
                            Text("关闭时仅写入系统剪贴板（按 ⌘↵ 始终仅复制）")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { model.isLaunchAtLoginEnabled },
                        set: { value in model.setLaunchAtLogin(value) }
                    )) {
                        Text("登录 macOS 时自动启动 Kooro")
                    }

                    accessibilityRow
                }

                Section("软件更新") {
                    updateSummaryRow

                    if case .downloading(_, let progress) = model.updateStatus {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                            .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .top))
                    }

                    if let releaseInfo = model.updateStatus.releaseInfo {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(releaseInfo.tagName) 更新说明")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                let linkButton = Button("在 GitHub 中查看") {
                                    NSWorkspace.shared.open(releaseInfo.htmlURL)
                                }
                                .font(.system(size: 11.5))
                                if model.isSnapshotMode {
                                    linkButton
                                        .buttonStyle(.plain)
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    linkButton
                                        .buttonStyle(.link)
                                }
                            }

                            if !releaseInfo.notesMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                ScrollView {
                                    Text(releaseInfo.notesMarkdown)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                                .frame(maxHeight: 96)
                                .padding(8)
                                .background {
                                    concentricInnerShape(minimum: 4, fallbackRadius: 6)
                                        .fill(Color(nsColor: .quaternarySystemFill))
                                }
                            }
                        }
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .top))
                    }

                    Toggle(isOn: Binding(
                        get: { model.preferences.automaticallyChecksForUpdates },
                        set: { value in model.updatePreferences { $0.automaticallyChecksForUpdates = value } }
                    )) {
                        Text("启动后自动检查 GitHub Releases 新版本")
                    }

                    Toggle(isOn: Binding(
                        get: { model.preferences.automaticallyDownloadsUpdates },
                        set: { value in model.updatePreferences { $0.automaticallyDownloadsUpdates = value } }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("后台自动下载并校验更新包")
                            Text("下载校验完成后将在启动器托盘与菜单栏提示重启安装")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .animation(
                    CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.updateStatus
                )
            }
            .formStyle(.grouped)
        }
    }

    private var updateSummaryRow: some View {
        let currentVer = AppUpdateService.currentAppVersion()
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("当前版本 v\(currentVer)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.isSnapshotMode ? palette.textPrimary : .primary)

                updateStatusSubtitleView(currentVersion: currentVer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(updateStatusColor)
                    .lineLimit(2)
                    .contentTransition(.opacity)
            }

            Spacer(minLength: 8)

            updateActionButton
        }
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.updateStatus
        )
    }

    private var updateStatusColor: Color {
        switch model.updateStatus {
        case .failed:
            return palette.danger
        case .readyToInstall, .updateAvailable:
            return Color.accentColor
        default:
            return model.isSnapshotMode ? palette.textSecondary : .secondary
        }
    }

    @ViewBuilder
    private func updateStatusSubtitleView(currentVersion: String) -> some View {
        switch model.updateStatus {
        case .idle:
            Text("通过 GitHub Releases (gozelus/kooro) 检查原生签名 ZIP 更新包")
        case .checking:
            HStack(spacing: 6) {
                if !model.isSnapshotMode {
                    ProgressView()
                        .controlSize(.mini)
                }
                Text("正在查询最新版本…")
            }
        case .upToDate(let current, _):
            Text("已是最新版本 (v\(current))")
        case .updateAvailable(let info):
            Text("发现新版本 \(info.tagName)：\(info.title)")
        case .downloading(let info, let progress):
            HStack(spacing: 4) {
                Text("正在下载 \(info.tagName)…")
                Text(progress, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .contentTransition(
                        reduceMotion || model.isSnapshotMode
                            ? .opacity
                            : .numericText(value: progress)
                    )
            }
        case .readyToInstall(let info, _):
            Text("新版本 \(info.tagName) 已下载并完成代码签名校验，随时可重启安装")
        case .installing(let info):
            Text("正在安全替换应用并重启至 \(info.tagName)…")
        case .failed(let message):
            Text(message)
        }
    }

    @ViewBuilder
    private var updateActionButton: some View {
        switch model.updateStatus {
        case .checking:
            HStack(spacing: 6) {
                if !model.isSnapshotMode {
                    ProgressView()
                        .controlSize(.mini)
                }
                settingsActionButton(title: "检查中…", disabled: true) {}
            }
        case .downloading:
            settingsActionButton(title: "下载中…", disabled: true) {}
        case .installing:
            settingsActionButton(title: "正在安装…", disabled: true) {}
        case .updateAvailable(let info):
            if info.zipAssetURL != nil {
                settingsActionButton(title: "下载更新") {
                    Task { @MainActor in
                        await model.downloadAvailableUpdate()
                    }
                }
            } else {
                settingsActionButton(title: "打开发布页") {
                    NSWorkspace.shared.open(info.htmlURL)
                }
            }
        case .readyToInstall:
            settingsActionButton(title: "立即重启更新", prominent: true) {
                model.installReadyUpdateAndRelaunch()
            }
        case .idle, .upToDate, .failed:
            settingsActionButton(title: "检查更新") {
                Task { @MainActor in
                    await model.checkForAppUpdates(userInitiated: true)
                }
            }
        }
    }

    @ViewBuilder
    private func settingsActionButton(
        title: String,
        prominent: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .capiSystemButton(
                prominent: prominent,
                tintKind: prominent ? .accent : .neutral,
                isSnapshotMode: model.isSnapshotMode
            )
            .disabled(disabled)
    }

    private var launcherHotkeyRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("呼出启动器")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.isSnapshotMode ? palette.textPrimary : .primary)
                Text("支持连按两次修饰键（如 ⌘⌘）或常规组合键")
                    .font(.system(size: 11.5))
                    .foregroundStyle(model.isSnapshotMode ? palette.textSecondary : .secondary)
            }
            Spacer()
            ShortcutRecorderView(
                title: "呼出启动器",
                binding: Binding(
                    get: { model.preferences.launcherHotkey },
                    set: { newBinding in
                        model.updatePreferences { $0.launcherHotkey = newBinding }
                    }
                ),
                palette: palette,
                isSnapshotMode: model.isSnapshotMode,
                onRecordingStateChanged: onRecordingHotkey
            )
        }
    }

    private var clipboardHotkeyRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("直达剪贴板历史")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.isSnapshotMode ? palette.textPrimary : .primary)
                Text("动态同步至启动器搜索栏右侧提示徽章")
                    .font(.system(size: 11.5))
                    .foregroundStyle(model.isSnapshotMode ? palette.textSecondary : .secondary)
            }
            Spacer()
            ShortcutRecorderView(
                title: "直达剪贴板历史",
                binding: Binding(
                    get: { model.preferences.clipboardHotkey },
                    set: { newBinding in
                        model.updatePreferences { $0.clipboardHotkey = newBinding }
                    }
                ),
                palette: palette,
                isSnapshotMode: model.isSnapshotMode,
                onRecordingStateChanged: onRecordingHotkey
            )
        }
    }

    private var accessibilityRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(
                        systemName: model.isAccessibilityTrusted
                            ? "checkmark.circle.fill"
                            : "exclamationmark.triangle.fill"
                    )
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(model.isAccessibilityTrusted ? palette.running : palette.pinned)
                    .contentTransition(
                        reduceMotion || model.isSnapshotMode
                            ? .opacity
                            : .symbolEffect(.replace)
                    )
                    .accessibilityHidden(true)

                    Text(model.isAccessibilityTrusted ? "辅助功能权限已开启" : "辅助功能权限未开启")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(model.isSnapshotMode ? palette.textPrimary : .primary)
                        .contentTransition(.opacity)
                }
                Text("用于全局窗口分屏贴靠，以及按 ↵ 自动粘贴剪贴板内容")
                    .font(.system(size: 11.5))
                    .foregroundStyle(model.isSnapshotMode ? palette.textSecondary : .secondary)
            }
            Spacer()
            if !model.isAccessibilityTrusted {
                settingsActionButton(title: "授权辅助功能") {
                    PasteService.repairAndRequestAccessibilityPermission()
                }
                .transition(.opacity)
            }
            accessibilityRefreshButton
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.isAccessibilityTrusted
        )
    }

    @ViewBuilder
    private var accessibilityRefreshButton: some View {
        let icon = Image(systemName: "arrow.clockwise")
            .font(.system(size: 11.5, weight: .medium))

        Button {
            permissionRefreshTick += 1
            model.refreshSystemPermissions()
        } label: {
            if #available(macOS 15.0, *) {
                icon
                    .symbolEffect(
                        .rotate,
                        value: (reduceMotion || model.isSnapshotMode) ? 0 : permissionRefreshTick
                    )
            } else {
                icon
            }
        }
        .capiSystemButton(isSnapshotMode: model.isSnapshotMode)
        .help("刷新辅助功能权限状态")
        .accessibilityLabel("刷新辅助功能权限状态")
    }

    private func snapshotGroupedCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let cardRadius: CGFloat = 12
        return VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(12)
            .capiContainerShape(cornerRadius: cardRadius)
            .background {
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .fill(palette.elevated)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .strokeBorder(
                        increaseContrast ? palette.borderStrong : palette.border,
                        lineWidth: 1
                    )
            }
        }
    }

    private func snapshotSwitchPill(isOn: Bool) -> some View {
        Capsule(style: .continuous)
            .fill(isOn ? Color.accentColor : palette.borderStrong)
            .frame(width: 32, height: 18)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .padding(2)
            }
    }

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

    // MARK: - Tab 2: 外观材质

    private var materialDescriptionCopy: String {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            return "原生液态玻璃在 macOS 26 上采用系统 Liquid Glass 材质并自适应背景明暗；开启系统「降低透明度」或选择「纯色纸墨」时自动切换为高对比不透明表面。"
        }
        #endif
        return "当前系统采用原生毛玻璃材质（macOS 26 及以上自动升级为原生液态玻璃）；开启系统「降低透明度」或选择「纯色纸墨」时自动切换为高对比不透明表面。"
    }

    private var appearanceTab: some View {
        Form {
            Section("色彩主题") {
                Picker("主题模式", selection: Binding(
                    get: { model.preferences.themeMode },
                    set: { mode in model.updatePreferences { $0.themeMode = mode } }
                )) {
                    ForEach(ThemeMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 12) {
                    themeSwatchCard(
                        title: "冰雾浅色",
                        ground: FlexokiPalette.light.ground,
                        elevated: FlexokiPalette.light.elevated,
                        accent: Color.accentColor,
                        ink: FlexokiPalette.light.textPrimary,
                        isSelected: model.preferences.themeMode == .lightPaper
                    )
                    themeSwatchCard(
                        title: "烟熏深色",
                        ground: FlexokiPalette.dark.ground,
                        elevated: FlexokiPalette.dark.elevated,
                        accent: Color.accentColor,
                        ink: FlexokiPalette.dark.textPrimary,
                        isSelected: model.preferences.themeMode == .darkInk
                    )
                }
                .padding(.vertical, 4)
            }

            Section("面板材质") {
                Picker("背景材质", selection: Binding(
                    get: { model.preferences.materialStyle },
                    set: { style in model.updatePreferences { $0.materialStyle = style } }
                )) {
                    ForEach(MaterialStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.radioGroup)

                Text(materialDescriptionCopy)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                if reduceTransparency {
                    Label("系统已开启「降低透明度」，面板当前自动以不透明模式呈现。", systemImage: "eye.slash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .top))
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: reduceTransparency
            )

            Section("界面缩放") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启动器、剪贴板与驾驶舱缩放比例")
                            .font(.system(size: 13, weight: .medium))
                        Text("高分屏推荐 110%–140%，在任意面板按 ⌘+ / ⌘- / ⌘0 随时调节")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 10)
                    Text("\(model.uiZoomPercentage)%")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                        .contentTransition(
                            reduceMotion || model.isSnapshotMode
                                ? .opacity
                                : .numericText(value: Double(model.uiZoomPercentage))
                        )
                        .animation(
                            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                            value: model.uiZoomPercentage
                        )
                }

                HStack(spacing: 10) {
                    settingsActionButton(title: "缩小 (⌘-)") {
                        model.zoomOutUI()
                    }
                    Slider(
                        value: Binding(
                            get: { model.preferences.uiZoomScale },
                            set: { newValue in
                                model.setUIZoomScale(newValue, showToast: false)
                            }
                        ),
                        in: CapiPreferences.minUIZoomScale...CapiPreferences.maxUIZoomScale,
                        step: 0.05
                    )
                    settingsActionButton(title: "放大 (⌘+)") {
                        model.zoomInUI()
                    }
                    settingsActionButton(
                        title: "重置 100%",
                        disabled: model.uiZoomPercentage == 100
                    ) {
                        model.resetUIZoom()
                    }
                }

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启动器窗口位置")
                            .font(.system(size: 13, weight: .medium))
                        Text("支持直接按住面板顶部或空白处拖动位置")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 10)
                    settingsActionButton(
                        title: "重置窗口位置",
                        disabled: !model.hasCustomLauncherPosition
                    ) {
                        model.resetLauncherWindowPosition()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func themeSwatchCard(
        title: String,
        ground: Color,
        elevated: Color,
        accent: Color,
        ink: Color,
        isSelected: Bool
    ) -> some View {
        let cardRadius: CGFloat = 12
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ink)
            }
            concentricInnerShape(minimum: 4, fallbackRadius: 4)
                .fill(elevated)
                .frame(height: 16)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .capiContainerShape(cornerRadius: cardRadius)
        .background {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .fill(ground)
        }
        .overlay {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : (increaseContrast ? palette.borderStrong : palette.border),
                    lineWidth: isSelected ? 1.5 : 1
                )
        }
        .animation(
            CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: isSelected
        )
    }

    // MARK: - Tab 3: 剪贴板与隐私

    private var clipboardAndPrivacyTab: some View {
        Form {
            Section("隐私保护") {
                Toggle(isOn: Binding(
                    get: { model.preferences.ignoreConcealedAndPasswordApps },
                    set: { value in model.updatePreferences { $0.ignoreConcealedAndPasswordApps = value } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动忽略密码管理器与机密剪贴板内容")
                        Text("默认排除 1Password、Apple 密码、Bitwarden、Dashlane、KeePassXC 及 Concealed/Transient 标记")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("历史保留上限", selection: Binding(
                    get: { model.preferences.maxClipboardItems },
                    set: { value in model.updatePreferences { $0.maxClipboardItems = value } }
                )) {
                    Text("100 条").tag(100)
                    Text("200 条（默认）").tag(200)
                    Text("500 条").tag(500)
                    Text("1000 条").tag(1000)
                }
            }

            Section("自定义排除应用（Bundle ID）") {
                HStack(spacing: 8) {
                    TextField("例如 com.example.vault", text: $newExcludedBundleID)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                    settingsActionButton(
                        title: "添加",
                        disabled: newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        let trimmed = newExcludedBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        model.updatePreferences { prefs in
                            if !prefs.excludedBundleIDs.contains(trimmed) {
                                prefs.excludedBundleIDs.append(trimmed)
                            }
                        }
                        newExcludedBundleID = ""
                    }
                }

                if model.preferences.excludedBundleIDs.isEmpty {
                    Text("暂无额外排除的 Bundle ID")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.preferences.excludedBundleIDs, id: \.self) { bundleID in
                        HStack {
                            Text(bundleID)
                                .font(.system(size: 12, design: .monospaced))
                            Spacer()
                            Button {
                                model.updatePreferences { prefs in
                                    prefs.excludedBundleIDs.removeAll { $0 == bundleID }
                                }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(palette.danger)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除 \(bundleID)")
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.preferences.excludedBundleIDs
            )

            Section("存储维护") {
                HStack {
                    HStack(spacing: 4) {
                        Text("当前已存储")
                        Text("\(model.totalClipboardCount)")
                            .monospacedDigit()
                            .contentTransition(
                                reduceMotion || model.isSnapshotMode
                                    ? .opacity
                                    : .numericText(value: Double(model.totalClipboardCount))
                            )
                        Text("条记录")
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                        value: model.totalClipboardCount
                    )

                    Spacer()

                    Button("清空未固定历史", role: .destructive) {
                        model.clearUnpinnedClipboard()
                    }
                    .capiSystemButton(
                        prominent: false,
                        tintKind: .destructive,
                        isSnapshotMode: model.isSnapshotMode
                    )
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tab 4: 效率扩展（Quicklinks / Snippets / Scripts / Raycast 导入）

    private var extensionsTab: some View {
        Form {
            windowSnapShortcutsSection

            Section("Raycast 一键导入") {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("导入 Raycast Quicklinks / Snippets JSON")
                            .font(.system(size: 13, weight: .medium))
                        Text("自动识别 Raycast 导出的 Snippets/Quicklinks 数组与组合包并按触发词去重")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    settingsActionButton(title: "选择 Raycast 导出 JSON…", prominent: true) {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.json]
                        panel.allowsMultipleSelection = false
                        panel.canChooseDirectories = false
                        panel.message = "选择从 Raycast 导出的 Quicklinks 或 Snippets JSON 文件"
                        if panel.runModal() == .OK, let url = panel.url {
                            _ = model.importRaycastProductivityJSON(from: url)
                        }
                    }
                }

                if let msg = model.lastProductivityImportMessage {
                    Text(msg)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .top))
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.lastProductivityImportMessage
            )

            Section("快捷链接（Quicklinks · \(model.quicklinks.count)）") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("标题，如 Google 搜索", text: $newQuicklinkTitle)
                            .textFieldStyle(.roundedBorder)
                        TextField("触发词，如 g", text: $newQuicklinkKeyword)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                    }
                    HStack(spacing: 8) {
                        TextField("URL 模板（支持 {query} 与 {clipboard}）", text: $newQuicklinkURL)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                        settingsActionButton(
                            title: "添加",
                            prominent: true,
                            disabled: newQuicklinkTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || newQuicklinkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            model.addQuicklink(
                                title: newQuicklinkTitle,
                                keyword: newQuicklinkKeyword,
                                urlTemplate: newQuicklinkURL
                            )
                            newQuicklinkTitle = ""
                            newQuicklinkKeyword = ""
                            newQuicklinkURL = ""
                        }
                    }
                }

                if model.quicklinks.isEmpty {
                    Text("暂无快捷链接")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.quicklinks) { item in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                    if let kw = item.keywords.first, !kw.isEmpty {
                                        extensionTagPill(kw, monospace: true)
                                    }
                                }
                                Text(item.urlTemplate)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                model.deleteQuicklink(id: item.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(palette.danger)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除快捷链接 \(item.title)")
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.quicklinks.map(\.id)
            )

            Section("文本片段（Snippets · \(model.snippets.count)）") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("标题，如 日报模板", text: $newSnippetTitle)
                            .textFieldStyle(.roundedBorder)
                        TextField("触发词，如 ;rb", text: $newSnippetKeyword)
                            .font(.system(size: 12, design: .monospaced))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                    }
                    HStack(spacing: 8) {
                        TextField("展开内容（支持 {date} / {time} / {clipboard} / {uuid}）", text: $newSnippetContent)
                            .textFieldStyle(.roundedBorder)
                        settingsActionButton(
                            title: "添加",
                            prominent: true,
                            disabled: newSnippetTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || newSnippetContent.isEmpty
                        ) {
                            model.addSnippet(
                                title: newSnippetTitle,
                                keyword: newSnippetKeyword,
                                content: newSnippetContent
                            )
                            newSnippetTitle = ""
                            newSnippetKeyword = ""
                            newSnippetContent = ""
                        }
                    }
                }

                if model.snippets.isEmpty {
                    Text("暂无文本片段")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.snippets) { snippet in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(snippet.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                    if !snippet.keyword.isEmpty {
                                        extensionTagPill(snippet.keyword, monospace: true)
                                    }
                                }
                                Text(snippet.content.replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                model.deleteSnippet(id: snippet.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(palette.danger)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("移除文本片段 \(snippet.title)")
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.snippets.map(\.id)
            )

            Section("脚本命令（~/.kooro/scripts · 兼容 @raycast 注释头）") {
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Text("已发现")
                        Text("\(model.scriptCommands.count)")
                            .monospacedDigit()
                            .contentTransition(
                                reduceMotion || model.isSnapshotMode
                                    ? .opacity
                                    : .numericText(value: Double(model.scriptCommands.count))
                            )
                        Text("条脚本命令")
                    }
                    .font(.system(size: 12.5, weight: .medium))

                    Spacer()
                    settingsActionButton(title: "打开脚本目录") {
                        model.openScriptsDirectoryInFinder()
                    }
                    settingsActionButton(title: "重新扫描") {
                        model.reloadProductivityData()
                        model.showTransientStatus("已重新扫描 \(model.scriptCommands.count) 条脚本")
                    }
                    settingsActionButton(title: "生成示例脚本", prominent: true) {
                        model.createSampleScriptCommand()
                    }
                }

                if model.scriptCommands.isEmpty {
                    Text("将带有 `# @raycast.schemaVersion 1` 与 `# @raycast.title ...` 的 .sh/.py/.swift 脚本放入 ~/.kooro/scripts 即可在启动器检索执行。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.scriptCommands) { command in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(command.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                    extensionTagPill(command.mode.rawValue, monospace: true)
                                }
                                Text(command.description ?? command.fileURL.lastPathComponent)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button("运行") {
                                model.executeScriptCommand(command)
                            }
                            .capiSystemButton(isSnapshotMode: model.isSnapshotMode)
                        }
                        .transition(.opacity)
                    }
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.scriptCommands.map(\.id)
            )

            Section("内建效率指令速查") {
                quickRefRow(title: "计算 / 换算 / 时间戳 / 日期", syntax: "20% of 350 · 1 gb to mb · 0xff to dec · now in tokyo · today + 14d")
                quickRefRow(title: "本地文件检索与 QuickLook", syntax: "'关键词 / f 关键词 / 文件 关键词 · 选中后按 ⌘Y 或 ⌥Space 预览")
                quickRefRow(title: "窗口分屏管理（20 项预设）", syntax: "窗口管理 / 分屏 (fp) · 左/右半屏连续触发循环 1/2→2/3→1/3 · 左/中/右 1/3 · 左/右 2/3 · 几乎最大化 · 居中 · 上/下一显示器 · 恢复")
            }
        }
        .formStyle(.grouped)
    }

    private static let configurableWindowSnapActions: [(action: WindowSnapAction, subtitle: String)] = [
        (.leftHalf, "连续触发循环 1/2 → 2/3 → 1/3"),
        (.rightHalf, "连续触发循环 1/2 → 2/3 → 1/3"),
        (.topHalf, "贴靠屏幕上半部分"),
        (.bottomHalf, "贴靠屏幕下半部分"),
        (.maximize, "铺满当前屏幕可用区域"),
        (.almostMaximize, "缩放至 90% 并居中"),
        (.center, "保持当前尺寸并移至屏幕中央"),
        (.center70, "缩放至 70% 并居中"),
        (.leftThird, "左侧三分之一（1/3）"),
        (.centerThird, "中间三分之一（1/3）"),
        (.rightThird, "右侧三分之一（1/3）"),
        (.leftTwoThirds, "左侧三分之二（2/3）"),
        (.rightTwoThirds, "右侧三分之二（2/3）"),
        (.nextDisplay, "移至下一个显示器"),
        (.previousDisplay, "移至上一个显示器"),
        (.restorePrevious, "还原调整前的窗口尺寸")
    ]

    private var windowSnapShortcutsSection: some View {
        Section("窗口分屏与快捷键") {
            VStack(alignment: .leading, spacing: 8) {
                Text("绑定全局快捷键后，无需呼出启动器即可随时贴靠前台应用窗口；需在「通用与快捷键」开启辅助功能权限。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    settingsActionButton(
                        title: "套用经典分屏快捷键（⌃⌥ 方向键 / D·E·F·G·T）",
                        prominent: true
                    ) {
                        model.updatePreferences { prefs in
                            prefs.applyClassicWindowSnapPreset()
                        }
                    }

                    settingsActionButton(
                        title: "清空分屏快捷键",
                        disabled: model.preferences.windowSnapHotkeys.isEmpty
                    ) {
                        model.updatePreferences { prefs in
                            prefs.clearWindowSnapHotkeys()
                        }
                    }
                }
            }

            ForEach(Self.configurableWindowSnapActions, id: \.action) { entry in
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: entry.action.symbolName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, alignment: .center)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.action.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                        Text(entry.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    ShortcutRecorderView(
                        title: entry.action.displayName,
                        binding: Binding(
                            get: { model.preferences.windowSnapHotkey(for: entry.action) },
                            set: { newBinding in
                                model.updatePreferences { prefs in
                                    prefs.setWindowSnapHotkey(newBinding, for: entry.action)
                                }
                            }
                        ),
                        palette: palette,
                        isSnapshotMode: model.isSnapshotMode,
                        onRecordingStateChanged: onRecordingHotkey
                    )
                }
            }
        }
    }

    private func extensionTagPill(_ text: String, monospace: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: monospace ? .monospaced : .default))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
            }
            .overlay {
                if increaseContrast {
                    Capsule(style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                }
            }
    }

    private func quickRefRow(title: String, syntax: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
            Text(syntax)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}
