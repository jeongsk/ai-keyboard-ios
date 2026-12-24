import Foundation
import Testing
import os
@testable import AIText

/// 네트워크 없이 302를 돌려주고, 요청이 간 주소를 적는다.
private final class Redirecting: URLProtocol, @unchecked Sendable {
    static let seen = OSAllocatedUnfairLock(initialState: [String]())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        Self.seen.withLock { $0.append(url.host()!) }
        guard url.host() == "openrouter.ai" else {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                                cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let target = URL(string: "https://elsewhere.invalid/")!
        let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil,
                                       headerFields: ["Location": target.absoluteString])!
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Test func redirectsAreNotFollowed() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [Redirecting.self]
    let transport = OpenRouterClient.transport(configuration)

    await #expect(throws: AIError.server(302)) {
        try await OpenRouterClient(key: "test", transport: transport).run(.refine, input: "글")
    }
    await #expect(throws: AIError.server(302)) {
        try await OpenRouterAccount(key: "test", transport: transport).keyInfo()
    }
    #expect(Redirecting.seen.withLock { $0 } == ["openrouter.ai", "openrouter.ai"])
}
