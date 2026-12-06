import AppKit
import CapiCore
import SwiftUI

/// Split-pane Clipboard History workstation (`660 × 468pt`, `46%` feed / `54%` specimen preview).
struct ClipboardHistoryView: View {
    @Bindable var model: CapiAppModel
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil

    @Namespace private var filterNS
    @State private var hoveredClipboardID: UUID?
    @State private var hoverTracker = ScrollHoverTracker()

    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var increaseContrast: Bool { colorSchemeContrast == .increased }
    private var resolvedPalette: FlexokiPalette { palette.resolved(increaseContrast: increaseContrast) }
    private var resolvedSurface: LauncherSurfacePalette? {
        surface?.resolved(contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
    }

    private var primaryInk: Color { resolvedSurface?.ink ?? resolvedPalette.textPrimary }
    private var secondaryInk: Color { resolvedSurface?.ink2 ?? resolvedPalette.textSecondary }
    private var dividerColor: Color {
        increaseContrast
            ? (resolvedSurface?.hairlineHC ?? resolvedPalette.borderStrong)
            : (resolvedSurface?.hairline ?? resolvedPalette.border)
    }
    private var previewPaneBackground: Color {
        if reduceTransparency || increaseContrast {
            return resolvedSurface?.contentOpaque ?? Color(nsColor: .textBackgroundColor)
        }
        return resolvedSurface?.cardBg ?? resolvedPalette.elevated.opacity(0.62)
    }
    private var wellFill: Color { resolvedSurface?.wellBg ?? resolvedPalette.elevated }
    private var pillFill: Color { resolvedSurface?.pillBg ?? resolvedPalette.elevated }
    private var pillBorder: Color {
        increaseContrast
            ? (resolvedSurface?.pillBorderHC ?? resolvedPalette.borderStrong)
            : (resolvedSurface?.pillBorder ?? resolvedPalette.borderStrong)
    }
    private var accentColor: Color { resolvedSurface?.accentSky ?? resolvedPalette.accent }
    private var linkColor: Color { resolvedSurface?.accentSky ?? resolvedPalette.link }
    private var runningColor: Color { resolvedSurface?.accentGreen ?? resolvedPalette.running }
    private var warningColor: Color { resolvedSurface?.accentAmber ?? resolvedPalette.pinned }
    private var toastStatusColor: Color {
        model.statusToastStyle == .warning ? warningColor : runningColor
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader

            Rectangle()
                .fill(dividerColor)
                .frame(height: 1)

            filterStrip

            Rectangle()
                .fill(dividerColor)
                .frame(height: 1)

            splitWorkspace
                .frame(height: 344.z(z))

            Rectangle()
                .fill(dividerColor)
                .frame(height: 1)

            footerBar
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
            case .ended:
                hoverTracker.lastPointerLocation = nil
                hoverTracker.pointerMovedRecently = false
                if hoveredClipboardID != nil {
                    hoveredClipboardID = nil
                }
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
                    if hoveredClipboardID != nil {
                        hoveredClipboardID = nil
                    }
                    hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScrollView.willStartLiveScrollNotification)) { _ in
            hoverTracker.pointerMovedRecently = false
            if hoveredClipboardID != nil {
                hoveredClipboardID = nil
            }
            hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
        }
        .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didLiveScrollNotification)) { _ in
            hoverTracker.pointerMovedRecently = false
            if hoveredClipboardID != nil {
                hoveredClipboardID = nil
            }
            hoverTracker.scrollHoverSuppressedUntil = ProcessInfo.processInfo.systemUptime + 0.14
        }
        .onChange(of: model.keyboardSelectionGeneration) { _, _ in
            hoverTracker.pointerMovedRecently = false
            if hoveredClipboardID != nil {
                hoveredClipboardID = nil
            }
        }
        .onChange(of: model.searchFocusTrigger) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
        .onChange(of: model.clipboardQuery) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
        .onChange(of: model.clipboardFilter) { _, _ in
            hoverTracker.pointerMovedRecently = false
        }
    }

    // MARK: - Search Header (`52pt`)

    private var searchHeader: some View {
        HStack(spacing: 10.z(z)) {
            KeycapBadge(text: "Esc", palette: resolvedPalette, surface: resolvedSurface)
                .allowsHitTesting(false)

            SearchTextField(
                text: $model.clipboardQuery,
                placeholder: "筛选剪贴板历史…",
                palette: resolvedPalette,
                surfacePalette: resolvedSurface,
                fieldIdentifier: "clipboard",
                focusTrigger: model.searchFocusTrigger,
                isSnapshotMode: model.isSnapshotMode,
                onMoveUp: { model.moveSelection(delta: -1) },
                onMoveDown: { model.moveSelection(delta: 1) },
                onReturn: { cmd in model.handleReturn(commandModifier: cmd) },
                onTab: { shift in model.cycleClipboardFilter(backward: shift) },
                onEscape: { model.handleEscape() }
            )

            HStack(spacing: 2.z(z)) {
                Text("\(model.filteredClipboardEntries.count)")
                    .monospacedDigit()
                    .contentTransition(
                        reduceMotion || model.isSnapshotMode
                            ? .opacity
                            : .numericText(value: Double(model.filteredClipboardEntries.count))
                    )
                Text("条")
            }
            .font(.system(size: 11.z(z), weight: .medium, design: .monospaced))
            .foregroundStyle(secondaryInk)
            .padding(.horizontal, 8.z(z))
            .frame(height: 22.z(z))
            .background {
                Capsule(style: .continuous)
                    .fill(pillFill)
            }
            .overlay {
                if increaseContrast {
                    Capsule(style: .continuous)
                        .strokeBorder(pillBorder, lineWidth: 1)
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.filteredClipboardEntries.count
            )
        }
        .padding(.horizontal, 16.z(z))
        .frame(height: 52.z(z))
    }

    // MARK: - Filter Strip (`36pt`, `Tab`-cycleable)

    private var filterStrip: some View {
        HStack(spacing: 6.z(z)) {
            ForEach(ClipboardFilterCategory.allCases, id: \.self) { category in
                let isActive = model.clipboardFilter == category
                Button {
                    model.clipboardFilter = category
                } label: {
                    Text(category.displayName)
                        .font(.system(size: 12.z(z), weight: .medium))
                        .foregroundStyle(isActive ? primaryInk : secondaryInk)
                        .padding(.horizontal, 10.z(z))
                        .frame(height: 24.z(z))
                        .background {
                            if isActive {
                                filterActiveCapsule
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(
                    ClipboardRowButtonStyle(
                        reduceMotion: reduceMotion,
                        isSnapshotMode: model.isSnapshotMode
                    )
                )
                .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : [.isButton])
                .capiKeyboardBinding("Tab")
            }

            Spacer(minLength: 8.z(z))

            HStack(spacing: 4.z(z)) {
                Text("切换")
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(secondaryInk)
                KeycapBadge(text: "Tab", palette: resolvedPalette, surface: resolvedSurface)
            }
        }
        .padding(.horizontal, 12.z(z))
        .frame(height: 36.z(z))
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.clipboardFilter
        )
    }

    @ViewBuilder
    private var filterActiveCapsule: some View {
        let activeFill = resolvedSurface?.pillActiveBg ?? resolvedPalette.elevated
        let activeBorder = increaseContrast
            ? (resolvedSurface?.selectedRowStroke ?? resolvedPalette.borderStrong)
            : (resolvedSurface?.pillActiveBorder ?? resolvedPalette.borderStrong)
        let capsule = Capsule(style: .continuous)
            .fill(activeFill)
            .overlay {
                if increaseContrast {
                    Capsule(style: .continuous)
                        .strokeBorder(activeBorder, lineWidth: 1)
                }
            }

        if !reduceMotion && !model.isSnapshotMode {
            capsule
                .matchedGeometryEffect(id: "clipFilter", in: filterNS)
        } else {
            capsule
        }
    }

    // MARK: - Split Workspace (`46%` feed / `54%` preview)

    private var splitWorkspace: some View {
        HStack(spacing: 0) {
            leftFeedPane
                .frame(width: 304.z(z).rounded())

            Rectangle()
                .fill(dividerColor)
                .frame(width: 1)

            rightPreviewPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(previewPaneBackground)
        }
    }

    private var leftFeedPane: some View {
        let activeSelectedID = model.selectedClipboardID ?? model.filteredClipboardEntries.first?.id

        return Group {
            if model.filteredClipboardEntries.isEmpty {
                VStack(spacing: 6.z(z)) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 20.z(z), weight: .regular))
                        .foregroundStyle(secondaryInk)
                    Text(model.clipboardQuery.isEmpty ? "暂无剪贴板记录" : "未找到匹配的记录")
                        .font(.system(size: 13.z(z), weight: .medium))
                        .foregroundStyle(primaryInk)
                    Text(model.clipboardQuery.isEmpty ? "复制文本、颜色、图片或文件后将自动记录" : "尝试其他关键词或切换顶部分类")
                        .font(.system(size: 11.5.z(z), weight: .regular))
                        .foregroundStyle(secondaryInk)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20.z(z))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            } else if model.isSnapshotMode {
                let snapshotReferenceDate = (model.filteredClipboardEntries.map(\.copiedAt).max() ?? Date())
                    .addingTimeInterval(20)
                SnapshotSafeScrollView(isSnapshotMode: true, showsIndicators: false) {
                    VStack(spacing: 2.z(z)) {
                        feedRows(activeSelectedID: activeSelectedID, referenceDate: snapshotReferenceDate)
                    }
                    .padding(CapiRadius.shellInset.z(z))
                }
            } else {
                ScrollViewReader { proxy in
                    TimelineView(.periodic(from: .now, by: 60)) { timeline in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 2.z(z)) {
                                feedRows(activeSelectedID: activeSelectedID, referenceDate: timeline.date)
                            }
                            .padding(CapiRadius.shellInset.z(z))
                        }
                    }
                    .onChange(of: model.keyboardSelectionGeneration) { _, _ in
                        if let currentID = model.selectedClipboardID ?? model.filteredClipboardEntries.first?.id {
                            if let anim = CapiMotion.glidePosition(reduceMotion: reduceMotion, isSnapshot: false) {
                                withAnimation(anim) {
                                    proxy.scrollTo(currentID, anchor: .center)
                                }
                            } else {
                                proxy.scrollTo(currentID, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.clipboardFilter
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.filteredClipboardEntries.isEmpty
        )
    }

    @ViewBuilder
    private func feedRows(activeSelectedID: UUID?, referenceDate: Date) -> some View {
        ForEach(model.filteredClipboardEntries) { entry in
            let isSelected = entry.id == activeSelectedID
            let isHovered = (hoveredClipboardID == entry.id) && !isSelected

            Button {
                let now = ProcessInfo.processInfo.systemUptime
                model.selectedClipboardID = entry.id
                if hoverTracker.lastTapEntryID == entry.id,
                   (now - hoverTracker.lastTapUptime) <= NSEvent.doubleClickInterval
                {
                    hoverTracker.lastTapEntryID = nil
                    hoverTracker.lastTapUptime = 0
                    model.pasteClipboardEntry(entry)
                } else {
                    hoverTracker.lastTapEntryID = entry.id
                    hoverTracker.lastTapUptime = now
                }
            } label: {
                ClipboardFeedRowView(
                    entry: entry,
                    store: model.clipboardStore,
                    referenceDate: referenceDate,
                    isSelected: isSelected,
                    isHovered: isHovered,
                    isSnapshotMode: model.isSnapshotMode,
                    increaseContrast: increaseContrast,
                    palette: resolvedPalette,
                    surface: resolvedSurface
                )
            }
            .buttonStyle(
                ClipboardRowButtonStyle(
                    reduceMotion: reduceMotion,
                    isSnapshotMode: model.isSnapshotMode
                )
            )
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .capiKeyboardBinding("↑/↓ · ↵")
            .id(entry.id)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active:
                    guard ProcessInfo.processInfo.systemUptime >= hoverTracker.scrollHoverSuppressedUntil else { return }
                    if hoveredClipboardID != entry.id {
                        hoveredClipboardID = entry.id
                    }
                    if hoverTracker.pointerMovedRecently, model.selectedClipboardID != entry.id {
                        model.selectedClipboardID = entry.id
                    }
                case .ended:
                    if hoveredClipboardID == entry.id {
                        hoveredClipboardID = nil
                    }
                }
            }
            .onDisappear {
                if hoveredClipboardID == entry.id {
                    hoveredClipboardID = nil
                }
            }
            .contextMenu {
                Button("粘贴到当前应用") {
                    model.pasteClipboardEntry(entry)
                }
                Button("仅复制到剪贴板") {
                    model.copyClipboardEntryOnly(entry)
                }
                Button {
                    model.togglePinClipboardEntry(entry)
                } label: {
                    Label(
                        entry.isPinned ? "取消固定" : "固定",
                        systemImage: entry.isPinned ? "pin.slash" : "pin"
                    )
                }
                Divider()
                Button("删除此条", role: .destructive) {
                    model.deleteClipboardEntry(entry)
                }
            }
        }
    }

    @ViewBuilder
    private var rightPreviewPane: some View {
        Group {
            if let entry = model.selectedClipboardEntry {
                VStack(spacing: 0) {
                    previewContent(for: entry)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 1)

                    metadataTable(for: entry)
                }
                .id(entry.id)
                .transition(.opacity)
            } else {
                VStack(spacing: 6.z(z)) {
                    Text("选择一条记录以预览")
                        .font(.system(size: 12.5.z(z), weight: .medium))
                        .foregroundStyle(secondaryInk)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id("__empty_preview__")
                .transition(.opacity)
            }
        }
        .animation(
            CapiMotion.microFade(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.selectedClipboardEntry?.id
        )
    }

    @ViewBuilder
    private func previewContent(for entry: ClipboardEntry) -> some View {
        let paneInnerRadius = CapiRadius.clipboardPaneInner.z(z)

        switch entry.content {
        case .text(let value):
            let displayText = value.count > 12_000
                ? String(value.prefix(12_000)) + "\n\n…（预览已截断，共 \(value.count) 字符，粘贴时保留完整原文）"
                : value
            SnapshotSafeScrollView(isSnapshotMode: model.isSnapshotMode, showsIndicators: true) {
                Text(displayText)
                    .font(.system(size: 12.z(z), weight: .regular, design: .monospaced))
                    .lineSpacing(5.z(z))
                    .foregroundStyle(primaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(14.z(z))
            }

        case .url(let urlString):
            SnapshotSafeScrollView(isSnapshotMode: model.isSnapshotMode, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 10.z(z)) {
                    HStack(spacing: 6.z(z)) {
                        Image(systemName: "link")
                            .font(.system(size: 12.z(z), weight: .semibold))
                            .foregroundStyle(linkColor)
                        Text("链接地址")
                            .font(.system(size: 11.5.z(z), weight: .semibold))
                            .foregroundStyle(linkColor)
                    }

                    Text(urlString)
                        .font(.system(size: 12.z(z), weight: .regular, design: .monospaced))
                        .lineSpacing(5.z(z))
                        .foregroundStyle(primaryInk)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14.z(z))
            }

        case .color(let color):
            VStack(alignment: .leading, spacing: 14.z(z)) {
                RoundedRectangle(cornerRadius: paneInnerRadius, style: .continuous)
                    .fill(Color(.sRGB, red: color.r, green: color.g, blue: color.b, opacity: color.a))
                    .frame(maxWidth: .infinity)
                    .frame(height: 92.z(z))
                    .overlay {
                        RoundedRectangle(cornerRadius: paneInnerRadius, style: .continuous)
                            .strokeBorder(pillBorder, lineWidth: 1)
                    }

                VStack(alignment: .leading, spacing: 8.z(z)) {
                    colorValueRow(label: "HEX", value: color.hexWithAlpha, cornerRadius: paneInnerRadius)
                    colorValueRow(
                        label: "RGB",
                        value: "rgb(\(Int((color.r * 255).rounded())), \(Int((color.g * 255).rounded())), \(Int((color.b * 255).rounded())))",
                        cornerRadius: paneInnerRadius
                    )
                    if color.a < 0.999 {
                        colorValueRow(
                            label: "ALPHA",
                            value: "\(Int((color.a * 100).rounded()))%",
                            cornerRadius: paneInnerRadius
                        )
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(14.z(z))

        case .image(let metadata):
            ClipboardImagePreviewView(
                metadata: metadata,
                store: model.clipboardStore,
                isSnapshotMode: model.isSnapshotMode,
                wellFill: wellFill,
                dividerColor: dividerColor,
                secondaryInk: secondaryInk
            )

        case .filePaths(let paths):
            SnapshotSafeScrollView(isSnapshotMode: model.isSnapshotMode, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8.z(z)) {
                    ForEach(paths, id: \.self) { path in
                        HStack(alignment: .top, spacing: 8.z(z)) {
                            Image(nsImage: AppIconCache.shared.iconForFile(path: path, size: 22))
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 22.z(z), height: 22.z(z))
                                .padding(.top, 1.z(z))
                            VStack(alignment: .leading, spacing: 2.z(z)) {
                                Text(URL(fileURLWithPath: path).lastPathComponent)
                                    .font(.system(size: 12.5.z(z), weight: .medium))
                                    .foregroundStyle(primaryInk)
                                Text(path)
                                    .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                                    .foregroundStyle(secondaryInk)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14.z(z))
            }
        }
    }

    private func colorValueRow(label: String, value: String, cornerRadius: CGFloat) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(secondaryInk)
            Spacer()
            Text(value)
                .font(.system(size: 12.z(z), weight: .medium, design: .monospaced))
                .foregroundStyle(primaryInk)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 10.z(z))
        .frame(height: 28.z(z))
        .background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(wellFill)
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(dividerColor, lineWidth: 1)
        }
    }

    private func metadataTable(for entry: ClipboardEntry) -> some View {
        VStack(spacing: 6.z(z)) {
            HStack {
                Text("来源应用")
                    .font(.system(size: 11.5.z(z), weight: .regular))
                    .foregroundStyle(secondaryInk)
                Spacer()
                HStack(spacing: 5.z(z)) {
                    if let icon = AppIconCache.shared.icon(forBundleIdentifier: entry.sourceBundleID) {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 14.z(z), height: 14.z(z))
                    }
                    Text(entry.sourceAppName ?? "未知应用")
                        .font(.system(size: 11.5.z(z), weight: .medium))
                        .foregroundStyle(primaryInk)
                }
            }

            HStack {
                Text("类型与大小")
                    .font(.system(size: 11.5.z(z), weight: .regular))
                    .foregroundStyle(secondaryInk)
                Spacer()
                Text(typeAndSizeDescription(for: entry))
                    .font(.system(size: 11.z(z), weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(primaryInk)
            }

            HStack {
                Text("复制时间")
                    .font(.system(size: 11.5.z(z), weight: .regular))
                    .foregroundStyle(secondaryInk)
                Spacer()
                Text(Self.exactTimeFormatter.string(from: entry.copiedAt))
                    .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(secondaryInk)
            }
        }
        .padding(.horizontal, 14.z(z))
        .padding(.vertical, 10.z(z))
    }

    private func typeAndSizeDescription(for entry: ClipboardEntry) -> String {
        switch entry.content {
        case .text:
            return "文本 · \(entry.characterCount ?? 0) 字符"
        case .url:
            return "链接 · \(entry.characterCount ?? 0) 字符"
        case .color(let color):
            return "颜色 · \(color.hex)"
        case .image(let meta):
            let kb = max(1, meta.byteSize / 1024)
            return "图片 · \(meta.pixelWidth)×\(meta.pixelHeight) · \(kb) KB"
        case .filePaths(let paths):
            return "文件 · \(paths.count) 项"
        }
    }

    private static let exactTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "MM-dd HH:mm:ss"
        return df
    }()

    // MARK: - Footer Bar (`34pt`)

    private var footerBar: some View {
        HStack(spacing: 12.z(z)) {
            HStack(spacing: 7.z(z)) {
                Circle()
                    .fill(model.statusMessage != nil ? toastStatusColor : accentColor)
                    .frame(width: 7.z(z), height: 7.z(z))
                    .accessibilityHidden(true)

                Group {
                    if let status = model.statusMessage {
                        Text(status)
                            .font(.system(size: 11.5.z(z), weight: .medium))
                            .foregroundStyle(toastStatusColor)
                            .id(status)
                            .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .bottom))
                    } else {
                        Text("剪贴板历史")
                            .font(.system(size: 11.5.z(z), weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .id("__clipboard_idle__")
                            .transition(.opacity)
                    }
                }
                .contentTransition(.opacity)
            }
            .animation(
                CapiMotion.present(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.statusMessage
            )

            Spacer(minLength: 8.z(z))

            HStack(spacing: 12.z(z)) {
                HStack(spacing: 5.z(z)) {
                    Text(model.preferences.autoPasteOnReturn ? "粘贴" : "复制")
                        .font(.system(size: 11.5.z(z), weight: .medium))
                        .foregroundStyle(primaryInk)
                    KeycapBadge(text: "↵", palette: resolvedPalette, surface: resolvedSurface, emphasized: true)
                }

                HStack(spacing: 5.z(z)) {
                    Text("固定")
                        .font(.system(size: 11.5.z(z), weight: .regular))
                        .foregroundStyle(secondaryInk)
                    KeycapBadge(text: "⌘P", palette: resolvedPalette, surface: resolvedSurface)
                }

                Button {
                    model.toggleActionsPopover()
                } label: {
                    HStack(spacing: 5.z(z)) {
                        Text("操作")
                            .font(.system(size: 11.5.z(z), weight: .medium))
                            .foregroundStyle(model.isActionsPopoverOpen ? accentColor : secondaryInk)
                        KeycapBadge(
                            text: "⌘K",
                            palette: resolvedPalette,
                            surface: resolvedSurface,
                            emphasized: model.isActionsPopoverOpen
                        )
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(
                    ClipboardRowButtonStyle(
                        reduceMotion: reduceMotion,
                        isSnapshotMode: model.isSnapshotMode
                    )
                )
                .animation(
                    CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.isActionsPopoverOpen
                )
                .accessibilityLabel("更多剪贴板操作")
                .capiKeyboardBinding("⌘K")
            }
        }
        .padding(.horizontal, 14.z(z))
        .frame(height: 34.z(z))
        .background(wellFill)
    }
}

/// Tactile press-state button style for clipboard rows and pills.
private struct ClipboardRowButtonStyle: ButtonStyle {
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

/// Compact `36pt` Clipboard feed row (`14pt` concentric radius under the `22pt` shell).
private struct ClipboardFeedRowView: View {
    let entry: ClipboardEntry
    let store: ClipboardStore
    let referenceDate: Date
    let isSelected: Bool
    let isHovered: Bool
    let isSnapshotMode: Bool
    let increaseContrast: Bool
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil

    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rowRadius = CapiRadius.inner.z(z)
        let selectionFill = surface?.selectedFill ?? (increaseContrast ? palette.borderStrong : palette.elevated)
        let hoverFill = surface?.hoverBg ?? palette.hoverFill
        let selectionStroke = surface?.selectedRowStroke ?? palette.borderStrong

        HStack(spacing: 8.z(z)) {
            semanticBadge

            Text(entry.displaySummary)
                .font(.system(size: 12.5.z(z), weight: .medium))
                .foregroundStyle(surface?.ink ?? palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 6.z(z))

            if entry.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9.5.z(z), weight: .semibold))
                    .foregroundStyle(surface?.accentAmber ?? palette.pinned)
                    .symbolEffect(
                        .bounce,
                        value: (reduceMotion || isSnapshotMode) ? false : entry.isPinned
                    )
                    .transition(CapiMotion.popTransition(reduceMotion: reduceMotion, scale: 0.8))
                    .accessibilityLabel("已固定")
            }

            Text(relativeTimestamp(for: entry.copiedAt, now: referenceDate))
                .font(.system(size: 10.5.z(z), weight: .regular, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(surface?.ink2 ?? palette.textSecondary)
        }
        .padding(.horizontal, 8.z(z))
        .frame(height: 36.z(z))
        .background {
            if isSelected {
                selectionHighlight(
                    fill: selectionFill,
                    stroke: increaseContrast ? selectionStroke : nil,
                    fallbackRadius: rowRadius
                )
            } else if isHovered {
                RoundedRectangle(cornerRadius: rowRadius, style: .continuous)
                    .fill(hoverFill)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: rowRadius, style: .continuous))
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: entry.isPinned
        )
    }

    @ViewBuilder
    private func selectionHighlight(
        fill: Color,
        stroke: Color?,
        fallbackRadius: CGFloat
    ) -> some View {
        RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
            .fill(fill)
            .overlay {
                if let stroke {
                    RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                        .strokeBorder(stroke, lineWidth: 1)
                }
            }
    }

    @ViewBuilder
    private var semanticBadge: some View {
        let linkTint = surface?.accentSky ?? palette.link
        let secTint = surface?.ink2 ?? palette.textSecondary
        let borderTint = surface?.pillBorder ?? palette.borderStrong
        let thumbRadius = CapiRadius.thumbnail.z(z)

        switch entry.content {
        case .text:
            Image(systemName: "doc.text")
                .font(.system(size: 12.z(z), weight: .medium))
                .foregroundStyle(secTint)
                .frame(width: 18.z(z), height: 18.z(z))

        case .url:
            Image(systemName: "link")
                .font(.system(size: 12.z(z), weight: .semibold))
                .foregroundStyle(linkTint)
                .frame(width: 18.z(z), height: 18.z(z))

        case .color(let color):
            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                .fill(Color(.sRGB, red: color.r, green: color.g, blue: color.b, opacity: color.a))
                .frame(width: 16.z(z), height: 16.z(z))
                .overlay {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .strokeBorder(borderTint, lineWidth: 1)
                }
                .frame(width: 18.z(z), height: 18.z(z))

        case .image(let meta):
            ClipboardThumbnailBadgeView(
                meta: meta,
                store: store,
                isSnapshotMode: isSnapshotMode,
                linkTint: linkTint,
                borderTint: borderTint
            )

        case .filePaths(let paths):
            if let firstPath = paths.first {
                Image(nsImage: AppIconCache.shared.iconForFile(path: firstPath, size: 18))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18.z(z), height: 18.z(z))
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 12.z(z), weight: .medium))
                    .foregroundStyle(linkTint)
                    .frame(width: 18.z(z), height: 18.z(z))
            }
        }
    }

    private func relativeTimestamp(for date: Date, now: Date) -> String {
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 { return "刚刚" }
        if elapsed < 3600 { return "\(Int(elapsed / 60))m" }
        if elapsed < 86_400 { return "\(Int(elapsed / 3600))h" }
        if elapsed < 172_800 { return "昨天" }
        return "\(Int(elapsed / 86_400))d"
    }
}

/// Asynchronous downsampled `72px` thumbnail badge avoiding main-thread full-PNG decoding.
private struct ClipboardThumbnailBadgeView: View {
    let meta: ClipboardImageMetadata
    let store: ClipboardStore
    let isSnapshotMode: Bool
    let linkTint: Color
    let borderTint: Color
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedKey: String = ""
    @State private var loadedCGImage: CGImage?

    private var cacheKey: String {
        meta.sha256.isEmpty ? meta.fileName : meta.sha256
    }

    var body: some View {
        let thumbRadius = CapiRadius.thumbnail.z(z)
        let resolvedImage: CGImage? = ((loadedKey == cacheKey) ? loadedCGImage : nil)
            ?? ClipboardImageCache.shared.cachedThumbnail(for: meta)
            ?? (isSnapshotMode ? ClipboardImageCache.shared.loadThumbnailSynchronously(for: meta, store: store) : nil)

        Group {
            if let cgImage = resolvedImage {
                Image(decorative: cgImage, scale: 2.0)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 18.z(z), height: 18.z(z))
                    .clipShape(RoundedRectangle(cornerRadius: thumbRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .strokeBorder(borderTint, lineWidth: 1)
                    }
                    .transition(.opacity)
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 12.z(z), weight: .medium))
                    .foregroundStyle(linkTint)
                    .frame(width: 18.z(z), height: 18.z(z))
                    .transition(.opacity)
            }
        }
        .animation(
            CapiMotion.microFade(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: resolvedImage != nil
        )
        .task(id: cacheKey) {
            guard !isSnapshotMode else { return }
            if ClipboardImageCache.shared.cachedThumbnail(for: meta) != nil {
                return
            }
            if let decoded = await ClipboardImageCache.shared.loadThumbnail(for: meta, store: store),
               !Task.isCancelled
            {
                loadedCGImage = decoded
                loadedKey = cacheKey
            }
        }
    }
}

/// Progressive right-pane preview decoding up to `1280px` off the main thread while displaying
/// an instant `72px` cached thumbnail fallback on first frame with smooth opacity crossfades.
private struct ClipboardImagePreviewView: View {
    let metadata: ClipboardImageMetadata
    let store: ClipboardStore
    let isSnapshotMode: Bool
    let wellFill: Color
    let dividerColor: Color
    let secondaryInk: Color
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedKey: String = ""
    @State private var loadedPreview: CGImage?
    @State private var failedKey: String = ""

    private var cacheKey: String {
        metadata.sha256.isEmpty ? metadata.fileName : metadata.sha256
    }

    var body: some View {
        let paneRadius = CapiRadius.clipboardPaneInner.z(z)
        let activeLoaded = (loadedKey == cacheKey) ? loadedPreview : nil
        let displayImage: CGImage? = activeLoaded
            ?? ClipboardImageCache.shared.cachedPreview(for: metadata)
            ?? (isSnapshotMode ? ClipboardImageCache.shared.loadPreviewSynchronously(for: metadata, store: store) : nil)
            ?? ClipboardImageCache.shared.cachedThumbnail(for: metadata)
        let loadStateKey: String = {
            if displayImage != nil { return "img:\(cacheKey):\(activeLoaded != nil)" }
            if failedKey == cacheKey { return "fail:\(cacheKey)" }
            return "loading:\(cacheKey)"
        }()

        VStack {
            if let cgImage = displayImage {
                Image(decorative: cgImage, scale: 2.0)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 205.z(z))
                    .padding(8.z(z))
                    .background {
                        RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                            .fill(wellFill)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                            .strokeBorder(dividerColor, lineWidth: 1)
                    }
                    .transition(.opacity)
            } else if failedKey == cacheKey {
                Text("无法读取图片文件")
                    .font(.system(size: 12.z(z), weight: .regular))
                    .foregroundStyle(secondaryInk)
                    .transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                    .fill(wellFill)
                    .frame(maxWidth: .infinity, maxHeight: 205.z(z))
                    .overlay {
                        ProgressView()
                            .controlSize(.small)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: paneRadius, style: .continuous)
                            .strokeBorder(dividerColor, lineWidth: 1)
                    }
                    .transition(.opacity)
            }
        }
        .padding(14.z(z))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(
            CapiMotion.microFade(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: loadStateKey
        )
        .task(id: cacheKey) {
            guard !isSnapshotMode else { return }
            if let cached = ClipboardImageCache.shared.cachedPreview(for: metadata) {
                loadedPreview = cached
                loadedKey = cacheKey
                return
            }
            if let decoded = await ClipboardImageCache.shared.loadPreview(for: metadata, store: store) {
                guard !Task.isCancelled else { return }
                loadedPreview = decoded
                loadedKey = cacheKey
            } else if !Task.isCancelled {
                failedKey = cacheKey
            }
        }
    }
}
