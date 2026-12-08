import AppKit
import CapiCore
import QuartzCore
import SwiftUI

/// Borderless, non-activating single-sheet Liquid Glass HUD panel for the Window Switcher
/// (`⌥Tab` / `⌘\``). Keeps `hasShadow = false` unconditionally so WindowServer never draws a
/// dark outer rim around the `48pt` transparent `shadowGutter` (`AGENTS.md` §2).
@MainActor
final class WindowSwitcherPanel: NSPanel {
    static let shadowGutter: CGFloat = 48

    let zoomHostView: FlippedZoomHostView
    var zoomState: PanelZoomState { zoomHostView.zoomState }
    private(set) var currentEffectiveScale: CGFloat = 1.0
    private var visibilityGeneration: UInt64 = 0

    init(contentView: NSView, zoomState: PanelZoomState = PanelZoomState()) {
        let gutter = Self.shadowGutter
        let initialLogicalSize = NSSize(
            width: 580 + gutter * 2.0,
            height: 248 + gutter * 2.0
        )
        let host = FlippedZoomHostView(
            hostingView: contentView,
            zoomState: zoomState,
            logicalSize: initialLogicalSize,
            scale: zoomState.effectiveScale
        )
        self.zoomHostView = host

        super.init(
            contentRect: NSRect(origin: .zero, size: initialLogicalSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.isMovable = false
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.hasShadow = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.animationBehavior = .none
        self.contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Centers the switcher HUD on `screen` (clamped inside `visibleFrame`) with `shadowGutter`
    /// padding and reveals it without stealing key focus from the frontmost application.
    func presentCentered(
        on screen: NSScreen?,
        contentSize: NSSize,
        zoomScale: CGFloat,
        reduceMotion: Bool
    ) {
        visibilityGeneration &+= 1
        let expectedGeneration = visibilityGeneration

        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let gutter = Self.shadowGutter
        let effectiveScale = Self.clampEffectiveScale(
            desiredScale: zoomScale,
            contentWidth: contentSize.width,
            contentHeight: contentSize.height,
            visibleFrame: visible
        )

        let totalWidth = contentSize.width + gutter * 2.0
        let totalHeight = contentSize.height + gutter * 2.0
        let windowWidth = (totalWidth * effectiveScale).rounded()
        let windowHeight = (totalHeight * effectiveScale).rounded()
        let scaledGutter = (gutter * effectiveScale).rounded()
        let scaledCardWidth = windowWidth - scaledGutter * 2.0
        let scaledCardHeight = windowHeight - scaledGutter * 2.0

        let minCardX = visible.minX + 12.0
        let maxCardX = max(minCardX, visible.maxX - 12.0 - scaledCardWidth)
        let centeredCardX = (visible.midX - scaledCardWidth / 2.0).rounded()
        let clampedCardX = min(maxCardX, max(minCardX, centeredCardX))

        let minCardY = visible.minY + 12.0
        let maxCardY = max(minCardY, visible.maxY - 12.0 - scaledCardHeight)
        let centeredCardY = (visible.midY - scaledCardHeight / 2.0).rounded()
        let clampedCardY = min(maxCardY, max(minCardY, centeredCardY))

        let targetFrame = NSRect(
            x: clampedCardX - scaledGutter,
            y: clampedCardY - scaledGutter,
            width: windowWidth,
            height: windowHeight
        )

        currentEffectiveScale = effectiveScale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            self.zoomHostView.applyLayout(
                logicalSize: NSSize(width: totalWidth, height: totalHeight),
                effectiveScale: effectiveScale,
                layoutImmediately: true
            )
            self.setFrame(targetFrame, display: false)
        }
        CATransaction.commit()
        invalidateShadow()

        _ = expectedGeneration
        _ = reduceMotion
        // Instant zero-lag reveal matching AltTab (0ms displayDelay) so quick `⌘+\`` presses
        // visibly present the Liquid Glass preview strip without fade lag.
        alphaValue = 1.0
        orderFrontRegardless()
        displayIfNeeded()
    }

    /// Orders the switcher panel out immediately with zero lingering fade so focus transfer feels instant.
    func dismissImmediately() {
        visibilityGeneration &+= 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            ctx.allowsImplicitAnimation = false
            self.animator().alphaValue = 0.0
        }
        CATransaction.commit()
        orderOut(nil)
    }

    private static func clampEffectiveScale(
        desiredScale: CGFloat,
        contentWidth: CGFloat,
        contentHeight: CGFloat,
        visibleFrame: NSRect
    ) -> CGFloat {
        let maxW = max(0.85, (visibleFrame.width - 24.0) / max(1.0, contentWidth))
        let maxH = max(0.85, (visibleFrame.height - 32.0) / max(1.0, contentHeight))
        let clampedDesired = CGFloat(CapiPreferences.clampZoomScale(Double(desiredScale)))
        return max(0.85, min(clampedDesired, min(maxW, maxH)))
    }
}
