import CoreGraphics
import Foundation

func check(_ condition: Bool, _ message: String) {
    guard condition else { fatalError("FAIL: \(message)") }
}

func checkFrame(_ frame: CGRect, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, _ message: String) {
    check(abs(frame.origin.x - x) < 0.001, "\(message) x: \(frame.origin.x) != \(x)")
    check(abs(frame.origin.y - y) < 0.001, "\(message) y: \(frame.origin.y) != \(y)")
    check(abs(frame.width - width) < 0.001, "\(message) width: \(frame.width) != \(width)")
    check(abs(frame.height - height) < 0.001, "\(message) height: \(frame.height) != \(height)")
}

@main
struct DanmakuOperationMenuLayoutTests {
    static func main() {
        let menuSize = CGSize(width: 132, height: 44)
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 400)

        let centered = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 350, y: 200, width: 100, height: 20),
            menuSize: menuSize,
            in: bounds
        )
        checkFrame(centered, x: 334, y: 148, width: 132, height: 44, "居中弹幕优先显示在上方")

        let nearTop = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 350, y: 10, width: 100, height: 20),
            menuSize: menuSize,
            in: bounds
        )
        checkFrame(nearTop, x: 334, y: 38, width: 132, height: 44, "上方空间不足时显示在下方")

        let nearLeft = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 0, y: 200, width: 10, height: 20),
            menuSize: menuSize,
            in: bounds
        )
        checkFrame(nearLeft, x: 0, y: 148, width: 132, height: 44, "左侧越界时贴边")

        let nearRight = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 790, y: 200, width: 10, height: 20),
            menuSize: menuSize,
            in: bounds
        )
        checkFrame(nearRight, x: 668, y: 148, width: 132, height: 44, "右侧越界时贴边")

        let nearBottom = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 350, y: 380, width: 100, height: 20),
            menuSize: menuSize,
            in: CGRect(x: 0, y: 0, width: 800, height: 360)
        )
        checkFrame(nearBottom, x: 334, y: 316, width: 132, height: 44, "下方空间不足时收进边界")

        let safeAreaBounds = CGRect(x: 20, y: 80, width: 600, height: 200)
        let safeArea = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 250, y: 120, width: 100, height: 20),
            menuSize: menuSize,
            in: safeAreaBounds
        )
        checkFrame(safeArea, x: 234, y: 148, width: 132, height: 44, "按安全区范围布局")

        let smallBounds = CGRect(x: 0, y: 0, width: 100, height: 30)
        let small = DanmakuOperationMenuLayout.frame(
            danmakuFrame: CGRect(x: 0, y: 0, width: 20, height: 20),
            menuSize: menuSize,
            in: smallBounds
        )
        checkFrame(small, x: 0, y: 0, width: 100, height: 30, "空间不足时收缩到可用范围")

        print("DanmakuOperationMenuLayout tests passed")
    }
}
