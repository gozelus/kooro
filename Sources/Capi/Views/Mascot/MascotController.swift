import AppKit
import Combine
import Foundation
import Observation
import QuartzCore

/// Contextual UI pose inputs passed into `MascotController` so the mascot reacts
/// naturally to Launcher stages, typing intent, row navigation, and loading states.
struct MascotBehaviorContext: Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case idle
        case running
        case fastLoading
        case fastSettled
        case recall
    }

    var stage: Stage = .idle
    var isAgentComposeIntent: Bool = false
    var queryLength: Int = 0
    var selectedRowIndex: Int = 0
}

@MainActor
private final class MascotDisplayLinkProxy: NSObject {
    weak var owner: MascotController?

    init(owner: MascotController) {
        self.owner = owner
    }

    @objc func handleTick(_ link: CADisplayLink) {
        guard let owner else {
            link.invalidate()
            return
        }
        owner.handleDisplayLinkTick()
    }
}

/// `@Observable @MainActor` spring-physics animator for Capi's 3D Titanium Silver mascot.
/// Driven by `NSScreen.displayLink` (macOS 14+) and pauses immediately when physics settle (`0%` idle CPU).
@Observable
@MainActor
final class MascotController {
    var rig = MascotRig.resting
    var isThinkingPhase: Bool = false
    var hoveringMascot: Bool = false

    private var targetYaw: Double = 0.34
    private var targetPitch: Double = 0.14
    private var targetRoll: Double = 0.0
    private var hopVy: Double = 0.0
    private var targetSquint: Double = 0.0

    private var happyUntil: TimeInterval = 0
    private var wideUntil: TimeInterval = 0
    private var overrideUntil: TimeInterval = 0
    private var lastPointerTime: TimeInterval = 0

    private var behaviorContext = MascotBehaviorContext()
    private var isPanelVisible: Bool = false
    private var isSnapshotMode: Bool = false
    private var reduceMotionEnabled: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    private var lastFrameTime: TimeInterval = 0
    private var nextBlinkTime: TimeInterval = 0
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: MascotDisplayLinkProxy?
    private var fallbackTimer: Timer?
    private var blinkWakeTask: Task<Void, Never>?
    private var reducedMotionResetTask: Task<Void, Never>?
    @ObservationIgnored private var accessibilityCancellable: AnyCancellable?

    private static let saccadeSteps: [Double] = [-0.34, 0.0, 0.36, -0.18]
    private static let settleEpsilon: Double = 0.0015

    init() {
        accessibilityCancellable = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleAccessibilityOptionsDidChange()
                }
            }
    }

    /// Updates visibility & motion flags; stops background ticking immediately when hidden (`0%` idle CPU).
    func setPanelVisible(_ visible: Bool, isSnapshotMode: Bool, reduceMotion: Bool) {
        self.isPanelVisible = visible
        self.isSnapshotMode = isSnapshotMode
        self.reduceMotionEnabled = reduceMotion

        guard visible, !isSnapshotMode else {
            hoveringMascot = false
            stopLoop()
            if !visible {
                resetPoseToRest()
            }
            return
        }

        if reduceMotion {
            stopLoop()
            applyStaticPose(now: CACurrentMediaTime())
            return
        }

        wakeLoopIfNeeded()
    }

    /// Updates semantic Launcher state so pose targets respond to typing, thinking, or selection.
    func updateContext(_ next: MascotBehaviorContext) {
        let changed = (behaviorContext != next)
        behaviorContext = next
        guard isPanelVisible, !isSnapshotMode else { return }
        if reduceMotionEnabled {
            applyStaticPose(now: CACurrentMediaTime())
        } else if changed {
            wakeLoopIfNeeded()
        }
    }

    /// Tracks cursor movement inside the panel and steers gaze toward the pointer, scaled by `capiZoom`.
    func updatePointerLocation(_ point: CGPoint, in panelSize: CGSize, zoom: CGFloat = 1.0) {
        guard isPanelVisible, !isSnapshotMode, !reduceMotionEnabled else { return }
        lastPointerTime = CACurrentMediaTime()

        let scale = max(0.5, Double(zoom))
        // Mascot rests near top-left of Search Well (~33pt, 32pt in logical 1.0x panel coordinates)
        let mascotCenterX: Double = 33.0 * scale
        let mascotCenterY: Double = 32.0 * scale
        let divisor: Double = 180.0 * scale
        let dx = Double(point.x) - mascotCenterX
        let dy = Double(point.y) - mascotCenterY

        targetYaw = Self.clamp(atan2(dx, divisor), -0.50, 0.56)
        targetPitch = Self.clamp(atan2(dy, divisor), -0.36, 0.44)
        targetRoll = Self.clamp((dx / scale) * 0.00036, -0.085, 0.085)
        wakeLoopIfNeeded()
    }

    /// Triggers an immediate anthropomorphic impulse (hop, squash/stretch, head tilt, nod, or transient happy eyes).
    func impulse(
        hopVy: Double? = nil,
        squash: Double? = nil,
        roll: Double? = nil,
        nodPitch: Double? = nil,
        yawKick: Double? = nil,
        happyMs: Int? = nil,
        wideMs: Int? = nil
    ) {
        guard !isSnapshotMode else { return }
        let now = CACurrentMediaTime()

        if reduceMotionEnabled {
            if let happyMs {
                let dur = Double(happyMs) / 1000.0
                happyUntil = now + dur
                applyStaticPose(now: now)
                reducedMotionResetTask?.cancel()
                reducedMotionResetTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(happyMs + 24))
                    guard !Task.isCancelled, let self else { return }
                    if CACurrentMediaTime() >= self.happyUntil && !self.hoveringMascot {
                        self.applyStaticPose(now: CACurrentMediaTime())
                    }
                }
            }
            if let wideMs {
                wideUntil = now + Double(wideMs) / 1000.0
            }
            return
        }

        if let hopVy {
            self.hopVy = hopVy
        }
        if let squash {
            rig.squashY = squash
            rig.squashX = 2.0 - squash
        }
        if let roll {
            rig.roll = roll
            targetRoll = roll * 0.45
            overrideUntil = max(overrideUntil, now + 0.45)
        }
        if let nodPitch {
            rig.pitch += nodPitch * 0.55
            targetPitch = Self.clamp(targetPitch + nodPitch * 0.45, -0.45, 0.50)
            overrideUntil = max(overrideUntil, now + 0.42)
        }
        if let yawKick {
            rig.yaw += yawKick
        }
        if let happyMs {
            happyUntil = now + Double(happyMs) / 1000.0
        }
        if let wideMs {
            wideUntil = now + Double(wideMs) / 1000.0
        }
        wakeLoopIfNeeded()
    }

    func setHovering(_ hovering: Bool) {
        hoveringMascot = hovering
        guard !isSnapshotMode else { return }
        if reduceMotionEnabled {
            applyStaticPose(now: CACurrentMediaTime())
            return
        }
        if hovering {
            impulse(squash: 0.94, roll: -0.09)
        } else {
            wakeLoopIfNeeded()
        }
    }

    // MARK: - Live Accessibility Updates

    private func handleAccessibilityOptionsDidChange() {
        let shouldReduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard shouldReduce != reduceMotionEnabled else { return }
        reduceMotionEnabled = shouldReduce

        guard isPanelVisible, !isSnapshotMode else { return }
        if shouldReduce {
            stopLoop()
            applyStaticPose(now: CACurrentMediaTime())
        } else {
            wakeLoopIfNeeded()
        }
    }

    // MARK: - Display-Linked & Settled-Pause Simulation Driver

    fileprivate func handleDisplayLinkTick() {
        guard isPanelVisible, !isSnapshotMode, !reduceMotionEnabled else {
            stopLoop()
            return
        }
        stepFrame(now: CACurrentMediaTime())
    }

    private func wakeLoopIfNeeded() {
        guard isPanelVisible, !isSnapshotMode, !reduceMotionEnabled else { return }
        blinkWakeTask?.cancel()
        blinkWakeTask = nil

        guard displayLink == nil, fallbackTimer == nil else { return }
        let now = CACurrentMediaTime()
        lastFrameTime = now
        if nextBlinkTime == 0 {
            nextBlinkTime = now + 3.3
        }

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let proxy = MascotDisplayLinkProxy(owner: self)
            let link = screen.displayLink(target: proxy, selector: #selector(MascotDisplayLinkProxy.handleTick(_:)))
            link.add(to: .main, forMode: .common)
            displayLinkProxy = proxy
            displayLink = link
        } else {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleDisplayLinkTick()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    private func pauseDisplayDriver() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    private func scheduleNextBlinkWake(now: TimeInterval) {
        blinkWakeTask?.cancel()
        blinkWakeTask = nil
        guard isPanelVisible, !isSnapshotMode, !reduceMotionEnabled else { return }
        let delay = max(0.15, nextBlinkTime - now)
        blinkWakeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.blinkWakeTask = nil
            self.wakeLoopIfNeeded()
        }
    }

    private func stopLoop() {
        pauseDisplayDriver()
        blinkWakeTask?.cancel()
        blinkWakeTask = nil
        reducedMotionResetTask?.cancel()
        reducedMotionResetTask = nil
    }

    private func resetPoseToRest() {
        rig = .resting
        targetYaw = 0.34
        targetPitch = 0.14
        targetRoll = 0.0
        hopVy = 0.0
        targetSquint = 0.0
        happyUntil = 0
        wideUntil = 0
        overrideUntil = 0
        lastPointerTime = 0
        isThinkingPhase = false
    }

    private func applyStaticPose(now: TimeInterval) {
        switch behaviorContext.stage {
        case .running:
            isThinkingPhase = true
            rig = .thinkingPreview
        case .fastLoading:
            isThinkingPhase = true
            rig = MascotRig(
                yaw: 0.24,
                pitch: -0.06,
                roll: -0.10,
                eyeSquint: 0.26
            )
        case .fastSettled, .recall, .idle:
            isThinkingPhase = false
            let isHappy = now < happyUntil || hoveringMascot
            rig = MascotRig(
                yaw: 0.34,
                pitch: 0.14,
                roll: isHappy ? -0.07 : 0.0,
                happy: isHappy ? 1.0 : 0.0
            )
        }
    }

    private func stepFrame(now: TimeInterval) {
        let dt = min(max(now - lastFrameTime, 0.001), 0.05)
        lastFrameTime = now

        let pointerActive = (now - lastPointerTime) < 1.2
        let inOverride = now < overrideUntil
        var thinkingNow = false

        switch behaviorContext.stage {
        case .running:
            // Organic 3.8s cycle: 0..2.3s saccade scan -> 2.3..3.8s concentrated thinking squint
            let phaseSec = now.truncatingRemainder(dividingBy: 3.8)
            if phaseSec < 2.3 {
                let stepIdx = Int(phaseSec / 0.575) % Self.saccadeSteps.count
                let saccadeYaw = Self.saccadeSteps[stepIdx]
                if !pointerActive {
                    targetYaw = saccadeYaw
                    targetPitch = 0.24
                    targetRoll = saccadeYaw * 0.14
                }
                targetSquint = 0.20
            } else {
                thinkingNow = true
                if !pointerActive {
                    targetYaw = 0.24
                    targetPitch = -0.10
                    targetRoll = -0.12
                }
                targetSquint = 0.58
            }

        case .fastLoading:
            // Grok Bot orbital 2.4s reasoning loop: memory-scan saccades -> concentrated synthesis focus
            // Keep eyeSquint <= 0.28 so vertical capsule eyes remain crisp & recognizable (Gate G-22).
            thinkingNow = true
            let phaseSec = now.truncatingRemainder(dividingBy: 2.4)
            if !pointerActive && !inOverride {
                if phaseSec < 1.44 {
                    let scanSteps = [-0.22, 0.16, 0.32]
                    let idx = min(scanSteps.count - 1, max(0, Int(phaseSec / 0.48)))
                    let scanYaw = scanSteps[idx]
                    targetYaw = scanYaw
                    targetPitch = 0.08 + sin(now * 4.2) * 0.035
                    targetRoll = scanYaw * 0.16
                    targetSquint = 0.18
                } else {
                    targetYaw = 0.22
                    targetPitch = -0.06 + sin(now * 4.2) * 0.025
                    targetRoll = -0.10
                    targetSquint = 0.26
                }
            } else {
                targetSquint = 0.24
            }

        case .fastSettled, .recall:
            targetSquint = 0.0
            if !pointerActive && !inOverride {
                targetYaw = 0.28
                targetPitch = 0.20
                targetRoll = -0.05
            }

        case .idle:
            targetSquint = 0.0
            if !pointerActive && !inOverride {
                if behaviorContext.isAgentComposeIntent {
                    targetYaw = 0.26 + min(Double(behaviorContext.queryLength) * 0.014, 0.26)
                    targetPitch = 0.06
                    targetRoll = -0.08
                } else if behaviorContext.queryLength > 0 {
                    targetYaw = 0.24 + min(Double(behaviorContext.queryLength) * 0.02, 0.26)
                    targetPitch = 0.08
                    targetRoll = 0.03
                } else {
                    targetYaw = 0.34
                    targetPitch = 0.14 + Double(min(max(behaviorContext.selectedRowIndex, 0), 5)) * 0.032
                    targetRoll = hoveringMascot ? -0.07 : 0.0
                }
            }
        }

        if isThinkingPhase != thinkingNow {
            isThinkingPhase = thinkingNow
        }

        // Damped spring integration
        let lerpRate = Self.clamp(dt * 11.0, 0.0, 1.0)
        rig.yaw += (targetYaw - rig.yaw) * lerpRate
        rig.pitch += (targetPitch - rig.pitch) * lerpRate
        rig.roll += (targetRoll - rig.roll) * Self.clamp(dt * 10.0, 0.0, 1.0)
        rig.eyeSquint += (targetSquint - rig.eyeSquint) * Self.clamp(dt * 12.0, 0.0, 1.0)

        let targetHappy = (now < happyUntil || hoveringMascot) ? 1.0 : 0.0
        rig.happy += (targetHappy - rig.happy) * Self.clamp(dt * 12.0, 0.0, 1.0)

        let targetWide = now < wideUntil ? 1.0 : 0.0
        rig.eyeWide += (targetWide - rig.eyeWide) * Self.clamp(dt * 14.0, 0.0, 1.0)

        // Vertical hop physics + landing squash bounce (gentle zero-gravity levitation during Grok fastLoading)
        let targetHopY: Double = (behaviorContext.stage == .fastLoading && !inOverride && !pointerActive)
            ? (-1.2 + sin(now * 3.6) * 0.95)
            : 0.0
        let hopSpringForce = -180.0 * (rig.hopY - targetHopY) - 17.0 * hopVy
        hopVy += hopSpringForce * dt
        rig.hopY += hopVy * dt
        if targetHopY == 0.0, rig.hopY > 0.4 {
            rig.hopY = 0.0
            if abs(hopVy) > 12.0 {
                rig.squashY = 0.92
                rig.squashX = 1.08
            }
            hopVy = 0.0
        }

        // Squash & stretch recovery toward (1, 1)
        let sqRate = Self.clamp(dt * 13.0, 0.0, 1.0)
        rig.squashX += (1.0 - rig.squashX) * sqRate
        rig.squashY += (1.0 - rig.squashY) * sqRate

        // Periodic natural 140ms blink
        var isBlinking = false
        if now >= nextBlinkTime && rig.happy < 0.2 && !thinkingNow {
            let dtBlink = now - nextBlinkTime
            if dtBlink < 0.14 {
                rig.blink = sin((dtBlink / 0.14) * Double.pi)
                isBlinking = true
            } else {
                rig.blink = 0.0
                nextBlinkTime = now + 3.8 + Double.random(in: 0.0...1.4)
            }
        } else if thinkingNow || rig.happy >= 0.2 {
            rig.blink = 0.0
        }

        // Pause the display link as soon as the rig settles (zero idle CPU)
        let hasActiveTimeline = (behaviorContext.stage == .running || behaviorContext.stage == .fastLoading)
            || pointerActive
            || inOverride
            || now < happyUntil
            || now < wideUntil
            || isBlinking

        if !hasActiveTimeline {
            let eps = Self.settleEpsilon
            let physicsSettled = abs(targetYaw - rig.yaw) <= eps
                && abs(targetPitch - rig.pitch) <= eps
                && abs(targetRoll - rig.roll) <= eps
                && abs(targetSquint - rig.eyeSquint) <= eps
                && abs(targetHappy - rig.happy) <= eps
                && abs(targetWide - rig.eyeWide) <= eps
                && abs(rig.hopY) <= 0.02
                && abs(hopVy) <= 0.05
                && abs(1.0 - rig.squashX) <= eps
                && abs(1.0 - rig.squashY) <= eps
                && rig.blink <= eps

            if physicsSettled {
                rig.yaw = targetYaw
                rig.pitch = targetPitch
                rig.roll = targetRoll
                rig.eyeSquint = targetSquint
                rig.happy = targetHappy
                rig.eyeWide = targetWide
                rig.hopY = 0.0
                hopVy = 0.0
                rig.squashX = 1.0
                rig.squashY = 1.0
                rig.blink = 0.0
                pauseDisplayDriver()
                if !thinkingNow && rig.happy < 0.2 {
                    if nextBlinkTime <= now {
                        nextBlinkTime = now + 3.8 + Double.random(in: 0.0...1.4)
                    }
                    scheduleNextBlinkWake(now: now)
                }
            }
        }
    }

    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v < lo ? lo : (v > hi ? hi : v)
    }
}
