import CoreGraphics

/// 글자판의 글자 키, shift, 지우기 자리. 키보드 화면과 채점 도구가 같은 값을 쓴다.
/// 순정 위치는 402pt 폭(iPhone 18 Pro)에서 잰 값이다.
public struct KeyLayout: Sendable {
    public var letters: [Character: CGRect] = [:]
    public var shift = CGRect.zero
    public var delete = CGRect.zero

    static let margin: CGFloat = 6.67, gap: CGFloat = 6

    /// 세로 화면(나누지 않은 가로 화면도). `top`은 추천 줄의 높이.
    public static func full(width: CGFloat, top: CGFloat) -> KeyLayout {
        let height: CGFloat = 43
        let unit = (width - margin * 2 - gap * 9) / 10
        func y(_ row: Int) -> CGFloat { top + 8 + CGFloat(row) * 54 }
        var layout = KeyLayout()
        for (row, letters) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            var x = (width - CGFloat(letters.count) * unit - CGFloat(letters.count - 1) * gap) / 2
            for letter in letters {
                layout.letters[letter] = CGRect(x: x, y: y(row), width: unit, height: height)
                x += unit + gap
            }
        }
        let side = unit + 12
        layout.shift = CGRect(x: margin, y: y(2), width: side, height: height)
        layout.delete = CGRect(x: width - margin - side - 0.33, y: y(2), width: side + 0.33, height: height)
        return layout
    }

    /// 좌우로 나눈 자판의 `row`번째 줄에서, 왼쪽이나 오른쪽 반의 `from`번째 칸부터 `count`칸.
    public static func splitFrame(width: CGFloat, top: CGFloat, row: Int, right: Bool, from: CGFloat, count: CGFloat) -> CGRect {
        let half = width * 0.395
        let pitch = (half + gap) / 5
        let left = right ? width - margin - half : margin
        return CGRect(x: left + from * pitch, y: top + 4 + CGFloat(row) * 42, width: count * pitch - gap, height: 35)
    }

    public static func split(width: CGFloat, top: CGFloat) -> KeyLayout {
        var layout = KeyLayout()
        func place(_ row: Int, _ list: String, right: Bool, from: CGFloat) {
            for (offset, letter) in list.enumerated() {
                layout.letters[letter] = splitFrame(width: width, top: top, row: row, right: right, from: from + CGFloat(offset), count: 1)
            }
        }
        place(0, "qwert", right: false, from: 0)
        place(0, "yuiop", right: true, from: 0)
        place(1, "asdfg", right: false, from: 0.5)
        place(1, "hjkl", right: true, from: 0.5)
        place(2, "zxcv", right: false, from: 1.5)
        place(2, "bnm", right: true, from: 0.5)
        layout.shift = splitFrame(width: width, top: top, row: 2, right: false, from: 0, count: 1.5)
        layout.delete = splitFrame(width: width, top: top, row: 2, right: true, from: 3.5, count: 1.5)
        return layout
    }
}
