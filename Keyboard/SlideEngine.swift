import CoreGraphics
import Suggester

/// 슬라이드 단어 찾기. Suggester는 KeyboardCore와 이름이 겹쳐 여기서만 import한다.
final class SlideEngine: Sendable {
    private let korean: SlideDecoder
    private let english: SlideDecoder

    init() throws {
        korean = try SlideDecoder(layout: .korean)
        english = try SlideDecoder(layout: .english)
    }

    /// 그럴듯한 순서대로 최대 4개(넣을 단어 하나와 추천 줄 세 칸).
    func words(for path: SlidePath, korean isKorean: Bool, previousWord: String?,
               userWords: [String], learned: [String: Int]) -> [String] {
        (isKorean ? korean : english).candidates(
            path: path.points.map { SlidePoint(x: $0.x, y: $0.y) },
            centers: path.centers.mapValues { SlidePoint(x: $0.x, y: $0.y) },
            pitch: path.pitch, previousWord: previousWord,
            user: UserWords(words: userWords, learned: learned), limit: 4)
    }
}
