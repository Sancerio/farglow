import SwiftUI
import UIKit

/// A view that reports finished gestures instead of touches.
class TouchSurfaceView: UIView {
    var onAction: ((TouchAction) -> Void)?
    var onTouchDown: (() -> Void)?
    /// Width of the strip on the right where one finger scrolls. Zero for none.
    var scrollStripWidth: CGFloat = 0

    private var interpreter = TouchInterpreter()
    private var holdTimer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onTouchDown?()
        interpreter.scrollStrip = scrollStripWidth > 0
            ? CGRect(x: bounds.maxX - scrollStripWidth, y: 0, width: scrollStripWidth, height: bounds.height)
            : .null
        report(interpreter.began(points(touches), at: time(touches)))
        holdTimer?.invalidate()
        guard interpreter.isWaitingForHold else { return }
        holdTimer = .scheduledTimer(withTimeInterval: TouchInterpreter.holdDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.report(self.interpreter.holdElapsed())
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        report(interpreter.moved(points(touches), at: time(touches)))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Lifting can carry a last bit of movement.
        report(interpreter.moved(points(touches), at: time(touches)))
        report(interpreter.ended(touches.map(Self.id), at: time(touches)))
        if !interpreter.isWaitingForHold { holdTimer?.invalidate() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        holdTimer?.invalidate()
        report(interpreter.cancelled())
    }

    private func report(_ actions: [TouchAction]) {
        for action in actions { onAction?(action) }
    }

    private static func id(_ touch: UITouch) -> Int { Int(bitPattern: ObjectIdentifier(touch)) }

    private func points(_ touches: Set<UITouch>) -> [Int: CGPoint] {
        Dictionary(uniqueKeysWithValues: touches.map { (Self.id($0), $0.location(in: self)) })
    }

    private func time(_ touches: Set<UITouch>) -> TimeInterval {
        touches.map(\.timestamp).max() ?? ProcessInfo.processInfo.systemUptime
    }
}

/// The trackpad under the picture, so fingers never cover what they work on.
struct TrackpadPanel: View {
    let controller: CanvasController
    static let stripWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: 8) {
            TrackpadSurface(controller: controller)
                .background {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color(white: 0.115))
                        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.07)))
                }
                .overlay(alignment: .trailing) { scrollStrip }
                .clipShape(RoundedRectangle(cornerRadius: 22))
            HStack(spacing: 8) {
                MouseButton(title: "Click", button: 1, controller: controller)
                MouseButton(title: "Right-click", button: 4, controller: controller)
            }
            .frame(height: 46)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private var scrollStrip: some View {
        VStack {
            Image(systemName: "chevron.up")
            Spacer()
            Capsule().fill(.white.opacity(0.22)).frame(width: 4, height: 44)
            Spacer()
            Image(systemName: "chevron.down")
        }
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(.white.opacity(0.4))
        .padding(.vertical, 16)
        .frame(width: Self.stripWidth)
        .frame(maxHeight: .infinity)
        .background(.white.opacity(0.035))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TrackpadSurface: UIViewRepresentable {
    let controller: CanvasController

    func makeUIView(context: Context) -> TouchSurfaceView {
        let view = TouchSurfaceView()
        view.scrollStripWidth = TrackpadPanel.stripWidth
        view.onAction = { [controller] in controller.perform($0) }
        view.onTouchDown = { [controller] in controller.touchedDown() }
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Trackpad"
        view.accessibilityIdentifier = "trackpad"
        view.accessibilityTraits = .allowsDirectInteraction
        return view
    }

    func updateUIView(_ view: TouchSurfaceView, context: Context) {}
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
            .foregroundStyle(.white.opacity(0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: isPressed ? 0.3 : 0.16), in: RoundedRectangle(cornerRadius: 14))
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
