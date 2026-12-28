import SwiftUI

/// Shows the gestures instead of describing them.
struct GestureGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)], spacing: 22) {
                        ForEach(GestureDemo.Kind.allCases, id: \.self) { kind in
                            VStack(alignment: .leading, spacing: 4) {
                                GestureDemo(kind: kind)
                                    .frame(height: 104)
                                    .padding(.bottom, 6)
                                Text(kind.result).font(.headline)
                                Text(kind.gesture).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Text("You can also tap and scroll right on the picture. Turn the phone sideways to see it full size.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(Color(red: 0.045, green: 0.05, blue: 0.085))
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("gestureGuideDone")
                }
            }
        }
        .tint(.white)
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
    }
}

/// Fingers on a small trackpad, repeating one gesture.
private struct GestureDemo: View {
    enum Kind: CaseIterable {
        case move, click, scroll, dial, rightClick, drag, zoom, missionControl

        var result: String {
            switch self {
            case .move: return "Move the pointer"
            case .click: return "Click"
            case .scroll, .dial: return "Scroll"
            case .rightClick: return "Right-click"
            case .drag: return "Drag or select"
            case .zoom: return "Zoom"
            case .missionControl: return "Mission Control"
            }
        }

        var gesture: String {
            switch self {
            case .move: return "Slide one finger"
            case .click: return "Tap"
            case .scroll: return "Slide two fingers"
            case .dial: return "Turn the dial with a thumb"
            case .rightClick: return "Tap with two fingers"
            case .drag: return "Hold, then slide"
            case .zoom: return "Pinch"
            case .missionControl: return "Three fingers up. Sideways switches desktops."
            }
        }
    }

    let kind: Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0.45 : (timeline.date.timeIntervalSinceReferenceDate / 2.4).truncatingRemainder(dividingBy: 1)
            Canvas { context, size in draw(in: &context, size: size, time: time) }
        }
        .background(Color(red: 0.09, green: 0.095, blue: 0.125), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
        .accessibilityHidden(true)
    }

    /// Each finger's place at a moment of the gesture, from 0 to 1.
    private func fingers(at t: CGFloat, in size: CGSize) -> [CGPoint] {
        let x = size.width / 2, y = size.height / 2
        let sweep = t * 2 - 1
        switch kind {
        case .move: return [CGPoint(x: x + sweep * 44, y: y - sin(t * .pi * 2) * 16)]
        case .click: return [CGPoint(x: x, y: y)]
        case .rightClick: return [CGPoint(x: x - 15, y: y + 3), CGPoint(x: x + 15, y: y - 3)]
        case .scroll: return [CGPoint(x: x - 15, y: y + 3 - sweep * 26), CGPoint(x: x + 15, y: y - 3 - sweep * 26)]
        case .dial: return [CGPoint(x: size.width - 17, y: y - sweep * 28)]
        case .drag: return [CGPoint(x: x + sweep * 40, y: y + sweep * 14)]
        case .zoom:
            let spread = 14 + t * 24
            return [CGPoint(x: x - spread, y: y + spread * 0.6), CGPoint(x: x + spread, y: y - spread * 0.6)]
        case .missionControl: return [-26, 0, 26].map { CGPoint(x: x + $0, y: y - sweep * 24 - ($0 == 0 ? 5 : 0)) }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let isTap = kind == .click || kind == .rightClick
        // Arrive, act, lift.
        let shown = min(1, time / 0.12) * min(1, max(0, (0.86 - time) / 0.12))
        let start = kind == .drag ? 0.34 : 0.14
        let raw = min(max((time - start) / (0.74 - start), 0), 1)
        let progress = raw * raw * (3 - 2 * raw)

        if kind == .dial {
            for step in 0 ..< 9 {
                let y = 10 + CGFloat(step) * (size.height - 20) / 8
                context.fill(Path(CGRect(x: size.width - 24, y: y, width: 14, height: 1.5)), with: .color(.white.opacity(0.22)))
            }
        }
        if isTap || kind == .drag {
            // The press spreads from the finger.
            let pulse = min(max((time - 0.16) / 0.42, 0), 1)
            for point in fingers(at: 0, in: size) where pulse > 0 && pulse < 1 {
                let radius = 9 + 22 * pulse
                context.stroke(
                    Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)),
                    with: .color(Color(red: 0.3, green: 0.8, blue: 1).opacity(0.8 * (1 - pulse))), lineWidth: 2
                )
            }
        }
        let count = fingers(at: 0, in: size).count
        for finger in 0 ..< count {
            let point = fingers(at: progress, in: size)[finger]
            if !isTap {
                let line = (0 ... 14).map { fingers(at: max(0, progress - CGFloat($0) * 0.045), in: size)[finger] }
                let end = line[line.count - 1]
                context.opacity = shown
                context.fill(
                    Ribbon.path(along: line, from: 15, to: 1),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.49, green: 0.95, blue: 1), Color(red: 0.13, green: 0.76, blue: 1),
                            Color(red: 0.36, green: 0.42, blue: 1), Color(red: 0.63, green: 0.29, blue: 1).opacity(0)
                        ]),
                        startPoint: point, endPoint: end == point ? CGPoint(x: end.x + 1, y: end.y) : end
                    )
                )
                context.opacity = 1
            }
            context.fill(
                Path(ellipseIn: CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18)),
                with: .color(.white.opacity(0.95 * shown))
            )
        }
    }
}
