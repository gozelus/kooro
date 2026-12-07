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

private struct StageKeycapHint: Identifiable {
    let id: String
    let keycap: String
    let label: String
    var emphasized: Bool = false

    init(_ keycap: String, _ label: String, emphasized: Bool = false) {
        self.id = "\(keycap):\(label)"
        self.keycap = keycap
        self.label = label
        self.emphasized = emphasized
    }
}

/// Passive, non-clickable bottom keyboard-shortcut legend for detail stages.
/// Reinforces keyboard-first muscle memory without visually inviting mouse clicks.
private struct StageKeycapFooterBar: View {
    let hints: [StageKeycapHint]
    let surface: LauncherSurfacePalette
    let increaseContrast: Bool
    @Environment(\.capiZoom) private var z

    private var palette: FlexokiPalette {
        surface.isDark ? .dark : .light
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(increaseContrast ? surface.hairlineHC : surface.hairline)
                .frame(height: 1)
                .padding(.bottom, 7.z(z))

            HStack(spacing: 10.z(z)) {
                ForEach(hints) { hint in
                    hintItem(hint)
                }

                Spacer(minLength: 6.z(z))

                hintItem(StageKeycapHint("Esc", "返回"))
                hintItem(StageKeycapHint("⌘K", "更多"))
            }
            .padding(.horizontal, 4.z(z))
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private func hintItem(_ hint: StageKeycapHint) -> some View {
        HStack(spacing: 4.z(z)) {
            KeycapBadge(
                text: hint.keycap,
                palette: palette,
                surface: surface,
                emphasized: hint.emphasized
            )
            Text(hint.label)
                .font(.system(size: 11.z(z), weight: .medium))
                .foregroundStyle(hint.emphasized ? surface.ink : surface.ink2)
                .lineLimit(1)
        }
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
        return lastLine ?? harnessLabel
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

                Text(isStopped ? "已停止" : "运行中")
                    .font(.system(size: 11.z(z), weight: .medium))
                    .foregroundStyle(isStopped ? resolvedSurface.ink3 : resolvedSurface.accentSky)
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
                    .allowsHitTesting(false)
                    .animation(
                        CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
                        value: isStopped
                    )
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

            StageKeycapFooterBar(
                hints: isStopped
                    ? [StageKeycapHint("⌘O", "驾驶舱")]
                    : [
                        StageKeycapHint("⌘.", "停止"),
                        StageKeycapHint("⌘O", "驾驶舱")
                    ],
                surface: resolvedSurface,
                increaseContrast: increaseContrast
            )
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
}

// MARK: - Stage 3: Conversational Inline Fast Answer View (Zero Box-in-Box, Direct-on-Glass)

private struct FastThreadIntrinsicHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 {
            value = next
        }
    }
}

private struct FastStageMascotAvatarView: View {
    let mascot: MascotController
    let surface: LauncherSurfacePalette
    let isActiveLoading: Bool
    let reduceMotion: Bool
    let isSnapshotMode: Bool
    @Environment(\.capiZoom) private var z

    var body: some View {
        ZStack {
            if isActiveLoading {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || isSnapshotMode)) { context in
                    let staticMode = reduceMotion || isSnapshotMode
                    let t = staticMode ? 0.0 : context.date.timeIntervalSinceReferenceDate
                    let pulse = staticMode ? 0.35 : (0.5 + 0.5 * sin(t * 3.8))
                    Circle()
                        .fill(surface.accentSky.opacity(staticMode ? 0.22 : (0.14 + 0.22 * pulse)))
                        .frame(width: 34.z(z), height: 34.z(z))
                        .scaleEffect(staticMode ? 1.0 : (0.94 + 0.12 * pulse))
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    surface.accentSky.opacity(staticMode ? 0.30 : (0.20 + 0.28 * pulse)),
                                    lineWidth: 1.z(z)
                                )
                        }
                }
                .allowsHitTesting(false)
            }

            TitaniumMascotView(
                size: 36,
                radius: 12.8,
                rig: mascot.rig
            )
        }
        .frame(width: 30.z(z).rounded(), height: 30.z(z).rounded())
        .shadow(
            color: surface.isDark ? .black.opacity(0.26) : Color(hex: 0x121614, alpha: 0.18),
            radius: (surface.isDark ? 3.0 : 2.0).z(z),
            x: 0,
            y: 1.5.z(z)
        )
        .allowsHitTesting(false)
        .accessibilityLabel("Kooro 形象")
    }
}

/// Grok-Bot-inspired 4-node neural wave pill with subtle specular sweep shown exclusively
/// during the brief pre-token reasoning beat before Markdown prose streams onto the glass.
private struct FastGrokLoadingPulseView: View {
    let surface: LauncherSurfacePalette
    let increaseContrast: Bool
    let isAnimating: Bool
    @Environment(\.capiZoom) private var z

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isAnimating)) { context in
            let t = isAnimating ? context.date.timeIntervalSinceReferenceDate : 0.0
            let sweepCycle = t.truncatingRemainder(dividingBy: 1.45) / 1.45

            HStack(spacing: 5.z(z)) {
                ForEach(0..<4, id: \.self) { idx in
                    let raw = isAnimating ? sin(t * 4.8 - Double(idx) * 0.85) : 0.0
                    let energy = 0.5 + 0.5 * raw
                    Circle()
                        .fill(
                            idx == 3
                                ? surface.accentSky.opacity(isAnimating ? (0.45 + 0.55 * energy) : 0.78)
                                : surface.ink.opacity(isAnimating ? (0.28 + 0.72 * energy) : 0.60)
                        )
                        .frame(width: 4.5.z(z), height: 4.5.z(z))
                        .scaleEffect(isAnimating ? (0.82 + 0.34 * energy) : 1.0)
                        .offset(y: isAnimating ? CGFloat(-1.4 * raw).z(z) : 0)
                }
            }
            .padding(.horizontal, 11.z(z))
            .frame(height: 24.z(z))
            .background {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(surface.pillBg)
                    if isAnimating {
                        LinearGradient(
                            colors: [
                                .clear,
                                Color.white.opacity(surface.isDark ? 0.14 : 0.38),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 30.z(z))
                        .offset(x: CGFloat(sweepCycle * 88.0 - 44.0).z(z))
                    }
                }
                .clipShape(Capsule(style: .continuous))
            }
            .overlay {
                if increaseContrast {
                    Capsule(style: .continuous)
                        .strokeBorder(surface.pillBorderHC, lineWidth: 1)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityLabel("正在生成回答")
    }
}

private struct FastStreamCaretView: View {
    let color: Color
    let isAnimating: Bool
    @Environment(\.capiZoom) private var z

    var body: some View {
        let caret = ZStack {
            Capsule(style: .continuous)
                .fill(color.opacity(0.30))
                .frame(width: 7.z(z), height: 16.z(z))
                .blur(radius: 2.5.z(z))
            Capsule(style: .continuous)
                .fill(color)
                .frame(width: 3.z(z), height: 14.z(z))
        }

        if isAnimating {
            caret
                .phaseAnimator([false, true]) { content, bright in
                    content.opacity(bright ? 0.98 : 0.34)
                } animation: { _ in
                    CapiMotion.standard(reduceMotion: false, isSnapshot: false)
                }
                .accessibilityHidden(true)
        } else {
            caret
                .opacity(0.92)
                .accessibilityHidden(true)
        }
    }
}

struct LauncherFastStageView: View {
    @Bindable var model: CapiAppModel
    let surface: LauncherSurfacePalette

    @State private var measuredThreadHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var isAnswering: Bool {
        model.assistantInlineMode == .answering
    }

    private var hasActiveTurn: Bool {
        !model.lastFastQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !model.assistantAnswerMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || isAnswering
            || model.isStreamingInlineAnswer
            || !(model.assistantErrorMessage ?? "").isEmpty
    }

    private var scrollBottomAnchorKey: Int {
        model.fastTurnGeneration * 100_000
            + model.assistantAnswerMarkdown.count
            + (isAnswering ? 1 : 0)
            + model.assistantSourceCitations.count * 17
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )
        let maxThreadHeight = 260.z(z)

        Group {
            if model.isSnapshotMode {
                SnapshotSafeScrollView(isSnapshotMode: true, showsIndicators: false) {
                    conversationThread(
                        resolvedSurface: resolvedSurface,
                        increaseContrast: increaseContrast
                    )
                }
                .frame(maxHeight: maxThreadHeight)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        conversationThread(
                            resolvedSurface: resolvedSurface,
                            increaseContrast: increaseContrast
                        )
                    }
                    .defaultScrollAnchor(.bottom)
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(
                        height: measuredThreadHeight > 1
                            ? min(measuredThreadHeight, maxThreadHeight)
                            : nil
                    )
                    .frame(maxHeight: maxThreadHeight)
                    .onChange(of: scrollBottomAnchorKey) { _, _ in
                        withAnimation(CapiMotion.glide(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode)) {
                            proxy.scrollTo("fast-thread-bottom", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .onPreferenceChange(FastThreadIntrinsicHeightKey.self) { nextHeight in
            if abs(measuredThreadHeight - nextHeight) > 0.5 {
                measuredThreadHeight = nextHeight
            }
        }
        .onDisappear {
            measuredThreadHeight = 0
        }
        .padding(.horizontal, 14.z(z))
        .padding(.top, 4.z(z))
        .padding(.bottom, 8.z(z))
        .animation(
            CapiMotion.emphasized(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: model.fastTurnGeneration
        )
    }

    private func conversationThread(
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14.z(z)) {
            ForEach(model.fastConversationHistory) { turn in
                fastTurnBlock(
                    query: turn.query,
                    markdown: turn.answerMarkdown,
                    citations: turn.citations,
                    errorText: nil,
                    isLiveTurn: false,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            }

            if hasActiveTurn {
                fastTurnBlock(
                    query: model.lastFastQuery,
                    markdown: model.assistantAnswerMarkdown,
                    citations: model.assistantSourceCitations,
                    errorText: model.assistantErrorMessage,
                    isLiveTurn: true,
                    resolvedSurface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            }

            Color.clear
                .frame(height: 1)
                .id("fast-thread-bottom")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: FastThreadIntrinsicHeightKey.self, value: proxy.size.height)
            }
        }
    }

    private func fastTurnBlock(
        query: String,
        markdown: String,
        citations: [CockpitNoteCitation],
        errorText: String?,
        isLiveTurn: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMarkdown = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasError = !(errorText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isLiveLoading = isLiveTurn && (isAnswering || model.isStreamingInlineAnswer)
        let isPreTokenBeat = isLiveLoading && trimmedMarkdown.isEmpty && !hasError

        return VStack(alignment: .leading, spacing: 10.z(z)) {
            if !trimmedQuery.isEmpty {
                HStack(spacing: 0) {
                    Spacer(minLength: 56.z(z))
                    Text(trimmedQuery)
                        .font(.system(size: 13.5.z(z), weight: .medium))
                        .foregroundStyle(resolvedSurface.ink)
                        .lineSpacing(3.z(z))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12.z(z))
                        .padding(.vertical, 7.z(z))
                        .background {
                            stageCardFill(resolvedSurface.pillActiveBg, zoom: z)
                        }
                        .overlay {
                            if increaseContrast {
                                stageCardStroke(resolvedSurface.selectedRowStroke, zoom: z)
                                    .allowsHitTesting(false)
                            }
                        }
                        .transition(
                            CapiMotion.popTransition(
                                reduceMotion: reduceMotion,
                                scale: 0.96,
                                anchor: .bottomTrailing
                            )
                        )
                }
            }

            HStack(alignment: .top, spacing: 10.z(z)) {
                if isLiveTurn {
                    FastStageMascotAvatarView(
                        mascot: model.mascot,
                        surface: resolvedSurface,
                        isActiveLoading: isLiveLoading,
                        reduceMotion: reduceMotion,
                        isSnapshotMode: model.isSnapshotMode
                    )
                } else {
                    Image(systemName: "sparkle")
                        .font(.system(size: 11.z(z), weight: .medium))
                        .foregroundStyle(resolvedSurface.ink3)
                        .frame(width: 30.z(z), height: 24.z(z))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 8.z(z)) {
                    if let errorText, hasError {
                        HStack(alignment: .top, spacing: 8.z(z)) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12.z(z), weight: .medium))
                                .foregroundStyle(resolvedSurface.accentDanger)
                                .accessibilityHidden(true)
                            Text(errorText)
                                .font(.system(size: 13.z(z), weight: .regular))
                                .foregroundStyle(resolvedSurface.accentDanger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2.z(z))
                    } else if isPreTokenBeat {
                        FastGrokLoadingPulseView(
                            surface: resolvedSurface,
                            increaseContrast: increaseContrast,
                            isAnimating: !reduceMotion && !model.isSnapshotMode
                        )
                        .padding(.top, 3.z(z))
                        .transition(
                            CapiMotion.popTransition(
                                reduceMotion: reduceMotion,
                                scale: 0.94,
                                anchor: .leading
                            )
                        )
                    } else {
                        LauncherMarkdownTextView(
                            source: markdown,
                            color: resolvedSurface.ink,
                            fontSize: 13.5,
                            omitTitleIfMatching: nil
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.top, 2.z(z))

                        if isLiveTurn && model.isStreamingInlineAnswer {
                            FastStreamCaretView(
                                color: resolvedSurface.accentSky,
                                isAnimating: !reduceMotion && !model.isSnapshotMode
                            )
                        }
                    }

                    if !citations.isEmpty && (!isLiveTurn || !isAnswering) {
                        citationCapsulesRow(
                            citations: citations,
                            showKeycaps: isLiveTurn,
                            resolvedSurface: resolvedSurface,
                            increaseContrast: increaseContrast
                        )
                        .transition(CapiMotion.revealTransition(reduceMotion: reduceMotion, edge: .bottom))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: citations.map(\.id)
        )
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: isPreTokenBeat
        )
    }

    private func citationCapsulesRow(
        citations: [CockpitNoteCitation],
        showKeycaps: Bool,
        resolvedSurface: LauncherSurfacePalette,
        increaseContrast: Bool
    ) -> some View {
        let citationPalette: FlexokiPalette = resolvedSurface.isDark ? .dark : .light
        return HStack(spacing: 6.z(z)) {
            ForEach(Array(citations.prefix(3).enumerated()), id: \.element.id) { idx, citation in
                HStack(spacing: 5.z(z)) {
                    if showKeycaps {
                        KeycapBadge(
                            text: "⌘\(idx + 1)",
                            palette: citationPalette,
                            surface: resolvedSurface
                        )
                    }
                    Image(systemName: citationSymbolName(for: citation))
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
                .padding(.horizontal, 7.z(z))
                .frame(height: 24.z(z))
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
                .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
        }
    }

    private func citationSymbolName(for citation: CockpitNoteCitation) -> String {
        let hay = "\(citation.title) \(citation.filePath)".lowercased()
        if hay.contains("日历") || hay.contains("日程") || hay.contains("会议") {
            return "calendar"
        }
        if hay.contains("天气") || hay.contains("降雨") || hay.contains("气象") {
            return "cloud.rain"
        }
        if hay.contains("http") || hay.contains("网页") || hay.contains("报价") || hay.contains("aws") {
            return "globe"
        }
        return "doc.text"
    }
}

struct LauncherFastStageFooterView: View {
    @Bindable var model: CapiAppModel
    let surface: LauncherSurfacePalette

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.capiZoom) private var z

    private var hints: [StageKeycapHint] {
        if model.assistantInlineMode == .answering || model.isStreamingInlineAnswer {
            return [StageKeycapHint("⌘.", "停止")]
        }
        var items: [StageKeycapHint] = []
        if !model.assistantAnswerMarkdown.isEmpty {
            items.append(StageKeycapHint("⌘S", "存入记忆"))
            items.append(StageKeycapHint("⇧⌘C", "复制"))
        }
        if !model.lastFastQuery.isEmpty {
            items.append(StageKeycapHint("⌘↵", "转后台"))
        }
        return items
    }

    var body: some View {
        let increaseContrast = colorSchemeContrast == .increased
        let resolvedSurface = surface.resolved(
            increaseContrast: increaseContrast,
            reduceTransparency: reduceTransparency
        )

        StageKeycapFooterBar(
            hints: hints,
            surface: resolvedSurface,
            increaseContrast: increaseContrast
        )
        .padding(.horizontal, 8.z(z))
        .padding(.top, 2.z(z))
        .padding(.bottom, 4.z(z))
        .frame(height: 32.z(z))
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
                recallHeader(entry, resolvedSurface: resolvedSurface)
                recallBody(entry, resolvedSurface: resolvedSurface)
                approvalReceiptList(entry, resolvedSurface: resolvedSurface, increaseContrast: increaseContrast)
                StageKeycapFooterBar(
                    hints: recallFooterHints(for: entry),
                    surface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            } else {
                Text("记录已归档")
                    .font(.system(size: 12.5.z(z), weight: .medium))
                    .foregroundStyle(resolvedSurface.ink2)
                    .padding(.vertical, 8.z(z))
                StageKeycapFooterBar(
                    hints: [],
                    surface: resolvedSurface,
                    increaseContrast: increaseContrast
                )
            }
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
    }

    private func recallFooterHints(for entry: TimelineEntry) -> [StageKeycapHint] {
        if model.firstPendingCockpitAction(for: entry) != nil {
            return [
                StageKeycapHint("⌘↵", "允许", emphasized: true),
                StageKeycapHint("⌘I", "跳过"),
                StageKeycapHint("⌘G", "禁区"),
                StageKeycapHint("⌘S", "存记忆")
            ]
        }
        var hints: [StageKeycapHint] = [StageKeycapHint("⌘S", "存入记忆")]
        if let path = entry.sourceFilePath, !path.isEmpty {
            hints.append(StageKeycapHint("⌘O", "原文"))
        } else {
            hints.append(StageKeycapHint("⇧⌘C", "复制"))
        }
        hints.append(StageKeycapHint("⌘D", "已阅"))
        return hints
    }

    private func recallHeader(
        _ entry: TimelineEntry,
        resolvedSurface: LauncherSurfacePalette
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

                        Text(resolutionBadgeLabel(rawResolution))
                            .font(.system(size: 11.z(z), weight: .medium))
                            .foregroundStyle(rawResolution == .pending ? resolvedSurface.accentAmber : resolvedSurface.ink2)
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
                            .allowsHitTesting(false)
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

                Text(model.isFinalizingMeeting ? "整理中" : (model.isMeetingRecording ? "录制中" : "未启动"))
                    .font(.system(size: 11.z(z), weight: .medium))
                    .foregroundStyle(
                        model.isFinalizingMeeting
                            ? resolvedSurface.accentSky
                            : (model.isMeetingRecording ? resolvedSurface.accentDanger : resolvedSurface.accentAmber)
                    )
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
                    .allowsHitTesting(false)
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

            StageKeycapFooterBar(
                hints: meetingStageFooterHints,
                surface: resolvedSurface,
                increaseContrast: increaseContrast
            )
        }
        .padding(.horizontal, 8.z(z))
        .padding(.top, 6.z(z))
        .padding(.bottom, 6.z(z))
        .animation(
            CapiMotion.standard(reduceMotion: reduceMotion, isSnapshot: model.isSnapshotMode),
            value: meetingBannerKey
        )
    }

    private var meetingStageFooterHints: [StageKeycapHint] {
        var hints: [StageKeycapHint] = []
        if model.isMeetingRecording && !model.isFinalizingMeeting {
            hints.append(StageKeycapHint("↵", "结束纪要", emphasized: true))
        } else if !model.isFinalizingMeeting {
            hints.append(StageKeycapHint("↵", "重试", emphasized: true))
        }
        hints.append(StageKeycapHint("⌘O", "驾驶舱"))
        if let msg = model.meetingErrorMessage ?? model.meetingWarningMessage, !msg.isEmpty {
            hints.append(StageKeycapHint("⇧⌘P", "隐私设置"))
        }
        return hints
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
