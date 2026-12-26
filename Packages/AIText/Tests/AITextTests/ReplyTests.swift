import Foundation
import Testing
@testable import AIText

@Test func repliesDropMarkersAndKeepThree() throws {
    let output = "1. 네, 좋아요\n\n2) \"내일은 어려워요\"\r\n- 몇 시예요?\n넷째 답"
    #expect(try AIOutput.replies(output, to: "내일 봐요") == ["네, 좋아요", "내일은 어려워요", "몇 시예요?"])
}

@Test func repliesKeepLeadingNumbersThatAreContent() throws {
    #expect(try AIOutput.replies("3시에 봐요\n3.5점이에요\n10분만요", to: "언제?") == ["3시에 봐요", "3.5점이에요", "10분만요"])
}

@Test func repliesDropEchoesAndDuplicates() throws {
    #expect(try AIOutput.replies("시간 돼?\n응\n응\n👍", to: " 시간 돼? ") == ["응", "👍"])
    #expect(throws: AIError.emptyResult) { try AIOutput.replies("시간 돼?\n---", to: "시간 돼?") }
}

@Test func replyAsksInTheLanguageOfTheMessage() throws {
    #expect(AITask.reply.instructions(for: "내일 봐요").contains("한 줄에 하나씩"))
    #expect(AITask.reply.instructions(for: "See you?").contains("One reply per line"))
    #expect(AITask.reply.prompt(for: "내일 봐요").hasSuffix("\n\n내일 봐요"))
    let request = try OpenRouterClient(key: "k").request(.reply, input: "내일 봐요")
    let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
    #expect(body.contains("\"zdr\":true") && body.contains("\"data_collection\":\"deny\""))
}
