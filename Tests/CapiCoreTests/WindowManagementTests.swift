import CapiCore
import CoreGraphics
import Foundation
import XCTest

final class WindowManagementTests: XCTestCase {
    // MARK: - Action Metadata

    func testAllTwelveSnapActionsHaveCompleteMetadataAndCodableRoundTrip() throws {
        XCTAssertEqual(WindowSnapAction.allCases.count, 12)

        for action in WindowSnapAction.allCases {
            XCTAssertFalse(action.displayName.isEmpty, "\(action) missing displayName")
            XCTAssertFalse(action.subtitle.isEmpty, "\(action) missing subtitle")
            XCTAssertFalse(action.symbolName.isEmpty, "\(action) missing symbolName")
            XCTAssertFalse(action.alternateSearchNames.isEmpty, "\(action) missing alternateSearchNames")

            let encoded = try JSONEncoder().encode(action)
            let decoded = try JSONDecoder().decode(WindowSnapAction.self, from: encoded)
            XCTAssertEqual(decoded, action)
        }

        XCTAssertEqual(WindowSnapAction.leftHalf.displayName, "窗口：左半屏")
        XCTAssertTrue(WindowSnapAction.leftHalf.alternateSearchNames.contains("Left Half"))
        XCTAssertTrue(WindowSnapAction.leftHalf.alternateSearchNames.contains("zbp"))

        XCTAssertEqual(WindowSnapAction.rightHalf.displayName, "窗口：右半屏")
        XCTAssertTrue(WindowSnapAction.rightHalf.alternateSearchNames.contains("Right Half"))
        XCTAssertTrue(WindowSnapAction.rightHalf.alternateSearchNames.contains("ybp"))

        XCTAssertEqual(WindowSnapAction.center70.displayName, "窗口：居中 70%")
        XCTAssertTrue(WindowSnapAction.center70.alternateSearchNames.contains("jz"))

        XCTAssertEqual(WindowSnapAction.maximize.displayName, "窗口：最大化")
        XCTAssertTrue(WindowSnapAction.maximize.alternateSearchNames.contains("zdh"))

        XCTAssertEqual(WindowSnapAction.nextDisplay.displayName, "窗口：移至下一显示器")
        XCTAssertTrue(WindowSnapAction.nextDisplay.alternateSearchNames.contains("Next Display"))

        XCTAssertEqual(WindowSnapAction.restorePrevious.displayName, "窗口：恢复原尺寸")
        XCTAssertTrue(WindowSnapAction.restorePrevious.alternateSearchNames.contains("Restore"))
    }

    // MARK: - Single-Screen Snap Presets

    func testAllTenLayoutPresetsOnStandardScreen() {
        let visible = CGRect(x: 0, y: 60, width: 1440, height: 800)
        let current = CGRect(x: 200, y: 180, width: 700, height: 500)
        let screens = [visible]

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .leftHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 0, y: 60, width: 720, height: 800)
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .rightHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 720, y: 60, width: 720, height: 800)
        )

        // AppKit coordinates have +Y upward, so topHalf sits above bottomHalf.
        let topHalf = WindowSnapGeometry.targetFrame(
            for: .topHalf,
            currentFrame: current,
            currentScreenVisibleFrame: visible,
            allScreenVisibleFrames: screens
        )
        let bottomHalf = WindowSnapGeometry.targetFrame(
            for: .bottomHalf,
            currentFrame: current,
            currentScreenVisibleFrame: visible,
            allScreenVisibleFrames: screens
        )
        XCTAssertEqual(topHalf, CGRect(x: 0, y: 460, width: 1440, height: 400))
        XCTAssertEqual(bottomHalf, CGRect(x: 0, y: 60, width: 1440, height: 400))

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .center70,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 216, y: 180, width: 1008, height: 560)
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .maximize,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            visible
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .topLeftQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 0, y: 460, width: 720, height: 400)
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .topRightQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 720, y: 460, width: 720, height: 400)
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .bottomLeftQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 0, y: 60, width: 720, height: 400)
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .bottomRightQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 720, y: 60, width: 720, height: 400)
        )
    }

    func testOddDimensionScreenPartitionsWithoutGapOrOverlap() throws {
        let visible = CGRect(x: -1511, y: 37, width: 1511, height: 945)
        let current = CGRect(x: -1200, y: 200, width: 600, height: 500)
        let screens = [visible]

        let left = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .leftHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        let right = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .rightHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        XCTAssertEqual(left.maxX, right.minX)
        XCTAssertEqual(left.union(right), visible)

        let top = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .topHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        let bottom = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .bottomHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        XCTAssertEqual(bottom.maxY, top.minY)
        XCTAssertEqual(top.union(bottom), visible)

        let tl = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .topLeftQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        let tr = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .topRightQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        let bl = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .bottomLeftQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )
        let br = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .bottomRightQuarter,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            )
        )

        XCTAssertEqual(tl.union(tr).union(bl).union(br), visible)
        XCTAssertEqual(
            tl.width * tl.height + tr.width * tr.height + bl.width * bl.height + br.width * br.height,
            visible.width * visible.height
        )
    }

    // MARK: - Multi-Display Next Display & Wrapping

    func testNextDisplayReturnsNilForSingleDisplay() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let current = CGRect(x: 100, y: 100, width: 800, height: 600)

        let target = WindowSnapGeometry.targetFrame(
            for: .nextDisplay,
            currentFrame: current,
            currentScreenVisibleFrame: screen,
            allScreenVisibleFrames: [screen]
        )
        XCTAssertNil(target)
    }

    func testNextDisplayCyclesAndWrapsAcrossThreeDisplays() throws {
        let leftScreen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let mainScreen = CGRect(x: 0, y: 0, width: 2880, height: 1800)
        let rightScreen = CGRect(x: 2880, y: 200, width: 1440, height: 900)

        let sorted = WindowSnapGeometry.sortedScreenFrames([rightScreen, leftScreen, mainScreen])
        XCTAssertEqual(sorted, [leftScreen, mainScreen, rightScreen])

        // Start as left-half on leftScreen -> should become left-half on mainScreen.
        let frameOnLeft = CGRect(x: -1440, y: 0, width: 720, height: 900)
        let movedToMain = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .nextDisplay,
                currentFrame: frameOnLeft,
                currentScreenVisibleFrame: leftScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(movedToMain, CGRect(x: 0, y: 0, width: 1440, height: 1800))

        // Move from mainScreen -> rightScreen.
        let movedToRight = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .nextDisplay,
                currentFrame: movedToMain,
                currentScreenVisibleFrame: mainScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(movedToRight, CGRect(x: 2880, y: 200, width: 720, height: 900))

        // Move from rightScreen -> wraps back to leftScreen!
        let wrappedToLeft = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .nextDisplay,
                currentFrame: movedToRight,
                currentScreenVisibleFrame: rightScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(wrappedToLeft, frameOnLeft)
    }

    func testNextDisplayClampsPartiallyOffscreenWindowIntoDestination() throws {
        let first = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let second = CGRect(x: 1440, y: 0, width: 1280, height: 720)
        let partiallyOffscreen = CGRect(x: -300, y: -150, width: 900, height: 600)

        let moved = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .nextDisplay,
                currentFrame: partiallyOffscreen,
                currentScreenVisibleFrame: first,
                allScreenVisibleFrames: [first, second]
            )
        )

        XCTAssertGreaterThanOrEqual(moved.minX, second.minX)
        XCTAssertGreaterThanOrEqual(moved.minY, second.minY)
        XCTAssertLessThanOrEqual(moved.maxX, second.maxX)
        XCTAssertLessThanOrEqual(moved.maxY, second.maxY)
    }

    func testScreenIndexPrefersLargestOverlapAndFallsBackToNearest() {
        let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let right = CGRect(x: 1440, y: 0, width: 1440, height: 900)

        // Straddling mostly on the right screen
        let straddling = CGRect(x: 1340, y: 100, width: 500, height: 500)
        XCTAssertEqual(WindowSnapGeometry.screenIndex(for: straddling, in: [left, right]), 1)

        // Completely off-screen to the far right
        let offscreen = CGRect(x: 4000, y: 100, width: 400, height: 300)
        XCTAssertEqual(WindowSnapGeometry.screenIndex(for: offscreen, in: [left, right]), 1)
    }

    // MARK: - Restore Previous

    func testRestorePreviousReturnsStoredFrameOrNil() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let snapped = CGRect(x: 0, y: 0, width: 720, height: 900)
        let original = CGRect(x: 240, y: 160, width: 920, height: 610)

        XCTAssertNil(
            WindowSnapGeometry.targetFrame(
                for: .restorePrevious,
                currentFrame: snapped,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible],
                previousFrame: nil
            )
        )

        XCTAssertNil(
            WindowSnapGeometry.targetFrame(
                for: .restorePrevious,
                currentFrame: snapped,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible],
                previousFrame: .zero
            )
        )

        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .restorePrevious,
                currentFrame: snapped,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible],
                previousFrame: original
            ),
            original
        )
    }

    // MARK: - AppKit <-> Accessibility Coordinate Conversions

    func testAppKitToAccessibilityAndInverseRoundTripAcrossDisplayLayouts() {
        let primaryHeight: CGFloat = 900

        let testCases: [(appKit: CGRect, expectedAX: CGRect)] = [
            // Window flush below a 25pt menu bar on the primary screen
            (
                appKit: CGRect(x: 0, y: 475, width: 1440, height: 400),
                expectedAX: CGRect(x: 0, y: 25, width: 1440, height: 400)
            ),
            // Window sitting on the bottom edge of the primary screen
            (
                appKit: CGRect(x: 100, y: 0, width: 800, height: 450),
                expectedAX: CGRect(x: 100, y: 450, width: 800, height: 450)
            ),
            // Secondary screen positioned ABOVE the primary screen (negative AX Y)
            (
                appKit: CGRect(x: 0, y: 900, width: 1920, height: 1080),
                expectedAX: CGRect(x: 0, y: -1080, width: 1920, height: 1080)
            ),
            // Secondary screen positioned BELOW the primary screen (AX Y >= primaryHeight)
            (
                appKit: CGRect(x: 200, y: -400, width: 1000, height: 400),
                expectedAX: CGRect(x: 200, y: 900, width: 1000, height: 400)
            ),
            // Secondary screen to the LEFT with negative X
            (
                appKit: CGRect(x: -1440, y: 120, width: 720, height: 600),
                expectedAX: CGRect(x: -1440, y: 180, width: 720, height: 600)
            )
        ]

        for (appKit, expectedAX) in testCases {
            let ax = WindowSnapGeometry.appKitToAccessibility(
                appKit,
                primaryScreenFrameHeight: primaryHeight
            )
            XCTAssertEqual(ax, expectedAX)

            let roundTrippedAppKit = WindowSnapGeometry.accessibilityToAppKit(
                ax,
                primaryScreenFrameHeight: primaryHeight
            )
            XCTAssertEqual(roundTrippedAppKit, appKit)

            let roundTrippedAX = WindowSnapGeometry.appKitToAccessibility(
                roundTrippedAppKit,
                primaryScreenFrameHeight: primaryHeight
            )
            XCTAssertEqual(roundTrippedAX, expectedAX)
        }
    }

    func testTopAndBottomHalvesMapToExpectedAccessibilityPositions() throws {
        // Primary screen 1440x900 with 25pt menu bar at top and 75pt dock at bottom:
        // visibleFrame in AppKit is y: 75..875 (height 800)
        let primaryHeight: CGFloat = 900
        let visible = CGRect(x: 0, y: 75, width: 1440, height: 800)
        let current = CGRect(x: 100, y: 200, width: 600, height: 400)

        let topHalfAppKit = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .topHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            )
        )
        let bottomHalfAppKit = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .bottomHalf,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            )
        )

        let topHalfAX = WindowSnapGeometry.appKitToAccessibility(
            topHalfAppKit,
            primaryScreenFrameHeight: primaryHeight
        )
        let bottomHalfAX = WindowSnapGeometry.appKitToAccessibility(
            bottomHalfAppKit,
            primaryScreenFrameHeight: primaryHeight
        )

        // In AX coordinates, topHalf starts right below the 25pt menu bar (y = 25),
        // and bottomHalf sits directly beneath it (y = 425..825), leaving 75pt for the dock.
        XCTAssertEqual(topHalfAX, CGRect(x: 0, y: 25, width: 1440, height: 400))
        XCTAssertEqual(bottomHalfAX, CGRect(x: 0, y: 425, width: 1440, height: 400))
    }
}
