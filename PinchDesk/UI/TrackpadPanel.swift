import SwiftUI
import UIKit

/// The trackpad under the picture, so fingers never cover what they work on.
/// One slab: the surface, a dial to scroll with a thumb, and two real buttons.
/// Above the keyboard only the surface and the dial fit, and taps do the clicking.
struct TrackpadPanel: View {
    let controller: CanvasController
    @ObservedObject var light: ScreenLight
    var showsButtons = true
    var buttonHeight: CGFloat = 56
    static let dialWidth: CGFloat = 46
    private let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            TrackpadSurface(controller: controller)
                .overlay(alignment: .trailing) {
                    ScrollDial(dial: controller.dial).frame(width: Self.dialWidth)
                }
            if showsButtons {
                line.frame(height: 1)
                HStack(spacing: 0) {
                    MouseButton(title: "Click", button: 1, controller: controller)
                    line.frame(width: 1)
                    MouseButton(title: "Right-click", button: 4, controller: controller)
                }
                .frame(height: buttonHeight)
            }
        }
        .background { surface }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.08)) }

    /// Dark glass, lit along its top edge by the screen above it.
    private var surface: some View {
        ZStack {
            Color(red: 0.075, green: 0.078, blue: 0.1)
            ScreenGlow(glow: light.glow)
                .scaleEffect(y: -1)
                .mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.7)))
                .opacity(0.26)
        }
    }
}

/// Turns the dial with the page. Not observed by SwiftUI: only the dial moves.
@MainActor
final class DialMotion {
    fileprivate weak var view: DialView?
    func move(by distance: CGFloat) { view?.turn(by: distance) }
}

/// Notches like those on a thumb wheel. They roll with the page and keep rolling
/// while it coasts.
private struct ScrollDial: UIViewRepresentable {
    let dial: DialMotion

    func makeUIView(context: Context) -> DialView {
        let view = DialView()
        dial.view = view
        return view
    }

    func updateUIView(_ view: DialView, context: Context) {}
}

private final class DialView: UIView {
    private static let gap: CGFloat = 13
    private var turned: CGFloat = 0
    private var notches: [CALayer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0, alpha: 0.18)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func turn(by distance: CGFloat) {
        turned = (turned + distance).truncatingRemainder(dividingBy: Self.gap)
        place()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let count = Int(bounds.height / Self.gap) + 1
        while notches.count < count {
            let notch = CALayer()
            notch.backgroundColor = UIColor.white.cgColor
            notch.cornerRadius = 1
            layer.addSublayer(notch)
            notches.append(notch)
        }
        while notches.count > count { notches.removeLast().removeFromSuperlayer() }
        place()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let middle = bounds.height / 2
        let start = (turned + Self.gap).truncatingRemainder(dividingBy: Self.gap)
        for (index, notch) in notches.enumerated() {
            // Notches crowd and fade toward the ends, as on something round.
            let away = min(max((start + CGFloat(index) * Self.gap - middle) / max(middle, 1), -1), 1)
            let strength = pow(max(cos(away * .pi / 2), 0), 0.8)
            notch.bounds = CGRect(x: 0, y: 0, width: 12 + 8 * strength, height: 2)
            notch.position = CGPoint(x: bounds.midX, y: middle + sin(away * .pi / 2) * middle * 0.88)
            notch.opacity = Float(0.06 + 0.4 * strength)
        }
        CATransaction.commit()
    }
}

private struct TrackpadSurface: UIViewRepresentable {
    let controller: CanvasController

    func makeUIView(context: Context) -> TrailSurfaceView {
        let view = TrailSurfaceView()
        view.scrollStripWidth = TrackpadPanel.dialWidth
        view.onAction = { [controller] in controller.perform($0) }
        view.onTouchDown = { [controller] in controller.touchedDown() }
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Trackpad"
        view.accessibilityIdentifier = "trackpad"
        view.accessibilityTraits = .allowsDirectInteraction
        return view
    }

    func updateUIView(_ view: TrailSurfaceView, context: Context) {}
}

/// Fingers leave the icon's flowing tail behind them on the glass.
private final class TrailSurfaceView: TouchSurfaceView {
    private final class Trail {
        var points: [(point: CGPoint, time: CFTimeInterval)] = []
        var isDown = true
        let hasTail: Bool
        let tail = CAGradientLayer()
        let ribbon = CAShapeLayer()
        let spot = CAGradientLayer()

        init(hasTail: Bool) {
            self.hasTail = hasTail
            // From the finger back: the colors of the tail in the icon.
            tail.colors = [
                UIColor(red: 0.8, green: 0.98, blue: 1, alpha: 1), UIColor(red: 0.13, green: 0.76, blue: 1, alpha: 0.95),
                UIColor(red: 0.36, green: 0.42, blue: 1, alpha: 0.75), UIColor(red: 0.63, green: 0.29, blue: 1, alpha: 0)
            ].map(\.cgColor)
            tail.locations = [0, 0.25, 0.6, 1]
            tail.mask = ribbon
            spot.type = .radial
            spot.colors = [
                UIColor(red: 0.6, green: 0.9, blue: 1, alpha: 0.34).cgColor, UIColor(red: 0.3, green: 0.6, blue: 1, alpha: 0).cgColor
            ]
            spot.startPoint = CGPoint(x: 0.5, y: 0.5)
            spot.endPoint = CGPoint(x: 1, y: 1)
            spot.bounds = CGRect(x: 0, y: 0, width: 120, height: 120)
        }
    }

    private static let life: CFTimeInterval = 0.32
    private var trails: [ObjectIdentifier: Trail] = [:]
    private var fading: [Trail] = []
    private var link: CADisplayLink?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        for touch in touches {
            // On the dial the notches already show the movement.
            let trail = Trail(hasTail: touch.location(in: self).x < bounds.width - scrollStripWidth)
            layer.addSublayer(trail.tail)
            layer.addSublayer(trail.spot)
            trails[ObjectIdentifier(touch)] = trail
        }
        follow(touches)
        // Now, or the light shows in the corner until the next frame.
        draw()
        guard link == nil else { return }
        let link = CADisplayLink(target: DisplayLinkTarget { [weak self] _ in self?.draw() }, selector: #selector(DisplayLinkTarget.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        follow(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        lift(touches)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil else { return }
        link?.invalidate()
        link = nil
    }

    private func follow(_ touches: Set<UITouch>) {
        for touch in touches {
            trails[ObjectIdentifier(touch)]?.points.append((touch.location(in: self), CACurrentMediaTime()))
        }
    }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches {
            guard let trail = trails.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            trail.isDown = false
            trail.points.append((touch.location(in: self), CACurrentMediaTime()))
            fading.append(trail)
        }
    }

    private func drawTail(of trail: Trail) {
        let line = Ribbon.smooth(trail.points.reversed().map(\.point))
        guard let head = line.first, let end = line.last, bounds.width > 0, bounds.height > 0 else { return }
        trail.tail.frame = bounds
        trail.ribbon.frame = bounds
        trail.ribbon.path = Ribbon.path(along: line, from: 16, to: 0.5, roundsHead: true).cgPath
        trail.tail.startPoint = CGPoint(x: head.x / bounds.width, y: head.y / bounds.height)
        // A trail that curls back on itself still needs a direction to fade in.
        let reach = max(hypot(end.x - head.x, end.y - head.y), 60)
        let angle = atan2(end.y - head.y, end.x - head.x)
        trail.tail.endPoint = CGPoint(
            x: (head.x + cos(angle) * reach) / bounds.width, y: (head.y + sin(angle) * reach) / bounds.height
        )
    }

    private func draw() {
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for trail in Array(trails.values) + fading {
            guard let head = trail.points.last else { continue }
            trail.points.removeAll { now - $0.time > Self.life }
            // A finger at rest keeps its spot of light.
            if trail.points.isEmpty, trail.isDown { trail.points = [(head.point, now)] }
            if trail.hasTail, !UIAccessibility.isReduceMotionEnabled { drawTail(of: trail) }
            trail.spot.position = head.point
            trail.spot.opacity = trail.isDown ? 1 : Float(max(0, 1 - (now - head.time) / Self.life))
        }
        for trail in fading where trail.points.isEmpty {
            trail.tail.removeFromSuperlayer()
            trail.spot.removeFromSuperlayer()
        }
        fading.removeAll { $0.points.isEmpty }
        CATransaction.commit()
        if trails.isEmpty, fading.isEmpty {
            link?.invalidate()
            link = nil
        }
    }
}

/// Presses for as long as it is touched, so another finger can drag meanwhile.
private struct MouseButton: View {
    let title: String
    let button: UInt8
    let controller: CanvasController
    @GestureState private var isPressed = false

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white.opacity(isPressed ? 1 : 0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(isPressed ? 0.16 : 0))
            .animation(.easeOut(duration: isPressed ? 0.05 : 0.25), value: isPressed)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($isPressed) { _, pressed, _ in pressed = true })
            // Gesture state also resets when the system cancels the touch.
            .onChange(of: isPressed) { _, pressed in controller.setButton(button, isDown: pressed) }
            .onDisappear { controller.setButton(button, isDown: false) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                controller.setButton(button, isDown: true)
                controller.setButton(button, isDown: false)
            }
    }
}
