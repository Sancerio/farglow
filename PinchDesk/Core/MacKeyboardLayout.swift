import CoreGraphics

/// The keys of PinchDesk's own keyboard, and where each one goes.
struct MacKey: Equatable {
    enum Action: Equatable {
        /// What it types, plain and with Shift.
        case character(Unicode.Scalar, shifted: Unicode.Scalar)
        case key(UInt32)
        case modifier(RemoteModifier)
        /// Swaps letters for numbers and symbols.
        case page
    }

    let name: String
    let title: String
    var symbol: String?
    let action: Action
    let width: CGFloat

    static func character(_ plain: Unicode.Scalar, _ shifted: Unicode.Scalar? = nil, width: CGFloat = 1) -> MacKey {
        let shifted = shifted ?? plain.properties.uppercaseMapping.unicodeScalars.first ?? plain
        return MacKey(name: String(plain), title: String(plain), action: .character(plain, shifted: shifted), width: width)
    }

    static func modifier(_ modifier: RemoteModifier, width: CGFloat = 1) -> MacKey {
        MacKey(name: modifier.name, title: modifier.symbol, action: .modifier(modifier), width: width)
    }

    static func key(_ name: String, _ title: String = "", symbol: String? = nil, _ keysym: UInt32, width: CGFloat = 1) -> MacKey {
        MacKey(name: name, title: title, symbol: symbol, action: .key(keysym), width: width)
    }

    /// Held down, it types again and again.
    var repeats: Bool {
        switch action {
        case .character: return true
        case .key(let keysym): return keysym != RemoteKey.escape && keysym != RemoteKey.returnKey
        case .modifier, .page: return false
        }
    }
}

struct MacKeyboardLayout: Equatable {
    enum Kind: Equatable {
        /// A whole Mac keyboard, for an iPad.
        case full
        /// Four rows for a phone held sideways, with the symbols on a second page.
        case letters, symbols
    }

    let rows: [[MacKey]]

    init(_ kind: Kind) {
        switch kind {
        case .full: rows = Self.full
        case .letters: rows = Self.letters
        case .symbols: rows = Self.symbols
        }
    }

    /// One frame for each key, row by row. Every row fills the width.
    func frames(in size: CGSize) -> [[CGRect]] {
        let height = size.height / CGFloat(rows.count)
        return rows.enumerated().map { index, row in
            let unit = size.width / row.reduce(0) { $0 + $1.width }
            var x: CGFloat = 0
            return row.map { key in
                defer { x += key.width * unit }
                return CGRect(x: x, y: CGFloat(index) * height, width: key.width * unit, height: height)
            }
        }
    }

    /// The frames touch, so a finger between two keys still presses one.
    func position(at point: CGPoint, in size: CGSize) -> (row: Int, column: Int)? {
        guard size.width > 0, size.height > 0, CGRect(origin: .zero, size: size).contains(point) else { return nil }
        for (row, frames) in frames(in: size).enumerated() {
            guard let last = frames.last, point.y < last.maxY || row == rows.count - 1 else { continue }
            return (row, frames.firstIndex { point.x < $0.maxX } ?? frames.count - 1)
        }
        return nil
    }

    private static func characters(_ plain: String, _ shifted: String? = nil) -> [MacKey] {
        guard let shifted else { return plain.unicodeScalars.map { .character($0) } }
        return zip(plain.unicodeScalars, shifted.unicodeScalars).map { .character($0, $1) }
    }

    private static func space(_ width: CGFloat) -> MacKey {
        MacKey(name: "Space", title: "", action: .character(" ", shifted: " "), width: width)
    }

    private static let escape = MacKey.key("Escape", "esc", RemoteKey.escape)
    private static let backspace = MacKey.key("Delete", symbol: "delete.left", RemoteKey.backspace)
    private static let left = MacKey.key("Left arrow", symbol: "arrow.left", RemoteKey.left)
    private static let right = MacKey.key("Right arrow", symbol: "arrow.right", RemoteKey.right)
    private static let up = MacKey.key("Up arrow", symbol: "arrow.up", RemoteKey.up)
    private static let down = MacKey.key("Down arrow", symbol: "arrow.down", RemoteKey.down)

    private static func tab(_ width: CGFloat) -> MacKey { .key("Tab", "tab", RemoteKey.tab, width: width) }
    private static func enter(_ width: CGFloat) -> MacKey {
        .key("Return", symbol: "return.left", RemoteKey.returnKey, width: width)
    }

    // 15 units a row.
    private static let full: [[MacKey]] = [
        [escape] + characters("1234567890-=", "!@#$%^&*()_+")
            + [.key("Delete", symbol: "delete.left", RemoteKey.backspace, width: 2)],
        [tab(1.5)] + characters("qwertyuiop") + characters("[]", "{}") + [.character("\\", "|", width: 1.5)],
        [.character("`", "~", width: 1.75)] + characters("asdfghjkl") + characters(";'", ":\"") + [enter(2.25)],
        [.modifier(.shift, width: 3)] + characters("zxcvbnm") + characters(",./", "<>?")
            + [up, .key("Forward delete", symbol: "delete.right", RemoteKey.forwardDelete)],
        [.modifier(.control, width: 1.25), .modifier(.option, width: 1.25), .modifier(.command, width: 1.5),
         space(6.5), .modifier(.command, width: 1.5), left, down, right]
    ]

    // 12 units a row.
    private static let letters: [[MacKey]] = [
        [escape] + characters("qwertyuiop") + [backspace],
        [tab(1.25)] + characters("asdfghjkl") + [enter(1.75)],
        [.modifier(.shift)] + characters("zxcvbnm") + characters(",.", "<>") + [up, .character("/", "?")],
        bottom(page: "123")
    ]

    private static let symbols: [[MacKey]] = [
        [escape] + characters("1234567890", "!@#$%^&*()") + [backspace],
        [tab(1.25)] + characters("-=[]\\;'`/", "_+{}|:\"~?") + [enter(1.75)],
        [.modifier(.shift)] + characters("!@#$%&*()", "!@#$%&*()") + [up, .character("?", "?")],
        bottom(page: "abc")
    ]

    private static func bottom(page: String) -> [MacKey] {
        [MacKey(name: page == "123" ? "Numbers and symbols" : "Letters", title: page, action: .page, width: 1.25),
         .modifier(.control), .modifier(.option), .modifier(.command, width: 1.25), space(4.5), left, down, right]
    }
}
