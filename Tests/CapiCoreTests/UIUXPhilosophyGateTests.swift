import Foundation
import XCTest

/// Automated UI/UX Design Philosophy & Keyboard-First Regression Gates (Kooro Standard v2.0).
/// Any code change by an agent or PR contributor violating Spotlight native appearance,
/// single-sheet glass, top-pinned motion, 120fps scroll architecture, keyboard-first UX,
/// or locked Titanium Silver Cube mascot integrity fails `swift test` immediately.
final class UIUXPhilosophyGateTests: XCTestCase {
    private static func repoRootURL(filePath: String = #filePath) throws -> URL {
        // .../Tests/CapiCoreTests/UIUXPhilosophyGateTests.swift -> repo root
        let url = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = url.appendingPathComponent("Sources/Capi", isDirectory: true)
        guard FileManager.default.fileExists(atPath: sourcesDir.path) else {
            throw NSError(
                domain: "UIUXPhilosophyGateTests",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to locate Sources/Capi from \(filePath)"]
            )
        }
        return url
    }

    private func readSource(_ relativePath: String) throws -> String {
        let root = try Self.repoRootURL()
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func swiftFiles(under relativeDir: String) throws -> [URL] {
        let root = try Self.repoRootURL()
        let base = root.appendingPathComponent(relativeDir, isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        var urls: [URL] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            urls.append(fileURL)
        }
        return urls.sorted { $0.path < $1.path }
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var searchRange = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, options: [], range: searchRange) {
            count += 1
            searchRange = found.upperBound..<haystack.endIndex
        }
        return count
    }

    // MARK: - Gate U-1: Locked Brand & Titanium Silver Cube Mascot Integrity

    func testLockedBrandAndTitaniumMascotIntegrity() throws {
        let mascot = try readSource("Sources/Capi/Views/Mascot/MascotRenderer.swift")
        XCTAssertTrue(mascot.contains("0xECEAE3"), "Locked Titanium Mascot highlight hex 0xECEAE3 missing")
        XCTAssertTrue(mascot.contains("0xD1CDC4"), "Locked Titanium Mascot midtone hex 0xD1CDC4 missing")
        XCTAssertTrue(mascot.contains("0x9B978E"), "Locked Titanium Mascot side fill hex 0x9B978E missing")
        XCTAssertTrue(mascot.contains("0x161817"), "Locked Titanium Mascot solid eye hex 0x161817 missing")
        XCTAssertTrue(mascot.contains("dash:"), "Locked Titanium Mascot dashed construction seams missing")

        let buildScript = try readSource("scripts/build_kooro.sh")
        XCTAssertTrue(buildScript.contains("Kooro.app"), "build_kooro.sh must package Kooro.app")
        XCTAssertTrue(buildScript.contains("com.kooro.app"), "build_kooro.sh must use bundle ID com.kooro.app")

        for fileURL in try swiftFiles(under: "Sources") {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertFalse(
                content.contains("Capibara"),
                "User-facing 'Capibara' naming regression found in \(fileURL.path)"
            )
        }
    }

    // MARK: - Gate U-2: Keyboard-First Product Philosophy

    func testKeyboardFirstPhilosophyForbidsMouseNagBars() throws {
        let forbiddenSymbols = [
            "frontmostContextBar",
            "shouldShowFrontmostContextBar",
            "attachDetectedFrontmostContext",
            "点击附带",
            "点击此处",
            "Click to attach",
            "请用鼠标"
        ]
        for dir in ["Sources/Capi/Views", "Sources/Capi/State"] {
            for fileURL in try swiftFiles(under: dir) {
                let content = try String(contentsOf: fileURL, encoding: .utf8)
                for symbol in forbiddenSymbols {
                    XCTAssertFalse(
                        content.contains(symbol),
                        "Keyboard-First violation '\(symbol)' found in \(fileURL.path)"
                    )
                }
            }
        }

        let launcherFiles = [try Self.repoRootURL().appendingPathComponent("Sources/Capi/Views/RootLauncherView.swift")]
            + (try swiftFiles(under: "Sources/Capi/Views/Launcher"))
        for fileURL in launcherFiles {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            XCTAssertFalse(
                content.contains(".onTapGesture"),
                "Interactive elements in \(fileURL.lastPathComponent) must use keyboard-accessible Button controls, never .onTapGesture"
            )
        }
    }

    // MARK: - Gate U-3: Zero Outer Floating Black Border Contract

    func testWindowShadowContractPreventsOuterBlackBorder() throws {
        let panelSource = try readSource("Sources/Capi/App/LauncherPanel.swift")
        XCTAssertTrue(
            panelSource.contains("self.hasShadow = false"),
            "LauncherPanel must disable AppKit WindowServer shadow when using shadowGutter glass shadows"
        )
        XCTAssertFalse(
            panelSource.contains("self.hasShadow = true"),
            "Setting LauncherPanel.hasShadow = true causes macOS WindowServer 1pt solid black rim around glass shadows"
        )
    }

    // MARK: - Gate U-4: Native macOS 26 Spotlight Single-Sheet Glass & Controls

    func testSpotlightSingleSheetNoBoxInBoxOrLegacySegmentedControls() throws {
        let header = try readSource("Sources/Capi/Views/Launcher/LauncherSearchWellView.swift")
        XCTAssertFalse(header.contains("wellBackgroundShape"), "LauncherSearchWellView must sit directly on primary glass shell without nested well box")
        XCTAssertFalse(header.contains("wellStrokeShape"), "LauncherSearchWellView must not draw a nested search-well stroke frame")
        XCTAssertFalse(header.contains(".pickerStyle(.segmented)"), "Row 2 route selector must use native Spotlight capsule pills, not AppKit segmented blue chrome")
        XCTAssertFalse(header.contains(".menuIndicator(.visible)"), "Row 2 menus must use unified spotlightMenuPill indicators")
        XCTAssertFalse(
            header.contains(".menuStyle(.borderlessButton)"),
            "SwiftUI Menu .borderlessButton strips capsule fills on Liquid Glass; use spotlightMenuPill Button + native NSMenu"
        )
        XCTAssertLessThanOrEqual(
            occurrences(of: "prominent: true", in: header),
            1,
            "Apple HIG allows at most ONE prominent accent control on LauncherSearchWellView"
        )
    }

    // MARK: - Gate U-5: Spotlight Zero-Jitter Top-Pinned Motion

    func testSpotlightMotionForbidsPerKeystrokeHeightAndRowAnimation() throws {
        let panelSource = try readSource("Sources/Capi/App/LauncherPanel.swift")
        XCTAssertFalse(
            panelSource.contains("animator().setFrame"),
            "AppKit bottom-left animator().setFrame causes vertical top-edge bounce; use top-pinned curtain resize"
        )

        let modelSource = try readSource("Sources/Capi/State/CapiAppModel.swift")
        XCTAssertTrue(
            modelSource.contains("static let canonicalLauncherIdleHeight"),
            "CapiAppModel must define a fixed canonicalLauncherIdleHeight to eliminate per-keystroke height jitter"
        )
        if let fnRange = modelSource.range(of: "func notifyDesiredPanelHeight()"),
           let bodyEnd = modelSource.range(of: "private func flushDesiredPanelSize()", range: fnRange.upperBound..<modelSource.endIndex)
        {
            let notifyBody = String(modelSource[fnRange.lowerBound..<bodyEnd.lowerBound])
            XCTAssertFalse(
                notifyBody.contains("Task.yield()"),
                "notifyDesiredPanelHeight() must sync panel size synchronously on @MainActor instead of deferring 1 frame"
            )
        } else {
            XCTFail("Could not locate notifyDesiredPanelHeight() in CapiAppModel.swift")
        }

        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        XCTAssertFalse(launcherView.contains("value: itemIDs"), "High-frequency keystroke filtering must not animate row diffs")
        XCTAssertFalse(launcherView.contains("value: idleContentKind"), "Empty/filtered stage swap must not overlap rows via animated crossfade")
        XCTAssertFalse(launcherView.contains("matchedGeometryEffect(id: \"launcherSel\""), "Row highlight must update instantaneously without sluggish glide lag")
    }

    // MARK: - Gate U-6: 120fps Scroll Virtualization, Pre-Rasterized Icons & Hover Immunity

    func testScrollPerformanceArchitectureVirtualizationAndComplexity() throws {
        let launcherView = try readSource("Sources/Capi/Views/RootLauncherView.swift")
        XCTAssertTrue(launcherView.contains("LazyVStack("), "RootLauncherView must virtualize live rows with LazyVStack")
        XCTAssertFalse(launcherView.contains("appShortcutDigit(for:"), "Do not run O(N) appShortcutDigit lookup inside ForEach rows")
        XCTAssertFalse(launcherView.contains("LauncherRowButtonBody"), "Launcher rows must stay stateless on hover during fast scroll")
        XCTAssertTrue(launcherView.contains("NSView.boundsDidChangeNotification"), "Launcher must suppress hover churn during scroll bounds changes")
        XCTAssertTrue(launcherView.contains("NSScrollView.didLiveScrollNotification"), "Launcher must suppress hover churn during live scroll")
        XCTAssertTrue(launcherView.contains("ScrollHoverTracker"), "RootLauncherView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        XCTAssertFalse(launcherView.contains("@State private var scrollHoverSuppressedUntil"), "Never store scroll-frame timestamps in @State (causes per-frame body invalidation)")

        let clipboardView = try readSource("Sources/Capi/Views/ClipboardHistoryView.swift")
        XCTAssertTrue(clipboardView.contains("NSView.boundsDidChangeNotification"), "Clipboard must suppress hover churn during scroll bounds changes")
        XCTAssertTrue(clipboardView.contains("NSScrollView.didLiveScrollNotification"), "Clipboard must suppress hover churn during live scroll")
        XCTAssertTrue(clipboardView.contains("ScrollHoverTracker"), "ClipboardHistoryView must isolate scroll/pointer timestamps in non-observable ScrollHoverTracker")
        XCTAssertFalse(clipboardView.contains("value: entryIDs"), "Clipboard scroll container must not wrap LazyVStack in animated entryIDs diffs")
        XCTAssertFalse(clipboardView.contains("value: hoveredClipboardID"), "Clipboard scroll container must not wrap LazyVStack in animated hover diffs")

        let iconCache = try readSource("Sources/Capi/System/AppActionService.swift")
        XCTAssertTrue(iconCache.contains("NSBitmapImageRep"), "AppIconCache must pre-rasterize icons into bounded NSBitmapImageRep bitmaps")
        XCTAssertTrue(iconCache.contains("min(96"), "AppIconCache bitmap side must remain bounded <= 96px for 120fps scroll performance")
        XCTAssertTrue(iconCache.contains("func prewarm("), "AppIconCache must support prewarming bundle icons off critical scroll frames")
    }

    // MARK: - Gate U-7: Zero Snapshot Control Divergence on Floating Glass Panels

    func testZeroSnapshotControlDivergenceOnFloatingPanels() throws {
        let floatingTargets = [
            "Sources/Capi/Views/RootLauncherView.swift",
            "Sources/Capi/Views/ClipboardHistoryView.swift",
            "Sources/Capi/Views/Assistant/MenuBarCockpitView.swift",
            "Sources/Capi/Views/Notification/CapiNotificationBanner.swift"
        ]
        var targetURLs = try floatingTargets.map { try Self.repoRootURL().appendingPathComponent($0) }
        targetURLs.append(contentsOf: try swiftFiles(under: "Sources/Capi/Views/Launcher"))

        for url in targetURLs {
            let content = try String(contentsOf: url, encoding: .utf8)
            XCTAssertFalse(
                content.contains(".capiSystemButton"),
                "Floating glass panel \(url.lastPathComponent) must use .capiGlassPillButton instead of .capiSystemButton snapshot-forked chrome"
            )
            XCTAssertFalse(
                content.contains("snapshotScopePill"),
                "Floating glass panel \(url.lastPathComponent) must not fork snapshot-only pills"
            )
        }
    }

    // MARK: - Gate G-3: Zero Raw Animation Literals in Views

    func testViewsContainZeroRawAnimationLiterals() throws {
        let pattern = #"\.(spring|easeInOut|easeOut|easeIn|linear|interpolatingSpring|bouncy|snappy|smooth)\("#
        let regex = try NSRegularExpression(pattern: pattern)

        for fileURL in try swiftFiles(under: "Sources/Capi/Views") {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            let range = NSRange(content.startIndex..<content.endIndex, in: content)
            let matches = regex.matches(in: content, range: range)
            XCTAssertEqual(
                matches.count,
                0,
                "Gate G-3 violation: raw Animation literal in \(fileURL.path); route all view animations through CapiMotion"
            )
        }
    }
}
