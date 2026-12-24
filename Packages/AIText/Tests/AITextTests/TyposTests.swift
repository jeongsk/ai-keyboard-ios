import Suggester
import Testing
@testable import AIText

private let spelling: @Sendable (String) -> String? = { Spelling.korean($0) }

@Test(arguments: [
    ("어의가 없네요 왠만하면 참을려고", "어이가 없네요 웬만하면 참을려고"),
    ("어의없는 실수, 어의 없다", "어이없는 실수, 어이 없다"),
    ("금새 끝나요. 몇 일 뒤에 드릴께요!", "금세 끝나요. 며칠 뒤에 드릴게요!"),
    ("궁금한데 말을 전하기도 어의가 없네", "궁금한데 말을 전하기도 어이가 없네"),
    ("할께요 갈께요 볼께요 줄께요 먹을께요 있을께요", "할게요 갈게요 볼게요 줄게요 먹을게요 있을게요"),
    ("올께, 다녀올께, 갔다올께요, 올릴께, 기다릴께요, 말씀드릴께", "올게, 다녀올게, 갔다올게요, 올릴게, 기다릴게요, 말씀드릴게"),
    ("버릴께요, 해버릴께, 그릴께, 걸릴께요, 차릴께", "버릴게요, 해버릴게, 그릴게, 걸릴게요, 차릴게"),
    ("내려올께, 따라올께요, 따라올께", "내려올게, 따라올게요, 따라올게"),
    ("몇 일 때문에? 몇 일 지나서, 몇 일 수업", "며칠 때문에? 며칠 지나서, 며칠 수업"),
    ("몇일 걸려? 몇 일이나? 몇일동안, 몇 일?", "며칠 걸려? 며칠이나? 며칠동안, 며칠?"),
    ("30분 정도 걸릴꺼 같아요 😊", "30분 정도 걸릴 것 같아요 😊"),
    ("늦을 꺼 같은데", "늦을 것 같은데"),
    ("선생님 내일 뵈요, 나 먼저 갈께", "선생님 내일 봬요, 나 먼저 갈게"),
    ("않되면 회신 부탁드리겠읍니다", "안 되면 회신 부탁드리겠습니다"),
    ("됬어요. 안 되요. 안되요", "됐어요. 안 돼요. 안돼요"),
    ("웬지 오랫만이야, 웬지모르게 어떻해", "왠지 오랜만이야, 왠지모르게 어떡해"),
])
func typosAreFixed(_ input: String, _ expected: String) {
    #expect(Typos.fix(input, word: spelling) == expected)
}

@Test(arguments: [
    "살찌게 황금새 가을께 선생님께 전해 주세요", "가을께요. 마을께요", "내일 것 같이", "대한민국 수도가 어디야?",
    "몇 일본인", "몇일본인", "정답은 몇일까요?", "몇 일지 모르겠어", "몇일 것 같아", "몇 일간지를 봐?",
    "그 사람의 어의를 불러라", "궁에 어의가 없다", "전하, 어의가 없사옵니다",
    "한올께 전해 주세요", "셰릴께 보냈어요", "에이프릴께", "다올께",
    "x가 몇 일 때", "답이 몇 일 수도 있어", "몇 일 줄 알았어", "몇 일 듯",
    "불을 꺼 같이 가자", "불 꺼 같이 자자", "전원을 꺼 같은 증상이 나오는지 봐",
    "금새우를 샀어", "서두르지 않되 꾸준히", "허용하지 않되, 예외는 둔다",
    "장사가 안돼요", "웬 지갑이야", "웬지갑이야", "자원 역활용 방안",
])
func correctWordsStay(_ text: String) {
    #expect(Typos.fix(text, word: spelling) == text)
}

@Test func rulesWrapOnlyRefine() async throws {
    let text = "금새 됬어"
    // 모델이 받은 글을 적고, 틀린 글을 다시 내놓게 한다.
    var sent: [String] = []
    let generate: (String) async throws -> String = { sent.append($0); return $0 + " 몇 일" }

    #expect(try await AITask.refine.rewrite(text, spelling: spelling, generate: generate) == "금세 됐어 며칠")
    #expect(try await AITask.tone(.short).rewrite(text, spelling: spelling, generate: generate) == "금새 됬어 몇 일")
    #expect(try await AITask.translate.rewrite(text, spelling: spelling, generate: generate) == "금새 됬어 몇 일")
    #expect(sent == ["금세 됐어", text, text])
}

@Test func rulesDoNotPushInputOverLimit() async throws {
    let text = String(repeating: "가", count: AIOutput.inputLimit - 4) + " 않되면"
    var sent = ""
    _ = try await AITask.refine.rewrite(text, spelling: spelling) { sent = $0; return $0 }
    #expect(sent == text)
}
