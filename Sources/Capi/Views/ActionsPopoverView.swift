import CapiCore
import SwiftUI

/// Transient floating Contextual Actions Popover (`236pt` wide, `CapiRadius.popover` radius) anchored above `操作 ⌘K`.
struct ActionsPopoverView: View {
    let actions: [ContextualAction]
    let selectedIndex: Int
    let palette: FlexokiPalette
    var surface: LauncherSurfacePalette? = nil
    var isSnapshotMode: Bool = false
    let onSelect: (ContextualAction) -> Void
    let onHover: (Int) -> Void

    @Namespace private var selectionNS
    @Environment(\.capiZoom) private var z
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    init(
        actions: [ContextualAction],
        selectedIndex: Int,
        palette: FlexokiPalette,
        surface: LauncherSurfacePalette? = nil,
        isSnapshotMode: Bool = false,
        onSelect: @escaping (ContextualAction) -> Void,
        onHover: @escaping (Int) -> Void
    ) {
        self.actions = actions
        self.selectedIndex = selectedIndex
        self.palette = palette
        self.surface = surface
        self.isSnapshotMode = isSnapshotMode
        self.onSelect = onSelect
        self.onHover = onHover
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface?.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let primaryFG = resolvedSurface?.ink ?? palette.textPrimary
        let secondaryFG = resolvedSurface?.ink2 ?? palette.textSecondary
        let dangerFG = resolvedSurface?.accentDanger ?? palette.danger
        let dividerColor = increaseContrast
            ? (resolvedSurface?.hairlineHC ?? palette.borderStrong)
            : (resolvedSurface?.hairline ?? palette.border)
        let selectionFill = resolvedSurface?.selectedFill ?? (increaseContrast ? palette.borderStrong : palette.elevated)
        let selectionStroke = resolvedSurface?.selectedRowStroke ?? palette.borderStrong
        let borderColor = increaseContrast
            ? (resolvedSurface?.cardBorderHC ?? palette.borderStrong)
            : (resolvedSurface?.cardBorder ?? palette.borderStrong)
        let popBackground = resolvedSurface?.cardBgOpaque ?? palette.ground
        let outerRadius = CapiRadius.popover.z(z)
        let rowRadius = CapiRadius.popoverRow.z(z)

        let listRows = VStack(alignment: .leading, spacing: 2.z(z)) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                if action.isDestructive && index > 0 && !actions[index - 1].isDestructive {
                    Rectangle()
                        .fill(dividerColor)
                        .frame(height: 1)
                        .padding(.horizontal, 4.z(z))
                        .padding(.vertical, 3.z(z))
                }

                let isSelected = index == selectedIndex
                Button {
                    onSelect(action)
                } label: {
                    HStack(spacing: 8.z(z)) {
                        Image(systemName: action.symbolName)
                            .font(.system(size: 12.z(z), weight: .medium))
                            .frame(width: 16.z(z), alignment: .center)
                            .foregroundStyle(action.isDestructive ? dangerFG : secondaryFG)
                            .accessibilityHidden(true)

                        Text(action.title)
                            .font(.system(size: 12.5.z(z), weight: .medium))
                            .foregroundStyle(action.isDestructive ? dangerFG : primaryFG)
                            .lineLimit(1)

                        Spacer(minLength: 8.z(z))

                        if !action.shortcut.isEmpty {
                            KeycapBadge(text: action.shortcut, palette: palette, surface: resolvedSurface)
                        }
                    }
                    .padding(.horizontal, 8.z(z))
                    .frame(height: 30.z(z))
                    .background {
                        if isSelected {
                            popoverRowSelectionPill(
                                fill: selectionFill,
                                stroke: increaseContrast ? selectionStroke : nil,
                                fallbackRadius: rowRadius
                            )
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(
                    ActionsPopoverRowButtonStyle(
                        reduceMotion: reduceMotion,
                        isSnapshotMode: isSnapshotMode
                    )
                )
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
                .capiKeyboardBinding("↑/↓ · ↵")
                .id(action.id)
                .onHover { inside in
                    if inside {
                        onHover(index)
                    }
                }
            }
        }

        let rowsContent = Group {
            if actions.count > 9 && !isSnapshotMode {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        listRows
                    }
                    .frame(maxHeight: 316.z(z))
                    .onChange(of: selectedIndex) { _, newIdx in
                        if actions.indices.contains(newIdx) {
                            proxy.scrollTo(actions[newIdx].id, anchor: .center)
                        }
                    }
                }
            } else {
                listRows
            }
        }
        .padding(6.z(z))
        .frame(width: 248.z(z).rounded())
        .capiContainerShape(cornerRadius: outerRadius)
        .animation(
            CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
            value: selectedIndex
        )

        popoverSurface(
            content: rowsContent,
            outerRadius: outerRadius,
            popBackground: popBackground,
            borderColor: borderColor,
            increaseContrast: increaseContrast
        )
    }

    @ViewBuilder
    private func popoverRowSelectionPill(
        fill: Color,
        stroke: Color?,
        fallbackRadius: CGFloat
    ) -> some View {
        let baseShape: AnyView = {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                return AnyView(
                    ConcentricRectangle(
                        corners: .concentric(minimum: .fixed(CapiRadius.minConcentric.z(z))),
                        isUniform: true
                    )
                    .fill(fill)
                    .overlay {
                        if let stroke {
                            ConcentricRectangle(
                                corners: .concentric(minimum: .fixed(CapiRadius.minConcentric.z(z))),
                                isUniform: true
                            )
                            .stroke(stroke, lineWidth: 1)
                            .padding(0.5)
                        }
                    }
                )
            }
            #endif
            return AnyView(
                RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                    .fill(fill)
                    .overlay {
                        if let stroke {
                            RoundedRectangle(cornerRadius: fallbackRadius, style: .continuous)
                                .strokeBorder(stroke, lineWidth: 1)
                        }
                    }
            )
        }()

        if !reduceMotion && !isSnapshotMode {
            baseShape
                .matchedGeometryEffect(id: "popoverSel", in: selectionNS)
        } else {
            baseShape
        }
    }

    @ViewBuilder
    private func popoverSurface<Content: View>(
        content: Content,
        outerRadius: CGFloat,
        popBackground: Color,
        borderColor: Color,
        increaseContrast _: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: outerRadius, style: .continuous)

        // Compliant in-panel L4 overlay (§2.3 & Gate G-11: no glass stacked inside an already-glass shell).
        content
            .background {
                shape.fill(popBackground)
            }
            .overlay {
                shape
                    .strokeBorder(borderColor, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(
                color: isSnapshotMode ? .clear : palette.popoverShadow,
                radius: isSnapshotMode ? 0 : (palette.isDark ? 16 : 14).z(z),
                x: 0,
                y: isSnapshotMode ? 0 : (palette.isDark ? 10 : 8).z(z)
            )
    }
}

private struct ActionsPopoverRowButtonStyle: ButtonStyle {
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
