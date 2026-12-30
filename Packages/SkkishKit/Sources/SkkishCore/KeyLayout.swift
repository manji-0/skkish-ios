public enum Face: Hashable, CaseIterable, Sendable {
    case japanese
    case alphabet
    case number
}

public enum KeyCommand: Hashable, Sendable {
    case input(InputAction)
    case switchFace(Face)
    case shift
    case nextKeyboard
}

public enum FlickDirection: CaseIterable, Sendable {
    case left, up, right, down
}

public struct KeyOption: Equatable, Sendable {
    public let label: String
    public let command: KeyCommand

    public init(_ label: String, _ command: KeyCommand) {
        self.label = label
        self.command = command
    }

    /// 変換対象の読みの最初の文字になれるかどうか。
    public var canStartReading: Bool {
        switch command {
        case .input(.kana), .input(.romaji): true
        case .input(.text(let text)): text.allSatisfy(\.isNumber)
        default: false
        }
    }

    static func text(_ text: String) -> KeyOption {
        KeyOption(text.trimmingSpaces, .input(.text(text)))
    }
}

public struct Key: Equatable, Sendable {
    public enum Role: Sendable {
        case character, function
        case space, enter, backspace, shift, nextKeyboard
    }

    public let role: Role
    public let tap: KeyOption
    public let flicks: [FlickDirection: KeyOption]
    /// このキーから別のキーへ指を滑らせると、そのキーの文字から変換対象の読みが始まる。
    public let startsConversion: Bool
    /// 配列全体の格子の上での位置と大きさ。
    public let x: Double, y: Double, width: Double, height: Double

    init(
        _ tap: KeyOption, role: Role = .character, flicks: [FlickDirection: KeyOption] = [:],
        startsConversion: Bool = false, x: Double, y: Double, width: Double = 1, height: Double = 1
    ) {
        self.tap = tap
        self.role = role
        self.flicks = flicks
        self.startsConversion = startsConversion
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct KeyLayout: Equatable, Sendable {
    public enum Form: Sendable { case flick, pc }

    public let form: Form
    public let columns: Double
    public let rows: Double
    public let keys: [Key]
}

public struct LayoutContext: Equatable, Sendable {
    public var settings: KeyboardSettings
    public var face: Face
    public var isShifted: Bool
    public var showsNextKeyboardKey: Bool

    /// 空白キーが変換開始を兼ねるかどうか。英字と数字は常に確定入力にする。
    public var startsConversion: Bool { settings.mode == .skk && face == .japanese }

    public init(
        settings: KeyboardSettings, face: Face = .japanese, isShifted: Bool = false,
        showsNextKeyboardKey: Bool = false
    ) {
        self.settings = settings
        self.face = face
        self.isShifted = isShifted
        self.showsNextKeyboardKey = showsNextKeyboardKey
    }
}

private extension String {
    var trimmingSpaces: String { filter { $0 != " " } }
}
