import Foundation

/// 다듬기에서 모델 앞뒤에 거는 맞춤법 규칙. 흔하고 답이 하나뿐인 것만 고친다(작은 모델은 뜻까지 바꿔 버린다).
/// 낱말 앞머리나 낱말 전체에만 맞추고, 같은 글자가 바른 말일 수 있는 자리는 건드리지 않는다.
public enum Typos {
    /// `word`는 한글 낱말 하나를 고치는 규칙(Suggester의 Spelling)이다. 고칠 것이 없으면 nil.
    public static func fix(_ text: String, word: (@Sendable (String) -> String?)?) -> String {
        var fixed = text
        // 두 낱말에 걸친 것. "몇일까", "몇 일본인", "몇 일 때"의 "일"은 며칠이 아닐 수 있다.
        fixed.replace(#/(^|[^가-힣])몇 ?일(?=(?![가-힣])|이|은|을|에|도|만|간(?!지)|째|전|후|뒤|치|씩|쯤|밖|마다|정도|동안|부터|까지)(?! ?(?:것|거|텐|때(?!문)|수(?:도| ?[있없])|줄 ?[알았몰]|듯))/#) {
            "\($0.1)며칠"
        }
        // 궁 이야기의 "어의가 없다"는 임금의 의사가 없다는 말이다.
        if !fixed.contains(#/궁[에궐중]|전하[께,!]|마마|의녀|내의원/#) {
            fixed.replace(#/(^|[^가-힣])어의(가?)( ?)없/#) { "\($0.1)어이\($0.2)\($0.3)없" }
        }
        // "전원을 꺼 같은 증상", "불 꺼 같이 자자"의 "꺼"는 끄라는 말이다.
        fixed.replace(#/([가-힣]) ?꺼( ?)같(?!이|은(?!데))/#) { match in
            // ㄹ 받침 뒤의 "꺼 같"만 "것 같"이다.
            endsWithRieul(match.1) ? "\(match.1) 것\(match.2.isEmpty ? " " : match.2)같" : String(match.0)
        }
        fixed.replace(#/[가-힣]+/#) { fixWord(String($0.0), word) }
        return fixed
    }

    private static func fixWord(_ original: String, _ rule: (@Sendable (String) -> String?)?) -> String {
        var word = original
        if word == "안되요" {
            // "장사가 안돼요"는 붙여 쓰므로 띄어쓰기는 두고 "되"만 고친다.
            word = "안돼요"
        } else if word.wholeMatch(of: #/몇일.*|웬지(?!모).+|역활[용성동력].*|.*[가고노마]을께요/#) == nil {
            // 빼는 것: "몇일까", "웬 지갑"을 붙여 쓴 것, "역활용", "가을께요".
            word = rule?(word) ?? word
        }
        // "황금새", "금새우", "지 않되"는 바른 말이라 낱말 전체나 뒤에 말이 더 붙은 것만 본다.
        if word == "금새" { word = "금세" }
        if word.hasPrefix("왠만") { word = "웬만" + word.dropFirst(2) }
        if word.hasPrefix("않되"), word.count > 2 { word = "안 되" + word.dropFirst(2) }
        for (wrong, right) in suffixes where word.hasSuffix(wrong) && !isName(word) {
            word = word.dropLast(wrong.count) + right
        }
        return word == "뵈요" ? "봬요" : word
    }

    /// "한올께", "셰릴께"처럼 올·릴로 끝나는 이름이 있어, 이 둘의 '께'는 흔한 동사 꼴만 고친다.
    /// '께요'는 Spelling이 자판에서와 같게 고친다.
    private static func isName(_ word: String) -> Bool {
        word.wholeMatch(of: #/.*[올릴]께/#) != nil
            && word.wholeMatch(of: #/((다녀|갔다|가져|갖고|데려|데리고|돌아|들어|들고|나|사|받아|찾아|알아|챙겨|내려|올라|따라|건너|넘어|모셔|빌려|타|먼저|다시)?올|.*(드|올|알|돌|다|내|빌|버|그|걸|차|때|살|뿌|들|말|흘|날|물|열|풀|끌|밀)릴)께/#) == nil
    }

    /// Spelling에 없는 것만 둔다. "할께요" 같은 '께요' 꼴은 Spelling이 고친다.
    private static let suffixes: [(String, String)] =
        ["할", "갈", "볼", "줄", "올", "릴", "먹을", "있을"].map { ($0 + "께", $0 + "게") }
        + [("겠읍니다", "겠습니다"), ("었읍니다", "었습니다"), ("았읍니다", "았습니다")]

    private static func endsWithRieul(_ syllable: Substring) -> Bool {
        guard let code = syllable.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(code) else { return false }
        return (code - 0xAC00) % 28 == 8
    }
}

extension AITask {
    /// 다듬기만 `generate`(모델) 앞뒤에 ``Typos``를 건다. 모델이 "몇 일"처럼 다시 틀리게 쓸 수 있다.
    public func rewrite(_ input: String, spelling: (@Sendable (String) -> String?)?,
                        generate: (String) async throws -> String) async throws -> String {
        guard self == .refine else { return try await generate(input) }
        let fixed = Typos.fix(input, word: spelling)
        // 규칙으로 글이 늘어 길이 제한을 넘으면 원문을 보낸다.
        let result = try await generate(fixed.count > AIOutput.inputLimit ? input : fixed)
        return Typos.fix(result, word: spelling)
    }
}
