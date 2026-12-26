import XCTest

/// 자동 검사가 실패를 잡는지 확인하려고 잠깐 넣었다. 병합 전에 되돌린다.
final class CIFailureProbe: XCTestCase {
    func testCIFailureProbe() { XCTAssertEqual(1, 2) }
}
