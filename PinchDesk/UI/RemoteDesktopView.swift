import SwiftUI

enum KeyboardStyle: String {
    case apple
    /// PinchDesk's own keys, with the trackpad to their right.
    case besideTrackpad
}

struct RemoteDesktopView: View {
    @ObservedObject var session: RemoteSessionModel
    @StateObject private var canvas = CanvasController()
    @AppStorage("pointerMode") private var pointerMode = PointerMode.trackpad
    @AppStorage("showsTrackpadPanel") private var showsTrackpadPanel = true
    @AppStorage("reverseScrolling") private var reverseScrolling = false
    @AppStorage("smoothScrolling") private var smoothScrolling = true
    @AppStorage("scrollSpeed") private var scrollSpeed = ScrollSpeed.normal
    @AppStorage("hasSeenLaptopGuide") private var hasSeenGuide = false
    @AppStorage("keyboardStyle") private var keyboardStyle = KeyboardStyle.apple
    @State private var keyboardActive = false
    /// A phone held upright is too narrow for keys and a trackpad side by side.
    @State private var isWideEnough = false
    @State private var showsGuide = false
    @State private var controlsCollapsed = false

    var body: some View {
        GeometryReader { geometry in
            // The keyboard counts as a safe area. On an upright iPad it leaves a space
            // that is wider than it is tall, which is not the same as turning it.
            let insets = geometry.safeAreaInsets
            let isLandscape = geometry.size.width > geometry.size.height + insets.top + insets.bottom
            // Upright, the phone works like a laptop: the screen above, the trackpad
            // below, and the keyboard under both. Sideways, the screen gets it all.
            let isWide = isLandscape || geometry.size.width >= 700
            let isBeside = keyboardActive && keyboardStyle == .besideTrackpad && isWide
            let isLaptop = isBeside || showsTrackpadPanel && !isLandscape
            let hasPanel = isLaptop && !keyboardActive
            VStack(spacing: 0) {
                screen(isLandscape: isLandscape, isLaptop: isLaptop)
                    .overlay(alignment: .trailing) {
                        if session.hasFrame, isLandscape, isBeside { typingSideDock }
                    }
                if session.hasFrame, isBeside {
                    if !isLandscape { typingDock }
                    keysAndTrackpad(in: geometry.size)
                } else if session.hasFrame, !isLandscape {
                    if !keyboardActive { dock(hasPanel: hasPanel) }
                    if isLaptop {
                        TrackpadPanel(controller: canvas, light: session.light, showsButtons: !keyboardActive)
                            .frame(height: keyboardActive
                                ? typingPanelHeight(in: geometry.size)
                                : min(geometry.size.height * 0.42, 400))
                            .transition(.move(edge: .bottom))
                    }
                }
            }
            .onChange(of: isWide, initial: true) { isWideEnough = isWide }
            .background {
                LiveRoom(light: session.light, center: UnitPoint(
                    x: 0.5, y: isLandscape ? 0.5 : hasPanel ? 0.25 : keyboardActive ? 0.3 : 0.45
                ))
            }
            .overlay(alignment: .trailing) {
                if session.hasFrame, isLandscape, !keyboardActive { sideDock }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .background {
            // UIKit will not promote an off-screen field to first responder on a
            // physical iPhone, so keep it in the hierarchy but invisible.
            KeyboardCaptureView(
                session: session, isActive: keyboardActive,
                showsKeys: !(keyboardStyle == .besideTrackpad && isWideEnough)
            ) { keyboardActive = false }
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
        .onChange(of: session.phase) { _, phase in
            guard phase == .paused else { return }
            keyboardActive = false
            showsGuide = false
        }
        .sheet(isPresented: $showsGuide, onDismiss: { hasSeenGuide = true }) {
            GestureGuide()
        }
    }

    /// With the keyboard up, the picture keeps the width of the phone and the
    /// trackpad takes what is left.
    private func typingPanelHeight(in size: CGSize) -> CGFloat {
        let remote = session.remoteSize
        let picture = remote.width > 0 ? size.width * remote.height / remote.width : size.height / 2
        return min(max(size.height - picture - 8, 112), max(size.height * 0.5, 112))
    }

    private func keysAndTrackpad(in size: CGSize) -> some View {
        let isCompact = size.height < 500
        return HStack(spacing: 0) {
            MacKeyboard(session: session, isCompact: isCompact)
                .padding(.leading, isCompact ? 0 : 10)
                .padding(.bottom, 6)
                .frame(width: size.width * 0.6)
            TrackpadPanel(controller: canvas, light: session.light, buttonHeight: isCompact ? 42 : 56)
        }
        .padding(.top, 6)
        .frame(height: isCompact ? 180 : min(size.height * 0.36, 330))
        .transition(.move(edge: .bottom))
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
            .ignoresSafeArea(.container, edges: isLandscape ? .all : isLaptop && keyboardActive ? .horizontal : [.top, .horizontal])
            .overlay(alignment: .top) {
                if session.phase == .reconnecting { reconnectingBanner }
            }
            .animation(.snappy, value: session.phase)
        }
    }

    private var reconnectingBanner: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small).tint(.white)
            Text("Reconnecting…").font(.subheadline.weight(.medium))
            Button("Close") { close() }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityIdentifier("reconnectingBanner")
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
        .frame(height: 50)
        .background(.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.07)))
        .frame(maxWidth: 480)
        .padding(.horizontal, 12)
        .padding(.bottom, hasPanel ? 10 : 6)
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

    private var typingDock: some View {
        HStack(spacing: 0) {
            hideKeyboardButton
            zoomButton
            menus
        }
        .controlStyle()
        .frame(height: 50)
        .background(.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.07)))
        .frame(maxWidth: 380)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
    }

    private var typingSideDock: some View {
        VStack(spacing: 0) {
            hideKeyboardButton
            zoomButton
            menus
        }
        .controlStyle()
        .frame(width: 48, height: 180)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
        .padding(.trailing, 6)
    }

    private var hideKeyboardButton: some View {
        control("Hide keyboard", systemImage: "keyboard.chevron.compact.down") { keyboardActive = false }
            .accessibilityIdentifier("hideKeyboardButton")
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
            .font(.system(size: 19, weight: .regular))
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
            // Folded away, so Disconnect stays on screen with the phone sideways.
            Menu("Picture", systemImage: "photo") {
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
            .accessibilityIdentifier("pictureMenu")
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
            Menu("Keyboard", systemImage: "keyboard") {
                Picker("Keyboard", selection: $keyboardStyle) {
                    Label("Apple’s keyboard", systemImage: "keyboard").tag(KeyboardStyle.apple)
                    // An upright phone keeps Apple's keyboard, so say when this one shows.
                    Label(
                        UIDevice.current.userInterfaceIdiom == .phone ? "Next to the trackpad, sideways" : "Next to the trackpad",
                        systemImage: "rectangle.split.2x1"
                    )
                    .tag(KeyboardStyle.besideTrackpad)
                }
            }
            .accessibilityIdentifier("keyboardMenu")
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
