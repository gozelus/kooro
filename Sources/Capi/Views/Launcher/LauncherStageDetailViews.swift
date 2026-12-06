import AppKit
import CapiCore
import SwiftUI

// MARK: - Concentric Stage Card Helpers (`CapiRadius.inner` = 14pt, macOS 26 ConcentricRectangle)

@ViewBuilder
private func stageCardFill(_ fill: Color, zoom z: CGFloat) -> some View {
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
private func stageCardStroke(_ stroke: Color, zoom z: CGFloat) -> some View {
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

private struct StagePillButtonStyle: ButtonStyle {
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

// MARK: - Stage 2: Live Running Worker Detail View

struct LauncherRunningStageView: View {
    @Bindable var model: CapiAppModel
    let workerID: UUID
    let surface: LauncherSurfacePalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var liveWorker: ActiveWorkerInfo? {
        model.activeWorkers.first(where: { $0.id == workerID })
    }

    private var cancelledSnapshot: CockpitActiveWorker? {
        model.cancelledWorkersInStage[workerID]
    }

    private var isStopped: Bool {
        liveWorker == nil && cancelledSnapshot != nil
    }

    private var titleText: String {
        liveWorker?.title ?? cancelledSnapshot?.title ?? "后台排查任务"
    }

    private var harnessLabel: String {
        if let worker = liveWorker {
            return CapiAppModel.shortHarnessName(worker.harness)
        }
        return cancelledSnapshot?.harnessName ?? model.cockpitAgentConfig.selectedHarnessShortName
    }

    private var elapsedSeconds: Int {
        if let worker = liveWorker {
            return max(0, Int(model.tickerNow.timeIntervalSince(worker.startedAt).rounded(.down)))
        }
        return cancelledSnapshot?.elapsedSeconds ?? 0
    }

    private var liveOutputTailLines: [String] {
        let raw = liveWorker?.liveOutput ?? cancelledSnapshot?.livePreview ?? ""
        return raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(6)
            .map { $0 }
    }

    private var liveOutputPreview: String {
        let lastLine = liveOutputTailLines.last
        if isStopped {
            return lastLine ?? "已中止本次运行"
        }
        return lastLine ?? "只读采样分析中"
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let guardrailCount = model.guardrailsPreviewLines.count
        let firstGuardrail = model.guardrailsPreviewLines.first ?? "常驻红线生效"
        let config = model.cockpitAgentConfig
        let notes = model.workerSteeringNotes[workerID] ?? []
        let formattedElapsed = CockpitDurationFormatter.format(seconds: elapsedSeconds)

        VStack(alignment: .leading, spacing: 10.z(z)) {
            HStack(spacing: 10.z(z)) {
                VStack(alignment: .leading, spacing: 2.z(z)) {
                    Text(titleText)
                        .font(.system(size: 13.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(1)

                    HStack(spacing: 4.z(z)) {
                        Text("\(harnessLabel) ·")
                            .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                        Text(formattedElapsed)
                            .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                            .monospacedDigit()
                            .contentTransition(
                                reduceMotion || model.isSnapshotMode
                                    ? .opacity
                                    : .numericText(countsDown: false)
                            )
                            .animation(
                                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                                value: elapsedSeconds
                            )
                    }
                    .foregroundStyle(resolvedSurface.ink2)
                }

                Spacer(minLength: 8.z(z))

                HStack(spacing: 6.z(z)) {
                    headPill(
                        title: "↗ 驾驶舱",
                        shortcut: "⌘O",
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    ) {
                        model.openCockpitFromLauncher()
                    }

                    headPill(
                        title: isStopped ? "已停止" : "停止",
                        isDisabled: isStopped,
                        shortcut: "⌘.",
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    ) {
                        model.stopWorkerFromLauncher(workerID: workerID)
                    }
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                        value: isStopped
                    )
                }
            }
            .padding(.horizontal, 4.z(z))

            HStack(spacing: 8.z(z)) {
                metricCard(
                    kicker: "红线保护",
                    kickerTrailing: nil,
                    main: guardrailCount > 0 ? "\(guardrailCount) 条规则" : "已启用",
                    sub: firstGuardrail,
                    isHighlighted: false,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )

                metricCard(
                    kicker: "执行引擎",
                    kickerTrailing: nil,
                    main: harnessLabel,
                    sub: "\(config.compactModelShortLabel) · \(config.effortShortLabel)",
                    isHighlighted: false,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )

                metricCard(
                    kicker: "实时状态",
                    kickerTrailing: formattedElapsed,
                    main: isStopped ? "已停止" : "运行中",
                    sub: liveOutputPreview,
                    isHighlighted: !isStopped,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: isStopped
            )

            if !liveOutputTailLines.isEmpty {
                VStack(alignment: .leading, spacing: 5.z(z)) {
                    HStack(spacing: 6.z(z)) {
                        Image(systemName: isStopped ? "stop.circle.fill" : "waveform")
                            .font(.system(size: 10.5.z(z), weight: .semibold))
                            .foregroundStyle(isStopped ? resolvedSurface.ink3 : resolvedSurface.accentSky)
                            .contentTransition(.symbolEffect(.replace))
                            .symbolEffect(
                                .variableColor.iterative,
                                options: .repeating,
                                isActive: !isStopped && !reduceMotion && !model.isSnapshotMode
                            )
                            .accessibilityHidden(true)

                        Text("实时输出流")
                            .font(.system(size: 10.5.z(z), weight: .semibold))
                            .foregroundStyle(resolvedSurface.ink2)

                        Spacer(minLength: 4.z(z))

                        HStack(spacing: 2.z(z)) {
                            Text("最新")
                            Text("\(liveOutputTailLines.count)")
                                .monospacedDigit()
                                .contentTransition(
                                    reduceMotion || model.isSnapshotMode
                                        ? .opacity
                                        : .numericText(countsDown: false)
                                )
                                .animation(
                                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                                    value: liveOutputTailLines.count
                                )
                            Text("行")
                        }
                        .font(.system(size: 10.z(z), weight: .regular, design: .monospaced))
                        .foregroundStyle(resolvedSurface.ink3)
                    }

                    if model.isSnapshotMode {
                        Text(liveOutputTailLines.joined(separator: "\n"))
                            .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                            .lineSpacing(3.z(z))
                            .foregroundStyle(resolvedSurface.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            Text(liveOutputTailLines.joined(separator: "\n"))
                                .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                                .lineSpacing(3.z(z))
                                .foregroundStyle(resolvedSurface.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .defaultScrollAnchor(.bottom)
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxHeight: 92.z(z))
                        .animation(
                            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                            value: liveOutputTailLines.count
                        )
                    }
                }
                .padding(.horizontal, 11.z(z))
                .padding(.vertical, 9.z(z))
                .background {
                    stageCardFill(resolvedSurface.cardBg, zoom: z)
                }
                .overlay {
                    stageCardStroke(
                        increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder,
                        zoom: z
                    )
                    .allowsHitTesting(false)
                }
                .transition(.opacity)
            }

            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 6.z(z)) {
                    ForEach(notes) { note in
                        Rectangle()
                            .fill(increaseContrast ? resolvedSurface.hairlineHC : resolvedSurface.hairline)
                            .frame(height: 1)

                        HStack {
                            HStack(spacing: 4.z(z)) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.z(z), weight: .semibold))
                                    .foregroundStyle(resolvedSurface.ink3)
                                    .accessibilityHidden(true)
                                Text(note.text)
                                    .font(.system(size: 11.5.z(z), weight: .regular))
                                    .foregroundStyle(resolvedSurface.ink2)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8.z(z))
                            Text(note.elapsed)
                                .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(resolvedSurface.ink2)
                        }
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
                    }
                }
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: notes.map(\.id)
                )
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: liveOutputTailLines.isEmpty
        )
    }

    private func metricCard(
        kicker: String,
        kickerTrailing: String?,
        main: String,
        sub: String,
        isHighlighted: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let borderStroke: Color = {
            if isHighlighted {
                return Color.accentColor.opacity(increaseContrast ? 0.80 : 0.45)
            }
            return increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder
        }()

        return VStack(alignment: .leading, spacing: 4.z(z)) {
            HStack {
                Text(kicker)
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink3)
                Spacer(minLength: 4.z(z))
                if let kickerTrailing {
                    Text(kickerTrailing)
                        .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedSurface.ink3)
                        .contentTransition(
                            reduceMotion || model.isSnapshotMode
                                ? .opacity
                                : .numericText(countsDown: false)
                        )
                        .animation(
                            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                            value: kickerTrailing
                        )
                }
            }

            Text(main)
                .font(.system(size: 13.5.z(z), weight: .semibold))
                .foregroundStyle(resolvedSurface.ink)
                .lineLimit(1)
                .contentTransition(.opacity)

            Text(sub)
                .font(.system(size: 11.z(z), weight: .regular))
                .foregroundStyle(resolvedSurface.ink2)
                .lineLimit(1)
        }
        .padding(.horizontal, 10.z(z))
        .padding(.top, 10.z(z))
        .padding(.bottom, 9.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            stageCardFill(resolvedSurface.cardBg, zoom: z)
        }
        .overlay {
            stageCardStroke(borderStroke, zoom: z)
                .allowsHitTesting(false)
        }
    }

    private func headPill(
        title: String,
        isDisabled: Bool = false,
        shortcut: String,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(isDisabled ? resolvedSurface.ink3 : resolvedSurface.ink)
                .contentTransition(.opacity)
                .padding(.horizontal, 10.z(z))
                .frame(height: 25.z(z))
                .background {
                    Capsule()
                        .fill(resolvedSurface.pillBg)
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                            lineWidth: 1
                        )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
        .capiKeyboardBinding(shortcut)
        .disabled(isDisabled)
    }
}

// MARK: - Stage 3: Inline Fast Answer View

struct LauncherFastStageView: View {
    @Bindable var model: CapiAppModel
    let surface: LauncherSurfacePalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var isAnswering: Bool {
        model.assistantInlineMode == .answering
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        VStack(alignment: .leading, spacing: 10.z(z)) {
            if isAnswering {
                shimmerSkeleton(resolvedSurface: resolvedSurface)
                    .transition(.opacity)
            } else {
                settledContent(resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: isAnswering
        )
    }

    private func shimmerSkeleton(resolvedSurface: LauncherSurfacePalette) -> some View {
        VStack(alignment: .leading, spacing: 9.z(z)) {
            skeletonBar(width: 190.z(z), height: 12.z(z), resolvedSurface: resolvedSurface)
            skeletonBar(width: nil, height: 56.z(z), resolvedSurface: resolvedSurface)
            skeletonBar(width: 300.z(z), height: 12.z(z), resolvedSurface: resolvedSurface)
        }
        .padding(.vertical, 2.z(z))
    }

    private func skeletonBar(
        width: CGFloat?,
        height: CGFloat,
        resolvedSurface: LauncherSurfacePalette
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: CapiRadius.iconTile.z(z), style: .continuous)
        return Group {
            if model.isSnapshotMode || reduceMotion {
                shape
                    .fill(resolvedSurface.cardBg)
            } else {
                shape
                    .fill(resolvedSurface.cardBg)
                    .phaseAnimator([false, true]) { content, bright in
                        content.opacity(bright ? 1.0 : 0.55)
                    } animation: { _ in
                        CapiMotion.standard(reduceMotion: false, isSnapshot: false)
                    }
            }
        }
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .frame(height: height)
    }

    private func settledContent(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let hasError = !(model.assistantErrorMessage ?? "").isEmpty

        return VStack(alignment: .leading, spacing: 10.z(z)) {
            HStack(spacing: 10.z(z)) {
                VStack(alignment: .leading, spacing: 2.z(z)) {
                    Text(model.lastFastQuery.isEmpty ? "本地记忆速答" : model.lastFastQuery)
                        .font(.system(size: 13.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(1)

                    Group {
                        if model.isStreamingInlineAnswer {
                            HStack(spacing: 4.z(z)) {
                                Text("正在流式生成")
                                Image(systemName: "ellipsis")
                                    .symbolEffect(
                                        .variableColor.iterative,
                                        options: .repeating,
                                        isActive: !reduceMotion && !model.isSnapshotMode
                                    )
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(resolvedSurface.accentSky)
                            .transition(.opacity)
                        } else if model.assistantSourceCitations.isEmpty {
                            Text("本地记忆库")
                                .foregroundStyle(resolvedSurface.ink2)
                                .transition(.opacity)
                        } else {
                            HStack(spacing: 2.z(z)) {
                                Text("命中")
                                Text("\(model.assistantSourceCitations.count)")
                                    .monospacedDigit()
                                    .contentTransition(
                                        reduceMotion || model.isSnapshotMode
                                            ? .opacity
                                            : .numericText(countsDown: false)
                                    )
                                    .animation(
                                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                                        value: model.assistantSourceCitations.count
                                    )
                                Text("条本地记录")
                            }
                            .foregroundStyle(resolvedSurface.ink2)
                            .transition(.opacity)
                        }
                    }
                    .font(.system(size: 11.z(z), weight: .regular))
                }
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.isStreamingInlineAnswer
                )

                Spacer(minLength: 8.z(z))

                HStack(spacing: 6.z(z)) {
                    if model.isStreamingInlineAnswer {
                        pillButton(
                            title: "停止",
                            shortcut: "⌘.",
                            resolvedSurface: resolvedSurface,
                            increaseContrast: increaseContrast
                        ) {
                            model.stopInlineAssistantAnswer()
                        }
                        .transition(.opacity)
                    } else {
                        if !model.assistantAnswerMarkdown.isEmpty {
                            pillButton(
                                title: "存入记忆",
                                shortcut: "⌘S",
                                resolvedSurface: resolvedSurface,
                                increaseContrast: increaseContrast
                            ) {
                                model.saveAssistantConclusionToMemory(
                                    title: model.lastFastQuery,
                                    markdown: model.assistantAnswerMarkdown
                                )
                            }
                            .transition(.opacity)

                            pillButton(
                                title: "复制",
                                shortcut: "⇧⌘C",
                                resolvedSurface: resolvedSurface,
                                increaseContrast: increaseContrast
                            ) {
                                model.copyInlineAssistantAnswer()
                            }
                            .transition(.opacity)
                        }

                        if !model.lastFastQuery.isEmpty {
                            pillButton(
                                title: "转后台 ⌘↵",
                                shortcut: "⌘↵",
                                resolvedSurface: resolvedSurface,
                                increaseContrast: increaseContrast
                            ) {
                                model.dispatchPromptToBackgroundFromLauncher(model.lastFastQuery)
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.isStreamingInlineAnswer
                )
            }
            .padding(.horizontal, 4.z(z))

            Group {
                if let error = model.assistantErrorMessage, !error.isEmpty {
                    HStack(alignment: .top, spacing: 8.z(z)) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12.z(z), weight: .medium))
                            .foregroundStyle(resolvedSurface.accentDanger)
                            .accessibilityHidden(true)
                        Text(error)
                            .font(.system(size: 12.5.z(z), weight: .regular))
                            .foregroundStyle(resolvedSurface.accentDanger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11.z(z))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        stageCardFill(resolvedSurface.cardBg, zoom: z)
                    }
                    .overlay {
                        stageCardStroke(
                            increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder,
                            zoom: z
                        )
                        .allowsHitTesting(false)
                    }
                    .transition(.opacity)
                } else {
                    ScrollableOrFitMarkdownCard(
                        markdown: model.assistantAnswerMarkdown,
                        omitTitleIfMatching: nil,
                        surface: resolvedSurface,
                        maxBodyHeight: 168,
                        isSnapshotMode: model.isSnapshotMode
                    )
                    .transition(.opacity)
                }
            }
            .animation(
                CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                value: hasError
            )

            if !model.assistantSourceCitations.isEmpty {
                HStack(spacing: 6.z(z)) {
                    ForEach(Array(model.assistantSourceCitations.prefix(3).enumerated()), id: \.element.id) { idx, citation in
                        Button {
                            model.openFileAtPath(citation.filePath)
                        } label: {
                            HStack(spacing: 5.z(z)) {
                                Image(systemName: "doc.text")
                                    .font(.system(size: 10.z(z), weight: .medium))
                                    .foregroundStyle(resolvedSurface.ink2)
                                    .accessibilityHidden(true)
                                Text(citation.title)
                                    .font(.system(size: 11.z(z), weight: .medium))
                                    .foregroundStyle(resolvedSurface.ink)
                                    .lineLimit(1)
                                Text(citation.dateLabel)
                                    .font(.system(size: 10.z(z), weight: .regular, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(resolvedSurface.ink2)
                            }
                            .padding(.horizontal, 8.z(z))
                            .frame(height: 22.z(z))
                            .background {
                                Capsule()
                                    .fill(resolvedSurface.pillBg)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                                        lineWidth: 1
                                    )
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                        .capiKeyboardBinding("⌘\(idx + 1)")
                    }
                    Spacer(minLength: 0)
                }
                .transition(.opacity)
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.assistantSourceCitations.map(\.id)
        )
    }

    private func pillButton(
        title: String,
        shortcut: String,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(resolvedSurface.ink)
                .padding(.horizontal, 10.z(z))
                .frame(height: 25.z(z))
                .background {
                    Capsule()
                        .fill(resolvedSurface.pillBg)
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                            lineWidth: 1
                        )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
        .capiKeyboardBinding(shortcut)
    }
}

// MARK: - Stage 4: Completed Recall & Action Approval View

struct LauncherRecallStageView: View {
    @Bindable var model: CapiAppModel
    let entryID: UUID
    let surface: LauncherSurfacePalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var entry: TimelineEntry? {
        model.timelineEntries.first(where: { $0.id == entryID })
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        VStack(alignment: .leading, spacing: 10.z(z)) {
            if let entry {
                recallHeader(entry, resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                recallBody(entry, resolvedSurface: resolvedSurface)
                approvalReceiptList(entry, resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
            } else {
                Text("记录已归档")
                    .font(.system(size: 12.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink2)
                    .padding(.vertical, 8.z(z))
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
    }

    private func recallHeader(
        _ entry: TimelineEntry,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let title = CapiAppModel.launcherTitle(for: entry, in: model.timelineEntries)

        return HStack(spacing: 10.z(z)) {
            VStack(alignment: .leading, spacing: 2.z(z)) {
                Text(title)
                    .font(.system(size: 13.z(z), weight: .semibold))
                    .foregroundStyle(resolvedSurface.ink)
                    .lineLimit(1)

                Text(CapiAppModel.launcherRecallSubtitle(for: entry, now: model.tickerNow))
                    .font(.system(size: 11.z(z), weight: .regular))
                    .foregroundStyle(resolvedSurface.ink2)
            }

            Spacer(minLength: 8.z(z))

            HStack(spacing: 6.z(z)) {
                recallHeadPill(
                    title: "存入记忆",
                    shortcut: "⌘S",
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                ) {
                    model.saveAssistantConclusionToMemory(title: title, markdown: entry.text)
                }

                if let path = entry.sourceFilePath, !path.isEmpty {
                    recallHeadPill(
                        title: "↗ 原文",
                        shortcut: "⌘O",
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    ) {
                        model.openFileAtPath(path)
                    }
                } else {
                    recallHeadPill(
                        title: "复制",
                        shortcut: "⇧⌘C",
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    ) {
                        model.copyMarkdownText(entry.text)
                    }
                }

                recallHeadPill(
                    title: "已阅",
                    shortcut: "⌘D",
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                ) {
                    model.markLauncherEntryRead(entry.id)
                }
            }
        }
        .padding(.horizontal, 4.z(z))
    }

    private func recallBody(
        _ entry: TimelineEntry,
        resolvedSurface: LauncherSurfacePalette
    ) -> some View {
        let title = CapiAppModel.launcherTitle(for: entry, in: model.timelineEntries)
        return ScrollableOrFitMarkdownCard(
            markdown: entry.text,
            omitTitleIfMatching: title,
            surface: resolvedSurface,
            maxBodyHeight: entry.proposedActions.isEmpty ? 210 : 140,
            isSnapshotMode: model.isSnapshotMode
        )
    }

    @ViewBuilder
    private func approvalReceiptList(
        _ entry: TimelineEntry,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        if !entry.proposedActions.isEmpty {
            ForEach(entry.proposedActions.prefix(2)) { proposed in
                let rawResolution = entry.actionResolutions[proposed.id] ?? .pending
                let mappedResolution: CockpitActionResolution = {
                    switch rawResolution {
                    case .pending: return .pending
                    case .approved: return .approved
                    case .ignored: return .ignored
                    case .guardrailed: return .guardrailed
                    }
                }()
                let cockpitAction = CockpitProposedAction(
                    id: proposed.id.uuidString,
                    title: proposed.title,
                    command: proposed.command,
                    targetEntity: proposed.targetEntity,
                    isDestructive: proposed.isDestructive,
                    resolution: mappedResolution,
                    resolutionNote: entry.actionNotes[proposed.id]
                )

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(increaseContrast ? resolvedSurface.hairlineHC : resolvedSurface.hairline)
                        .frame(height: 1)
                        .padding(.bottom, 8.z(z))

                    HStack(spacing: 9.z(z)) {
                        statusSymbol(for: rawResolution, resolvedSurface: resolvedSurface)

                        VStack(alignment: .leading, spacing: 1.z(z)) {
                            Text(resolvedTitle(proposed: proposed, resolution: rawResolution))
                                .font(.system(size: 12.5.z(z), weight: .medium))
                                .foregroundStyle(resolvedSurface.ink)
                                .lineLimit(1)
                                .contentTransition(.opacity)

                            Text(entry.actionNotes[proposed.id] ?? proposed.command)
                                .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                                .foregroundStyle(resolvedSurface.ink2)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8.z(z))

                        Group {
                            if rawResolution == .pending {
                                HStack(spacing: 6.z(z)) {
                                    Button("允许") {
                                        model.resolveLauncherApproval(
                                            entryID: entry.id,
                                            action: cockpitAction,
                                            resolution: .approved
                                        )
                                    }
                                    .capiGlassPillButton(
                                        prominent: true,
                                        shape: .capsule,
                                        tintKind: proposed.isDestructive ? .destructive : .accent,
                                        reduceMotion: reduceMotion,
                                        isSnapshotMode: model.isSnapshotMode
                                    )
                                    .capiKeyboardBinding("⌘↵")

                                    recallHeadPill(
                                        title: "跳过",
                                        shortcut: "⌘I",
                                        resolvedSurface: resolvedSurface,
                                        increaseContrast: increaseContrast
                                    ) {
                                        model.resolveLauncherApproval(
                                            entryID: entry.id,
                                            action: cockpitAction,
                                            resolution: .ignored
                                        )
                                    }

                                    recallHeadPill(
                                        title: "别碰此项",
                                        shortcut: "⌘G",
                                        resolvedSurface: resolvedSurface,
                                        increaseContrast: increaseContrast
                                    ) {
                                        model.resolveLauncherApproval(
                                            entryID: entry.id,
                                            action: cockpitAction,
                                            resolution: .guardrailed
                                        )
                                    }
                                }
                                .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                            } else {
                                Text(resolutionBadgeLabel(rawResolution))
                                    .font(.system(size: 11.z(z), weight: .medium))
                                    .foregroundStyle(resolvedSurface.ink2)
                                    .padding(.horizontal, 9.z(z))
                                    .frame(height: 22.z(z))
                                    .background {
                                        Capsule()
                                            .fill(resolvedSurface.pillBg)
                                    }
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                                                lineWidth: 1
                                            )
                                    }
                                    .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                            }
                        }
                        .animation(
                            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                            value: rawResolution
                        )
                    }
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                        value: rawResolution
                    )
                }
            }
        }
    }

    private func statusSymbol(
        for resolution: ActionResolutionState,
        resolvedSurface: LauncherSurfacePalette
    ) -> some View {
        let symbolName: String = {
            switch resolution {
            case .pending: return "exclamationmark.circle.fill"
            case .approved: return "checkmark.circle.fill"
            case .ignored, .guardrailed: return "minus.circle.fill"
            }
        }()
        let tint: Color = {
            switch resolution {
            case .pending: return resolvedSurface.accentAmber
            case .approved: return resolvedSurface.accentGreen
            case .ignored, .guardrailed: return resolvedSurface.ink2
            }
        }()
        let side = 24.z(z).rounded()

        return Image(systemName: symbolName)
            .font(.system(size: 18.z(z), weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }

    private func resolvedTitle(proposed: ProposedAction, resolution: ActionResolutionState) -> String {
        switch resolution {
        case .pending:
            return proposed.title
        case .approved:
            return "已执行：\(proposed.title)"
        case .ignored:
            return "已跳过：\(proposed.title)"
        case .guardrailed:
            return "已写入红线：\(proposed.targetEntity)"
        }
    }

    private func resolutionBadgeLabel(_ resolution: ActionResolutionState) -> String {
        switch resolution {
        case .pending: return "待确认"
        case .approved: return "已完成"
        case .ignored: return "已跳过"
        case .guardrailed: return "GUARDRAILS"
        }
    }

    private func recallHeadPill(
        title: String,
        shortcut: String,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(resolvedSurface.ink)
                .padding(.horizontal, 10.z(z))
                .frame(height: 25.z(z))
                .background {
                    Capsule()
                        .fill(resolvedSurface.pillBg)
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                            lineWidth: 1
                        )
                }
                .contentShape(Capsule())
        }
        .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
        .capiKeyboardBinding(shortcut)
    }
}

/// Fits short Markdown answers tightly to intrinsic wrapped height without dead space,
/// switching cleanly to a capped scrollable box when content exceeds `maxBodyHeight`
/// without ever getting stuck after content shrinks or changes.
struct ScrollableOrFitMarkdownCard: View {
    let markdown: String
    let omitTitleIfMatching: String?
    let surface: LauncherSurfacePalette
    let maxBodyHeight: CGFloat
    let isSnapshotMode: Bool

    @State private var measuredTextHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let scaledMaxH = maxBodyHeight.z(z)
        let clampedHeight = measuredTextHeight > 0 ? min(measuredTextHeight, scaledMaxH) : nil
        let heightBucket = Int(((clampedHeight ?? 0) / 8.0).rounded())
        let textView = LauncherMarkdownTextView(
            source: markdown,
            color: resolvedSurface.ink,
            fontSize: 12.5,
            omitTitleIfMatching: omitTitleIfMatching
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)

        Group {
            if isSnapshotMode {
                textView
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: scaledMaxH, alignment: .topLeading)
                    .clipped()
            } else {
                ZStack(alignment: .topLeading) {
                    // Hidden intrinsic measurement view keeps height accurate on both grow and shrink.
                    textView
                        .fixedSize(horizontal: false, vertical: true)
                        .opacity(0)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .background {
                            GeometryReader { proxy in
                                Color.clear
                                    .onAppear {
                                        measuredTextHeight = proxy.size.height
                                    }
                                    .onChange(of: proxy.size.height) { _, newHeight in
                                        measuredTextHeight = newHeight
                                    }
                            }
                        }
                        .frame(maxHeight: scaledMaxH, alignment: .topLeading)
                        .clipped()

                    ScrollView(.vertical, showsIndicators: measuredTextHeight > scaledMaxH + 1) {
                        textView
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: clampedHeight)
                }
                .animation(
                    CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: isSnapshotMode),
                    value: heightBucket
                )
            }
        }
        .padding(11.z(z))
        .background {
            stageCardFill(resolvedSurface.cardBg, zoom: z)
        }
        .overlay {
            stageCardStroke(
                increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder,
                zoom: z
            )
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Stage 5: Live Meeting Recording & Finalization View

struct LauncherMeetingStageView: View {
    @Bindable var model: CapiAppModel
    let surface: LauncherSurfacePalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var titleText: String {
        if model.isFinalizingMeeting {
            return model.activeMeetingTitle.map { "正在整理：\($0)" } ?? "正在整理会议纪要…"
        }
        if model.meetingErrorMessage != nil, !model.isMeetingRecording {
            return "会议录音未能启动"
        }
        return model.activeMeetingTitle ?? "双轨会议录音"
    }

    private var channelSummary: (main: String, sub: String) {
        if model.isMeetingRecording {
            return model.isMeetingSystemAudioCaptured
                ? ("双轨混录", "麦克风 [我] + 系统声")
                : ("单轨麦克风", "仅本地麦克风")
        }
        if model.isFinalizingMeeting {
            return ("已完成采集", "正在生成纪要与待办")
        }
        return ("未开始", "按 Return 重试，或按 ⇧⌘P 授权麦克风")
    }

    private var transcriptSummary: (main: String, sub: String) {
        if model.isFinalizingMeeting {
            return ("转写整理中", model.meetingFinalizingStatusLabel ?? "提取纪要与待办")
        }
        if let warning = model.meetingWarningMessage, !warning.isEmpty {
            return ("仅录音频", "未开启语音识别权限")
        }
        if model.isMeetingRecording {
            return ("实时转写", "离线中文/英文识别")
        }
        return ("需授权", "检查系统隐私权限")
    }

    private var meetingBannerKey: Int {
        if let err = model.meetingErrorMessage ?? model.meetingWarningMessage, !err.isEmpty {
            return 1
        }
        if let preview = model.meetingLiveTranscriptPreview, !preview.isEmpty {
            return 2
        }
        return 0
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let elapsed = CockpitDurationFormatter.format(seconds: model.currentMeetingElapsedSeconds)
        let ch = channelSummary
        let tr = transcriptSummary

        VStack(alignment: .leading, spacing: 10.z(z)) {
            HStack(spacing: 10.z(z)) {
                Group {
                    if model.isFinalizingMeeting {
                        Image(systemName: "waveform")
                            .font(.system(size: 13.z(z), weight: .semibold))
                            .foregroundStyle(resolvedSurface.accentSky)
                            .symbolEffect(
                                .variableColor.iterative,
                                options: .repeating,
                                isActive: !reduceMotion && !model.isSnapshotMode
                            )
                    } else if model.isMeetingRecording {
                        Image(systemName: "record.circle.fill")
                            .font(.system(size: 14.z(z), weight: .semibold))
                            .foregroundStyle(resolvedSurface.accentDanger)
                            .symbolEffect(
                                .pulse,
                                options: .repeating,
                                isActive: !reduceMotion && !model.isSnapshotMode
                            )
                    } else {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 14.z(z), weight: .semibold))
                            .foregroundStyle(resolvedSurface.accentAmber)
                    }
                }
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2.z(z)) {
                    Text(titleText)
                        .font(.system(size: 13.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(1)

                    Group {
                        if model.isFinalizingMeeting {
                            Text("整理完成后将自动弹出纪要预览")
                        } else if model.isMeetingRecording {
                            HStack(spacing: 4.z(z)) {
                                Text("REC")
                                Text(elapsed)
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
                                Text("· 按 Esc 后台继续录制")
                            }
                        } else {
                            Text("请检查系统权限后重试")
                        }
                    }
                    .font(.system(size: 11.z(z), weight: .regular, design: .monospaced))
                    .foregroundStyle(resolvedSurface.ink2)
                }

                Spacer(minLength: 8.z(z))

                HStack(spacing: 6.z(z)) {
                    Button {
                        model.openCockpitFromLauncher()
                    } label: {
                        Text("↗ 驾驶舱")
                            .font(.system(size: 11.z(z), weight: .medium))
                            .foregroundStyle(resolvedSurface.ink)
                            .padding(.horizontal, 10.z(z))
                            .frame(height: 25.z(z))
                            .background {
                                Capsule()
                                    .fill(resolvedSurface.pillBg)
                            }
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        increaseContrast ? resolvedSurface.pillBorderHC : resolvedSurface.pillBorder,
                                        lineWidth: 1
                                    )
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                    .capiKeyboardBinding("⌘O")

                    if model.isMeetingRecording && !model.isFinalizingMeeting {
                        Button("结束并生成纪要 ↵", role: .destructive) {
                            model.toggleMeetingRecording()
                        }
                        .capiGlassPillButton(
                            prominent: true,
                            shape: .capsule,
                            tintKind: .destructive,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: model.isSnapshotMode
                        )
                        .capiKeyboardBinding("↵")
                        .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                    } else if !model.isFinalizingMeeting {
                        Button("重新开始") {
                            model.toggleMeetingRecording()
                        }
                        .capiGlassPillButton(
                            prominent: true,
                            shape: .capsule,
                            tintKind: .accent,
                            reduceMotion: reduceMotion,
                            isSnapshotMode: model.isSnapshotMode
                        )
                        .capiKeyboardBinding("↵")
                        .transition(CapiMotion.popTransition(reduceMotion: reduceMotion))
                    }
                }
                .animation(
                    CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                    value: model.isMeetingRecording
                )
            }
            .padding(.horizontal, 4.z(z))

            HStack(spacing: 8.z(z)) {
                meetingMetricCard(
                    kicker: "声道采集",
                    kickerTrailing: model.isMeetingRecording ? elapsed : nil,
                    main: ch.main,
                    sub: ch.sub,
                    isHighlighted: model.isMeetingRecording,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )

                meetingMetricCard(
                    kicker: "实时转写",
                    kickerTrailing: nil,
                    main: tr.main,
                    sub: tr.sub,
                    isHighlighted: model.isFinalizingMeeting,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )

                meetingMetricCard(
                    kicker: "本地归档",
                    kickerTrailing: nil,
                    main: "纯本地存储",
                    sub: "~/.kooro/memory/meetings",
                    isHighlighted: false,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            }

            if let errorMsg = model.meetingErrorMessage ?? model.meetingWarningMessage,
               !errorMsg.isEmpty
            {
                HStack(spacing: 8.z(z)) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.accentAmber)
                        .accessibilityHidden(true)

                    Text(errorMsg)
                        .font(.system(size: 11.z(z), weight: .regular))
                        .foregroundStyle(resolvedSurface.ink2)
                        .lineLimit(2)

                    Spacer(minLength: 6.z(z))

                    Button("隐私设置") {
                        model.openMeetingPrivacySettings()
                    }
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .buttonStyle(StagePillButtonStyle(reduceMotion: reduceMotion, isSnapshotMode: model.isSnapshotMode))
                    .capiKeyboardBinding("⇧⌘P")
                    .foregroundStyle(resolvedSurface.accentSky)
                    .padding(.horizontal, 8.z(z))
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
                .padding(.horizontal, 10.z(z))
                .padding(.vertical, 8.z(z))
                .background {
                    stageCardFill(resolvedSurface.cardBg, zoom: z)
                }
                .overlay {
                    stageCardStroke(
                        increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder,
                        zoom: z
                    )
                    .allowsHitTesting(false)
                }
                .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
            } else if let preview = model.meetingLiveTranscriptPreview, !preview.isEmpty {
                HStack(spacing: 6.z(z)) {
                    Text("实时")
                        .font(.system(size: 10.z(z), weight: .semibold))
                        .foregroundStyle(resolvedSurface.ink2)
                        .padding(.horizontal, 6.z(z))
                        .frame(height: 18.z(z))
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

                    Text(preview)
                        .font(.system(size: 11.5.z(z), weight: .regular))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineLimit(2)
                }
                .padding(.horizontal, 10.z(z))
                .padding(.vertical, 8.z(z))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    stageCardFill(resolvedSurface.cardBg, zoom: z)
                }
                .overlay {
                    stageCardStroke(
                        increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder,
                        zoom: z
                    )
                    .allowsHitTesting(false)
                }
                .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion))
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: meetingBannerKey
        )
    }

    private func meetingMetricCard(
        kicker: String,
        kickerTrailing: String?,
        main: String,
        sub: String,
        isHighlighted: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let borderStroke: Color = {
            if isHighlighted {
                return Color.accentColor.opacity(increaseContrast ? 0.80 : 0.45)
            }
            return increaseContrast ? resolvedSurface.cardBorderHC : resolvedSurface.cardBorder
        }()

        return VStack(alignment: .leading, spacing: 4.z(z)) {
            HStack {
                Text(kicker)
                    .font(.system(size: 10.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink3)
                Spacer(minLength: 4.z(z))
                if let kickerTrailing {
                    Text(kickerTrailing)
                        .font(.system(size: 10.5.z(z), weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(resolvedSurface.ink2)
                        .contentTransition(
                            reduceMotion || model.isSnapshotMode
                                ? .opacity
                                : .numericText(countsDown: false)
                        )
                        .animation(
                            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                            value: kickerTrailing
                        )
                }
            }

            Text(main)
                .font(.system(size: 13.z(z), weight: .semibold))
                .foregroundStyle(resolvedSurface.ink)
                .lineLimit(1)

            Text(sub)
                .font(.system(size: 11.z(z), weight: .regular))
                .foregroundStyle(resolvedSurface.ink2)
                .lineLimit(1)
        }
        .padding(.horizontal, 10.z(z))
        .padding(.top, 9.z(z))
        .padding(.bottom, 9.z(z))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            stageCardFill(resolvedSurface.cardBg, zoom: z)
        }
        .overlay {
            stageCardStroke(borderStroke, zoom: z)
                .allowsHitTesting(false)
        }
    }
}

/// Shared concise block+inline Markdown renderer inside Launcher stage cards
/// (strips raw `###` prefixes, optionally deduplicates header line, and renders clean bullet lists).
struct LauncherMarkdownTextView: View {
    let source: String
    let color: Color
    var fontSize: CGFloat = 12.5
    var omitTitleIfMatching: String? = nil
    @Environment(\.capiZoom) private var z

    var body: some View {
        let rawLines = source
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let lines: [String] = {
            guard let omit = omitTitleIfMatching,
                  let first = rawLines.first
            else {
                return rawLines
            }
            let normalizedFirst = first
                .replacingOccurrences(of: #"^#{1,6}\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if normalizedFirst == omit {
                return Array(rawLines.dropFirst())
            }
            return rawLines
        }()

        VStack(alignment: .leading, spacing: 5.z(z)) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if let heading = stripHeadingPrefix(line) {
                    inlineText(heading, size: (fontSize + 0.5).z(z), weight: .semibold)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    let body = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    HStack(alignment: .top, spacing: 6.z(z)) {
                        Text("•")
                            .font(.system(size: fontSize.z(z), weight: .semibold))
                            .foregroundStyle(color.opacity(0.65))
                        inlineText(body, size: fontSize.z(z), weight: .regular)
                    }
                } else {
                    inlineText(line, size: fontSize.z(z), weight: .regular)
                }
            }
        }
    }

    private func stripHeadingPrefix(_ line: String) -> String? {
        guard line.hasPrefix("#") else { return nil }
        let stripped = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty ? nil : stripped
    }

    @ViewBuilder
    private func inlineText(_ raw: String, size: CGFloat, weight: Font.Weight) -> some View {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let parsed = try? AttributedString(markdown: raw, options: options) {
            Text(parsed)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineSpacing(3.z(z))
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(raw)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .lineSpacing(3.z(z))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
