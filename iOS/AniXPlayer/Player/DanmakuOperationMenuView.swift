//
//  DanmakuOperationMenuView.swift
//  AniXPlayer
//
//  弹幕操作菜单：固定在弹幕附近显示的小气泡，不依赖 popover/sheet。
//

import UIKit
import SnapKit

final class DanmakuOperationMenuView: UIView {

    var onTouchCopy: (() -> Void)?
    var onTouchFilter: (() -> Void)?

    override var intrinsicContentSize: CGSize {
        return DanmakuOperationMenuLayout.menuSize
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

    private func setupUI() {
        backgroundColor = UIColor(white: 0, alpha: 0.82)
        layer.cornerRadius = 10
        layer.masksToBounds = true
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor

        addSubview(copyButton)
        addSubview(separatorView)
        addSubview(filterButton)

        copyButton.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.trailing.equalTo(self.snp.centerX).offset(-0.5)
        }

        filterButton.snp.makeConstraints { make in
            make.trailing.top.bottom.equalToSuperview()
            make.leading.equalTo(self.snp.centerX).offset(0.5)
        }

        separatorView.snp.makeConstraints { make in
            make.centerX.centerY.equalToSuperview()
            make.width.equalTo(1)
            make.height.equalToSuperview().multipliedBy(0.5)
        }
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

    func setMenuFrame(_ frame: CGRect) {
        menuView.frame = frame
    }

    @objc private func onTouchBackground() {
        onDismiss?()
    }
}
