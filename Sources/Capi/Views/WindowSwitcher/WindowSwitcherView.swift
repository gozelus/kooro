import AppKit
import CapiCore
import Observation
import SwiftUI

/// Observable state backing Kooro's AltTab-grade Liquid Glass Window Switcher (`⌥Tab` / `⌘\``).
@Observable
@MainActor
final class WindowSwitcherViewModel {
    var scope: WindowSwitcherScope = .allWindows
    var entries: [SwitcherWindowEntry] = []
    var selectedIndex: Int = 0
    var thumbnails: [UInt32: NSImage] = [:]
    var appIcons: [String: NSImage] = [:]
    var statusMessage: String? = nil
    var hasMultipleDisplays: Bool = false
    var isScreenRecordingGranted: Bool = true
    var maxScreenWidth: CGFloat = 1440
    var surfaceStyle: MaterialStyle = .liquidGlass
    var themeMode: ThemeMode = .system
    var onSelectIndex: ((Int) -> Void)?
    var onCommitIndex: ((Int) -> Void)?

    init() {}

    var safeSelectedIndex: Int? {
        guard !entries.isEmpty else { return nil }
        return min(max(0, selectedIndex), entries.count - 1)
    }

    var selectedEntry: SwitcherWindowEntry? {
        guard let idx = safeSelectedIndex else { return nil }
        return entries[idx]
    }
}

/// AltTab-grade single-sheet macOS 26 Liquid Glass Window Switcher HUD:
/// - Aspect-ratio-preserving live window thumbnails (`WindowSwitcherTileLayout`)
/// - Clean AltTab header-above-thumbnail tile anatomy (zero redundant outer header bar)
/// - Crisp selection plate on bare glass (zero heavy card-in-card borders)
/// - Passive keyboard-first shortcut footer for instant screen placement (`1..5`, `F`, `R`, `D`)
struct WindowSwitcherView: View {
    let viewModel: WindowSwitcherViewModel
    let zoomState: PanelZoomState
    var isSnapshotMode: Bool = false
    var forcedColorScheme: ColorScheme? = nil

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var hoverTracker = ScrollHoverTracker()
    @State private var hoveredEntryID: UInt32? = nil

    /// Computes exact tight HUD logical dimensions hugging the aspect-ratio-preserving rows.
    static func computeContentSize(
        entries: [SwitcherWindowEntry],
        maxScreenWidth: CGFloat
    ) -> NSSize {
        let size = WindowSwitcherTileLayout.compute(
            entries: entries,
            maxScreenWidth: maxScreenWidth
        ).contentSize
        return NSSize(width: size.width, height: size.height)
    }

    private var explicitPreferredColorScheme: ColorScheme? {
        if let forcedColorScheme {
            return forcedColorScheme
        }
        switch viewModel.themeMode {
        case .darkInk: return .dark
        case .lightPaper: return .light
        case .system: return nil
        }
    }

    private var effectiveColorScheme: ColorScheme {
        explicitPreferredColorScheme ?? systemColorScheme
    }

    private var increaseContrast: Bool {
        colorSchemeContrast == .increased
    }

    var body: some View {
        let resolvedSurface = LauncherSurfacePalette.resolve(
            colorScheme: effectiveColorScheme,
            themeMode: viewModel.themeMode,
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let scale: CGFloat = isSnapshotMode ? 1.0 : zoomState.effectiveScale
        let gutter: CGFloat = isSnapshotMode ? 0 : WindowSwitcherPanel.shadowGutter
        let scaledGutter = (gutter * scale).rounded()
        let shellCornerRadius = CapiRadius.shell.z(scale)
        let layout = WindowSwitcherTileLayout.compute(
            entries: viewModel.entries,
            maxScreenWidth: isSnapshotMode ? 1440 : viewModel.maxScreenWidth
        )
        let snapshotSize = NSSize(width: layout.contentSize.width, height: layout.contentSize.height)

        VStack(spacing: 0) {
            tileGridArea(layout: layout, surface: resolvedSurface, scale: scale)
                .padding(.top, WindowSwitcherTileLayout.panelTopPadding.z(scale))
                .padding(.horizontal, WindowSwitcherTileLayout.panelHorizontalPadding.z(scale))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            Spacer()
                .frame(height: WindowSwitcherTileLayout.gridToFooterGap.z(scale))

            footerLegendBar(surface: resolvedSurface, scale: scale)
                .padding(.horizontal, WindowSwitcherTileLayout.panelHorizontalPadding.z(scale))
                .padding(.bottom, WindowSwitcherTileLayout.panelBottomPadding.z(scale))
        }
        .frame(
            width: isSnapshotMode ? snapshotSize.width : nil,
            height: isSnapshotMode ? snapshotSize.height : nil,
            alignment: .top
        )
        .frame(
            maxWidth: isSnapshotMode ? nil : .infinity,
            maxHeight: isSnapshotMode ? nil : .infinity,
            alignment: .top
        )
        .launcherPanelSurface(
            surface: resolvedSurface,
            materialStyle: viewModel.surfaceStyle,
            isSnapshotMode: isSnapshotMode,
            cornerRadius: shellCornerRadius,
            hasShadow: gutter > 0
        )
        .capiContainerShape(cornerRadius: shellCornerRadius)
        .padding(scaledGutter)
        .frame(
            width: isSnapshotMode ? snapshotSize.width : nil,
            height: isSnapshotMode ? snapshotSize.height : nil,
            alignment: .center
        )
        .frame(
            maxWidth: isSnapshotMode ? nil : .infinity,
            maxHeight: isSnapshotMode ? nil : .infinity,
            alignment: .center
        )
        .environment(\.capiZoom, scale)
        .environment(\.colorScheme, effectiveColorScheme)
        .preferredColorScheme(explicitPreferredColorScheme)
        .onAppear {
            hoverTracker.lastPointerLocation = NSEvent.mouseLocation
        }
        .onChange(of: viewModel.selectedIndex) { _, _ in
            hoverTracker.lastPointerLocation = NSEvent.mouseLocation
        }
        .transaction { transaction in
            if isSnapshotMode {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    // MARK: - AltTab Aspect-Ratio Centered Tile Rows

    @ViewBuilder
    private func tileGridArea(
        layout: WindowSwitcherTileLayout,
        surface: LauncherSurfacePalette,
        scale z: CGFloat
    ) -> some View {
        if viewModel.entries.isEmpty {
            VStack(spacing: 6.z(z)) {
                Image(systemName: "macwindow")
                    .font(.system(size: 24.z(z), weight: .medium))
                    .foregroundStyle(surface.ink3)
                    .accessibilityHidden(true)

                Text(viewModel.scope == .activeAppWindows ? "当前应用没有可切换的窗口" : "没有可切换的窗口")
                    .font(.system(size: 13.z(z), weight: .medium))
                    .foregroundStyle(surface.ink2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let spacing = WindowSwitcherTileLayout.interTileSpacing.z(z)
            ScrollViewReader { scrollProxy in
                SnapshotSafeScrollView(isSnapshotMode: isSnapshotMode, showsIndicators: false) {
                    VStack(alignment: .center, spacing: spacing) {
                        ForEach(Array(layout.rows.enumerated()), id: \.offset) { _, rowIndices in
                            HStack(alignment: .center, spacing: spacing) {
                                ForEach(rowIndices, id: \.self) { index in
                                    if viewModel.entries.indices.contains(index),
                                       layout.tiles.indices.contains(index)
                                    {
                                        let entry = viewModel.entries[index]
                                        let metrics = layout.tiles[index]
                                        windowTile(
                                            entry: entry,
                                            metrics: metrics,
                                            index: index,
                                            isSelected: index == viewModel.safeSelectedIndex,
                                            surface: surface,
                                            scale: z
                                        )
                                        .id(entry.id)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .onChange(of: viewModel.selectedIndex) { _, _ in
                    guard let selectedID = viewModel.selectedEntry?.id else { return }
                    if let anim = CapiMotion.glidePosition(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode) {
                        withAnimation(anim) {
                            scrollProxy.scrollTo(selectedID, anchor: .center)
                        }
                    } else {
                        scrollProxy.scrollTo(selectedID, anchor: .center)
                    }
                }
            }
        }
    }

    private func windowTile(
        entry: SwitcherWindowEntry,
        metrics: WindowSwitcherTileLayout.TileMetrics,
        index: Int,
        isSelected: Bool,
        surface: LauncherSurfacePalette,
        scale z: CGFloat
    ) -> some View {
        let isHovered = (hoveredEntryID == entry.id)
        let tileRadius = CapiRadius.inner.z(z)
        let tileShape = RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
        let inset = WindowSwitcherTileLayout.tileInset
        let thumbRadius = CapiRadius.concentric(outer: CapiRadius.inner, inset: inset).z(z)
        let thumbShape = RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)

        let tileFill: Color = {
            if isSelected {
                return surface.accentSky.opacity(effectiveColorScheme == .dark ? 0.20 : 0.14)
            }
            if isHovered {
                return surface.hoverBg
            }
            return Color.clear
        }()

        let appIcon = viewModel.appIcons[entry.bundleIdentifier]
        let thumbnail = viewModel.thumbnails[entry.id]
        let thumbW = metrics.thumbnailSize.width.z(z)
        let thumbH = metrics.thumbnailSize.height.z(z)
        let headerTitle = formattedTileTitle(for: entry)

        return Button {
            viewModel.onCommitIndex?(index)
        } label: {
            VStack(alignment: .leading, spacing: WindowSwitcherTileLayout.tileHeaderToThumbGap.z(z)) {
                // 1. AltTab Header ABOVE thumbnail: [20pt Icon] [Title] [Optional Compact Status Icons]
                HStack(spacing: 6.z(z)) {
                    appIconImage(appIcon, size: 20.z(z), surface: surface)

                    Text(headerTitle)
                        .font(.system(size: 12.5.z(z), weight: .medium))
                        .foregroundStyle(isSelected ? surface.ink : surface.ink2)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4.z(z))

                    tileStatusBadges(entry: entry, surface: surface, scale: z)
                }
                .frame(height: WindowSwitcherTileLayout.tileHeaderHeight.z(z), alignment: .center)

                // 2. Large, Crisp, Aspect-Ratio-Preserving Live Thumbnail
                ZStack {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: thumbW, height: thumbH)
                            .clipShape(thumbShape)
                            .shadow(
                                color: Color.black.opacity(effectiveColorScheme == .dark ? 0.34 : 0.18),
                                radius: 5.z(z),
                                x: 0,
                                y: 2.z(z)
                            )
                            .opacity((entry.isMinimized || entry.isHidden) ? 0.58 : 1.0)
                    } else {
                        ZStack {
                            thumbShape
                                .fill(surface.wellBg)
                            appIconImage(appIcon, size: 46.z(z), surface: surface)
                                .opacity((entry.isMinimized || entry.isHidden) ? 0.62 : 0.92)
                        }
                        .frame(width: thumbW, height: thumbH)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .padding(inset.z(z))
            .frame(
                width: metrics.tileWidth.z(z),
                height: metrics.tileHeight.z(z),
                alignment: .top
            )
            .background {
                tileShape
                    .fill(tileFill)
            }
            .overlay {
                if isSelected {
                    tileShape
                        .strokeBorder(
                            increaseContrast ? surface.selectedRowStroke : surface.accentSky,
                            lineWidth: 2.z(z)
                        )
                } else if isHovered {
                    tileShape
                        .strokeBorder(
                            surface.accentSky.opacity(0.45),
                            lineWidth: 1.5.z(z)
                        )
                } else if increaseContrast {
                    tileShape
                        .strokeBorder(surface.cardBorderHC, lineWidth: 1)
                }
            }
            .contentShape(tileShape)
        }
        .buttonStyle(.plain)
        .capiKeyboardBinding("Tab / ` / ↵")
        .onHover { hovering in
            handleCardHover(hovering, entryID: entry.id, index: index)
        }
        .accessibilityLabel("\(entry.appName)，\(entry.displayTitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func formattedTileTitle(for entry: SwitcherWindowEntry) -> String {
        let cleanTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if viewModel.scope == .activeAppWindows {
            return cleanTitle.isEmpty ? entry.appName : cleanTitle
        }
        if cleanTitle.isEmpty || cleanTitle == entry.appName {
            return entry.appName
        }
        return "\(entry.appName) — \(cleanTitle)"
    }

    @ViewBuilder
    private func tileStatusBadges(
        entry: SwitcherWindowEntry,
        surface: LauncherSurfacePalette,
        scale z: CGFloat
    ) -> some View {
        HStack(spacing: 4.z(z)) {
            if let slot = entry.assignedSlot {
                HStack(spacing: 3.z(z)) {
                    Image(systemName: slot.symbolName)
                        .font(.system(size: 9.5.z(z), weight: .semibold))
                        .accessibilityHidden(true)

                    Text(slot.shortTitle)
                        .font(.system(size: 10.z(z), weight: .medium))
                }
                .foregroundStyle(surface.sendFg)
                .padding(.horizontal, 6.z(z))
                .padding(.vertical, 2.z(z))
                .background {
                    Capsule(style: .continuous)
                        .fill(surface.sendBg)
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("已分配\(slot.title)")
            }

            if entry.isOnOtherSpace, let spaceIndex = entry.spaceIndex {
                Text("\(spaceIndex)")
                    .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(surface.ink2)
                    .padding(.horizontal, 5.z(z))
                    .padding(.vertical, 1.5.z(z))
                    .background {
                        RoundedRectangle(cornerRadius: CapiRadius.keycap.z(z), style: .continuous)
                            .fill(surface.pillBg)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("桌面 \(spaceIndex)")
            }

            if entry.isMinimized {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 12.z(z), weight: .medium))
                    .foregroundStyle(surface.ink2)
                    .accessibilityLabel("已最小化")
            } else if entry.isHidden {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 11.z(z), weight: .medium))
                    .foregroundStyle(surface.ink2)
                    .accessibilityLabel("已隐藏")
            }
        }
    }

    private func handleCardHover(_ hovering: Bool, entryID: UInt32, index: Int) {
        guard !isSnapshotMode else { return }
        if !hovering {
            if hoveredEntryID == entryID {
                hoveredEntryID = nil
            }
            return
        }
        hoveredEntryID = entryID
        let currentLoc = NSEvent.mouseLocation
        if let prevLoc = hoverTracker.lastPointerLocation {
            let delta = hypot(currentLoc.x - prevLoc.x, currentLoc.y - prevLoc.y)
            guard delta >= 1.5 else { return }
        }
        hoverTracker.lastPointerLocation = currentLoc
        if viewModel.selectedIndex != index {
            viewModel.onSelectIndex?(index)
        }
    }

    @ViewBuilder
    private func appIconImage(_ image: NSImage?, size: CGFloat, surface: LauncherSurfacePalette) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: size * 0.72, weight: .medium))
                .foregroundStyle(surface.ink2)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Whisper-Quiet Passive Bottom Shortcut Bar (Zero Interactive Buttons)

    private func footerLegendBar(surface: LauncherSurfacePalette, scale z: CGFloat) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(increaseContrast ? surface.hairlineHC : surface.hairline)
                .frame(height: 1)
                .padding(.bottom, 7.z(z))

            HStack(spacing: 8.z(z)) {
                HStack(spacing: 7.z(z)) {
                    footerKeycapHint("1", "左", surface: surface, scale: z)
                    footerKeycapHint("2", "右", surface: surface, scale: z)
                    footerKeycapHint("3", "居中", surface: surface, scale: z)
                    footerKeycapHint("F", "全屏", surface: surface, scale: z)
                    footerKeycapHint("R", "还原", surface: surface, scale: z)
                    if viewModel.hasMultipleDisplays {
                        footerKeycapHint("D", "换屏", surface: surface, scale: z)
                    }
                }

                Spacer(minLength: 8.z(z))

                if let status = viewModel.statusMessage, !status.isEmpty {
                    statusPill(status, surface: surface, scale: z)
                } else if !viewModel.isScreenRecordingGranted && viewModel.thumbnails.isEmpty {
                    statusPill("需开启“录屏与系统录音”以显示窗口实时预览", surface: surface, scale: z)
                } else {
                    HStack(spacing: 7.z(z)) {
                        footerKeycapHint("W", "关闭", surface: surface, scale: z)
                        footerKeycapHint("M", "最小化", surface: surface, scale: z)
                        footerKeycapHint("Q", "退出", surface: surface, scale: z)
                        footerKeycapHint("Esc", "取消", surface: surface, scale: z)
                    }
                }
            }
            .frame(height: 22.z(z))
            .animation(
                CapiMotion.microFade(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                value: viewModel.statusMessage
            )
        }
        .frame(height: WindowSwitcherTileLayout.footerHeight.z(z), alignment: .top)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func statusPill(
        _ message: String,
        surface: LauncherSurfacePalette,
        scale z: CGFloat
    ) -> some View {
        Text(message)
            .font(.system(size: 10.5.z(z), weight: .medium))
            .foregroundStyle(surface.ink)
            .lineLimit(1)
            .padding(.horizontal, 8.z(z))
            .padding(.vertical, 2.5.z(z))
            .background {
                Capsule(style: .continuous)
                    .fill(surface.pillActiveBg)
            }
            .overlay {
                if increaseContrast {
                    Capsule(style: .continuous)
                        .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
    }

    private func footerKeycapHint(
        _ keycap: String,
        _ label: String,
        surface: LauncherSurfacePalette,
        scale z: CGFloat
    ) -> some View {
        HStack(spacing: 3.z(z)) {
            Text(keycap)
                .font(.system(size: 10.z(z), weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(increaseContrast ? Color.primary : surface.ink2)
                .padding(.horizontal, 4.5.z(z))
                .frame(minWidth: 17.z(z), minHeight: 16.z(z))
                .background {
                    RoundedRectangle(cornerRadius: CapiRadius.keycap.z(z), style: .continuous)
                        .fill(surface.pillBg)
                }
                .overlay {
                    if increaseContrast {
                        RoundedRectangle(cornerRadius: CapiRadius.keycap.z(z), style: .continuous)
                            .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                    }
                }

            Text(label)
                .font(.system(size: 10.5.z(z), weight: .medium))
                .foregroundStyle(surface.ink2)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}
