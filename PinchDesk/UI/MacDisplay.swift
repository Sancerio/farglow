import SwiftUI

/// A Mac's display standing on a desk, showing the screen as it was last time.
struct MacDisplay: View {
    enum Light: Equatable { case off, dim, on, connecting }

    let preview: PreviewStore.Preview?
    let light: Light
    let width: CGFloat
    /// The app's pointer on a screen that has no picture yet.
    var showsMark = true

    private var screenWidth: CGFloat { width - 2 * bezel }
    private var bezel: CGFloat { max(5, width * 0.018) }
    private var radius: CGFloat { width * 0.036 }
    /// The panel and the stand, without the reflection.
    static func height(for width: CGFloat) -> CGFloat { width * (0.625 + 0.014 + 0.155) }

    var body: some View {
        VStack(spacing: 0) {
            panel
            stand
        }
        .overlay(alignment: .bottom) { reflection.offset(y: width * 0.16) }
        .animation(.easeInOut(duration: 0.7), value: light)
    }

    private var panel: some View {
        picture
            .frame(width: screenWidth, height: screenWidth * 0.625)
            .saturation(light == .off ? 0.25 : 1)
            .brightness(light == .off ? -0.34 : light == .dim ? -0.12 : light == .connecting ? -0.16 : 0)
            .clipShape(RoundedRectangle(cornerRadius: max(1, radius - bezel)))
            .padding(bezel)
            .background(Color(white: 0.02), in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.5), .white.opacity(0.12), .white.opacity(0.22)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .overlay {
                if light == .connecting { CometBorder(radius: radius, lineWidth: bezel * 0.55) }
            }
            .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
            .zIndex(1)
    }

    @ViewBuilder
    private var picture: some View {
        if let preview {
            Image(uiImage: preview.image).resizable().scaledToFill()
        } else {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.2, blue: 0.5), Color(red: 0.03, green: 0.04, blue: 0.13)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                if showsMark { PointerMark().frame(width: width * 0.32, height: width * 0.32) }
            }
        }
    }

    private var stand: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(LinearGradient(
                    colors: [Color(white: 0.13), Color(white: 0.42), Color(white: 0.5)],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: width * 0.23, height: width * 0.14)
            RoundedRectangle(cornerRadius: 2)
                .fill(LinearGradient(
                    colors: [Color(white: 0.62), Color(white: 0.28)], startPoint: .top, endPoint: .bottom
                ))
                .frame(width: width * 0.27, height: width * 0.015)
        }
    }

    /// The light of the screen on the desk, brightest along the edge it stands on.
    private var reflection: some View {
        ScreenGlow(glow: preview?.glow)
            // Only the lowest part of the screen is close enough to reach it.
            .frame(width: width * 1.1, height: width * 0.8)
            .scaleEffect(y: -1)
            .frame(height: width * 0.16, alignment: .top)
            .clipped()
            .mask {
                LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
                    .mask(LinearGradient(colors: [.clear, .white, .white, .clear], startPoint: .leading, endPoint: .trailing))
            }
            .overlay(alignment: .top) {
                // The front edge of the desk catching the light.
                LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1)
            }
            .opacity(light == .off ? 0.1 : 0.5)
            .allowsHitTesting(false)
    }
}

/// A light with a tail that circles the display while it connects.
private struct CometBorder: View {
    let radius: CGFloat
    let lineWidth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Comet(radius: radius, lineWidth: lineWidth, isStill: reduceMotion)
            .transition(.opacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Turns outside the app's own process, so it never stutters while the app
    /// is busy unpacking the first picture.
    private struct Comet: UIViewRepresentable {
        let radius: CGFloat
        let lineWidth: CGFloat
        let isStill: Bool

        func makeUIView(context: Context) -> CometView { CometView() }

        func updateUIView(_ view: CometView, context: Context) {
            view.radius = radius
            view.lineWidth = lineWidth
            view.isStill = isStill
            view.setNeedsLayout()
        }
    }
}

private final class CometView: UIView {
    var radius: CGFloat = 0
    var lineWidth: CGFloat = 0
    var isStill = false

    private let light = CAGradientLayer()
    private let ring = CAShapeLayer()
    /// Room for the glow around the line.
    private static let reach: CGFloat = 24
    private let canvas = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        light.type = .conic
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        ring.fillColor = nil
        ring.strokeColor = UIColor.white.cgColor
        ring.shadowColor = UIColor.white.cgColor
        ring.shadowOffset = .zero
        ring.shadowRadius = 9
        ring.shadowOpacity = 0.9
        canvas.addSublayer(light)
        canvas.mask = ring
        layer.addSublayer(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        canvas.frame = bounds.insetBy(dx: -Self.reach, dy: -Self.reach)
        ring.frame = canvas.bounds
        ring.lineWidth = lineWidth
        let line = bounds.offsetBy(dx: Self.reach, dy: Self.reach).insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
        ring.path = UIBezierPath(roundedRect: line, cornerRadius: max(radius - lineWidth / 2, 0)).cgPath
        let side = hypot(canvas.bounds.width, canvas.bounds.height)
        light.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        light.position = CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)
        let cyan = UIColor(red: 0.13, green: 0.76, blue: 1, alpha: 1)
        light.colors = (isStill ? [cyan, cyan] : [
            .clear, UIColor(red: 0.63, green: 0.29, blue: 1, alpha: 0.5), cyan, .white, UIColor(white: 1, alpha: 0)
        ]).map(\.cgColor)
        light.locations = isStill ? [0, 1] : [0, 0.45, 0.8, 0.985, 1]
        CATransaction.commit()
        turn()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Leaving the screen drops animations.
        turn()
    }

    private func turn() {
        guard window != nil, !isStill else { return light.removeAnimation(forKey: "turn") }
        guard light.animation(forKey: "turn") == nil else { return }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0
        animation.toValue = CGFloat.pi * 2
        animation.duration = 1.7
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        light.add(animation, forKey: "turn")
    }
}

/// The pointer with a flowing tail from the app's icon.
struct PointerMark: View {
    /// How much of the tail has been drawn, from the pointer outwards.
    var progress: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                PointerTail(progress: progress)
                    .fill(LinearGradient(
                        colors: [
                            Color(red: 0.49, green: 0.95, blue: 1), Color(red: 0.13, green: 0.76, blue: 1),
                            Color(red: 0.36, green: 0.42, blue: 1), Color(red: 0.63, green: 0.29, blue: 1)
                        ],
                        startPoint: UnitPoint(x: 0.4, y: 0.3), endPoint: UnitPoint(x: 0.3, y: 0.9)
                    ))
                PointerArrow()
                    .fill(LinearGradient(colors: [.white, Color(red: 0.81, green: 0.9, blue: 1)], startPoint: .top, endPoint: .bottom))
                    .overlay {
                        PointerArrow().stroke(
                            Color(red: 0.93, green: 0.97, blue: 1),
                            style: StrokeStyle(lineWidth: side * 0.07, lineJoin: .round)
                        )
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.35), radius: side * 0.03, y: side * 0.02)
            }
            .frame(width: side, height: side)
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .accessibilityHidden(true)
    }
}

/// Both shapes use the icon's own coordinates, cropped to the drawing.
private enum Mark {
    static let bounds = CGRect(x: 190, y: 120, width: 700, height: 760)
    static func transform(to rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        return CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
    }
}

struct PointerArrow: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([
            CGPoint(x: 0, y: -235), CGPoint(x: 185, y: 190), CGPoint(x: 0, y: 108), CGPoint(x: -185, y: 190)
        ])
        path.closeSubpath()
        return path
            .applying(CGAffineTransform(translationX: 412, y: 376).rotated(by: -35 * .pi / 180))
            .applying(Mark.transform(to: rect))
    }
}

private struct PointerTail: Shape {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let points: [CGPoint] = {
        let curves: [[CGPoint]] = [
            [CGPoint(x: 440, y: 410), CGPoint(x: 560, y: 610), CGPoint(x: 806, y: 540), CGPoint(x: 806, y: 694)],
            [CGPoint(x: 806, y: 694), CGPoint(x: 806, y: 860), CGPoint(x: 500, y: 900), CGPoint(x: 222, y: 776)]
        ]
        return curves.enumerated().flatMap { index, curve in
            ((index == 0 ? 0 : 1) ... 40).map { step in
                let t = CGFloat(step) / 40, u = 1 - t
                let weights = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
                return zip(curve, weights).reduce(CGPoint.zero) {
                    CGPoint(x: $0.x + $1.0.x * $1.1, y: $0.y + $1.0.y * $1.1)
                }
            }
        }
    }()

    func path(in rect: CGRect) -> Path {
        let all = Self.points
        let count = Int((CGFloat(all.count) * min(max(progress, 0), 1)).rounded())
        guard count > 2 else { return Path() }
        return Ribbon.path(along: Array(all.prefix(count)), from: 150, to: 4)
            .applying(Mark.transform(to: rect))
    }
}

/// A band that narrows along a line, as the tail in the icon does.
enum Ribbon {
    /// Rounds the corners between the places a finger was seen.
    static func smooth(_ line: [CGPoint]) -> [CGPoint] {
        var line = line
        for _ in 0 ..< 3 where line.count > 2 {
            var next = [line[0]]
            for (a, b) in zip(line, line.dropFirst()) {
                next.append(CGPoint(x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25))
                next.append(CGPoint(x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75))
            }
            next.append(line[line.count - 1])
            line = next
        }
        return line
    }

    static func path(
        along line: [CGPoint], from start: CGFloat, to end: CGFloat, roundsHead: Bool = false
    ) -> Path {
        var points: [CGPoint] = []
        for point in line where points.last.map({ hypot($0.x - point.x, $0.y - point.y) > 0.01 }) ?? true {
            points.append(point)
        }
        guard points.count > 1 else { return Path() }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for (index, point) in points.enumerated() {
            let before = points[max(index - 1, 0)], after = points[min(index + 1, points.count - 1)]
            let length = max(hypot(after.x - before.x, after.y - before.y), 0.001)
            let half = (end + (start - end) * (1 - CGFloat(index) / CGFloat(points.count - 1))) / 2
            let normal = CGPoint(x: -(after.y - before.y) / length * half, y: (after.x - before.x) / length * half)
            left.append(CGPoint(x: point.x + normal.x, y: point.y + normal.y))
            right.append(CGPoint(x: point.x - normal.x, y: point.y - normal.y))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        if roundsHead {
            // The outline has come back to the head: carry it around the front.
            let head = points[0]
            let angle = atan2(right[0].y - head.y, right[0].x - head.x)
            path.addArc(
                center: head, radius: start / 2, startAngle: .radians(angle),
                endAngle: .radians(angle - .pi), clockwise: true
            )
        }
        path.closeSubpath()
        return path
    }
}
