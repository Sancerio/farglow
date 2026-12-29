import SwiftUI
import UIKit

/// PinchDesk's own keyboard. Apple's always takes the whole width, so this one is
/// what fits next to the trackpad.
struct MacKeyboard: UIViewRepresentable {
    @ObservedObject var session: RemoteSessionModel
    let isCompact: Bool

    func makeUIView(context: Context) -> MacKeyboardView {
        MacKeyboardView(session: session, isCompact: isCompact)
    }

    func updateUIView(_ view: MacKeyboardView, context: Context) {
        view.isCompact = isCompact
        view.showModifiers()
    }
}

/// One view follows every finger, so fast typing with several thumbs and holding
/// ⌘ while tapping another key both work.
final class MacKeyboardView: UIView {
    var isCompact: Bool {
        didSet { if isCompact != oldValue { showsSymbols = false; rebuild() } }
    }

    private let session: RemoteSessionModel
    private var showsSymbols = false
    private var layout: MacKeyboardLayout
    private var caps: [[MacKeyCap]] = []
    private var pressed: [ObjectIdentifier: MacKeyCap] = [:]
    /// Modifiers with a finger on them, and whether another key was used meanwhile.
    private var heldModifiers: [ObjectIdentifier: (modifier: RemoteModifier, wasUsed: Bool)] = [:]
    private var repeating: (touch: ObjectIdentifier, timer: Timer)?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    init(session: RemoteSessionModel, isCompact: Bool) {
        self.session = session
        self.isCompact = isCompact
        layout = MacKeyboardLayout(isCompact ? .letters : .full)
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        accessibilityIdentifier = "macKeyboard"
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func rebuild() {
        layout = MacKeyboardLayout(isCompact ? (showsSymbols ? .symbols : .letters) : .full)
        caps.joined().forEach { $0.removeFromSuperview() }
        caps = layout.rows.map { row in
            row.map { key in
                let cap = MacKeyCap(key: key)
                cap.onActivate = { [weak self] in self?.press(key) }
                addSubview(cap)
                return cap
            }
        }
        showModifiers()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap: CGFloat = isCompact ? 4 : 6
        for (caps, frames) in zip(caps, layout.frames(in: bounds.size)) {
            for (cap, frame) in zip(caps, frames) { cap.frame = frame.insetBy(dx: gap / 2, dy: gap / 2) }
        }
    }

    func showModifiers() {
        let isShifted = session.modifiers[.shift] != .off
        for cap in caps.joined() { cap.show(session.modifiers, isShifted: isShifted) }
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let spot = layout.position(at: touch.location(in: self), in: bounds.size) else { continue }
            let cap = caps[spot.row][spot.column]
            let id = ObjectIdentifier(touch)
            pressed[id] = cap
            cap.isPressed = true
            haptic.impactOccurred(intensity: 0.5)
            if case .modifier(let modifier) = cap.key.action { heldModifiers[id] = (modifier, false) }
            press(cap.key)
            if cap.key.repeats { startRepeating(cap.key, for: id) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopRepeating() }
    }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            pressed.removeValue(forKey: id)?.isPressed = false
            if repeating?.touch == id { stopRepeating() }
            // Held with another key, it was a chord. Tapped, it stays on for the next key.
            if let held = heldModifiers.removeValue(forKey: id), held.wasUsed {
                session.releaseModifier(held.modifier)
            }
        }
    }

    private func press(_ key: MacKey) {
        switch key.action {
        case .character(let plain, let shifted): session.type(plain, shifted: shifted)
        case .key(let keysym): session.sendKey(keysym)
        case .modifier(let modifier): return session.tapModifier(modifier)
        case .page:
            showsSymbols.toggle()
            pressed = [:]
            return rebuild()
        }
        for (id, held) in heldModifiers {
            heldModifiers[id]?.wasUsed = true
            session.holdModifier(held.modifier)
        }
    }

    private func startRepeating(_ key: MacKey, for touch: ObjectIdentifier) {
        stopRepeating()
        let timer = Timer(fire: .now + 0.45, interval: 0.06, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.press(key) }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeating = (touch, timer)
    }

    private func stopRepeating() {
        repeating?.timer.invalidate()
        repeating = nil
    }
}

private final class MacKeyCap: UIView {
    let key: MacKey
    var onActivate: (() -> Void)?
    var isPressed = false { didSet { color() } }
    private var isOn = false
    private let label = UILabel()
    private let icon = UIImageView()

    init(key: MacKey) {
        self.key = key
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 8
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.text = key.title
        addSubview(label)
        if let symbol = key.symbol {
            icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium))
            icon.contentMode = .center
            addSubview(icon)
        }
        isAccessibilityElement = true
        accessibilityLabel = key.name
        accessibilityTraits = .keyboardKey
        accessibilityIdentifier = "key-\(key.name)"
        color()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0)
        icon.frame = bounds
        let isCharacter = if case .character = key.action { true } else { false }
        label.font = .systemFont(ofSize: isCharacter ? min(bounds.height * 0.5, 21) : 14, weight: isCharacter ? .regular : .medium)
    }

    func show(_ modifiers: StickyModifiers, isShifted: Bool) {
        switch key.action {
        case .character(let plain, let shifted):
            label.text = String(isShifted ? shifted : plain)
        case .modifier(let modifier):
            let state = modifiers[modifier]
            isOn = state != .off
            label.attributedText = NSAttributedString(
                string: key.title, attributes: state == .locked ? [.underlineStyle: NSUnderlineStyle.single.rawValue] : [:]
            )
            accessibilityValue = state == .off ? "Off" : (state == .once ? "On for next key" : "Locked")
            color()
        case .key, .page: break
        }
    }

    private func color() {
        let isCharacter = if case .character = key.action { true } else { false }
        backgroundColor = UIColor(white: 1, alpha: isOn ? 1 : isPressed ? 0.42 : isCharacter ? 0.17 : 0.09)
        label.textColor = isOn ? .black : .white
        icon.tintColor = .white
    }
}
