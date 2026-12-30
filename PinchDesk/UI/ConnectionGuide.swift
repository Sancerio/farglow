import SwiftUI

/// What has to be in place before the first connection. One picture, one choice and
/// three lines: at home and away need different things, so only one of them shows.
struct ConnectionGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var place = Place.home
    @State private var reach: CGFloat = 0
    @State private var hasArrived = false

    enum Place: Hashable { case home, away }

    private var isSideways: Bool { verticalSizeClass == .compact }
    /// The iPad's sheet is wide but short, so the picture gives some height to the words.
    private var isWide: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        ScrollView {
            // Sideways there is no height to spare, so the words stand next to the picture.
            let layout = isSideways
                ? AnyLayout(HStackLayout(alignment: .center, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                VStack(spacing: 10) {
                    LinkPicture(reach: reach, hasArrived: hasArrived, isAway: place == .away)
                        .frame(height: isSideways ? 240 : isWide ? 250 : 300)
                        .accessibilityHidden(true)
                    Picker("Where you are", selection: $place.animation(reduceMotion ? nil : .smooth(duration: 0.45))) {
                        Text("At home").tag(Place.home)
                        Text("Away").tag(Place.away)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                    .accessibilityIdentifier("connectionPlacePicker")
                }
                .frame(maxWidth: isSideways ? 380 : .infinity)
                .padding(.top, isSideways ? 0 : isWide ? 20 : 40)
                steps
                    .frame(maxWidth: isWide ? 440 : 400, alignment: .leading)
                    .padding(.top, isSideways ? 24 : isWide ? 28 : 34)
                    .padding(.horizontal, 28)
                    .padding(.bottom, isSideways ? 24 : 32)
                    // Clear of the close button.
                    .padding(.trailing, isSideways ? 44 : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Room.wall.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("connectionGuideDone")
        }
        .tint(.white)
        .onAppear {
            guard !reduceMotion else { return (reach, hasArrived) = (1, true) }
            withAnimation(.easeInOut(duration: 1.1).delay(0.35)) { reach = 1 } completion: { hasArrived = true }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 22) {
            line("Turn on Screen Sharing.", "On the Mac, open System Settings, General, Sharing.")
            VStack(alignment: .leading, spacing: 22) {
                switch place {
                case .home:
                    line("Join the same Wi-Fi.", "There’s nothing else to install.")
                    line("Pick your Mac.", "PinchDesk finds it for you. Then sign in the way you do on the Mac.")
                    note("Not in the list? Type its local hostname, from the bottom of that Sharing page.")
                case .away:
                    VStack(alignment: .leading, spacing: 0) {
                        line("Install Tailscale on both.", "It’s a private link between your devices. Use the same account on each.")
                        Link(destination: URL(string: "https://tailscale.com/download")!) {
                            Text("Get Tailscale").font(.body.weight(.semibold)).frame(minHeight: 44)
                        }
                        .foregroundStyle(Color(red: 0.36, green: 0.82, blue: 1))
                    }
                    // The link brings its own space to tap in.
                    .padding(.bottom, -12)
                    line("Copy the Mac’s address.", "In Tailscale it starts with 100. Paste it here, then sign in the way you do on the Mac.")
                    note("Already use WireGuard or another VPN? The Mac’s address there works too.")
                }
            }
            .id(place)
            // The old lines are gone before the new ones come, so they never overlap.
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.15).delay(0.1)),
                removal: .opacity.animation(.easeOut(duration: 0.1))
            ))
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.55))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// What to do, then how, in one breath.
    private func line(_ what: LocalizedStringKey, _ how: LocalizedStringKey) -> some View {
        (Text(what).fontWeight(.semibold).foregroundStyle(.white) + Text(verbatim: " ")
            + Text(how).foregroundStyle(.white.opacity(0.6)))
            .font(.body)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The app's icon, played out on a desk: the pointer is on the Mac, and its tail runs
/// back to the phone that moves it.
private struct LinkPicture: View {
    /// How far the light has come from the phone, up to the pointer.
    let reach: CGFloat
    /// The Mac wakes when the light gets there, not before.
    let hasArrived: Bool
    let isAway: Bool

    var body: some View {
        GeometryReader { geometry in
            let middle = geometry.size.width / 2
            let desk = geometry.size.height - 52
            let mac = CGPoint(x: middle + (isAway ? 76 : 42), y: desk)
            let phone = CGPoint(x: middle - (isAway ? 142 : 128), y: desk)
            let width: CGFloat = isAway ? 188 : 236
            let pointer = CGPoint(x: mac.x - width * 0.08, y: desk - width * 0.52)
            let trail = LinkTrail(
                pointer: pointer, phone: CGPoint(x: phone.x, y: desk - 30), drop: isAway ? 36 : 26, reach: reach
            )
            ZStack {
                MacDisplay(preview: nil, light: hasArrived ? .on : .off, width: width, showsMark: false)
                    .position(x: mac.x, y: desk - MacDisplay.height(for: width) / 2)
                // The phone's own edge of the desk: joined to the Mac's at home, apart when away.
                LinearGradient(colors: [.clear, .white.opacity(0.4), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: isAway ? 96 : 170, height: 1)
                    .position(x: phone.x + (isAway ? 0 : 20), y: desk)
                PhoneOnDesk()
                    .position(x: phone.x, y: desk - PhoneOnDesk.size.height / 2)
                trail.fill(LinearGradient(
                    colors: [
                        Color(red: 0.63, green: 0.29, blue: 1), Color(red: 0.36, green: 0.42, blue: 1),
                        Color(red: 0.13, green: 0.76, blue: 1), Color(red: 0.49, green: 0.95, blue: 1)
                    ],
                    startPoint: .leading, endPoint: .trailing
                ))
                .shadow(color: Color(red: 0.2, green: 0.45, blue: 1).opacity(0.7), radius: 9)
                PointerArrow()
                    .fill(.white)
                    // Rounded like the pointer in the icon.
                    .overlay { PointerArrow().stroke(.white, style: StrokeStyle(lineWidth: 6, lineJoin: .round)) }
                    .compositingGroup()
                    .frame(width: 84, height: 84)
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    // The arrow sits up and to the left inside the icon's square.
                    .position(x: pointer.x + 14, y: pointer.y + 13)
                    .opacity(hasArrived ? 1 : 0.35)
                    .animation(.easeOut(duration: 0.3), value: hasArrived)
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color(red: 0.16, green: 0.17, blue: 0.42), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3)))
                    .scaleEffect(isAway ? 1 : 0.4)
                    .opacity(isAway ? 1 : 0)
                    .position(trail.point(at: 0.36))
            }
        }
    }
}

private struct PhoneOnDesk: View {
    static let size = CGSize(width: 54, height: 112)

    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(Color(white: 0.03))
            .overlay {
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(
                            colors: [Color(red: 0.2, green: 0.3, blue: 0.72), Color(red: 0.07, green: 0.09, blue: 0.28)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .frame(height: 29)
                    RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.1))
                }
                .padding(EdgeInsets(top: 10, leading: 4, bottom: 5, trailing: 4))
            }
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.4)))
            .frame(width: Self.size.width, height: Self.size.height)
            .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
    }
}

/// The icon's tail, stretched from the pointer to the phone.
private struct LinkTrail: Shape {
    var pointer: CGPoint
    var phone: CGPoint
    var drop: CGFloat
    var reach: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData>> {
        get { .init(.init(drop, reach), .init(pointer.animatableData, phone.animatableData)) }
        set {
            (drop, reach) = (newValue.first.first, newValue.first.second)
            pointer.animatableData = newValue.second.first
            phone.animatableData = newValue.second.second
        }
    }

    /// From the phone, at 0, to the pointer, at 1.
    func point(at t: CGFloat) -> CGPoint {
        let low = phone.y + 30 + drop
        let bend = CGPoint(x: pointer.x + 62, y: (pointer.y + low) / 2 + 14)
        return t < 0.6
            ? Self.curve(phone, CGPoint(x: phone.x + 20, y: low + 10), CGPoint(x: bend.x, y: low + 12), bend, t / 0.6)
            : Self.curve(bend, CGPoint(x: bend.x, y: bend.y - 34), CGPoint(x: pointer.x + 26, y: pointer.y + 44), pointer, (t - 0.6) / 0.4)
    }

    private static func curve(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        let (w0, w1, w2, w3) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
        return CGPoint(
            x: a.x * w0 + b.x * w1 + c.x * w2 + d.x * w3, y: a.y * w0 + b.y * w1 + c.y * w2 + d.y * w3
        )
    }

    func path(in rect: CGRect) -> Path {
        guard reach > 0.02 else { return Path() }
        let line = (0 ... 80).map { point(at: reach * (1 - CGFloat($0) / 80)) }
        return Ribbon.path(along: line, from: 4 + 15 * reach, to: 2, roundsHead: true)
    }
}

/// Opens the guide from wherever someone may be stuck.
struct ConnectionGuideButton: View {
    let title: LocalizedStringKey
    /// Without it the space stays, and so does a guide that is already open.
    var isOffered = true
    @State private var isShown = false

    var body: some View {
        ZStack {
            if isOffered {
                Button { isShown = true } label: {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("connectionGuideButton")
            }
        }
        .frame(minHeight: 44)
        .sheet(isPresented: $isShown) { ConnectionGuide().preferredColorScheme(.dark) }
    }
}
