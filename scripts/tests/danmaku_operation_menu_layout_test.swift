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

func checkResult(
    _ result: DanmakuOperationMenuLayout.Result,
    frame: CGRect,
    bubble: CGRect,
    arrowX: CGFloat,
    direction: DanmakuOperationMenuLayout.ArrowDirection,
    _ message: String
) {
    checkFrame(result.frame, x: frame.minX, y: frame.minY, width: frame.width, height: frame.height, "\(message) frame")
    checkFrame(result.bubbleFrame, x: bubble.minX, y: bubble.minY, width: bubble.width, height: bubble.height, "\(message) bubble")
    check(abs(result.arrowCenterX - arrowX) < 0.001, "\(message) arrowX: \(result.arrowCenterX) != \(arrowX)")
    check(result.arrowDirection == direction, "\(message) arrowDirection")
}

@main
struct DanmakuOperationMenuLayoutTests {
    static func main() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 400)

        let centered = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 350, y: 200, width: 100, height: 20),
            in: bounds
        )
        checkResult(
            centered,
            frame: CGRect(x: 334, y: 146, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 0, width: 132, height: 44),
            arrowX: 66,
            direction: .down,
            "居中弹幕优先显示在上方，箭头向下"
        )

        let nearTop = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 350, y: 10, width: 100, height: 20),
            in: bounds
        )
        checkResult(
            nearTop,
            frame: CGRect(x: 334, y: 34, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 6, width: 132, height: 44),
            arrowX: 66,
            direction: .up,
            "上方空间不足时显示在下方，箭头向上"
        )

        let nearLeft = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 0, y: 200, width: 10, height: 20),
            in: bounds
        )
        checkResult(
            nearLeft,
            frame: CGRect(x: 0, y: 146, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 0, width: 132, height: 44),
            arrowX: 16,
            direction: .down,
            "左侧越界时贴边，箭头收进圆角"
        )

        let nearRight = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 790, y: 200, width: 10, height: 20),
            in: bounds
        )
        checkResult(
            nearRight,
            frame: CGRect(x: 668, y: 146, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 0, width: 132, height: 44),
            arrowX: 116,
            direction: .down,
            "右侧越界时贴边，箭头收进圆角"
        )

        let nearBottom = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 350, y: 380, width: 100, height: 20),
            in: CGRect(x: 0, y: 0, width: 800, height: 360)
        )
        checkResult(
            nearBottom,
            frame: CGRect(x: 334, y: 310, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 0, width: 132, height: 44),
            arrowX: 66,
            direction: .down,
            "下方空间不足时收进边界"
        )

        let safeAreaBounds = CGRect(x: 20, y: 80, width: 600, height: 200)
        let safeArea = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 250, y: 120, width: 100, height: 20),
            in: safeAreaBounds
        )
        checkResult(
            safeArea,
            frame: CGRect(x: 234, y: 144, width: 132, height: 50),
            bubble: CGRect(x: 0, y: 6, width: 132, height: 44),
            arrowX: 66,
            direction: .up,
            "按安全区范围布局"
        )

        let small = DanmakuOperationMenuLayout.layout(
            danmakuFrame: CGRect(x: 0, y: 0, width: 20, height: 20),
            in: CGRect(x: 0, y: 0, width: 100, height: 30)
        )
        checkResult(
            small,
            frame: CGRect(x: 0, y: 0, width: 100, height: 30),
            bubble: CGRect(x: 0, y: 6, width: 100, height: 24),
            arrowX: 16,
            direction: .up,
            "空间不足时收缩到可用范围"
        )

        print("DanmakuOperationMenuLayout tests passed")
    }
}
