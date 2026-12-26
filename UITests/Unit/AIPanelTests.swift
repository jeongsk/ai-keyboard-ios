import AIText
import KeyboardCore
import UIKit
import XCTest

/// AI 줄: 상태별 버튼과 폭, 그리고 패널이 자판 접근성·터치를 막는지 본다.
@MainActor
final class AIPanelTests: XCTestCase {
    private var view: KeyboardView!
    private var actions: [KeyAction] = []
    private final class Finger {}

    override func setUp() async throws {
        view = KeyboardView()
        view.frame = CGRect(x: 0, y: 0, width: 402, height: KeyboardView.height)
        view.layoutIfNeeded()
        actions = []
        view.onAction = { [unowned self] in actions.append($0) }
    }

    private func find(_ id: String, in root: UIView? = nil) -> UIView? {
        let root = root ?? view!
        if root.accessibilityIdentifier == id { return root }
        for child in root.subviews {
            if let found = find(id, in: child) { return found }
        }
        return nil
    }

    private func visible(_ element: UIView) -> Bool {
        var current: UIView? = element
        while let node = current {
            if node.isHidden || node.alpha < 0.01 { return false }
            current = node.superview
        }
        return true
    }

    private func shows(_ id: String) -> Bool {
        guard let element = find(id) else { return false }
        return visible(element)
    }

    private func accessibilityIDs() -> [String] {
        (view.accessibilityElements ?? []).compactMap { ($0 as? UIView)?.accessibilityIdentifier }
    }

    private func frameInView(_ id: String) -> CGRect? {
        guard let element = find(id) else { return nil }
        return element.convert(element.bounds, to: view)
    }

    private func labels(withText text: String) -> [UILabel] {
        var found: [UILabel] = []
        func walk(_ node: UIView) {
            if let label = node as? UILabel, label.text == text, visible(label) { found.append(label) }
            for child in node.subviews { walk(child) }
        }
        walk(view)
        return found
    }

    private func activityIndicator() -> UIActivityIndicatorView? {
        func walk(_ node: UIView) -> UIActivityIndicatorView? {
            if let spinner = node as? UIActivityIndicatorView { return spinner }
            for child in node.subviews {
                if let found = walk(child) { return found }
            }
            return nil
        }
        return walk(view)
    }

    private func keyCenter(_ id: String) -> CGPoint {
        guard let key = find(id), let parent = key.superview else { return .zero }
        return view.convert(key.center, from: parent)
    }

    func testHiddenKeepsFullWidthSuggestionBar() {
        XCTAssertFalse(shows("ai-open"))
        view.showBar([BarItem(text: "가"), BarItem(text: "나"), BarItem(text: "다")])
        view.layoutIfNeeded()
        XCTAssertTrue(shows("candidate-0"))
        XCTAssertEqual(find("candidate-0")?.superview?.frame,
                       CGRect(x: 0, y: 0, width: 402, height: KeyboardView.barHeight))
        let first = frameInView("candidate-0")
        XCTAssertEqual(first?.minX ?? -1, 4, accuracy: 0.01)
        XCTAssertEqual(first?.width ?? -1, 402 / 3 - 8, accuracy: 0.01)
        let second = frameInView("candidate-1")
        XCTAssertEqual(second?.minX ?? -1, 402 / 3 + 4, accuracy: 0.01)
    }

    func testButtonPlacesOpenButtonAndDividesRest() {
        view.showBar([BarItem(text: "가"), BarItem(text: "나"), BarItem(text: "다")])
        view.ai = .button
        view.layoutIfNeeded()
        XCTAssertTrue(shows("ai-open"))
        XCTAssertEqual(find("ai-open")?.accessibilityLabel, "AI")
        let open = frameInView("ai-open")
        XCTAssertEqual(open?.width ?? -1, 40, accuracy: 0.01)
        XCTAssertEqual(open?.height ?? -1, KeyboardView.barHeight, accuracy: 0.01)
        XCTAssertEqual(find("candidate-0")?.superview?.frame,
                       CGRect(x: 40, y: 0, width: 362, height: KeyboardView.barHeight))
        let first = frameInView("candidate-0")
        let second = frameInView("candidate-1")
        let third = frameInView("candidate-2")
        XCTAssertEqual(first?.minX ?? -1, 44, accuracy: 0.01)
        XCTAssertEqual(first?.width ?? -1, 362 / 3 - 8, accuracy: 0.01)
        XCTAssertEqual(second?.minX ?? -1, 40 + 362 / 3 + 4, accuracy: 0.01)
        XCTAssertEqual(second?.width ?? -1, first?.width ?? -2, accuracy: 0.01)
        XCTAssertEqual(third?.maxX ?? -1, 398, accuracy: 1.01)
        XCTAssertTrue(accessibilityIDs().contains("ai-open"))
        XCTAssertTrue(accessibilityIDs().contains("r"))
        XCTAssertFalse(shows("ai-refine"))
    }

    func testMenuAndToneButtonsKeepKeyboard() {
        view.showBar([BarItem(text: "가")])
        view.ai = .menu
        view.layoutIfNeeded()
        XCTAssertFalse(shows("ai-open"))
        XCTAssertFalse(shows("candidate-0"))
        XCTAssertTrue(shows("ai-close"))
        XCTAssertTrue(shows("ai-refine"))
        XCTAssertTrue(shows("ai-tones"))
        XCTAssertTrue(shows("ai-translate"))
        XCTAssertEqual((find("ai-refine") as? UIButton)?.title(for: .normal), "다듬기")
        XCTAssertEqual((find("ai-tones") as? UIButton)?.title(for: .normal), "말투")
        XCTAssertEqual((find("ai-translate") as? UIButton)?.title(for: .normal), "번역")
        XCTAssertEqual((find("ai-reply") as? UIButton)?.title(for: .normal), "답장")
        XCTAssertEqual(frameInView("ai-reply")?.maxX ?? -1, 398, accuracy: 0.01)
        XCTAssertTrue(accessibilityIDs().contains("r"))
        XCTAssertTrue(accessibilityIDs().contains("ai-refine"))

        view.ai = .tones
        view.layoutIfNeeded()
        XCTAssertFalse(shows("ai-refine"))
        XCTAssertTrue(shows("ai-close"))
        XCTAssertEqual((find("ai-tone-0") as? UIButton)?.title(for: .normal), "정중하게")
        XCTAssertEqual((find("ai-tone-1") as? UIButton)?.title(for: .normal), "친근하게")
        XCTAssertEqual((find("ai-tone-2") as? UIButton)?.title(for: .normal), "짧게")
        XCTAssertTrue(accessibilityIDs().contains("ai-tone-2"))
        XCTAssertFalse(shows("ai-reply"))
        XCTAssertFalse(accessibilityIDs().contains("ai-reply"))
        XCTAssertEqual(frameInView("ai-tone-2")?.maxX ?? -1, 398, accuracy: 0.01)
        XCTAssertTrue(accessibilityIDs().contains("r"))
    }

    func testLoadingCoversKeyboardAndShowsSpinner() {
        view.showBar([BarItem(text: "가")])
        view.ai = .loading(title: "다듬기")
        view.layoutIfNeeded()
        XCTAssertTrue(shows("ai-close"))
        XCTAssertFalse(shows("ai-retry"))
        XCTAssertFalse(shows("ai-apply"))
        XCTAssertFalse(labels(withText: "다듬기").isEmpty)
        XCTAssertFalse(labels(withText: "만드는 중…").isEmpty)
        XCTAssertEqual(activityIndicator()?.isAnimating, true)
        let ids = accessibilityIDs()
        XCTAssertTrue(ids.contains("ai-close"))
        XCTAssertFalse(ids.contains("r"))
        XCTAssertFalse(ids.contains("space"))
        XCTAssertFalse(ids.contains("delete"))
    }

    func testPreviewShowsResultAndApply() {
        let result = "첫 문장입니다.\n둘째 문장입니다."
        view.ai = .preview(title: "다듬기", text: result)
        view.layoutIfNeeded()
        XCTAssertTrue(shows("ai-close"))
        XCTAssertTrue(shows("ai-retry"))
        XCTAssertTrue(shows("ai-result"))
        XCTAssertTrue(shows("ai-apply"))
        guard let textView = find("ai-result") as? UITextView else {
            return XCTFail("결과는 UITextView여야 한다")
        }
        XCTAssertEqual(textView.text, result)
        XCTAssertFalse(textView.isEditable)
        XCTAssertFalse(textView.isSelectable)
        XCTAssertTrue(textView.isScrollEnabled)
        XCTAssertEqual(textView.font?.pointSize, 17)
        XCTAssertEqual((find("ai-apply") as? UIButton)?.title(for: .normal), "바꾸기")
        XCTAssertEqual((find("ai-retry") as? UIButton)?.title(for: .normal), "다시")
        XCTAssertFalse(labels(withText: "다듬기").isEmpty)
        let ids = accessibilityIDs()
        XCTAssertTrue(ids.contains("ai-result"))
        XCTAssertTrue(ids.contains("ai-apply"))
        XCTAssertTrue(ids.contains("ai-retry"))
        XCTAssertFalse(ids.contains("r"))
        XCTAssertFalse(ids.contains("space"))
    }

    func testPasteStateAsksForMessage() {
        view.ai = .paste()
        view.layoutIfNeeded()
        XCTAssertTrue(shows("ai-paste"))
        XCTAssertFalse(shows("ai-retry"))
        XCTAssertFalse(accessibilityIDs().contains("r"))
        view.ai = .loading(title: "답장")
        XCTAssertFalse(shows("ai-paste"))
    }

    /// 긴 후보도 줄이지 않고 다 보이고, 넘치면 밀어서 본다.
    func testRepliesShowWholeTextAndPick() throws {
        let long = String(repeating: "내일은 조금 어려울 것 같아요. ", count: 6)
        var picked: [AIBarAction] = []
        view.onAI = { picked.append($0) }
        for width in [320.0, 402.0] {
            view.frame = CGRect(x: 0, y: 0, width: width, height: KeyboardView.height)
            view.ai = .replies(["네", long, "몇 시예요?"])
            view.layoutIfNeeded()
            let button = try XCTUnwrap(find("ai-reply-1") as? UIButton)
            let label = try XCTUnwrap(button.titleLabel)
            let needed = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude))
            XCTAssertLessThanOrEqual(needed.height, label.bounds.height + 1, "\(width)")
            let scroll = try XCTUnwrap(find("ai-replies") as? UIScrollView)
            XCTAssertGreaterThanOrEqual(scroll.contentSize.height, find("ai-reply-2")!.frame.maxY - 1)
            XCTAssertGreaterThanOrEqual(find("ai-reply-0")!.frame.height, 44)
            view.ai = .hidden
        }
        view.ai = .replies(["네"])
        view.layoutIfNeeded()
        XCTAssertFalse(shows("ai-reply-1"))
        XCTAssertTrue(accessibilityIDs().contains("ai-reply-0"))
        (find("ai-reply-0") as? UIButton)?.sendActions(for: .touchUpInside)
        XCTAssertEqual(picked, [.pick(0)])
    }

    func testRefinePreviewMarksOnlyChangedWords() throws {
        view.ai = .preview(title: "다듬기", text: "어이가 없네요 정말", original: "어의가 없네요 정말")
        view.layoutIfNeeded()
        let textView = try XCTUnwrap(find("ai-result") as? UITextView)
        XCTAssertEqual(markedWords(textView), ["어이가"])
        // 표시는 화면에만 있고 VoiceOver가 읽는 값은 글 그대로다.
        XCTAssertEqual(textView.accessibilityValue, "어이가 없네요 정말")

        // 이어서 뜨는 말투·번역 결과에는 앞의 표시가 남지 않는다. 첫 낱말이 표시됐던 뒤에도 같다.
        view.ai = .loading(title: "정중하게")
        view.ai = .preview(title: "정중하게", text: "어이가 없습니다")
        XCTAssertEqual(markedWords(textView), [])
        let attributes = textView.attributedText.attributes(at: 0, effectiveRange: nil)
        XCTAssertEqual(attributes[.foregroundColor] as? UIColor, .aiText)
        // TextKit 1은 한글에 대체 글꼴을 끼워 넣어 이름 대신 크기와 굵기를 본다.
        let font = try XCTUnwrap(attributes[.font] as? UIFont)
        XCTAssertEqual(font.pointSize, 17)
        XCTAssertFalse(font.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    private func markedWords(_ textView: UITextView) -> [String] {
        var words: [String] = []
        let text = textView.attributedText!
        text.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value != nil { words.append(text.attributedSubstring(from: range).string) }
        }
        return words
    }

    /// 긴 안내도 좁은 화면의 패널에 다 들어간다.
    func testLongErrorMessagesFit() throws {
        for width in [320.0, 402.0] {
            view.frame = CGRect(x: 0, y: 0, width: width, height: KeyboardView.height)
            for error in [AIError.noProvider, .modelOrNoProvider, .noProviderNow] {
                view.ai = .failed(title: "다듬기", message: error.message)
                view.layoutIfNeeded()
                let label = try XCTUnwrap(find("ai-error") as? UILabel)
                let needed = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude))
                XCTAssertLessThanOrEqual(needed.height, label.bounds.height, "\(width) \(error)")
                XCTAssertGreaterThan(label.bounds.height, 0)
            }
        }
    }

    /// 입력 한도 길이의 글. 낱말이 한 글자라 낱말 수가 가장 많고, `changed`번째마다 원문과 다르다.
    private func longTexts(changed: Int) -> (original: String, result: String) {
        let old = (0..<2000).map { String(UnicodeScalar(0xAC00 + $0)!) }
        let new = old.enumerated().map { $0.offset % changed == 0 ? String(UnicodeScalar(0xB400 + $0.offset)!) : $0.element }
        return (old.joined(separator: " "), new.joined(separator: " "))
    }

    private func preview(_ text: String, original: String?) -> Duration {
        view.ai = .loading(title: "다듬기")
        return ContinuousClock().measure {
            view.ai = .preview(title: "다듬기", text: text, original: original)
            view.layoutIfNeeded()
            CATransaction.flush()
        }
    }

    func testLongMarkedPreviewIsQuickAndScrollsToEnd() throws {
        let window = try show()
        defer { window.isHidden = true }
        for (name, changed) in [("열에 하나", 10), ("전부", 1)] {
            let texts = longTexts(changed: changed)
            XCTAssertEqual(texts.result.count, AIOutput.inputLimit - 1)
            let diff = ContinuousClock().measure { _ = WordDiff.added(from: texts.original, to: texts.result) }
            let plain = preview(texts.result, original: nil)
            let marked = preview(texts.result, original: texts.original)
            print("LONG \(name) diff \(diff) 표시 없음 \(plain) 표시 \(marked)")
            // 시뮬레이터의 디버그 빌드에서 잰다. 멈춘 것처럼 느껴지는 1초를 넘기지 않아야 한다.
            XCTAssertLessThan(marked, .seconds(1), name)

            let textView = try XCTUnwrap(find("ai-result") as? UITextView)
            XCTAssertEqual(markedWords(textView).count, 2000 / changed)
            // 새 결과는 앞의 결과를 어디까지 내렸든 맨 위부터 보인다.
            XCTAssertEqual(textView.contentOffset.y, -textView.adjustedContentInset.top, accuracy: 1, name)

            // 손가락으로 밀 수 있는 높이(contentSize)가 마지막 줄까지 닿아야 한다.
            XCTAssertGreaterThanOrEqual(textView.contentSize.height + 1, textView.caretRect(for: textView.endOfDocument).maxY)
            let bottom = textView.contentSize.height - textView.bounds.height
            XCTAssertGreaterThan(bottom, 1000)
            var steps: [Duration] = []
            for step in 1...40 {
                steps.append(ContinuousClock().measure {
                    textView.setContentOffset(CGPoint(x: 0, y: Double(step) * 8), animated: false)
                    textView.layoutIfNeeded()
                    CATransaction.flush()
                })
            }
            let median = steps.sorted()[steps.count / 2]
            print("LONG \(name) 스크롤 한 걸음 중앙값 \(median) 최대 \(steps.max()!)")
            XCTAssertLessThan(median, .milliseconds(16), name)
            textView.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
            textView.layoutIfNeeded()
            let last = textView.caretRect(for: textView.endOfDocument)
            XCTAssertTrue(textView.bounds.intersects(last), "\(last) \(textView.bounds)")
        }
    }

    func testMarkedPreviewIsOneAccessibilityElement() throws {
        view.ai = .preview(title: "다듬기", text: "어이가 없네요 정말", original: "어의가 없네요 정말")
        view.layoutIfNeeded()
        let textView = try XCTUnwrap(find("ai-result") as? UITextView)
        XCTAssertTrue(textView.isAccessibilityElement)
        XCTAssertEqual(textView.accessibilityLabel, "AI 결과")
        XCTAssertEqual(textView.accessibilityValue, "어이가 없네요 정말")
        XCTAssertEqual(accessibilityIDs().filter { $0 == "ai-result" }.count, 1)
    }

    func testMarksAreDrawnInEveryTheme() throws {
        let window = try show()
        defer { window.isHidden = true }
        for theme in KeyboardTheme.allCases {
            for dark in [false, true] {
                view.theme = theme
                window.overrideUserInterfaceStyle = dark ? .dark : .light
                let name = "\(theme.title) \(dark ? "어두움" : "밝음")"
                _ = preview("어이가 없네요 정말", original: "어의가 없네요 정말")
                let textView = try XCTUnwrap(find("ai-result") as? UITextView)
                let mark = theme.colors(dark: dark).mark.resolvedColor(with: textView.traitCollection)
                XCTAssertGreaterThan(pixels(of: mark, in: textView), 30, name)
                _ = preview("어이가 없네요 정말", original: nil)
                XCTAssertEqual(pixels(of: mark, in: textView), 0, name)
            }
        }
    }

    private func show() throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = view.frame
        window.addSubview(view)
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// 그려진 화면에서 `color`와 거의 같은 점의 수.
    private func pixels(of color: UIColor, in target: UIView) -> Int {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(bounds: target.bounds, format: format).image { _ in
            target.drawHierarchy(in: target.bounds, afterScreenUpdates: true)
        }.cgImage!
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        let want = [r, g, b].map { Int(($0 * 255).rounded()) }
        return stride(from: 0, to: bytes.count, by: 4).count { i in
            bytes[i + 3] > 250 && (0..<3).allSatisfy { abs(Int(bytes[i + $0]) - want[$0]) <= 6 }
        }
    }

    func testFailedShowsMessageAndRetry() {
        view.ai = .failed(title: "다듬기", message: "잠시 후 다시 시도해 주세요.")
        view.layoutIfNeeded()
        XCTAssertTrue(shows("ai-close"))
        XCTAssertTrue(shows("ai-retry"))
        XCTAssertTrue(shows("ai-error"))
        XCTAssertFalse(shows("ai-apply"))
        XCTAssertFalse(shows("ai-result"))
        XCTAssertEqual((find("ai-error") as? UILabel)?.text, "잠시 후 다시 시도해 주세요.")
        let ids = accessibilityIDs()
        XCTAssertTrue(ids.contains("ai-error"))
        XCTAssertTrue(ids.contains("ai-retry"))
        XCTAssertFalse(ids.contains("r"))
    }

    func testPanelBlocksKeyTouches() {
        view.ai = .preview(title: "다듬기", text: "고친 글")
        let point = keyCenter("r")
        XCTAssertNotEqual(view.hitTest(point, with: nil)?.accessibilityIdentifier, "r")
        let finger = Finger()
        view.touchDown(ObjectIdentifier(finger), at: point)
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(actions, [])

        view.ai = .button
        view.touchDown(ObjectIdentifier(finger), at: point)
        view.touchUp(ObjectIdentifier(finger))
        XCTAssertEqual(actions, [.letter("r")])
    }

    func testPanelHidesKeysAndGlobeThenRestores() {
        view.state.needsGlobe = true
        view.layoutIfNeeded()
        XCTAssertTrue(shows("r"))
        XCTAssertTrue(shows("globe"))

        view.ai = .loading(title: "다듬기")
        view.layoutIfNeeded()
        XCTAssertFalse(shows("r"))
        XCTAssertFalse(shows("globe"))

        // 패널이 떠 있는 동안 폭이 바뀌어 자판을 다시 만들어도 숨김을 유지한다.
        view.frame = CGRect(x: 0, y: 0, width: 375, height: KeyboardView.height)
        view.layoutIfNeeded()
        XCTAssertFalse(shows("r"))
        XCTAssertFalse(shows("globe"))

        view.ai = .button
        view.layoutIfNeeded()
        XCTAssertTrue(shows("r"))
        XCTAssertTrue(shows("globe"))

        view.state.needsGlobe = false
        view.ai = .preview(title: "다듬기", text: "고친 글")
        view.layoutIfNeeded()
        XCTAssertFalse(shows("r"))
        XCTAssertFalse(shows("globe"))
        view.ai = .hidden
        view.layoutIfNeeded()
        XCTAssertTrue(shows("r"))
        XCTAssertFalse(shows("globe"))
    }

    func testOpeningPanelReleasesHeldShift() {
        let shift = Finger()
        view.touchDown(ObjectIdentifier(shift), at: keyCenter("shift"))
        view.ai = .loading(title: "다듬기")
        view.touchUp(ObjectIdentifier(shift))
        XCTAssertEqual(actions, [.shift, .shiftRelease])
    }

    func testOpeningPanelCancelsHeldKeyAndStopsDeleteRepeat() {
        let held = Finger()
        view.touchDown(ObjectIdentifier(held), at: keyCenter("r"))
        view.ai = .loading(title: "다듬기")
        view.touchUp(ObjectIdentifier(held))
        view.ai = .button
        view.touchUp(ObjectIdentifier(held))
        XCTAssertEqual(actions, [])

        let delete = Finger()
        view.touchDown(ObjectIdentifier(delete), at: keyCenter("delete"))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.8))
        let typed = actions
        XCTAssertTrue(typed.contains(.backspace), "반복 삭제가 시작되어야 한다")
        view.ai = .failed(title: "다듬기", message: "잠시 후 다시 시도해 주세요.")
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        XCTAssertEqual(actions, typed, "패널이 뜨면 반복 삭제가 멈춘다")
    }
}
