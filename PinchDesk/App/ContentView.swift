import SwiftUI

struct ContentView: View {
    @StateObject private var session: RemoteSessionModel
    @StateObject private var store = ComputerStore()
    @StateObject private var license = License()
    @State private var showsUnlock = false
    @State private var showsTimeNote = false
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
                ComputersView(session: session, store: store, license: license) { showsUnlock = true }
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity,
                        removal: .scale(scale: 1.35, anchor: UnitPoint(x: 0.5, y: 0.3)).combined(with: .opacity)
                    ))
            }
            if session.phase == .paused {
                UnlockView(license: license, isPaused: true, onContinue: {}) {
                    session.disconnect()
                }
                .background {
                    Rectangle().fill(.ultraThinMaterial)
                        .overlay(Color.black.opacity(0.45))
                        .ignoresSafeArea()
                }
                .transition(.opacity)
                .zIndex(2)
            }
        }
        .overlay(alignment: .top) {
            if showsTimeNote, isCounting { timeNote }
        }
        .animation(.smooth, value: session.phase == .paused)
        .animation(.snappy, value: showsTimeNote)
        .sheet(isPresented: $showsUnlock) {
            UnlockView(license: license, isPaused: false) {
                showsUnlock = false
            } onClose: {
                showsUnlock = false
            }
            .presentationBackground(Color(red: 0.045, green: 0.05, blue: 0.085))
            .presentationDragIndicator(.visible)
        }
        .task(id: isCounting) {
            if isCounting { await license.countTime() }
        }
        .onChange(of: license.isBlocked && session.phase == .connected) { _, mustStop in
            if mustStop { session.pause() }
        }
        .onChange(of: license.isBlocked) { _, isBlocked in
            // More time, a purchase, or a new day.
            if !isBlocked, session.phase == .paused { session.reconnect() }
        }
        .task(id: isCounting ? license.minutesLeft : nil) {
            // Said twice, and out of the way again.
            guard isCounting, [5, 1].contains(license.minutesLeft) else { return showsTimeNote = false }
            showsTimeNote = true
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { showsTimeNote = false }
        }
        .background(Color.black.ignoresSafeArea())
        .animation(.smooth(duration: 0.55), value: session.hasFrame)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: session.enterBackground()
            case .active:
                license.refreshDay()
                session.enterForeground()
            default: break
            }
        }
    }

    private var isCounting: Bool {
        license.isMetered && session.phase == .connected && scenePhase == .active && !showsUnlock
    }

    private var timeNote: some View {
        Button { showsUnlock = true } label: {
            HStack(spacing: 10) {
                Text(license.minutesLeft == 1 ? "1 free minute left today" : "\(license.minutesLeft) free minutes left today")
                Text("Unlock").fontWeight(.semibold)
            }
            .font(.subheadline)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityIdentifier("timeNote")
    }
}
