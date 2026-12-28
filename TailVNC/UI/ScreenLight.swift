import SwiftUI

/// The colors of a screen as a handful of pixels: what a display throws on the
/// room around it. The same light joins the list, the picture, and the trackpad.
@MainActor
final class ScreenLight: ObservableObject {
    @Published private(set) var glow: UIImage?
    private var lastUpdate: ContinuousClock.Instant?
    private var isBusy = false

    /// Follows the screen loosely. Light that reacts to every frame distracts.
    func follow(_ frame: CGImage) {
        if let lastUpdate, lastUpdate.duration(to: .now) < .seconds(1.5) { return }
        guard !isBusy else { return }
        lastUpdate = .now
        // The first picture has to arrive together with its light.
        guard glow != nil else {
            glow = Self.soften(frame)
            return
        }
        isBusy = true
        Task.detached(priority: .utility) {
            let soft = Self.soften(frame)
            await MainActor.run {
                self.isBusy = false
                self.glow = soft
            }
        }
    }

    func reset() {
        glow = nil
        lastUpdate = nil
    }

    nonisolated static func soften(_ image: CGImage) -> UIImage? {
        // Two steps, so every part of the screen counts and not just a few pixels.
        var result = image
        for size in [CGSize(width: 96, height: 60), CGSize(width: 8, height: 5)] {
            guard let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return nil }
            context.interpolationQuality = .high
            context.draw(result, in: CGRect(origin: .zero, size: size))
            guard let smaller = context.makeImage() else { return nil }
            result = smaller
        }
        return UIImage(cgImage: result)
    }
}

/// That light, stretched soft over whatever size it is given.
struct ScreenGlow: View {
    let glow: UIImage?

    var body: some View {
        ZStack {
            if let glow {
                Image(uiImage: glow).resizable().interpolation(.high)
                    .id(ObjectIdentifier(glow))
                    .transition(.opacity)
            } else {
                Color(red: 0.16, green: 0.26, blue: 0.78)
            }
        }
        .saturation(1.6)
        .animation(.easeInOut(duration: 1.2), value: glow.map(ObjectIdentifier.init))
    }
}

enum Room {
    static let wall = Color(red: 0.022, green: 0.024, blue: 0.042)
}

/// The light around the live picture.
struct LiveRoom: View {
    @ObservedObject var light: ScreenLight
    /// Where the middle of the picture is.
    let center: UnitPoint

    var body: some View {
        GeometryReader { geometry in
            ScreenGlow(glow: light.glow)
                .frame(width: geometry.size.width * 1.5, height: geometry.size.width * 1.15)
                .mask(RadialGradient(
                    colors: [.white, .white.opacity(0.55), .clear],
                    center: .center, startRadius: 0, endRadius: geometry.size.width * 0.72
                ))
                .blur(radius: 36)
                .opacity(0.5)
                .position(x: geometry.size.width * center.x, y: geometry.size.height * center.y)
        }
        .background(Room.wall)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
