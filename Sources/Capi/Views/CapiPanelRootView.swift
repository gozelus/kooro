import CapiCore
import SwiftUI

/// Top-level adaptive panel shell switching between the `560pt` Liquid Glass Titanium Mascot
/// Root Launcher and the `660pt` Clipboard History workstation, with an anchored `⌘K` Contextual
/// Actions Popover, transient launcher status toast (`F-7b`/`M-24`), concentric container shape
/// (`P-14`), and animated grow/shrink geometry (`P-07`, `P-08`).
struct CapiPanelRootView: View {
    @Bindable var model: CapiAppModel
    var forcedColorScheme: ColorScheme?
    var zoomState: PanelZoomState? = nil
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var explicitPreferredColorScheme: ColorScheme? {
        if let forcedColorScheme {
            return forcedColorScheme
        }
        switch model.preferences.themeMode {
        case .darkInk: return .dark
        case .lightPaper: return .light
        case .system: return nil
        }
    }

    private var effectiveColorScheme: ColorScheme {
        explicitPreferredColorScheme ?? systemColorScheme
    }

    private var increaseContrast: Bool {
        contrast == .increased
    }

    private var palette: FlexokiPalette {
        let base: FlexokiPalette = (effectiveColorScheme == .dark) ? .dark : .light
        return base.resolved(increaseContrast: increaseContrast)
    }

    private var launcherSurface: LauncherSurfacePalette {
        let base: LauncherSurfacePalette = (effectiveColorScheme == .dark) ? .smokedDark : .frostedLight
        return base.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        let width = model.desiredPanelWidth
        let height = model.desiredPanelHeight
        let gutter: CGFloat = model.isSnapshotMode ? 0 : LauncherPanel.shadowGutter

        let logicalWidth = width + gutter * 2.0
        let logicalHeight = height + gutter * 2.0
        let effectiveScale: CGFloat = model.isSnapshotMode ? 1.0 : (zoomState?.effectiveScale ?? 1.0)
        let scaledGutter = (gutter * effectiveScale).rounded()
        let windowWidth = (logicalWidth * effectiveScale).rounded()
        let windowHeight = (logicalHeight * effectiveScale).rounded()
        let scaledCardWidth = windowWidth - scaledGutter * 2.0
        let scaledCardHeight = windowHeight - scaledGutter * 2.0
        let shellCornerRadius = CapiRadius.shell.z(effectiveScale)
        let glassSurfaceOrNil: LauncherSurfacePalette? = (model.preferences.materialStyle == .liquidGlass)
            ? launcherSurface
            : nil

        return ZStack(alignment: .bottomTrailing) {
            ZStack {
                Group {
                    switch model.surfaceMode {
                    case .launcher:
                        RootLauncherView(model: model, palette: palette, surface: launcherSurface)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .clipboard:
                        ClipboardHistoryView(
                            model: model,
                            palette: palette,
                            surface: glassSurfaceOrNil
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .id(model.surfaceMode)
                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion, scale: 0.98))
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.surfaceMode
                )

                // Launcher transient status toast overlay (F-7b, M-24)
                if model.surfaceMode == .launcher,
                   let statusMessage = model.statusMessage,
                   !statusMessage.isEmpty
                {
                    launcherStatusToast(message: statusMessage, scale: effectiveScale)
                        .padding(.horizontal, 16.z(effectiveScale))
                        .padding(.bottom, 10.z(effectiveScale))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .allowsHitTesting(false)
                        .id(statusMessage)
                        .transition(
                            CapiMotion.popTransition(
                                reduceMotion: reduceMotion,
                                scale: 0.96,
                                anchor: .bottom
                            )
                        )
                }
            }
            .frame(width: scaledCardWidth, height: scaledCardHeight, alignment: .top)
            .launcherPanelSurface(
                surface: launcherSurface,
                materialStyle: model.preferences.materialStyle,
                isSnapshotMode: model.isSnapshotMode,
                cornerRadius: shellCornerRadius,
                hasShadow: gutter > 0
            )
            .capiContainerShape(cornerRadius: shellCornerRadius)
            .animation(
                model.statusMessage != nil
                    ? CapiMotion.present(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode)
                    : CapiMotion.dismiss(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: model.statusMessage
            )

            if model.isActionsPopoverOpen {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.isActionsPopoverOpen = false
                    }

                ActionsPopoverView(
                    actions: model.currentContextualActions,
                    selectedIndex: model.selectedActionIndex,
                    palette: palette,
                    surface: glassSurfaceOrNil,
                    isSnapshotMode: model.isSnapshotMode,
                    onSelect: { action in
                        model.executeContextualAction(action)
                    },
                    onHover: { index in
                        model.selectedActionIndex = index
                    }
                )
                .padding(.trailing, 10.z(effectiveScale))
                .padding(.bottom, (model.surfaceMode == .clipboard ? 40 : 12).z(effectiveScale))
                .transition(
                    CapiMotion.popTransition(
                        reduceMotion: reduceMotion,
                        scale: 0.96,
                        anchor: .bottomTrailing
                    )
                )
            }
        }
        .frame(width: scaledCardWidth, height: scaledCardHeight)
        .animation(
            CapiMotion.layout(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.desiredPanelWidth
        )
        .animation(
            CapiMotion.layout(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.desiredPanelHeight
        )
        .animation(
            model.isActionsPopoverOpen
                ? CapiMotion.present(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode)
                : CapiMotion.dismiss(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.isActionsPopoverOpen
        )
        .padding(scaledGutter)
        .frame(
            width: model.isSnapshotMode ? windowWidth : nil,
            height: model.isSnapshotMode ? windowHeight : nil,
            alignment: .top
        )
        .frame(
            maxWidth: model.isSnapshotMode ? nil : .infinity,
            maxHeight: model.isSnapshotMode ? nil : .infinity,
            alignment: .top
        )
        .environment(\.capiZoom, effectiveScale)
        .environment(\.colorScheme, effectiveColorScheme)
        .preferredColorScheme(explicitPreferredColorScheme)
        .transaction { transaction in
            if model.isSnapshotMode {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    private func launcherStatusToast(message: String, scale: CGFloat) -> some View {
        let isWarning = model.statusToastStyle == .warning
        let iconName = isWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
        let iconColor = isWarning ? launcherSurface.accentAmber : launcherSurface.accentGreen
        return HStack(spacing: 6.z(scale)) {
            Image(systemName: iconName)
                .font(.system(size: 11.5.z(scale), weight: .semibold))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)

            Text(message)
                .font(.system(size: 11.5.z(scale), weight: .medium))
                .foregroundStyle(launcherSurface.ink)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12.z(scale))
        .padding(.vertical, 6.z(scale))
        .background {
            Capsule(style: .circular)
                .fill(launcherSurface.panelOpaqueFallback)
        }
        .overlay {
            Capsule(style: .circular)
                .strokeBorder(
                    increaseContrast ? launcherSurface.pillBorderHC : launcherSurface.pillActiveBorder,
                    lineWidth: 1
                )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
    }
}
