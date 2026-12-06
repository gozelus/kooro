import CapiCore
import CoreGraphics
import Foundation
import XCTest

final class WindowManagementTests: XCTestCase {
    // MARK: - Action Metadata

    func testAllTwentySnapActionsHaveCompleteMetadataAndCodableRoundTrip() throws {
        XCTAssertEqual(WindowSnapAction.allCases.count, 20)

        for action in WindowSnapAction.allCases {
            XCTAssertFalse(action.displayName.isEmpty, "\(action) missing displayName")
            XCTAssertFalse(action.subtitle.isEmpty, "\(action) missing subtitle")
            XCTAssertFalse(action.symbolName.isEmpty, "\(action) missing symbolName")
            XCTAssertFalse(action.alternateSearchNames.isEmpty, "\(action) missing alternateSearchNames")

            let encoded = try JSONEncoder().encode(action)
            let decoded = try JSONDecoder().decode(WindowSnapAction.self, from: encoded)
            XCTAssertEqual(decoded, action)

            // Every action must be searchable via universal window/snap/Chinese/Pinyin triggers.
            for universalQuery in ["窗口", "分屏", "window", "snap", "fp", "ck"] {
                XCTAssertNotNil(
                    SearchMatcher.match(
                        query: universalQuery,
                        displayName: action.displayName,
                        alternateNames: action.alternateSearchNames,
                        allowFuzzy: false
                    ),
                    "Expected '\(universalQuery)' to match \(action)"
                )
            }
        }

        XCTAssertEqual(WindowSnapAction.leftHalf.displayName, "窗口：左半屏")
        XCTAssertTrue(WindowSnapAction.leftHalf.alternateSearchNames.contains("Left Half"))
        XCTAssertTrue(WindowSnapAction.leftHalf.alternateSearchNames.contains("zbp"))

        XCTAssertEqual(WindowSnapAction.rightHalf.displayName, "窗口：右半屏")
        XCTAssertTrue(WindowSnapAction.rightHalf.alternateSearchNames.contains("Right Half"))
        XCTAssertTrue(WindowSnapAction.rightHalf.alternateSearchNames.contains("ybp"))

        XCTAssertEqual(WindowSnapAction.leftThird.displayName, "窗口：左三分之一")
        XCTAssertTrue(WindowSnapAction.leftThird.alternateSearchNames.contains("1/3"))
        XCTAssertTrue(WindowSnapAction.leftThird.alternateSearchNames.contains("zsfzy"))

        XCTAssertEqual(WindowSnapAction.centerThird.displayName, "窗口：中三分之一")
        XCTAssertTrue(WindowSnapAction.centerThird.alternateSearchNames.contains("1/3"))

        XCTAssertEqual(WindowSnapAction.rightThird.displayName, "窗口：右三分之一")
        XCTAssertTrue(WindowSnapAction.rightThird.alternateSearchNames.contains("ysfzy"))

        XCTAssertEqual(WindowSnapAction.leftTwoThirds.displayName, "窗口：左三分之二")
        XCTAssertTrue(WindowSnapAction.leftTwoThirds.alternateSearchNames.contains("2/3"))

        XCTAssertEqual(WindowSnapAction.rightTwoThirds.displayName, "窗口：右三分之二")
        XCTAssertTrue(WindowSnapAction.rightTwoThirds.alternateSearchNames.contains("2/3"))

        XCTAssertEqual(WindowSnapAction.almostMaximize.displayName, "窗口：几乎最大化")
        XCTAssertEqual(WindowSnapAction.center.displayName, "窗口：居中（保持尺寸）")
        XCTAssertTrue(WindowSnapAction.center.alternateSearchNames.contains("juzhong"))

        XCTAssertEqual(WindowSnapAction.center70.displayName, "窗口：居中 70%")
        XCTAssertTrue(WindowSnapAction.center70.alternateSearchNames.contains("jz"))

        XCTAssertEqual(WindowSnapAction.maximize.displayName, "窗口：最大化")
        XCTAssertTrue(WindowSnapAction.maximize.alternateSearchNames.contains("zdh"))

        XCTAssertEqual(WindowSnapAction.nextDisplay.displayName, "窗口：移至下一显示器")
        XCTAssertTrue(WindowSnapAction.nextDisplay.alternateSearchNames.contains("Next Display"))

        XCTAssertEqual(WindowSnapAction.previousDisplay.displayName, "窗口：移至上一显示器")
        XCTAssertTrue(WindowSnapAction.previousDisplay.alternateSearchNames.contains("Previous Display"))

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

        // Thirds & Two-Thirds on 1440px screen (exact 480 / 960 splits)
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .leftThird,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 0, y: 60, width: 480, height: 800)
        )
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .centerThird,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 480, y: 60, width: 480, height: 800)
        )
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .rightThird,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 960, y: 60, width: 480, height: 800)
        )
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .leftTwoThirds,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 0, y: 60, width: 960, height: 800)
        )
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .rightTwoThirds,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 480, y: 60, width: 960, height: 800)
        )

        // Almost Maximize (90% centered)
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .almostMaximize,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 72, y: 100, width: 1296, height: 720)
        )

        // Center (keep current 700x500 size)
        XCTAssertEqual(
            WindowSnapGeometry.targetFrame(
                for: .center,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: screens
            ),
            CGRect(x: 370, y: 210, width: 700, height: 500)
        )
    }

    func testThirdsPartitionOddDimensionScreenWithoutGapOrOverlap() throws {
        let visible = CGRect(x: -1511, y: 37, width: 1511, height: 945)
        let current = CGRect(x: -1200, y: 200, width: 600, height: 500)
        let screens = [visible]

        let t1 = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .leftThird, currentFrame: current, currentScreenVisibleFrame: visible, allScreenVisibleFrames: screens))
        let t2 = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .centerThird, currentFrame: current, currentScreenVisibleFrame: visible, allScreenVisibleFrames: screens))
        let t3 = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .rightThird, currentFrame: current, currentScreenVisibleFrame: visible, allScreenVisibleFrames: screens))
        let l23 = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .leftTwoThirds, currentFrame: current, currentScreenVisibleFrame: visible, allScreenVisibleFrames: screens))
        let r23 = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .rightTwoThirds, currentFrame: current, currentScreenVisibleFrame: visible, allScreenVisibleFrames: screens))

        XCTAssertEqual(t1.maxX, t2.minX)
        XCTAssertEqual(t2.maxX, t3.minX)
        XCTAssertEqual(t1.union(t2).union(t3), visible)
        XCTAssertEqual(l23.maxX, t3.minX)
        XCTAssertEqual(l23.union(t3), visible)
        XCTAssertEqual(t1.maxX, r23.minX)
        XCTAssertEqual(t1.union(r23), visible)
    }

    func testCenterClampsOversizedWindowToVisibleFrameAndHandlesEmptySize() throws {
        let visible = CGRect(x: 0, y: 50, width: 1280, height: 720)
        let oversized = CGRect(x: -200, y: -100, width: 1920, height: 1080)

        let clamped = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .center,
                currentFrame: oversized,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            )
        )
        XCTAssertEqual(clamped, visible)

        let fallback = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .center,
                currentFrame: .zero,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            )
        )
        XCTAssertEqual(
            fallback,
            WindowSnapGeometry.targetFrame(
                for: .center70,
                currentFrame: .zero,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            )
        )
    }

    func testRepeatedActionCyclingLeftAndRightHalves() throws {
        let visible = CGRect(x: 0, y: 60, width: 1440, height: 800)
        let arbitrary = CGRect(x: 200, y: 180, width: 700, height: 500)

        // Left side cycle: arbitrary -> 1/2 -> 2/3 -> 1/3 -> 1/2 (including <=8pt tolerance)
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.leftHalf, currentFrame: arbitrary, currentScreenVisibleFrame: visible),
            .leftHalf
        )
        let leftHalf = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .leftHalf, currentFrame: arbitrary, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        let leftHalfJittered = CGRect(x: leftHalf.minX + 3, y: leftHalf.minY, width: leftHalf.width - 4, height: leftHalf.height)
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.leftHalf, currentFrame: leftHalfJittered, currentScreenVisibleFrame: visible),
            .leftTwoThirds
        )
        let leftTwoThirds = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .leftTwoThirds, currentFrame: leftHalf, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.leftHalf, currentFrame: leftTwoThirds, currentScreenVisibleFrame: visible),
            .leftThird
        )
        let leftThird = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .leftThird, currentFrame: leftTwoThirds, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.leftHalf, currentFrame: leftThird, currentScreenVisibleFrame: visible),
            .leftHalf
        )

        // Right side cycle: arbitrary -> 1/2 -> 2/3 -> 1/3 -> 1/2
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.rightHalf, currentFrame: arbitrary, currentScreenVisibleFrame: visible),
            .rightHalf
        )
        let rightHalf = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .rightHalf, currentFrame: arbitrary, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.rightHalf, currentFrame: rightHalf, currentScreenVisibleFrame: visible),
            .rightTwoThirds
        )
        let rightTwoThirds = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .rightTwoThirds, currentFrame: rightHalf, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.rightHalf, currentFrame: rightTwoThirds, currentScreenVisibleFrame: visible),
            .rightThird
        )
        let rightThird = try XCTUnwrap(WindowSnapGeometry.targetFrame(for: .rightThird, currentFrame: rightTwoThirds, currentScreenVisibleFrame: visible, allScreenVisibleFrames: [visible]))
        XCTAssertEqual(
            WindowSnapGeometry.resolvedActionForCycling(.rightHalf, currentFrame: rightThird, currentScreenVisibleFrame: visible),
            .rightHalf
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

        // Previous display wraps backward: leftScreen -> rightScreen -> mainScreen -> leftScreen!
        let prevToRight = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .previousDisplay,
                currentFrame: frameOnLeft,
                currentScreenVisibleFrame: leftScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(prevToRight, CGRect(x: 2880, y: 200, width: 720, height: 900))

        let prevToMain = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .previousDisplay,
                currentFrame: prevToRight,
                currentScreenVisibleFrame: rightScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(prevToMain, CGRect(x: 0, y: 0, width: 1440, height: 1800))

        let prevBackToLeft = try XCTUnwrap(
            WindowSnapGeometry.targetFrame(
                for: .previousDisplay,
                currentFrame: prevToMain,
                currentScreenVisibleFrame: mainScreen,
                allScreenVisibleFrames: sorted
            )
        )
        XCTAssertEqual(prevBackToLeft, frameOnLeft)

        // Single display returns nil for previousDisplay as well.
        XCTAssertNil(
            WindowSnapGeometry.targetFrame(
                for: .previousDisplay,
                currentFrame: frameOnLeft,
                currentScreenVisibleFrame: leftScreen,
                allScreenVisibleFrames: [leftScreen]
            )
        )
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
