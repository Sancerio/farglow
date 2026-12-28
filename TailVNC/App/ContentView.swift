import SwiftUI

struct ContentView: View {
    @StateObject private var session: RemoteSessionModel
    @StateObject private var store = ComputerStore()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let session = RemoteSessionModel()
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-remote") {
            session.prepareUITestSession()
        }
#endif
        _session = StateObject(wrappedValue: session)
    }

    var body: some View {
        ZStack {
            if session.isSessionVisible, session.hasFrame {
                RemoteDesktopView(session: session)
                    .transition(.opacity)
                    .zIndex(1)
            } else {
                // Leaning in to the display, which sits above the middle.
                ComputersView(session: session, store: store)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity,
                        removal: .scale(scale: 1.35, anchor: UnitPoint(x: 0.5, y: 0.3)).combined(with: .opacity)
                    ))
            }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.smooth(duration: 0.55), value: session.hasFrame)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: session.enterBackground()
            case .active: session.enterForeground()
            default: break
            }
        }
    }
}
