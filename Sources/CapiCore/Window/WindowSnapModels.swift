import CoreGraphics
import Foundation

/// Built-in Raycast / Rectangle-grade window snapping and display management actions (20 presets).
public enum WindowSnapAction: String, CaseIterable, Codable, Hashable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case leftThird
    case centerThird
    case rightThird
    case leftTwoThirds
    case rightTwoThirds
    case maximize
    case almostMaximize
    case center
    case center70
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
    case nextDisplay
    case previousDisplay
    case restorePrevious

    public var displayName: String {
        switch self {
        case .leftHalf:
            return "窗口：左半屏"
        case .rightHalf:
            return "窗口：右半屏"
        case .topHalf:
            return "窗口：上半屏"
        case .bottomHalf:
            return "窗口：下半屏"
        case .leftThird:
            return "窗口：左三分之一"
        case .centerThird:
            return "窗口：中三分之一"
        case .rightThird:
            return "窗口：右三分之一"
        case .leftTwoThirds:
            return "窗口：左三分之二"
        case .rightTwoThirds:
            return "窗口：右三分之二"
        case .maximize:
            return "窗口：最大化"
        case .almostMaximize:
            return "窗口：几乎最大化"
        case .center:
            return "窗口：居中（保持尺寸）"
        case .center70:
            return "窗口：居中 70%"
        case .topLeftQuarter:
            return "窗口：左上角"
        case .topRightQuarter:
            return "窗口：右上角"
        case .bottomLeftQuarter:
            return "窗口：左下角"
        case .bottomRightQuarter:
            return "窗口：右下角"
        case .nextDisplay:
            return "窗口：移至下一显示器"
        case .previousDisplay:
            return "窗口：移至上一显示器"
        case .restorePrevious:
            return "窗口：恢复原尺寸"
        }
    }

    public var alternateSearchNames: [String] {
        switch self {
        case .leftHalf:
            return ["Left Half", "Window Left Half", "Snap Left", "Left", "1/2", "左半屏", "靠左", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zbp", "ckzbp"]
        case .rightHalf:
            return ["Right Half", "Window Right Half", "Snap Right", "Right", "1/2", "右半屏", "靠右", "分屏", "窗口", "Window", "Snap", "fp", "ck", "ybp", "ckybp"]
        case .topHalf:
            return ["Top Half", "Window Top Half", "Snap Top", "Top", "上半屏", "靠上", "分屏", "窗口", "Window", "Snap", "fp", "ck", "sbp", "cksbp"]
        case .bottomHalf:
            return ["Bottom Half", "Window Bottom Half", "Snap Bottom", "Bottom", "下半屏", "靠下", "分屏", "窗口", "Window", "Snap", "fp", "ck", "xbp", "ckxbp"]
        case .leftThird:
            return ["Left Third", "First Third", "Window Left Third", "Snap Left Third", "Left 1/3", "1/3", "窗口左三分之一", "左三分之一", "左 1/3", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zsfzy", "ckzsfzy"]
        case .centerThird:
            return ["Center Third", "Middle Third", "Window Center Third", "Center 1/3", "1/3", "窗口中三分之一", "中三分之一", "中间三分之一", "中 1/3", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zsfzy", "zzsfzy", "ckzsfzy"]
        case .rightThird:
            return ["Right Third", "Last Third", "Window Right Third", "Snap Right Third", "Right 1/3", "1/3", "窗口右三分之一", "右三分之一", "右 1/3", "分屏", "窗口", "Window", "Snap", "fp", "ck", "ysfzy", "ckysfzy"]
        case .leftTwoThirds:
            return ["Left Two Thirds", "First Two Thirds", "Window Left Two Thirds", "Left 2/3", "2/3", "窗口左三分之二", "左三分之二", "左 2/3", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zsfze", "ckzsfze"]
        case .rightTwoThirds:
            return ["Right Two Thirds", "Last Two Thirds", "Window Right Two Thirds", "Right 2/3", "2/3", "窗口右三分之二", "右三分之二", "右 2/3", "分屏", "窗口", "Window", "Snap", "fp", "ck", "ysfze", "ckysfze"]
        case .maximize:
            return ["Maximize", "Full Screen", "Window Maximize", "最大化", "全屏", "铺满", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zdh", "ckzdh"]
        case .almostMaximize:
            return ["Almost Maximize", "Window Almost Maximize", "90%", "窗口几乎最大化", "几乎最大化", "接近最大化", "大屏居中", "分屏", "窗口", "Window", "Snap", "fp", "ck", "jhzdh", "ckjhzdh"]
        case .center:
            return ["Center", "Window Center", "Center Keep Size", "窗口居中", "窗口居中（保持尺寸）", "居中保持尺寸", "保持尺寸居中", "juzhong", "分屏", "窗口", "Window", "Snap", "fp", "ck", "jz", "ckjz"]
        case .center70:
            return ["Center 70%", "Reasonable Size", "Window Center 70%", "居中", "居中 70%", "juzhong", "分屏", "窗口", "Window", "Snap", "fp", "ck", "jz", "jz70", "ckjz"]
        case .topLeftQuarter:
            return ["Top Left", "Top Left Quarter", "Upper Left", "1/4", "左上角", "左上四分之一", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zsj", "ckzsj"]
        case .topRightQuarter:
            return ["Top Right", "Top Right Quarter", "Upper Right", "1/4", "右上角", "右上四分之一", "分屏", "窗口", "Window", "Snap", "fp", "ck", "ysj", "ckysj"]
        case .bottomLeftQuarter:
            return ["Bottom Left", "Bottom Left Quarter", "Lower Left", "1/4", "左下角", "左下四分之一", "分屏", "窗口", "Window", "Snap", "fp", "ck", "zxj", "ckzxj"]
        case .bottomRightQuarter:
            return ["Bottom Right", "Bottom Right Quarter", "Lower Right", "1/4", "右下角", "右下四分之一", "分屏", "窗口", "Window", "Snap", "fp", "ck", "yxj", "ckyxj"]
        case .nextDisplay:
            return ["Next Display", "Next Screen", "Move to Next Display", "下一显示器", "移至下一显示器", "切换屏幕", "分屏", "窗口", "Window", "Snap", "fp", "ck", "xyxsq", "qhpm"]
        case .previousDisplay:
            return ["Previous Display", "Previous Screen", "Prev Display", "Move to Previous Display", "上一显示器", "移至上一显示器", "切换上一屏幕", "分屏", "窗口", "Window", "Snap", "fp", "ck", "syxsq", "qhpm"]
        case .restorePrevious:
            return ["Restore", "Restore Window", "Undo Window", "Previous Size", "恢复原尺寸", "恢复窗口", "还原窗口", "分屏", "窗口", "Window", "Snap", "fp", "ck", "hfyc", "hfck"]
        }
    }

    public var symbolName: String {
        switch self {
        case .leftHalf:
            return "rectangle.lefthalf.filled"
        case .rightHalf:
            return "rectangle.righthalf.filled"
        case .topHalf:
            return "rectangle.tophalf.filled"
        case .bottomHalf:
            return "rectangle.bottomhalf.filled"
        case .leftThird:
            return "rectangle.leadingthird.inset.filled"
        case .centerThird:
            return "rectangle.center.inset.filled"
        case .rightThird:
            return "rectangle.trailingthird.inset.filled"
        case .leftTwoThirds:
            return "rectangle.split.3x1"
        case .rightTwoThirds:
            return "rectangle.split.3x1"
        case .maximize:
            return "rectangle.inset.filled"
        case .almostMaximize:
            return "arrow.up.left.and.arrow.down.right"
        case .center:
            return "macwindow"
        case .center70:
            return "rectangle.center.inset.filled"
        case .topLeftQuarter:
            return "rectangle.inset.topleft.filled"
        case .topRightQuarter:
            return "rectangle.inset.topright.filled"
        case .bottomLeftQuarter:
            return "rectangle.inset.bottomleft.filled"
        case .bottomRightQuarter:
            return "rectangle.inset.bottomright.filled"
        case .nextDisplay:
            return "display.2"
        case .previousDisplay:
            return "display.2"
        case .restorePrevious:
            return "arrow.uturn.backward"
        }
    }

    public var subtitle: String {
        switch self {
        case .leftHalf:
            return "将当前窗口贴靠至屏幕左半部分（连续触发循环 1/2→2/3→1/3）"
        case .rightHalf:
            return "将当前窗口贴靠至屏幕右半部分（连续触发循环 1/2→2/3→1/3）"
        case .topHalf:
            return "将当前窗口贴靠至屏幕上半部分"
        case .bottomHalf:
            return "将当前窗口贴靠至屏幕下半部分"
        case .leftThird:
            return "将当前窗口贴靠至屏幕左侧三分之一"
        case .centerThird:
            return "将当前窗口贴靠至屏幕中间三分之一"
        case .rightThird:
            return "将当前窗口贴靠至屏幕右侧三分之一"
        case .leftTwoThirds:
            return "将当前窗口铺满屏幕左侧三分之二"
        case .rightTwoThirds:
            return "将当前窗口铺满屏幕右侧三分之二"
        case .maximize:
            return "将当前窗口铺满当前屏幕可用区域"
        case .almostMaximize:
            return "将当前窗口缩放至 90% 并居中显示"
        case .center:
            return "保持当前窗口尺寸并将其移至屏幕中央"
        case .center70:
            return "将当前窗口缩放至 70% 并居中显示"
        case .topLeftQuarter:
            return "将当前窗口贴靠至屏幕左上四分之一"
        case .topRightQuarter:
            return "将当前窗口贴靠至屏幕右上四分之一"
        case .bottomLeftQuarter:
            return "将当前窗口贴靠至屏幕左下四分之一"
        case .bottomRightQuarter:
            return "将当前窗口贴靠至屏幕右下四分之一"
        case .nextDisplay:
            return "将当前窗口移至下一个显示器并保持比例"
        case .previousDisplay:
            return "将当前窗口移至上一个显示器并保持比例"
        case .restorePrevious:
            return "恢复窗口在上一次调整前的位置与尺寸"
        }
    }
}

/// Pure geometry helpers for computing window snap frames in AppKit screen coordinates
/// and converting between AppKit and Accessibility (`AXUIElement`) coordinate spaces.
public enum WindowSnapGeometry {
    /// Converts a frame from AppKit global coordinates (bottom-left primary origin, +Y upward)
    /// to Accessibility (`AXUIElement`) coordinates (top-left primary origin, +Y downward).
    public static func appKitToAccessibility(
        _ appKitFrame: CGRect,
        primaryScreenFrameHeight: CGFloat
    ) -> CGRect {
        let normalized = appKitFrame.standardized
        let axY = primaryScreenFrameHeight - (normalized.origin.y + normalized.size.height)
        return CGRect(
            x: normalized.origin.x,
            y: axY,
            width: normalized.size.width,
            height: normalized.size.height
        )
    }

    /// Converts a frame from Accessibility (`AXUIElement`) coordinates (top-left primary origin, +Y downward)
    /// to AppKit global coordinates (bottom-left primary origin, +Y upward).
    public static func accessibilityToAppKit(
        _ axFrame: CGRect,
        primaryScreenFrameHeight: CGFloat
    ) -> CGRect {
        let normalized = axFrame.standardized
        let appKitY = primaryScreenFrameHeight - (normalized.origin.y + normalized.size.height)
        return CGRect(
            x: normalized.origin.x,
            y: appKitY,
            width: normalized.size.width,
            height: normalized.size.height
        )
    }

    /// Sorts screen visible frames deterministically left-to-right, then top-to-bottom in AppKit coordinates.
    public static func sortedScreenFrames(_ frames: [CGRect]) -> [CGRect] {
        frames.map(\.standardized).sorted { lhs, rhs in
            if abs(lhs.minX - rhs.minX) > 1 {
                return lhs.minX < rhs.minX
            }
            if abs(lhs.maxY - rhs.maxY) > 1 {
                return lhs.maxY > rhs.maxY
            }
            return lhs.minY > rhs.minY
        }
    }

    /// Finds the index of the screen in `screenVisibleFrames` that best hosts `windowFrame`
    /// (maximum intersection area, falling back to nearest center distance).
    public static func screenIndex(
        for windowFrame: CGRect,
        in screenVisibleFrames: [CGRect]
    ) -> Int? {
        guard !screenVisibleFrames.isEmpty else { return nil }
        let normalizedWindow = windowFrame.standardized

        var bestIndex: Int?
        var bestArea: CGFloat = 0
        for (index, rawScreen) in screenVisibleFrames.enumerated() {
            let screen = rawScreen.standardized
            let intersection = normalizedWindow.intersection(screen)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    bestIndex = index
                }
            }
        }
        if let bestIndex {
            return bestIndex
        }

        let windowCenter = CGPoint(x: normalizedWindow.midX, y: normalizedWindow.midY)
        return screenVisibleFrames.enumerated().min { lhs, rhs in
            let leftScreen = lhs.element.standardized
            let rightScreen = rhs.element.standardized
            let leftDistance = hypot(leftScreen.midX - windowCenter.x, leftScreen.midY - windowCenter.y)
            let rightDistance = hypot(rightScreen.midX - windowCenter.x, rightScreen.midY - windowCenter.y)
            return leftDistance < rightDistance
        }?.offset
    }

    /// Resolves Rectangle-style repeated-action width cycling (`1/2 → 2/3 → 1/3 → 1/2`) when
    /// `.leftHalf` or `.rightHalf` is invoked consecutively on a window already snapped to that side
    /// within `tolerance` points (default `8pt`).
    public static func resolvedActionForCycling(
        _ requestedAction: WindowSnapAction,
        currentFrame: CGRect,
        currentScreenVisibleFrame: CGRect,
        tolerance: CGFloat = 8
    ) -> WindowSnapAction {
        let visible = currentScreenVisibleFrame.standardized
        guard visible.width > 0, visible.height > 0 else { return requestedAction }
        let current = currentFrame.standardized

        let sequence: [WindowSnapAction]
        switch requestedAction {
        case .leftHalf:
            sequence = [.leftHalf, .leftTwoThirds, .leftThird]
        case .rightHalf:
            sequence = [.rightHalf, .rightTwoThirds, .rightThird]
        default:
            return requestedAction
        }

        for (index, stepAction) in sequence.enumerated() {
            if let expectedFrame = targetFrame(
                for: stepAction,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            ), approximatelyEqual(current, expectedFrame, tolerance: tolerance) {
                return sequence[(index + 1) % sequence.count]
            }
        }
        return requestedAction
    }

    /// Returns `true` when `currentFrame` already matches any step of the side-snap cycle for `.leftHalf` / `.rightHalf`.
    public static func isWindowInSideCycle(
        for requestedAction: WindowSnapAction,
        currentFrame: CGRect,
        currentScreenVisibleFrame: CGRect,
        tolerance: CGFloat = 8
    ) -> Bool {
        let sequence: [WindowSnapAction]
        switch requestedAction {
        case .leftHalf:
            sequence = [.leftHalf, .leftTwoThirds, .leftThird]
        case .rightHalf:
            sequence = [.rightHalf, .rightTwoThirds, .rightThird]
        default:
            return false
        }
        let visible = currentScreenVisibleFrame.standardized
        let current = currentFrame.standardized
        return sequence.contains { stepAction in
            guard let expected = targetFrame(
                for: stepAction,
                currentFrame: current,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: [visible]
            ) else { return false }
            return approximatelyEqual(current, expected, tolerance: tolerance)
        }
    }

    /// Computes the target window frame in AppKit screen coordinates (`visibleFrame`) for `action`.
    ///
    /// - Parameters:
    ///   - action: The snap action to compute.
    ///   - currentFrame: Current window frame in AppKit global coordinates.
    ///   - currentScreenVisibleFrame: Visible frame of the screen currently hosting the window.
    ///   - allScreenVisibleFrames: Sorted visible frames of all connected screens.
    ///   - previousFrame: Optional stored pre-snap frame in AppKit global coordinates for `.restorePrevious`.
    /// - Returns: Target frame in AppKit global coordinates, or `nil` if the action cannot be applied.
    public static func targetFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        currentScreenVisibleFrame: CGRect,
        allScreenVisibleFrames: [CGRect],
        previousFrame: CGRect? = nil
    ) -> CGRect? {
        if action == .restorePrevious {
            guard let previousFrame else { return nil }
            let normalized = previousFrame.standardized
            guard normalized.width > 0, normalized.height > 0 else { return nil }
            return normalized
        }

        let visible = currentScreenVisibleFrame.standardized
        if action == .nextDisplay {
            return adjacentDisplayFrame(
                currentFrame: currentFrame.standardized,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: allScreenVisibleFrames,
                step: 1
            )
        }
        if action == .previousDisplay {
            return adjacentDisplayFrame(
                currentFrame: currentFrame.standardized,
                currentScreenVisibleFrame: visible,
                allScreenVisibleFrames: allScreenVisibleFrames,
                step: -1
            )
        }

        guard visible.width > 0, visible.height > 0 else { return nil }

        let leftWidth = floor(visible.width / 2)
        let rightWidth = visible.width - leftWidth
        let bottomHeight = floor(visible.height / 2)
        let topHeight = visible.height - bottomHeight

        let firstThirdWidth = floor(visible.width / 3)
        let secondThirdWidth = floor((visible.width - firstThirdWidth) / 2)
        let thirdThirdWidth = visible.width - firstThirdWidth - secondThirdWidth

        switch action {
        case .leftHalf:
            return CGRect(
                x: visible.minX,
                y: visible.minY,
                width: leftWidth,
                height: visible.height
            )
        case .rightHalf:
            return CGRect(
                x: visible.minX + leftWidth,
                y: visible.minY,
                width: rightWidth,
                height: visible.height
            )
        case .topHalf:
            return CGRect(
                x: visible.minX,
                y: visible.minY + bottomHeight,
                width: visible.width,
                height: topHeight
            )
        case .bottomHalf:
            return CGRect(
                x: visible.minX,
                y: visible.minY,
                width: visible.width,
                height: bottomHeight
            )
        case .leftThird:
            return CGRect(
                x: visible.minX,
                y: visible.minY,
                width: firstThirdWidth,
                height: visible.height
            )
        case .centerThird:
            return CGRect(
                x: visible.minX + firstThirdWidth,
                y: visible.minY,
                width: secondThirdWidth,
                height: visible.height
            )
        case .rightThird:
            return CGRect(
                x: visible.minX + firstThirdWidth + secondThirdWidth,
                y: visible.minY,
                width: thirdThirdWidth,
                height: visible.height
            )
        case .leftTwoThirds:
            return CGRect(
                x: visible.minX,
                y: visible.minY,
                width: firstThirdWidth + secondThirdWidth,
                height: visible.height
            )
        case .rightTwoThirds:
            return CGRect(
                x: visible.minX + firstThirdWidth,
                y: visible.minY,
                width: secondThirdWidth + thirdThirdWidth,
                height: visible.height
            )
        case .maximize:
            return visible
        case .almostMaximize:
            return centeredScaledFrame(in: visible, scale: 0.9)
        case .center:
            return centeredKeepSizeFrame(currentFrame: currentFrame.standardized, in: visible)
        case .center70:
            return centeredScaledFrame(in: visible, scale: 0.7)
        case .topLeftQuarter:
            return CGRect(
                x: visible.minX,
                y: visible.minY + bottomHeight,
                width: leftWidth,
                height: topHeight
            )
        case .topRightQuarter:
            return CGRect(
                x: visible.minX + leftWidth,
                y: visible.minY + bottomHeight,
                width: rightWidth,
                height: topHeight
            )
        case .bottomLeftQuarter:
            return CGRect(
                x: visible.minX,
                y: visible.minY,
                width: leftWidth,
                height: bottomHeight
            )
        case .bottomRightQuarter:
            return CGRect(
                x: visible.minX + leftWidth,
                y: visible.minY,
                width: rightWidth,
                height: bottomHeight
            )
        case .nextDisplay, .previousDisplay, .restorePrevious:
            return nil
        }
    }

    private static func centeredScaledFrame(in visible: CGRect, scale: CGFloat) -> CGRect {
        let width = (visible.width * scale).rounded()
        let height = (visible.height * scale).rounded()
        let x = (visible.minX + (visible.width - width) / 2).rounded()
        let y = (visible.minY + (visible.height - height) / 2).rounded()
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func centeredKeepSizeFrame(currentFrame: CGRect, in visible: CGRect) -> CGRect {
        guard currentFrame.width > 0, currentFrame.height > 0 else {
            return centeredScaledFrame(in: visible, scale: 0.7)
        }
        let width = min(currentFrame.width, visible.width)
        let height = min(currentFrame.height, visible.height)
        let x = (visible.minX + (visible.width - width) / 2).rounded()
        let y = (visible.minY + (visible.height - height) / 2).rounded()
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private static func adjacentDisplayFrame(
        currentFrame: CGRect,
        currentScreenVisibleFrame: CGRect,
        allScreenVisibleFrames: [CGRect],
        step: Int
    ) -> CGRect? {
        let screens = allScreenVisibleFrames
            .map(\.standardized)
            .filter { $0.width > 0 && $0.height > 0 }
        guard screens.count > 1 else { return nil }

        let currentIndex: Int
        if let exactIndex = screens.firstIndex(where: { approximatelyEqual($0, currentScreenVisibleFrame) }) {
            currentIndex = exactIndex
        } else if let overlapIndex = screenIndex(for: currentFrame, in: screens) {
            currentIndex = overlapIndex
        } else {
            currentIndex = 0
        }

        let sourceScreen = screens[currentIndex]
        let destinationIndex = ((currentIndex + step) % screens.count + screens.count) % screens.count
        let destinationScreen = screens[destinationIndex]

        guard currentFrame.width > 0, currentFrame.height > 0 else {
            return centeredScaledFrame(in: destinationScreen, scale: 0.7)
        }

        let widthRatio = min(max(currentFrame.width / sourceScreen.width, 0), 1)
        let heightRatio = min(max(currentFrame.height / sourceScreen.height, 0), 1)
        let targetWidth = max(1, (destinationScreen.width * widthRatio).rounded())
        let targetHeight = max(1, (destinationScreen.height * heightRatio).rounded())

        let normalizedX = (currentFrame.minX - sourceScreen.minX) / sourceScreen.width
        let normalizedY = (currentFrame.minY - sourceScreen.minY) / sourceScreen.height
        let rawX = destinationScreen.minX + (destinationScreen.width * normalizedX).rounded()
        let rawY = destinationScreen.minY + (destinationScreen.height * normalizedY).rounded()

        let maxX = max(destinationScreen.minX, destinationScreen.maxX - targetWidth)
        let maxY = max(destinationScreen.minY, destinationScreen.maxY - targetHeight)
        let clampedX = min(max(rawX, destinationScreen.minX), maxX)
        let clampedY = min(max(rawY, destinationScreen.minY), maxY)

        return CGRect(x: clampedX, y: clampedY, width: targetWidth, height: targetHeight)
    }

    private static func approximatelyEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 1) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance
            && abs(lhs.origin.y - rhs.origin.y) <= tolerance
            && abs(lhs.size.width - rhs.size.width) <= tolerance
            && abs(lhs.size.height - rhs.size.height) <= tolerance
    }
}
