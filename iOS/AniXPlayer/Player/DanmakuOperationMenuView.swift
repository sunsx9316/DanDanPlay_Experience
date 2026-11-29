//
//  DanmakuOperationMenuView.swift
//  AniXPlayer
//
//  弹幕操作菜单：带指向箭头的悬浮气泡，不依赖 popover/sheet。
//

import UIKit
import SnapKit

final class DanmakuOperationMenuView: UIView {

    var onTouchCopy: (() -> Void)?
    var onTouchFilter: (() -> Void)?

    private let shapeLayer = CAShapeLayer()
    private var bubbleFrame: CGRect = .zero
    private var arrowDirection: DanmakuOperationMenuLayout.ArrowDirection = .down
    private var arrowCenterX: CGFloat = 0

    override var intrinsicContentSize: CGSize {
        return CGSize(
            width: DanmakuOperationMenuLayout.bubbleSize.width,
            height: DanmakuOperationMenuLayout.bubbleSize.height + DanmakuOperationMenuLayout.arrowHeight
        )
    }

    private lazy var copyButton: Button = {
        let button = Button()
        button.titleLabel?.font = .ddp_normal
        button.setTitle(NSLocalizedString("复制", comment: ""), for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.addTarget(self, action: #selector(onTouchCopyButton), for: .touchUpInside)
        return button
    }()

    private lazy var filterButton: Button = {
        let button = Button()
        button.titleLabel?.font = .ddp_normal
        button.setTitle(NSLocalizedString("屏蔽", comment: ""), for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.addTarget(self, action: #selector(onTouchFilterButton), for: .touchUpInside)
        return button
    }()

    private lazy var separatorView: UIView = {
        let view = UIView()
        view.backgroundColor = UIColor.white.withAlphaComponent(0.2)
        return view
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ result: DanmakuOperationMenuLayout.Result) {
        self.frame = result.frame
        self.bubbleFrame = result.bubbleFrame
        self.arrowDirection = result.arrowDirection
        self.arrowCenterX = result.arrowCenterX
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bubble = bubbleFrame
        guard bubble.width > 0, bubble.height > 0 else {
            shapeLayer.path = nil
            return
        }

        let halfGap: CGFloat = 0.5
        copyButton.frame = CGRect(
            x: bubble.minX,
            y: bubble.minY,
            width: bubble.width / 2 - halfGap,
            height: bubble.height
        )
        filterButton.frame = CGRect(
            x: bubble.midX + halfGap,
            y: bubble.minY,
            width: bubble.width / 2 - halfGap,
            height: bubble.height
        )
        separatorView.frame = CGRect(
            x: bubble.midX - halfGap,
            y: bubble.midY - bubble.height / 4,
            width: 1,
            height: bubble.height / 2
        )

        updateShapePath()
    }

    private func setupUI() {
        backgroundColor = .clear
        clipsToBounds = false

        shapeLayer.fillColor = UIColor(white: 0, alpha: 0.82).cgColor
        shapeLayer.strokeColor = UIColor.white.withAlphaComponent(0.18).cgColor
        shapeLayer.lineWidth = 0.5
        shapeLayer.lineJoin = .round
        layer.addSublayer(shapeLayer)

        addSubview(copyButton)
        addSubview(separatorView)
        addSubview(filterButton)
    }

    private func updateShapePath() {
        let bubble = bubbleFrame
        let radius = min(DanmakuOperationMenuLayout.cornerRadius, bubble.height / 2)
        let arrowHeight = DanmakuOperationMenuLayout.arrowHeight
        let arrowHalf = DanmakuOperationMenuLayout.arrowWidth / 2

        let minArrowX = bubble.minX + radius + arrowHalf
        let maxArrowX = bubble.maxX - radius - arrowHalf
        let arrowX = maxArrowX >= minArrowX
            ? min(max(arrowCenterX, minArrowX), maxArrowX)
            : bubble.midX

        let path = UIBezierPath()
        let left = bubble.minX
        let right = bubble.maxX
        let top = bubble.minY
        let bottom = bubble.maxY

        if arrowDirection == .down {
            path.move(to: CGPoint(x: left + radius, y: top))
            path.addLine(to: CGPoint(x: right - radius, y: top))
            path.addArc(
                withCenter: CGPoint(x: right - radius, y: top + radius),
                radius: radius,
                startAngle: -CGFloat.pi / 2,
                endAngle: 0,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: right, y: bottom - radius))
            path.addArc(
                withCenter: CGPoint(x: right - radius, y: bottom - radius),
                radius: radius,
                startAngle: 0,
                endAngle: CGFloat.pi / 2,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: arrowX + arrowHalf, y: bottom))
            path.addLine(to: CGPoint(x: arrowX, y: bottom + arrowHeight))
            path.addLine(to: CGPoint(x: arrowX - arrowHalf, y: bottom))
            path.addLine(to: CGPoint(x: left + radius, y: bottom))
            path.addArc(
                withCenter: CGPoint(x: left + radius, y: bottom - radius),
                radius: radius,
                startAngle: CGFloat.pi / 2,
                endAngle: CGFloat.pi,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: left, y: top + radius))
            path.addArc(
                withCenter: CGPoint(x: left + radius, y: top + radius),
                radius: radius,
                startAngle: CGFloat.pi,
                endAngle: CGFloat.pi * 1.5,
                clockwise: true
            )
        } else {
            path.move(to: CGPoint(x: left + radius, y: top))
            path.addLine(to: CGPoint(x: arrowX - arrowHalf, y: top))
            path.addLine(to: CGPoint(x: arrowX, y: top - arrowHeight))
            path.addLine(to: CGPoint(x: arrowX + arrowHalf, y: top))
            path.addLine(to: CGPoint(x: right - radius, y: top))
            path.addArc(
                withCenter: CGPoint(x: right - radius, y: top + radius),
                radius: radius,
                startAngle: -CGFloat.pi / 2,
                endAngle: 0,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: right, y: bottom - radius))
            path.addArc(
                withCenter: CGPoint(x: right - radius, y: bottom - radius),
                radius: radius,
                startAngle: 0,
                endAngle: CGFloat.pi / 2,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: left + radius, y: bottom))
            path.addArc(
                withCenter: CGPoint(x: left + radius, y: bottom - radius),
                radius: radius,
                startAngle: CGFloat.pi / 2,
                endAngle: CGFloat.pi,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: left, y: top + radius))
            path.addArc(
                withCenter: CGPoint(x: left + radius, y: top + radius),
                radius: radius,
                startAngle: CGFloat.pi,
                endAngle: CGFloat.pi * 1.5,
                clockwise: true
            )
        }

        path.close()
        shapeLayer.frame = bounds
        shapeLayer.path = path.cgPath
    }

    @objc private func onTouchCopyButton() {
        onTouchCopy?()
    }

    @objc private func onTouchFilterButton() {
        onTouchFilter?()
    }
}

final class DanmakuOperationOverlayView: UIView {

    let menuView: DanmakuOperationMenuView
    var onDismiss: (() -> Void)?

    private let dismissControl = UIControl()

    init(menuView: DanmakuOperationMenuView) {
        self.menuView = menuView
        super.init(frame: .zero)

        backgroundColor = .clear

        dismissControl.backgroundColor = .clear
        dismissControl.addTarget(self, action: #selector(onTouchBackground), for: .touchUpInside)
        addSubview(dismissControl)
        addSubview(menuView)

        dismissControl.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateLayout(_ result: DanmakuOperationMenuLayout.Result) {
        menuView.apply(result)
    }

    @objc private func onTouchBackground() {
        onDismiss?()
    }
}
