//
//  DanmakuOperationMenuLayout.swift
//  AniXPlayer
//
//  弹幕操作菜单的纯布局计算：气泡优先显示在弹幕上方，空间不足时放到下方；
//  箭头始终指向弹幕，并在气泡范围内做边界收缩。
//

import CoreGraphics

struct DanmakuOperationMenuLayout {

    enum ArrowDirection: Equatable {
        case up
        case down
    }

    struct Result: Equatable {
        /// 包含箭头在内的整个菜单 frame
        let frame: CGRect
        /// 气泡区域，相对菜单 frame
        let bubbleFrame: CGRect
        /// 箭头中心在菜单 frame 内的 x
        let arrowCenterX: CGFloat
        let arrowDirection: ArrowDirection
    }

    static let bubbleSize = CGSize(width: 132, height: 44)
    static let arrowHeight: CGFloat = 6
    static let arrowWidth: CGFloat = 12
    static let gap: CGFloat = 4
    static let cornerRadius: CGFloat = 10

    static func layout(
        danmakuFrame: CGRect,
        bubbleSize: CGSize = DanmakuOperationMenuLayout.bubbleSize,
        in bounds: CGRect
    ) -> Result {
        guard bounds.width > 0, bounds.height > 0 else {
            return Result(frame: .zero, bubbleFrame: .zero, arrowCenterX: 0, arrowDirection: .down)
        }

        let width = min(bubbleSize.width, bounds.width)
        let fullHeight = min(bubbleSize.height + arrowHeight, bounds.height)
        let bubbleHeight = max(fullHeight - arrowHeight, 0)

        let preferredX = danmakuFrame.midX - width / 2
        let x = clamp(preferredX, lower: bounds.minX, upper: bounds.maxX - width)

        let aboveY = danmakuFrame.minY - gap - fullHeight
        let belowY = danmakuFrame.maxY + gap
        let useAbove = aboveY >= bounds.minY
        let preferredY = useAbove ? aboveY : belowY
        let y = clamp(preferredY, lower: bounds.minY, upper: bounds.maxY - fullHeight)

        let direction: ArrowDirection = useAbove ? .down : .up
        let bubbleFrame: CGRect
        if direction == .down {
            bubbleFrame = CGRect(x: 0, y: 0, width: width, height: bubbleHeight)
        } else {
            bubbleFrame = CGRect(x: 0, y: fullHeight - bubbleHeight, width: width, height: bubbleHeight)
        }

        let arrowHalf = arrowWidth / 2
        let minArrowX = min(cornerRadius + arrowHalf, width / 2)
        let maxArrowX = max(width - cornerRadius - arrowHalf, width / 2)
        let arrowCenterX = clamp(danmakuFrame.midX - x, lower: minArrowX, upper: maxArrowX)

        return Result(
            frame: CGRect(x: x, y: y, width: width, height: fullHeight),
            bubbleFrame: bubbleFrame,
            arrowCenterX: arrowCenterX,
            arrowDirection: direction
        )
    }

    private static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        return min(max(value, lower), upper)
    }
}
