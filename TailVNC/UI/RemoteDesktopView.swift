import SwiftUI

struct RemoteDesktopView: View {
    @ObservedObject var session: RemoteSessionModel
    @StateObject private var canvas = CanvasController()
    @AppStorage("pointerMode") private var pointerMode = PointerMode.trackpad
    @AppStorage("showsTrackpadPanel") private var showsTrackpadPanel = true
    @AppStorage("reverseScrolling") private var reverseScrolling = false
    @AppStorage("smoothScrolling") private var smoothScrolling = true
    @AppStorage("scrollSpeed") private var scrollSpeed = ScrollSpeed.normal
    @AppStorage("hasSeenLaptopGuide") private var hasSeenGuide = false
    @State private var keyboardActive = false
    @State private var showsGuide = false
    @State private var controlsCollapsed = false

    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height
            // Upright, the phone works like a laptop: the screen above, and the
            // trackpad or the keyboard below. Sideways, the screen gets it all.
            let isLaptop = showsTrackpadPanel && !isLandscape
            let hasPanel = isLaptop && !keyboardActive
            VStack(spacing: 0) {
                screen(isLandscape: isLandscape, isLaptop: isLaptop)
                if session.hasFrame, !isLandscape, !keyboardActive {
                    dock(hasPanel: hasPanel)
                    if hasPanel {
                        TrackpadPanel(controller: canvas)
                            .frame(height: min(geometry.size.height * 0.42, 400))
                            .transition(.move(edge: .bottom))
                    }
                }
            }
            .overlay(alignment: .trailing) {
                if session.hasFrame, isLandscape, !keyboardActive { sideDock }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .background {
            // UIKit will not promote an off-screen field to first responder on a
            // physical iPhone, so keep it in the hierarchy but invisible.
            KeyboardCaptureView(session: session, isActive: keyboardActive) { keyboardActive = false }
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .persistentSystemOverlays(.hidden)
        // A slide that starts at an edge belongs to the Mac first.
        .defersSystemGestures(on: .all)
        .statusBarHidden()
        .onChange(of: session.hasFrame, initial: true) { _, hasFrame in
            if hasFrame, !hasSeenGuide { showsGuide = true }
        }
        .sheet(isPresented: $showsGuide, onDismiss: { hasSeenGuide = true }) {
            GestureGuide()
        }
    }

    @ViewBuilder
    private func screen(isLandscape: Bool, isLaptop: Bool) -> some View {
        if session.hasFrame {
            RemoteCanvas(
                session: session,
                controller: canvas,
                settings: InputSettings(
                    // With a trackpad below, the picture itself can be touched.
                    pointerMode: isLaptop ? .touch : pointerMode,
                    isLaptop: isLaptop,
                    reverseScrolling: reverseScrolling,
                    smoothScrolling: smoothScrolling,
                    scrollSpeed: scrollSpeed
                )
            )
            .ignoresSafeArea(.container, edges: isLandscape ? .all : [.top, .horizontal])
            .overlay(alignment: .top) {
                if session.phase == .reconnecting { reconnectingBanner }
            }
            .animation(.snappy, value: session.phase)
        } else {
            connectingView
        }
    }

    private var reconnectingBanner: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Reconnecting…").font(.subheadline.weight(.semibold))
            Button("Close") { close() }
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .background(.regularMaterial, in: Capsule())
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityIdentifier("reconnectingBanner")
    }

    private var connectingView: some View {
        VStack(spacing: 18) {
            ProgressView()
                .controlSize(.large)
                .tint(.cyan)
            Text(session.computer?.displayName ?? "")
                .font(.title3.weight(.semibold))
            Text(connectingText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Cancel", role: .cancel) { close() }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("cancelConnectionButton")
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var connectingText: String {
        switch session.phase {
        case .connecting(let text): return text
        case .reconnecting: return "Reconnecting…"
        default: return "Loading the screen…"
        }
    }

    // MARK: Controls

    /// The row between the screen and the trackpad.
    private func dock(hasPanel: Bool) -> some View {
        HStack(spacing: 0) {
            keyboardButton
            control(
                hasPanel ? "Hide trackpad" : "Show trackpad",
                systemImage: hasPanel ? "rectangle.bottomhalf.inset.filled" : "rectangle.bottomhalf.filled"
            ) {
                withAnimation(.snappy) { showsTrackpadPanel.toggle() }
            }
            .accessibilityIdentifier("trackpadPanelButton")
            if !hasPanel { pointerModeButton }
            zoomButton
            menus
        }
        .controlStyle()
        .frame(maxWidth: 480)
        .frame(height: 52)
        .frame(maxWidth: .infinity)
    }

    /// Floats over the picture sideways, and folds away to a single button.
    private var sideDock: some View {
        VStack(spacing: 0) {
            if !controlsCollapsed {
                keyboardButton
                pointerModeButton
                zoomButton
                menus
            }
            control(
                controlsCollapsed ? "Show controls" : "Hide controls",
                systemImage: controlsCollapsed ? "chevron.left" : "chevron.right"
            ) {
                withAnimation(.snappy) { controlsCollapsed.toggle() }
            }
            .accessibilityIdentifier("collapseControlsButton")
        }
        .controlStyle()
        .frame(width: 48, height: controlsCollapsed ? 48 : 288)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
        .opacity(controlsCollapsed ? 0.6 : 1)
        .padding(.trailing, 6)
    }

    private var keyboardButton: some View {
        control("Keyboard", systemImage: "keyboard") { keyboardActive = true }
            .accessibilityIdentifier("keyboardToggleButton")
    }

    private var pointerModeButton: some View {
        control(
            pointerMode == .trackpad ? "Trackpad mode" : "Touch mode",
            systemImage: pointerMode == .trackpad ? "cursorarrow" : "hand.point.up.left"
        ) {
            pointerMode = pointerMode == .trackpad ? .touch : .trackpad
        }
        .accessibilityHint("Switches between trackpad and touch")
        .accessibilityIdentifier("pointerModeButton")
    }

    private var zoomButton: some View {
        control(
            canvas.isZoomed ? "Fit screen" : "Zoom in",
            systemImage: canvas.isZoomed ? "arrow.down.right.and.arrow.up.left" : "plus.magnifyingglass"
        ) {
            canvas.toggleZoom()
        }
        .accessibilityIdentifier("zoomButton")
    }

    @ViewBuilder
    private var menus: some View {
        Menu { shortcuts } label: { controlLabel("command") }
            .accessibilityLabel("Shortcuts")
            .accessibilityIdentifier("shortcutsMenu")
        Menu { moreMenu } label: { controlLabel("ellipsis") }
            .accessibilityLabel("More")
            .accessibilityIdentifier("moreMenu")
    }

    private func control(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { controlLabel(systemImage) }
            .accessibilityLabel(title)
    }

    private func controlLabel(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 20, weight: .medium))
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var shortcuts: some View {
        Section {
            shortcut("Spotlight", "magnifyingglass", [.command], RemoteKey.character(" "))
            shortcut("Mission Control", "rectangle.3.group", [.control], RemoteKey.up)
            shortcut("Switch app", "square.on.square", [.command], RemoteKey.tab)
        }
        Section {
            shortcut("Copy", "doc.on.doc", [.command], RemoteKey.character("c"))
            shortcut("Paste", "doc.on.clipboard", [.command], RemoteKey.character("v"))
            shortcut("Undo", "arrow.uturn.backward", [.command], RemoteKey.character("z"))
            shortcut("Select all", "checklist", [.command], RemoteKey.character("a"))
            Button {
                if let text = UIPasteboard.general.string { session.sendText(text) }
            } label: {
                Label("Type iPhone clipboard", systemImage: "iphone.and.arrow.forward")
            }
        }
        Section {
            shortcut("Close window", "xmark.square", [.command], RemoteKey.character("w"))
            shortcut("Lock screen", "lock", [.control, .command], RemoteKey.character("q"))
        }
    }

    private func shortcut(
        _ title: String,
        _ systemImage: String,
        _ modifiers: [RemoteModifier],
        _ key: UInt32
    ) -> some View {
        Button { session.sendShortcut(modifiers, key: key) } label: {
            Label(title, systemImage: systemImage)
        }
    }

    @ViewBuilder
    private var moreMenu: some View {
        Section {
            Picker("Picture", selection: Binding(
                get: { session.performanceMode },
                set: { session.setPerformanceMode($0) }
            )) {
                ForEach(RFBPerformanceMode.allCases) { mode in
                    Label {
                        Text(mode.title)
                        Text(mode.detail)
                    } icon: {
                        Image(systemName: mode.systemImage)
                    }
                    .tag(mode)
                }
            }
        }
        Section {
            Menu("Scrolling", systemImage: "arrow.up.and.down") {
                Picker("Speed", selection: $scrollSpeed) {
                    ForEach(ScrollSpeed.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Reverse direction", isOn: $reverseScrolling)
                Toggle(isOn: $smoothScrolling) {
                    Text("Mac trackpad scrolling")
                    Text("Turn off if scrolling does nothing")
                }
            }
            .accessibilityIdentifier("scrollingMenu")
            Button("Refresh screen", systemImage: "arrow.clockwise") { session.refreshScreen() }
            Button("Gestures", systemImage: "hand.draw") { showsGuide = true }
        }
        Section {
            Button("Disconnect", systemImage: "xmark.circle", role: .destructive) { close() }
                .accessibilityIdentifier("disconnectButton")
        }
    }

    private func close() {
        keyboardActive = false
        session.disconnect()
    }
}

private extension View {
    func controlStyle() -> some View {
        menuOrder(.fixed).buttonStyle(.plain).foregroundStyle(.white)
    }
}

private struct GestureGuide: View {
    @Environment(\.dismiss) private var dismiss

    private typealias Row = (symbol: String, gesture: String, result: String)
    private let trackpad: [Row] = [
        ("cursorarrow.motionlines", "Slide one finger", "Move the pointer"),
        ("cursorarrow.click", "Tap", "Click"),
        ("arrow.up.and.down", "Slide on the right edge", "Scroll with one thumb")
    ]
    private let picture: [Row] = [
        ("hand.tap", "Tap", "Click there"),
        ("hand.draw", "Slide one finger", "Scroll, or move around when zoomed in")
    ]
    private let everywhere: [Row] = [
        ("arrow.up.and.down", "Slide two fingers", "Scroll"),
        ("hand.tap", "Tap with two fingers", "Right-click"),
        ("hand.draw", "Hold, then move", "Drag or select"),
        ("arrow.up.left.and.arrow.down.right", "Pinch", "Zoom"),
        ("rectangle.3.group", "Swipe three fingers up", "Mission Control"),
        ("arrow.left.and.right", "Swipe three fingers sideways", "Switch desktops")
    ]

    var body: some View {
        NavigationStack {
            List {
                section("On the trackpad", trackpad)
                section("On the picture", picture)
                section("On both", everywhere)
                Section {} footer: {
                    Text("Turn the phone sideways for a full-size picture. There, the pointer button chooses whether the picture acts as a trackpad or is touched directly.")
                }
            }
            .navigationTitle("Gestures")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("gestureGuideDone")
                }
            }
        }
        .tint(.cyan)
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, _ rows: [Row]) -> some View {
        Section(title) {
            ForEach(rows, id: \.gesture) { row in
                LabeledContent {
                    Text(row.result).multilineTextAlignment(.trailing)
                } label: {
                    Label(row.gesture, systemImage: row.symbol)
                }
            }
        }
    }
}
