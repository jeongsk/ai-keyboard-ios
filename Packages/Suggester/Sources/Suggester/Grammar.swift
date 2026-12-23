/// 낱말 목록으로 활용을 확인하는 문법 규칙. 낱말을 따로 나열하지 않는다.
struct Grammar {
    /// 목록에 있는(추천 가능한) 낱말인지.
    let listed: (String) -> Bool

    /// 용언 줄기인지: -고와 다른 활용 하나(-다, -게, -어, -아)가 있는 말. 자막에는 "늦다"처럼 기본형이 드문 것도 있다.
    private func isPredicate(_ stem: String) -> Bool { listed(stem + "고") && ["다", "게", "어", "아"].contains { listed(stem + $0) } }

    private static let endings = ["니", "냐", "네", "지", "자", "군", "구나", "구만", "거든", "나", "는데", "지만", "더라", "던데", "니까", "잖아", "는구나", "겠네", "겠지"]

    /// 용언 줄기 + 의문·평서 어미(늦니, 춥더라): 바른 말로 본다.
    func isInflected(_ word: String) -> Bool {
        Self.endings.contains { word.hasSuffix($0) && word.count > $0.count && isPredicate(String(word.dropLast($0.count))) }
    }

    /// "ㄹ께(요)" → "ㄹ게(요)". ㄹ이 어미일 때만: 떼어낸 말에 -려고가 붙고(가려고, 하려고),
    /// 남긴 말에 -한테·-에게가 붙지 않아야 한다(딸께, 아들께는 높임 조사). 을께는 앞말이 용언이고 "…을"이 명사가 아닐 때.
    func futurePromise(_ word: String) -> String? {
        let polite = word.hasSuffix("께요")
        guard polite || word.hasSuffix("께") else { return nil }
        let head = String(word.dropLast(polite ? 2 : 1))
        guard let last = head.last, let v = last.unicodeScalars.first?.value,
              (0xAC00...0xD7A3).contains(v), (v - 0xAC00) % 28 == 8 else { return nil }
        if last == "을" {
            let stem = String(head.dropLast())
            guard !stem.isEmpty, isPredicate(stem), !listed(head + "에"), !listed(head + "이") else { return nil }
        } else {
            let stem = String(head.dropLast()) + String(Character(Unicode.Scalar(v - 8)!))
            // ㄹ 받침 줄기(놀다, 만들다)는 ㄹ을 둔 채 "려고"가 붙는다.
            guard listed(stem + "려고") || listed(head + "려고"), !listed(head + "한테"), !listed(head + "에게") else { return nil }
        }
        return head + (polite ? "게요" : "게")
    }

    /// 말끝의 -여(안녕하세여, 그래써여)를 -요로 바꾼 꼴. 일부러 쓰는 말투라 후보로만 낸다.
    static func politeForm(_ word: String) -> String? {
        ["세여", "에여", "어여", "아여", "해여"].contains(where: word.hasSuffix) ? word.dropLast() + "요" : nil
    }
}
