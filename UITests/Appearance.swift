import XCTest

/// 시뮬레이터는 값만 바뀌고 화면은 밝은 채로 남는 일이 있다. 어두운 상태로 한 번 부팅하면 그 뒤로는 전환된다(docs/spec.md ‘검증’).
/// 앱이 시스템을 따르는 화면을 띄운 뒤 부른다. 적용되지 않았으면 앱 결함으로 오해하지 않게 이유를 적어 실패한다.
@MainActor
func checkAppearance(dark: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
    // 상태 막대 왼쪽 위의 앱 배경.
    let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: image.width / 2, y: 30, width: 1, height: 1)))
    var bytes = [UInt8](repeating: 0, count: 4)
    let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    XCTAssertEqual(bytes[0] < 128, dark, "시뮬레이터가 \(dark ? "어두운" : "밝은") 화면을 적용하지 않았다. 어두운 상태로 한 번 부팅한 뒤 다시 돌린다.",
                   file: file, line: line)
}
