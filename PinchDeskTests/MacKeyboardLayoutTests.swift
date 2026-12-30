import XCTest
@testable import PinchDesk

final class MacKeyboardLayoutTests: XCTestCase {
    private let kinds: [MacKeyboardLayout.Kind] = [.full, .letters, .symbols]

    func testEveryRowIsTheSameLengthAndFillsTheSpace() {
        let size = CGSize(width: 480, height: 170)
        for (kind, units) in zip(kinds, [15, 12, 12] as [CGFloat]) {
            let layout = MacKeyboardLayout(kind)
            for row in layout.rows { XCTAssertEqual(row.reduce(0) { $0 + $1.width }, units, accuracy: 0.001, "\(kind)") }
            for row in layout.frames(in: size) { XCTAssertEqual(row.last!.maxX, size.width, accuracy: 0.01) }
            XCTAssertEqual(layout.frames(in: size).last!.last!.maxY, size.height, accuracy: 0.01)
        }
    }

    func testTheMiddleAndTheEdgesOfAKeyPressIt() {
        let size = CGSize(width: 600, height: 300)
        for kind in kinds {
            let layout = MacKeyboardLayout(kind)
            for (row, frames) in layout.frames(in: size).enumerated() {
                for (column, frame) in frames.enumerated() {
                    for point in [CGPoint(x: frame.midX, y: frame.midY), CGPoint(x: frame.minX + 0.1, y: frame.minY + 0.1)] {
                        let spot = layout.position(at: point, in: size)
                        XCTAssertEqual(spot?.row, row)
                        XCTAssertEqual(spot?.column, column)
                    }
                }
            }
            XCTAssertNil(layout.position(at: CGPoint(x: -1, y: 10), in: size))
        }
    }

    func testEveryCharacterOfAMacKeyboardCanBeTyped() {
        let printable = Set((0x20...0x7e).compactMap(Unicode.Scalar.init))
        func typed(_ kinds: [MacKeyboardLayout.Kind]) -> Set<Unicode.Scalar> {
            Set(kinds.flatMap { MacKeyboardLayout($0).rows.joined() }.flatMap { key -> [Unicode.Scalar] in
                if case .character(let plain, let shifted) = key.action { return [plain, shifted] }
                return []
            })
        }
        XCTAssertEqual(typed([.full]), printable)
        XCTAssertEqual(typed([.letters, .symbols]), printable)
    }

    func testAModifierWithAFingerOnItLastsUntilTheFingerLifts() {
        var modifiers = StickyModifiers()
        modifiers.tap(.command)
        modifiers.consume()
        modifiers.hold(.command)
        XCTAssertEqual(modifiers.active, [.command])
        modifiers.release(.command)
        XCTAssertTrue(modifiers.active.isEmpty)

        modifiers.tap(.shift)
        modifiers.tap(.shift)
        modifiers.hold(.shift)
        XCTAssertEqual(modifiers[.shift], .locked)
    }
}
