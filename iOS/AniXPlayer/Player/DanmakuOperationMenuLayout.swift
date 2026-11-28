//
//  DanmakuOperationMenuLayout.swift
//  AniXPlayer
//
//  弹幕操作菜单的纯布局计算：优先显示在弹幕上方，空间不足时放到下方。
//

import CoreGraphics

struct DanmakuOperationMenuLayout {

    static let menuSize = CGSize(width: 132, height: 44)
    static let gap: CGFloat = 8

    static func frame(
        danmakuFrame: CGRect,
        menuSize: CGSize = DanmakuOperationMenuLayout.menuSize,
        in bounds: CGRect
    ) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }

        let width = min(menuSize.width, bounds.width)
        let height = min(menuSize.height, bounds.height)

        let preferredX = danmakuFrame.midX - width / 2
        let x = min(max(preferredX, bounds.minX), bounds.maxX - width)

        let aboveY = danmakuFrame.minY - gap - height
        let belowY = danmakuFrame.maxY + gap
        let preferredY = aboveY >= bounds.minY ? aboveY : belowY
        let y = min(max(preferredY, bounds.minY), bounds.maxY - height)

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
