import UIKit

/// 글자 위를 미끄러진 경로와 그때의 글자 키 자리. 단어를 고르는 일은 컨트롤러가 한다.
struct SlidePath: Equatable {
    var points: [CGPoint]
    /// QWERTY 소문자 → 키 가운데
    var centers: [Character: CGPoint]
    /// 옆 키와의 간격
    var pitch: CGFloat
}

/// 글자 키를 누른 손가락 하나가 슬라이드 입력을 시작했는지 가린다.
struct SlideTracker {
    /// 누른 자리에서 이만큼 멀어지면 슬라이드다. 바로 옆 키(39.5pt)와 위아래 키(약 57pt)로 미끄러진 것은
    /// 지금처럼 그 키 하나를 넣는다.
    static let startDistance: CGFloat = 62
    /// 가까운 키만 돌아다니는 단어(was)는 지나온 길이로 가린다.
    static let startLength: CGFloat = 87

    let id: ObjectIdentifier
    private(set) var points: [CGPoint]
    private(set) var isSliding = false
    /// 누른 채 손끝이 떨린 것은 길이로 세지 않는다.
    private var anchor: CGPoint
    private var length: CGFloat = 0

    init(id: ObjectIdentifier, at point: CGPoint) {
        self.id = id
        points = [point]
        anchor = point
    }

    /// 이번 움직임으로 슬라이드가 시작됐으면 true.
    mutating func move(to point: CGPoint) -> Bool {
        points.append(point)
        let step = hypot(point.x - anchor.x, point.y - anchor.y)
        if step >= 6 {
            length += step
            anchor = point
        }
        guard !isSliding else { return false }
        let start = points[0]
        isSliding = hypot(point.x - start.x, point.y - start.y) >= Self.startDistance || length >= Self.startLength
        return isSliding
    }
}

/// 긋는 동안 경로를 옅게 그린다. 터치와 VoiceOver에는 잡히지 않는다.
final class SlideTrailView: UIView {
    private let line = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        line.fillColor = nil
        line.lineWidth = 7
        line.lineCap = .round
        line.lineJoin = .round
        layer.addSublayer(line)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ points: [CGPoint]) {
        let path = UIBezierPath()
        for (index, point) in points.enumerated() {
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.strokeColor = UIColor.themeAccent.resolvedColor(with: traitCollection).withAlphaComponent(0.35).cgColor
        line.path = path.cgPath
        CATransaction.commit()
    }

    /// 손을 떼면 잠깐 흐려지며 사라진다. 동작 줄이기가 켜져 있으면 바로 지운다.
    func finish(animated: Bool) {
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return removeFromSuperview() }
        UIView.animate(withDuration: 0.18, animations: { self.alpha = 0 }, completion: { _ in self.removeFromSuperview() })
    }
}
