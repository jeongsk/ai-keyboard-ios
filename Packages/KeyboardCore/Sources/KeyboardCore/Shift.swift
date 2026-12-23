/// shift 한 번은 다음 글자만, 빠르게 두 번은 대문자 고정.
public struct ShiftState: Equatable, Sendable {
    public enum Mode: Sendable { case off, on, locked }
    public private(set) var mode: Mode = .off
    /// 자동 대문자로 켜진 상태인지.
    public private(set) var isAutomatic = false
    private var lastTap: Double?
    /// shift를 누르고 있는 동안.
    public private(set) var isHeld = false
    private var modeBeforePress = Mode.off
    private var typedWhileHeld = false

    public init() {}

    public var isUppercase: Bool { isHeld || mode != .off }

    public mutating func press(at time: Double) {
        modeBeforePress = mode
        tap(at: time)
        isHeld = true
        typedWhileHeld = false
    }

    /// 누른 채 글자를 쳤으면 대문자 고정이 아니던 shift는 꺼진다. 그냥 뗀 것이면 누를 때 바뀐 대로 둔다.
    public mutating func release() {
        guard isHeld else { return }
        isHeld = false
        if typedWhileHeld {
            mode = modeBeforePress == .locked ? .locked : .off
            isAutomatic = false
            lastTap = nil
        }
    }

    /// 한글에는 대문자 고정이 없다.
    public mutating func unlock() {
        if mode == .locked { mode = .off }
    }

    public mutating func tap(at time: Double) {
        if let lastTap, time - lastTap < 0.3, mode != .locked {
            mode = .locked
            self.lastTap = nil
        } else {
            mode = mode == .off ? .on : .off
            lastTap = time
        }
        isAutomatic = false
    }

    public mutating func didTypeLetter() {
        if isHeld {
            typedWhileHeld = true
            return
        }
        if mode == .on { mode = .off }
        isAutomatic = false
        lastTap = nil
    }

    public mutating func applyAutomatic(_ capitalize: Bool) {
        if isHeld || mode == .locked || (mode == .on && !isAutomatic) { return }
        mode = capitalize ? .on : .off
        isAutomatic = capitalize
    }

    public mutating func reset() { self = ShiftState() }
}

public enum Capitalization: Sendable {
    case none, words, sentences, all

    public func shouldCapitalize(after context: String) -> Bool {
        switch self {
        case .none: false
        case .all: true
        case .words: context.last?.isWhitespace ?? true
        case .sentences:
            if context.isEmpty || context.last == "\n" {
                true
            } else if context.last?.isWhitespace == true {
                context.reversed().drop(while: \.isWhitespace).first.map { ".?!".contains($0) } ?? true
            } else {
                false
            }
        }
    }
}
