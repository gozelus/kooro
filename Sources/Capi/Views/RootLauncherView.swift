import AppKit
import CapiCore
import SwiftUI

/// Progressive Root Launcher (`560pt` wide, dynamic height up to `440pt`) centered around the
/// 3D Titanium Silver Mascot Search Well, smoothly revealing only what the current task needs:
/// - Empty idle: Search Well + compact background Agent tray + keyboard app/command list
/// - App filtering: matching apps with highlighted characters & Pinyin proofs
/// - Natural-language query: Search Well expands Row 2 (`后台` / `快答`, Engine/Model, Effort) & collapses tray
/// - Active inspection: `.running`, `.fast`, `.recall`, or `.meeting` stage views inside the same glass surface
struct RootLauncherView: View {
    @Bindable var model: CapiAppModel
    let palette: FlexokiPalette
    let surface: LauncherSurfacePalette

    @State private var hoverTracker = ScrollHoverTracker()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private enum IdleContentKind: Equatable {
        case tray
        case fileSearch
        case emptyMatch
        case none
    }

    private var idleContentKind: IdleContentKind {
        if !model.visibleLauncherTrayItems.isEmpty {
            return .tray
        }
        if model.isFileSearchMode {
            return .fileSearch
        }
        if !model.launcherQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !model.isAgentComposeIntent
        {
            return .emptyMatch
        }
        return .none
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        VStack(spacing: 0) {
            LauncherSearchWellView(model: model, palette: palette, surface: resolvedSurface)

            Group {
                if let payload = model.quickNotePayload {
                    quickNoteCard(
                        payload: payload,
                        isGuardrail: model.quickNoteTargetsGuardrail,
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    )
                    .padding(.top, 6.z(z))
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: LauncherStageHeightKey.self, value: proxy.size.height / max(0.5, z))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                } else {
                    Group {
                        switch model.launcherStageMode {
                        case .idle:
                            ZStack(alignment: .topLeading) {
                                if idleContentKind != .none {
                                    idleTrayView(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                                        .padding(.top, 6.z(z))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .opacity(idleContentKind == .tray ? 1.0 : 0.0)
                                        .allowsHitTesting(idleContentKind == .tray)
                                }

                                if idleContentKind == .fileSearch {
                                    fileSearchStatusView(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                                        .padding(.top, 6.z(z))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                } else if idleContentKind == .emptyMatch {
                                    emptyAppMatchView(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                                        .padding(.top, 6.z(z))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                }
                            }
                        case .running(let workerID):
                            measuredDetailStage {
                                LauncherRunningStageView(model: model, workerID: workerID, surface: resolvedSurface)
                            }
                        case .fast:
                            measuredDetailStage {
                                LauncherFastStageView(model: model, surface: resolvedSurface)
                            }
                        case .recall(let entryID):
                            measuredDetailStage {
                                LauncherRecallStageView(model: model, entryID: entryID, surface: resolvedSurface)
                            }
                        case .meeting:
                            measuredDetailStage {
                                LauncherMeetingStageView(model: model, surface: resolvedSurface)
                            }
                        }
                    }
                    .id(model.launcherStageMode)
                    .transition(CapiMotion.stageTransition(reduceMotion: reduceMotion))
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.launcherStageMode
            )
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.quickNotePayload != nil
            )
        }
        .padding(.vertical, 8.z(z))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(LauncherStageHeightKey.self) { height in
            model.updateMeasuredStageHeight(height)
        }
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let location):
                let now = ProcessInfo.processInfo.systemUptime
                if now >= hoverTracker.scrollHoverSuppressedUntil,
                   let prev = hoverTracker.lastPointerLocation,
                   hypot(location.x - prev.x, location.y - prev.y) > 2.0.z(z)
                {
                    hoverTracker.pointerMovedRecently = true
                }
                hoverTracker.lastPointerLocation = location
                model.mascot.updatePointerLocation(
                    location,
                    in: CGSize(width: model.desiredPanelWidth.z(z), height: model.desiredPanelHeight.z(z))
                )
            case .ended:
                hoverTracker.lastPointerLocation = nil
                hoverTracker.pointerMovedRecently = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSView.boundsDidChangeNotification)) { notif in
            if let clip = notif.object as? NSClipView, clip.enclosingScrollView != nil {
                let key = ObjectIdentifier(clip)
                let origin = clip.bounds.origin
                let prev = hoverTracker.lastClipOrigins[key]
                hoverTracker.lastClipOrigins[key] = origin
                if let prev, hypot(origin.x - prev.x, origin.y - prev.y) > 0.5 {
                    hoverTracker.pointerMovedRecently = false
                    hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScrollView.willStartLiveScrollNotification)) { _ in
            hoverTracker.pointerMovedRecently = false
            hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didLiveScrollNotification)) { _ in
            hoverTracker.pointerMovedRecently = false
            hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
        }
        .onChange(of: model.keyboardSelectionGeneration) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
        .onChange(of: model.searchFocusTrigger) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
        .onChange(of: model.launcherQuery) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
        .onChange(of: model.launcherStageMode) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
    }

    @ViewBuilder
    private func measuredDetailStage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: LauncherStageHeightKey.self, value: proxy.size.height / max(0.5, z))
                }
            }
            .padding(.top, 6.z(z))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Idle Unified Tray

    private func idleTrayView(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let items = model.visibleLauncherTrayItems
        let firstAppIndex = items.firstIndex(where: { !$0.isAgentGroup })
        let hasAgentGroup = items.contains(where: \.isAgentGroup)

        return ScrollViewReader { proxy in
            Group {
                if model.isSnapshotMode {
                    SnapshotSafeScrollView(isSnapshotMode: true, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            trayRows(
                                Array(items.prefix(12)),
                                firstAppIndex: firstAppIndex,
                                hasAgentGroup: hasAgentGroup,
                                resolvedSurface: resolvedSurface,
                                increaseContrast: increaseContrast
                            )
                        }
                        .padding(.horizontal, 8.z(z))
                        .padding(.bottom, 6.z(z))
                    }
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            trayRows(
                                items,
                                firstAppIndex: firstAppIndex,
                                hasAgentGroup: hasAgentGroup,
                                resolvedSurface: resolvedSurface,
                                increaseContrast: increaseContrast
                            )
                        }
                        .padding(.horizontal, 8.z(z))
                        .padding(.bottom, 6.z(z))
                    }
                }
            }
            .onChange(of: model.keyboardSelectionGeneration) { _, _ in
                let currentItems = model.visibleLauncherTrayItems
                if currentItems.indices.contains(model.selectedLauncherIndex) {
                    let targetID = currentItems[model.selectedLauncherIndex].id
                    withAnimation(
                        CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode)
                    ) {
                        proxy.scrollTo(targetID, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func trayRows(
        _ items: [LauncherTrayItem],
        firstAppIndex: Int?,
        hasAgentGroup: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, trayItem in
            if hasAgentGroup && index == firstAppIndex {
                Rectangle()
                    .fill(increaseContrast ? resolvedSurface.hairlineHC : resolvedSurface.hairline)
                    .frame(height: 1)
                    .padding(.horizontal, 10.z(z))
                    .padding(.vertical, 4.z(z))
            }

            let isSelected = index == model.selectedLauncherIndex
            let shortcutDigit: Int? = {
                guard !trayItem.isAgentGroup, let firstApp = firstAppIndex else { return nil }
                let appOffset = index - firstApp
                return (appOffset >= 0 && appOffset < 9) ? (appOffset + 1) : nil
            }()

            Button {
                model.selectedLauncherIndex = index
                model.activateTrayItem(trayItem)
            } label: {
                LauncherTrayRowView(
                    trayItem: trayItem,
                    shortcutDigit: shortcutDigit,
                    clipboardShortcutLabel: model.preferences.clipboardHotkey.compactLabel,
                    windowSnapHotkeys: model.preferences.windowSnapHotkeys,
                    isSelected: isSelected,
                    isSnapshotMode: model.isSnapshotMode,
                    reduceMotion: reduceMotion,
                    increaseContrast: increaseContrast,
                    isMeetingRecording: model.isMeetingRecording,
                    isFinalizingMeeting: model.isFinalizingMeeting,
                    meetingElapsedSeconds: model.currentMeetingElapsedSeconds,
                    onStopMeeting: {
                        model.launcherQuery = ""
                        model.launcherStageMode = .meeting
                        model.toggleMeetingRecording()
                    },
                    palette: palette,
                    surface: resolvedSurface
                )
            }
            .buttonStyle(
                LauncherRowButtonStyle(
                    reduceMotion: reduceMotion,
                    isSnapshotMode: model.isSnapshotMode
                )
            )
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .capiKeyboardBinding("↑/↓ · ↵")
            .id(trayItem.id)
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active = phase,
                   model.launcherStageMode == .idle,
                   ProcessInfo.processInfo.systemUptime >= hoverTracker.scrollHoverSuppressedUntil,
                   hoverTracker.pointerMovedRecently,
                   model.selectedLauncherIndex != index
                {
                    model.selectedLauncherIndex = index
                }
            }
            .contextMenu {
                contextMenuButtons(for: trayItem)
            }
        }
    }

    @ViewBuilder
    private func contextMenuButtons(for trayItem: LauncherTrayItem) -> some View {
        switch trayItem {
        case .app(let ranked):
            contextMenuButtons(for: ranked.item)
        case .calculator:
            Button("复制计算结果") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
            Button("粘贴计算结果") {
                model.activateTrayItem(trayItem, commandModifier: true)
            }
        case .fileHit(let hit):
            Button("打开文件") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
            Button("快速预览 (⌘Y)") {
                QuickLookPreviewController.shared.togglePreview(for: hit.url)
            }
            Button("在访达中显示") {
                model.activateTrayItem(trayItem, commandModifier: true)
            }
            Button("复制路径") {
                PasteService.copyText(hit.url.path, monitor: model.clipboardMonitor)
                model.showTransientStatus("已复制文件路径")
            }
        case .windowSnap:
            Button("执行窗口布局") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
        case .quicklink:
            Button("打开快捷链接") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
            Button("复制链接") {
                model.activateTrayItem(trayItem, commandModifier: true)
            }
        case .snippet:
            Button("粘贴片段") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
            Button("复制展开内容") {
                model.activateTrayItem(trayItem, commandModifier: true)
            }
        case .scriptCommand(let ranked):
            Button("运行脚本") {
                model.activateTrayItem(trayItem, commandModifier: false)
            }
            Button("在访达中显示") {
                model.activateTrayItem(trayItem, commandModifier: true)
            }
            Button("复制脚本路径") {
                PasteService.copyText(ranked.command.fileURL.path, monitor: model.clipboardMonitor)
                model.showTransientStatus("已复制脚本路径")
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func contextMenuButtons(for item: LauncherItem) -> some View {
        Button("打开") {
            model.activateLauncherItem(item)
        }
        if !item.isBuiltIn {
            Button("在访达中显示") {
                model.revealLauncherItem(item)
            }
            Button("复制路径") {
                model.copyLauncherItemPath(item)
            }
            if item.isRunning {
                Divider()
                Button("退出应用", role: .destructive) {
                    model.quitLauncherItem(item, force: false)
                }
                Button("强制退出", role: .destructive) {
                    model.quitLauncherItem(item, force: true)
                }
            }
        }
    }

    private func fileSearchStatusView(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let hasQuery = FileSearchTrigger.extractFileQuery(from: model.launcherQuery) != nil
        let title: String = {
            if model.isSearchingFiles { return "正在检索本地文件…" }
            if !hasQuery { return "输入关键词检索本地文件与目录" }
            return "未找到匹配的本地文件"
        }()
        let subtitle: String = {
            if model.isSearchingFiles { return "通过 Spotlight 与常用文稿目录并行匹配中" }
            if !hasQuery { return "支持中文/拼音缩写 · 选中后按 ⌘Y 预览，按 ↵ 打开" }
            return "可尝试更换文件名或拼音缩写，或按 Esc 清除"
        }()

        return HStack(spacing: 11.z(z)) {
            ZStack {
                RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                    .fill(resolvedSurface.pillBg)
                    .overlay {
                        if increaseContrast {
                            RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                                .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                        }
                    }
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 11.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink2)
                    .accessibilityHidden(true)
            }
            .frame(width: 24.z(z), height: 24.z(z))

            VStack(alignment: .leading, spacing: 1.z(z)) {
                Text(title)
                    .font(.system(size: 13.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(resolvedSurface.ink2)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            Text("文件")
                .font(.system(size: 10.5.z(z), weight: .medium))
                .foregroundStyle(resolvedSurface.ink2)
                .padding(.horizontal, 8.z(z))
                .frame(height: 20.z(z))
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
        .padding(.horizontal, 11.z(z))
        .frame(height: 46.z(z))
        .background {
            concentricInnerFill(resolvedSurface.cardBg, zoom: z)
        }
        .overlay {
            if increaseContrast {
                concentricInnerStroke(resolvedSurface.cardBorderHC, zoom: z)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.bottom, 6.z(z))
    }

    private func emptyAppMatchView(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        Button {
            model.promoteCurrentQueryToAgentCompose()
        } label: {
            HStack(spacing: 11.z(z)) {
                ZStack {
                    RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                        .fill(resolvedSurface.pillBg)
                        .overlay {
                            if increaseContrast {
                                RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                            }
                        }
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.z(z), weight: .medium))
                        .foregroundStyle(resolvedSurface.ink2)
                        .accessibilityHidden(true)
                }
                .frame(width: 24.z(z), height: 24.z(z))

                VStack(alignment: .leading, spacing: 1.z(z)) {
                    Text("未找到匹配应用")
                        .font(.system(size: 13.z(z), weight: .medium))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(1)

                    Text("继续输入问题，或按 Return / ? 向 Kooro 提问")
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(resolvedSurface.ink2)
                        .lineLimit(1)
                }
                .layoutPriority(1)

                Spacer(minLength: 8.z(z))

                Text("提问")
                    .font(.system(size: 11.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink)
                    .padding(.horizontal, 9.z(z))
                    .frame(height: 22.z(z))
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
            .padding(.horizontal, 11.z(z))
            .frame(height: 46.z(z))
            .contentShape(Rectangle())
        }
        .buttonStyle(
            LauncherCardButtonStyle(
                surface: resolvedSurface,
                reduceMotion: reduceMotion,
                isSnapshotMode: model.isSnapshotMode,
                increaseContrast: increaseContrast
            )
        )
        .capiKeyboardBinding("↵")
        .padding(.horizontal, 8.z(z))
        .padding(.bottom, 6.z(z))
    }

    // MARK: - Touchpoint A: Quick Memory Card (`记住：...`)

    private func quickNoteCard(
        payload: String,
        isGuardrail: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        Button {
            model.executeQuickNoteCommand()
        } label: {
            HStack(spacing: 10.z(z)) {
                ZStack {
                    RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                        .fill(resolvedSurface.pillBg)
                        .overlay {
                            if increaseContrast {
                                RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                                    .strokeBorder(resolvedSurface.pillBorderHC, lineWidth: 1)
                            }
                        }
                    Image(systemName: isGuardrail ? "shield.fill" : "bookmark.fill")
                        .font(.system(size: 12.z(z), weight: .medium))
                        .foregroundStyle(isGuardrail ? resolvedSurface.accentDanger : resolvedSurface.accentSky)
                        .accessibilityHidden(true)
                }
                .frame(width: 24.z(z), height: 24.z(z))

                VStack(alignment: .leading, spacing: 2.z(z)) {
                    Text(isGuardrail ? "写入常驻红线（GUARDRAILS.md）" : "归档至永久事实记忆（facts/）")
                        .font(.system(size: 13.z(z), weight: .medium))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(1)

                    Text(payload)
                        .font(.system(size: 11.5.z(z), weight: .regular))
                        .foregroundStyle(resolvedSurface.ink2)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                .layoutPriority(1)

                Spacer(minLength: 8.z(z))

                KeycapBadge(text: "↵", palette: palette, surface: resolvedSurface, emphasized: true)
            }
            .padding(.horizontal, 11.z(z))
            .padding(.vertical, 10.z(z))
            .contentShape(Rectangle())
        }
        .buttonStyle(
            LauncherCardButtonStyle(
                surface: resolvedSurface,
                reduceMotion: reduceMotion,
                isSnapshotMode: model.isSnapshotMode,
                increaseContrast: increaseContrast
            )
        )
        .capiKeyboardBinding("↵")
        .padding(.horizontal, 8.z(z))
        .padding(.bottom, 6.z(z))
    }
}

// MARK: - Concentric Inner Shape Helpers (`CapiRadius.inner` = 14pt, macOS 26 ConcentricRectangle)

@ViewBuilder
private func concentricInnerFill(_ fill: Color, zoom z: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
        ConcentricRectangle(
            corners: .concentric(minimum: .fixed(CapiRadius.minConcentric.z(z))),
            isUniform: true
        )
        .fill(fill)
    } else {
        RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
            .fill(fill)
    }
    #else
    RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
        .fill(fill)
    #endif
}

@ViewBuilder
private func concentricInnerStroke(_ stroke: Color, zoom z: CGFloat) -> some View {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
        ConcentricRectangle(
            corners: .concentric(minimum: .fixed(CapiRadius.minConcentric.z(z))),
            isUniform: true
        )
        .stroke(stroke, lineWidth: 1)
        .padding(0.5)
    } else {
        RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
            .strokeBorder(stroke, lineWidth: 1)
    }
    #else
    RoundedRectangle(cornerRadius: CapiRadius.inner.z(z), style: .continuous)
        .strokeBorder(stroke, lineWidth: 1)
    #endif
}

// MARK: - Interactive Row & Card Button Styles

private struct LauncherRowButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    let isSnapshotMode: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion && !isSnapshotMode ? 0.985 : 1.0)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: configuration.isPressed
            )
    }
}

private struct LauncherCardButtonStyle: ButtonStyle {
    let surface: LauncherSurfacePalette
    let reduceMotion: Bool
    let isSnapshotMode: Bool
    let increaseContrast: Bool

    func makeBody(configuration: Configuration) -> some View {
        LauncherCardButtonBody(
            configuration: configuration,
            surface: surface,
            reduceMotion: reduceMotion,
            isSnapshotMode: isSnapshotMode,
            increaseContrast: increaseContrast
        )
    }
}

private struct LauncherCardButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let surface: LauncherSurfacePalette
    let reduceMotion: Bool
    let isSnapshotMode: Bool
    let increaseContrast: Bool

    @State private var isHovering = false
    @Environment(\.capiZoom) private var z

    var body: some View {
        configuration.label
            .background {
                concentricInnerFill(
                    isHovering
                        ? (increaseContrast ? surface.hoverBgHC : surface.hoverBg)
                        : surface.cardBg,
                    zoom: z
                )
            }
            .overlay {
                if increaseContrast {
                    concentricInnerStroke(surface.cardBorderHC, zoom: z)
                        .allowsHitTesting(false)
                }
            }
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .scaleEffect(configuration.isPressed && !reduceMotion && !isSnapshotMode ? 0.985 : 1.0)
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: configuration.isPressed
            )
            .animation(
                CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: isHovering
            )
            .onHover { hovering in
                isHovering = hovering
            }
    }
}

/// Unified tray row rendering Agent Status rows (`46pt`) and App/Command rows (`36pt`)
/// aligned directly along the left mascot spine (`padding(.horizontal, 11)`).
private struct LauncherTrayRowView: View {
    let trayItem: LauncherTrayItem
    let shortcutDigit: Int?
    let clipboardShortcutLabel: String
    let windowSnapHotkeys: [String: HotkeyBinding]
    let isSelected: Bool
    let isSnapshotMode: Bool
    let reduceMotion: Bool
    let increaseContrast: Bool
    let isMeetingRecording: Bool
    let isFinalizingMeeting: Bool
    let meetingElapsedSeconds: Int
    let onStopMeeting: () -> Void
    let palette: FlexokiPalette
    let surface: LauncherSurfacePalette
    @Environment(\.capiZoom) private var z

    var body: some View {
        let _ = LauncherScrollTelemetry.recordRowBodyEvaluation()
        Group {
            switch trayItem {
            case .liveMeeting(let isFinalizing, let title, let subtitle, let elapsedLabel, let hasWarning):
                liveMeetingRow(
                    isFinalizing: isFinalizing,
                    title: title,
                    subtitle: subtitle,
                    elapsedLabel: elapsedLabel,
                    hasWarning: hasWarning
                )

            case .updateReady(_, let title, let subtitle):
                agentRow(
                    title: title,
                    subtitle: subtitle,
                    pill: "重启更新"
                ) {
                    symbolCircle(systemName: "arrow.clockwise", bg: surface.accentGreen, fg: surface.onAccentFg)
                }

            case .updateAvailable(_, let title, let subtitle):
                agentRow(
                    title: title,
                    subtitle: subtitle,
                    pill: "更新"
                ) {
                    symbolCircle(systemName: "arrow.down", bg: surface.accentSky, fg: surface.onAccentFg)
                }

            case .recallEntry(_, let title, let subtitle):
                agentRow(
                    title: title,
                    subtitle: subtitle,
                    pill: "查看"
                ) {
                    symbolStatusIcon(
                        systemName: "checkmark.circle.fill",
                        tint: surface.accentGreen
                    )
                }

            case .runningWorker(_, let title, let subtitle):
                agentRow(
                    title: title,
                    subtitle: subtitle,
                    pill: "详情"
                ) {
                    runningSpinnerCircle
                }

            case .approvalEntry(_, let title, let subtitle):
                agentRow(
                    title: title,
                    subtitle: subtitle,
                    pill: "确认"
                ) {
                    symbolStatusIcon(
                        systemName: "exclamationmark.circle.fill",
                        tint: surface.accentAmber
                    )
                }

            case .calculator(let calc):
                calculatorRow(calc)

            case .quicklink(let match):
                quicklinkRow(match)

            case .snippet(let ranked):
                snippetRow(ranked)

            case .windowSnap(let ranked):
                windowSnapRow(ranked)

            case .scriptCommand(let ranked):
                scriptCommandRow(ranked)

            case .fileHit(let hit):
                fileHitRow(hit)

            case .app(let ranked):
                appRow(ranked)
            }
        }
        .padding(.horizontal, 11.z(z)) // spine
        .frame(height: (trayItem.isTallRow ? 46 : 36).z(z))
        .background {
            if isSelected {
                selectionPillBackground
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var selectionPillBackground: some View {
        concentricInnerFill(surface.selectedFill, zoom: z)
            .overlay {
                if increaseContrast {
                    concentricInnerStroke(surface.selectedRowStroke, zoom: z)
                        .allowsHitTesting(false)
                }
            }
    }

    private func liveMeetingRow(
        isFinalizing: Bool,
        title: String,
        subtitle: String,
        elapsedLabel: String,
        hasWarning: Bool
    ) -> some View {
        let formattedElapsed = CockpitDurationFormatter.format(seconds: meetingElapsedSeconds)

        return HStack(spacing: 11.z(z)) {
            Group {
                if isFinalizing {
                    Image(systemName: "waveform")
                        .font(.system(size: 13.z(z), weight: .semibold))
                        .foregroundStyle(surface.accentSky)
                        .symbolEffect(
                            .variableColor.iterative,
                            options: .repeating,
                            isActive: !reduceMotion && !isSnapshotMode
                        )
                        .frame(width: 24.z(z), height: 24.z(z))
                } else if hasWarning {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 18.z(z), weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(surface.accentAmber)
                        .frame(width: 24.z(z), height: 24.z(z))
                } else {
                    Image(systemName: "record.circle.fill")
                        .font(.system(size: 18.z(z), weight: .medium))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(surface.accentDanger)
                        .symbolEffect(
                            .pulse,
                            options: .repeating,
                            isActive: isMeetingRecording && !reduceMotion && !isSnapshotMode
                        )
                        .frame(width: 24.z(z), height: 24.z(z))
                }
            }
            .contentTransition(.symbolEffect(.replace))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1.z(z)) {
                HStack(spacing: 6.z(z)) {
                    Text(title)
                        .font(.system(size: 13.z(z), weight: .semibold))
                        .foregroundStyle(surface.ink)
                        .lineLimit(1)

                    HStack(spacing: 3.z(z)) {
                        if !isFinalizing && isMeetingRecording && !hasWarning {
                            Text("REC")
                                .font(.system(size: 9.5.z(z), weight: .semibold, design: .monospaced))
                            Text(formattedElapsed)
                                .font(.system(size: 10.z(z), weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .contentTransition(
                                    reduceMotion || isSnapshotMode
                                        ? .opacity
                                        : .numericText(countsDown: false)
                                )
                                .animation(
                                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                                    value: meetingElapsedSeconds
                                )
                        } else {
                            Text(elapsedLabel)
                                .font(.system(size: 10.z(z), weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(hasWarning ? surface.accentAmber : surface.ink2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 17.z(z))
                    .background {
                        Capsule()
                            .fill(surface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                        }
                    }
                }

                Text(subtitle)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(hasWarning ? surface.accentAmber : surface.ink2)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if !isFinalizing {
                HStack(spacing: 6.z(z)) {
                    if isMeetingRecording {
                        Button("结束", role: .destructive) {
                            onStopMeeting()
                        }
                        .capiGlassPillButton(
                            prominent: true,
                            shape: .capsule,
                            tintKind: .destructive,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: isSnapshotMode
                        )
                        .capiKeyboardBinding("⌘.")
                    }

                    Text("详情")
                        .font(.system(size: 11.z(z), weight: .medium))
                        .foregroundStyle(surface.ink)
                        .padding(.horizontal, 9.z(z))
                        .frame(height: 22.z(z))
                        .background {
                            Capsule()
                                .fill(surface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Capsule()
                                    .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                            }
                        }
                }
            }
        }
    }

    private func agentRow<Leading: View>(
        title: String,
        subtitle: String,
        pill: String,
        @ViewBuilder leading: () -> Leading
    ) -> some View {
        HStack(spacing: 11.z(z)) {
            leading()

            VStack(alignment: .leading, spacing: 1.z(z)) {
                Text(title)
                    .font(.system(size: 13.z(z), weight: .medium))
                    .foregroundStyle(surface.ink)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(surface.ink2)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            Text(pill)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(surface.ink)
                .padding(.horizontal, 9.z(z))
                .frame(height: 22.z(z))
                .background {
                    Capsule()
                        .fill(surface.pillBg)
                }
                .overlay {
                    if increaseContrast {
                        Capsule()
                            .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                    }
                }
        }
    }

    @ViewBuilder
    private func appRow(_ ranked: RankedLauncherItem) -> some View {
        let isToggleMeetingRecording = ranked.item.builtInCommand == .toggleMeeting && isMeetingRecording
        let displayTitle: String = {
            if ranked.item.builtInCommand == .toggleMeeting {
                if isMeetingRecording {
                    return "结束会议录音"
                }
                if isFinalizingMeeting {
                    return "正在整理会议纪要…"
                }
                return "开始会议录音"
            }
            return ranked.item.displayName
        }()

        HStack(spacing: 11.z(z)) {
            appLeadingIcon(for: ranked.item)

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: displayTitle,
                    matchedOffsets: ranked.match?.matchedCharacterOffsets ?? IndexSet(),
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                if isToggleMeetingRecording {
                    Text(CockpitDurationFormatter.format(seconds: meetingElapsedSeconds))
                        .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(surface.ink2)
                        .contentTransition(
                            reduceMotion || isSnapshotMode
                                ? .opacity
                                : .numericText(countsDown: false)
                        )
                        .animation(
                            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                            value: meetingElapsedSeconds
                        )
                }

                if let proof = ranked.match?.pinyinProof, !proof.isEmpty {
                    pinyinProofBadge(proof)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if let badgeText = trailingShortcutLabel(for: ranked.item) {
                KeycapBadge(text: badgeText, palette: palette, surface: surface)
            }
        }
    }

    private func calculatorRow(_ calc: CalculatorResult) -> some View {
        let iconSize = 24.z(z).rounded()
        return HStack(spacing: 11.z(z)) {
            if let calcIcon = AppIconCache.shared.iconForSystemApp(bundlePath: "/System/Applications/Calculator.app") {
                Image(nsImage: calcIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
            } else {
                symbolSquareBadge(
                    systemName: "equal",
                    tint: surface.ink2,
                    fill: surface.pillBg
                )
            }

            VStack(alignment: .leading, spacing: 1.z(z)) {
                HStack(spacing: 6.z(z)) {
                    Text(calc.normalizedExpression)
                        .font(.system(size: 12.5.z(z), weight: .medium))
                        .foregroundStyle(surface.ink)
                        .lineLimit(1)

                    Text(calc.categoryBadge)
                        .font(.system(size: 10.z(z), weight: .semibold))
                        .foregroundStyle(surface.ink2)
                        .padding(.horizontal, 6.z(z))
                        .frame(height: 17.z(z))
                        .background {
                            Capsule()
                                .fill(surface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Capsule()
                                    .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                            }
                        }
                }

                Text(calc.subtitle)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(surface.ink2)
                    .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            Text(calc.formattedValue)
                .font(.system(size: 15.z(z), weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(surface.ink)
                .lineLimit(1)

            Text("↵ 复制")
                .font(.system(size: 10.5.z(z), weight: .medium))
                .foregroundStyle(surface.ink)
                .padding(.horizontal, 8.z(z))
                .frame(height: 21.z(z))
                .background {
                    Capsule()
                        .fill(surface.pillBg)
                }
                .overlay {
                    if increaseContrast {
                        Capsule()
                            .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                    }
                }
        }
    }

    private func fileHitRow(_ hit: FileSearchHit) -> some View {
        let iconSize = 24.z(z).rounded()
        return HStack(spacing: 11.z(z)) {
            Image(nsImage: AppIconCache.shared.fileIcon(for: hit.url))
                .resizable()
                .interpolation(.high)
                .frame(width: iconSize, height: iconSize)

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: hit.displayName,
                    matchedOffsets: hit.matchedOffsets,
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                Text(hit.abbreviatedParentPath)
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(surface.ink3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if isSelected {
                Text("⌘Y 预览")
                    .font(.system(size: 10.z(z), weight: .medium))
                    .foregroundStyle(surface.ink2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 18.z(z))
                    .background {
                        Capsule()
                            .fill(surface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                        }
                    }
                    .transition(.opacity)
            }

            if let shortcutDigit {
                KeycapBadge(text: "⌘\(shortcutDigit)", palette: palette, surface: surface)
            }
        }
    }

    private func windowSnapRow(_ ranked: RankedWindowSnapItem) -> some View {
        HStack(spacing: 11.z(z)) {
            symbolSquareBadge(
                systemName: ranked.action.symbolName,
                tint: surface.ink2,
                fill: surface.pillBg
            )

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: ranked.action.displayName,
                    matchedOffsets: ranked.match?.matchedCharacterOffsets ?? IndexSet(),
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                if let proof = ranked.match?.pinyinProof, !proof.isEmpty {
                    pinyinProofBadge(proof)
                } else {
                    Text(ranked.action.subtitle)
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(surface.ink3)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if let configured = windowSnapHotkeys[ranked.action.rawValue], !configured.isDisabled {
                KeycapBadge(
                    text: configured.compactLabel,
                    palette: palette,
                    surface: surface,
                    emphasized: true
                )
            }

            if let shortcutDigit {
                KeycapBadge(text: "⌘\(shortcutDigit)", palette: palette, surface: surface)
            }
        }
    }

    private func quicklinkRow(_ match: QuicklinkMatch) -> some View {
        HStack(spacing: 11.z(z)) {
            symbolSquareBadge(
                systemName: match.item.iconSymbol,
                tint: surface.ink2,
                fill: surface.pillBg
            )

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: match.item.title,
                    matchedOffsets: match.searchMatch?.matchedCharacterOffsets ?? IndexSet(),
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                if !match.extractedArgument.isEmpty {
                    Text("→ \(match.extractedArgument)")
                        .font(.system(size: 10.5.z(z), weight: .medium))
                        .foregroundStyle(surface.ink2)
                        .padding(.horizontal, 6.z(z))
                        .frame(height: 17.z(z))
                        .background {
                            Capsule()
                                .fill(surface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Capsule()
                                    .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                            }
                        }
                        .lineLimit(1)
                } else if match.item.requiresQueryArgument {
                    Text("空格输入参数")
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(surface.ink3)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if let kw = match.matchedKeyword ?? match.item.keywords.first, !kw.isEmpty {
                Text(kw)
                    .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                    .foregroundStyle(surface.ink2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 18.z(z))
                    .background {
                        Capsule()
                            .fill(surface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                        }
                    }
            }

            if let shortcutDigit {
                KeycapBadge(text: "⌘\(shortcutDigit)", palette: palette, surface: surface)
            }
        }
    }

    private func snippetRow(_ ranked: RankedSnippetItem) -> some View {
        let compactPreview = ranked.item.content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return HStack(spacing: 11.z(z)) {
            symbolSquareBadge(
                systemName: "text.badge.plus",
                tint: surface.ink2,
                fill: surface.pillBg
            )

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: ranked.item.title,
                    matchedOffsets: ranked.match?.matchedCharacterOffsets ?? IndexSet(),
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                if !compactPreview.isEmpty {
                    Text(compactPreview)
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(surface.ink3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if !ranked.item.keyword.isEmpty {
                Text(ranked.item.keyword)
                    .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                    .foregroundStyle(surface.ink2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 18.z(z))
                    .background {
                        Capsule()
                            .fill(surface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                        }
                    }
            }

            if let shortcutDigit {
                KeycapBadge(text: "⌘\(shortcutDigit)", palette: palette, surface: surface)
            }
        }
    }

    private func scriptCommandRow(_ ranked: RankedScriptCommandItem) -> some View {
        let iconSide = 24.z(z).rounded()
        return HStack(spacing: 11.z(z)) {
            Group {
                if let icon = ranked.command.icon,
                   !icon.isEmpty,
                   icon.count <= 2,
                   let scalar = icon.unicodeScalars.first,
                   scalar.properties.isEmojiPresentation || scalar.value > 0x2000
                {
                    ZStack {
                        RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                            .fill(surface.pillBg)
                            .overlay {
                                if increaseContrast {
                                    RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                                        .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                                }
                            }
                        Text(icon)
                            .font(.system(size: 12.z(z)))
                    }
                    .frame(width: iconSide, height: iconSide)
                } else if let terminalIcon = AppIconCache.shared.iconForSystemApp(bundlePath: "/System/Applications/Utilities/Terminal.app") {
                    Image(nsImage: terminalIcon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: iconSide, height: iconSide)
                } else {
                    symbolSquareBadge(
                        systemName: "terminal",
                        tint: surface.ink2,
                        fill: surface.pillBg
                    )
                }
            }

            HStack(spacing: 7.z(z)) {
                HighlightedTextView(
                    text: ranked.command.title,
                    matchedOffsets: ranked.match?.matchedCharacterOffsets ?? IndexSet(),
                    palette: palette,
                    fontSize: 13,
                    baseColorOverride: surface.ink
                )

                if !ranked.inlineArgument.isEmpty {
                    Text("→ \(ranked.inlineArgument)")
                        .font(.system(size: 10.5.z(z), weight: .medium))
                        .foregroundStyle(surface.ink2)
                        .padding(.horizontal, 6.z(z))
                        .frame(height: 17.z(z))
                        .background {
                            Capsule()
                                .fill(surface.pillBg)
                        }
                        .overlay {
                            if increaseContrast {
                                Capsule()
                                    .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                            }
                        }
                        .lineLimit(1)
                } else if let pkg = ranked.command.packageName, !pkg.isEmpty {
                    Text(pkg)
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(surface.ink3)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8.z(z))

            if !ranked.command.arguments.isEmpty && ranked.inlineArgument.isEmpty {
                Text("需参数")
                    .font(.system(size: 10.z(z), weight: .medium))
                    .foregroundStyle(surface.ink2)
                    .padding(.horizontal, 6.z(z))
                    .frame(height: 18.z(z))
                    .background {
                        Capsule()
                            .fill(surface.pillBg)
                    }
                    .overlay {
                        if increaseContrast {
                            Capsule()
                                .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                        }
                    }
            }

            if let shortcutDigit {
                KeycapBadge(text: "⌘\(shortcutDigit)", palette: palette, surface: surface)
            }
        }
    }

    private func symbolSquareBadge(
        systemName: String,
        tint: Color,
        fill: Color
    ) -> some View {
        let iconSize = 24.z(z).rounded()
        return ZStack {
            RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                .fill(fill)
                .overlay {
                    if increaseContrast {
                        RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                            .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                    }
                }
            Image(systemName: systemName)
                .font(.system(size: 11.5.z(z), weight: .medium))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        }
        .frame(width: iconSize, height: iconSize)
    }

    private func pinyinProofBadge(_ proof: String) -> some View {
        Text(proof)
            .font(.system(size: 10.5.z(z), weight: .medium, design: proof.allSatisfy(\.isASCII) ? .monospaced : .default))
            .foregroundStyle(surface.ink2)
            .padding(.horizontal, 6.z(z))
            .frame(height: 17.z(z))
            .background {
                Capsule()
                    .fill(surface.pillBg)
            }
            .overlay {
                if increaseContrast {
                    Capsule()
                        .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                }
            }
            .lineLimit(1)
    }

    private func appLeadingIcon(for item: LauncherItem) -> some View {
        let iconSize = 24.z(z).rounded()
        return ZStack(alignment: .bottomTrailing) {
            Group {
                if let url = item.bundleURL {
                    Image(nsImage: AppIconCache.shared.icon(forBundleURL: url))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: iconSize, height: iconSize)
                } else if let command = item.builtInCommand {
                    builtInSquircleIcon(for: command)
                }
            }

            if item.isRunning {
                Circle()
                    .fill(surface.accentGreen)
                    .frame(width: 5.5.z(z), height: 5.5.z(z))
                    .overlay {
                        Circle()
                            .strokeBorder(surface.panelOpaqueFallback, lineWidth: 1)
                    }
                    .offset(x: 1.5.z(z), y: 1.5.z(z))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: iconSize, height: iconSize)
    }

    private func builtInSquircleIcon(for command: BuiltInCommand) -> some View {
        let iconSize = 24.z(z).rounded()
        let baseColor: Color = {
            switch command {
            case .clipboardHistory: return .blue
            case .windowManagement: return .indigo
            case .toggleMeeting: return .red
            case .openCockpit: return .purple
            case .settings: return .gray
            }
        }()
        let symbolName: String = {
            if command == .toggleMeeting && isMeetingRecording {
                return "stop.circle.fill"
            }
            return command.symbolName
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                .fill(baseColor.gradient)
                .overlay {
                    if increaseContrast {
                        RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
                            .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                    }
                }
            Image(systemName: symbolName)
                .font(.system(size: 12.z(z), weight: .semibold))
                .foregroundStyle(Color.white)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        }
        .frame(width: iconSize, height: iconSize)
    }

    private func symbolStatusIcon(systemName: String, tint: Color) -> some View {
        let side = 24.z(z).rounded()
        return Image(systemName: systemName)
            .font(.system(size: 18.z(z), weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    private func symbolCircle(systemName: String, bg: Color, fg: Color) -> some View {
        let side = 24.z(z).rounded()
        return Image(systemName: systemName)
            .font(.system(size: 11.z(z), weight: .bold))
            .foregroundStyle(fg)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: side, height: side)
            .background {
                Circle()
                    .fill(bg)
            }
            .accessibilityHidden(true)
    }

    private var runningSpinnerCircle: some View {
        let side = 24.z(z).rounded()
        let ringSide = 14.z(z).rounded()
        return Group {
            if isSnapshotMode || reduceMotion {
                ZStack {
                    Circle()
                        .stroke(surface.accentSky.opacity(0.22), lineWidth: 2.z(z))
                        .frame(width: ringSide, height: ringSide)
                    Circle()
                        .trim(from: 0.0, to: 0.28)
                        .stroke(surface.accentSky, style: StrokeStyle(lineWidth: 2.z(z), lineCap: .round))
                        .rotationEffect(.degrees(-60))
                        .frame(width: ringSide, height: ringSide)
                }
            } else {
                Image(systemName: "rays")
                    .font(.system(size: 13.z(z), weight: .semibold))
                    .foregroundStyle(surface.accentSky)
                    .symbolEffect(
                        .variableColor.iterative,
                        options: .repeating,
                        isActive: !isSnapshotMode && !reduceMotion
                    )
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func trailingShortcutLabel(for item: LauncherItem) -> String? {
        if item.builtInCommand == .clipboardHistory && !clipboardShortcutLabel.isEmpty {
            return clipboardShortcutLabel
        }
        if let shortcutDigit {
            return "⌘\(shortcutDigit)"
        }
        return nil
    }
}

private struct LauncherStageHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > value {
            value = next
        }
    }
}

/// Non-observable reference box for high-frequency pointer and scroll-suppression timestamps.
/// Mutating these fields must NEVER invalidate SwiftUI `body` during 120fps scrolling.
@MainActor
final class ScrollHoverTracker {
    var lastPointerLocation: CGPoint?
    var pointerMovedRecently = false
    var scrollHoverSuppressedUntil: TimeInterval = 0
    var lastClipOrigins: [ObjectIdentifier: CGPoint] = [:]
    var lastTapEntryID: UUID?
    var lastTapUptime: TimeInterval = 0
}
