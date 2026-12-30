import SwiftUI

/// A dark room with your Mac in it. The display is lit when the Mac answers, and
/// connecting happens on that display before the view moves into it.
struct ComputersView: View {
    @ObservedObject var session: RemoteSessionModel
    @ObservedObject var store: ComputerStore
    @ObservedObject var license: License
    let onUnlock: () -> Void
    @StateObject private var previews: PreviewStore
    @StateObject private var monitor = HostMonitor()
    @AppStorage("selectedComputer") private var lastSelected = ""
    @State private var selection: UUID?
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.38))) private var drag: CGFloat = 0
    @State private var editor: EditorRequest?
    @Environment(\.scenePhase) private var scenePhase

    init(session: RemoteSessionModel, store: ComputerStore, license: License, onUnlock: @escaping () -> Void) {
        self.license = license
        self.onUnlock = onUnlock
        self.session = session
        self.store = store
        _previews = StateObject(wrappedValue: PreviewStore(store.computers))
    }

    private struct EditorRequest: Identifiable {
        let id = UUID()
        let computer: SavedComputer
        let isNew: Bool
    }

    private struct WatchKey: Equatable {
        let computers: [SavedComputer]
        let isActive: Bool
    }

    private var selected: SavedComputer? {
        store.computers.first { $0.id == selection }
            ?? store.computers.first { $0.id.uuidString == lastSelected }
            ?? store.computers.first
    }

    private var isConnecting: Bool { session.isSessionVisible }

    var body: some View {
        GeometryReader { geometry in
            // The keyboard of a sheet on top counts as a safe area, so add it back.
            let insets = geometry.safeAreaInsets
            let isWide = geometry.size.width > geometry.size.height + insets.top + insets.bottom
            ZStack {
                room
                if store.computers.isEmpty {
                    WelcomeView(isWide: isWide, onAdd: add)
                } else if isWide {
                    HStack(spacing: 0) {
                        carousel(
                            width: displayWidth(in: geometry.size, isWide: true), page: geometry.size.width * 0.56
                        )
                        VStack(spacing: 22) {
                            details
                            actions
                        }
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        carousel(width: displayWidth(in: geometry.size, isWide: false), page: geometry.size.width)
                        details
                            .padding(.top, 44)
                            .padding(.horizontal, 24)
                        Spacer(minLength: 0)
                        Spacer(minLength: 0)
                        actions
                            .padding(.horizontal, 24)
                            .padding(.bottom, 12)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if !store.computers.isEmpty { addButton }
            }
        }
        .tint(.white)
        .onAppear {
            selection = selected?.id
        }
        .onReceive(NotificationCenter.default.publisher(for: ScreenPreview.didChange)) { _ in
            previews.load(store.computers)
        }
        .onChange(of: selection) { _, new in
            if let new { lastSelected = new.uuidString }
        }
        .onChange(of: store.computers) { old, new in
            // Turn to a computer that was just added.
            if new.count > old.count { withAnimation(.smooth) { selection = new.last?.id } }
            if !new.contains(where: { $0.id == selection }) { selection = new.first?.id }
        }
        .task(id: WatchKey(computers: store.computers, isActive: scenePhase == .active && !isConnecting)) {
            guard scenePhase == .active, !isConnecting else { return }
            await monitor.watch(store.computers)
        }
        .sensoryFeedback(.error, trigger: failure) { _, new in new != nil }
        .sheet(item: $editor) { request in
            ComputerEditor(
                preview: previews[request.computer.id], computer: request.computer, isNew: request.isNew,
                addedHosts: Set(store.computers.map { $0.host.lowercased() })
            ) { computer, authentication in
                store.save(computer)
                start(computer, authentication)
            } onSave: { computer in
                store.save(computer)
            } onDelete: { computer in
                session.dismissError()
                store.delete(computer)
            }
        }
    }

    // MARK: Room

    /// The wall behind the display, lit by whatever is on its screen.
    private var room: some View {
        ZStack {
            Room.wall
            if let selected {
                GeometryReader { geometry in
                    // Centred behind the display and wider than it.
                    let isWide = geometry.size.width > geometry.size.height
                    let width = isWide ? geometry.size.width * 1.1 : geometry.size.width * 2
                    ScreenGlow(glow: previews[selected.id]?.glow)
                        .frame(width: width, height: width * 0.8)
                        .mask(RadialGradient(
                            stops: [
                                .init(color: .white, location: 0), .init(color: .white.opacity(0.5), location: 0.5),
                                .init(color: .clear, location: 1)
                            ],
                            center: .center, startRadius: 0, endRadius: width * 0.42
                        ))
                        .blur(radius: 40)
                        .position(
                            x: geometry.size.width * (isWide ? 0.3 : 0.5),
                            y: geometry.size.height * (isWide ? 0.45 : 0.31)
                        )
                }
                .opacity(light(of: selected) == .off ? 0.1 : 0.6)
                .id(selected.id)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.7), value: selected?.id)
        .animation(.easeInOut(duration: 0.7), value: selected.map(light))
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func displayWidth(in size: CGSize, isWide: Bool) -> CGFloat {
        isWide
            ? min(size.width * 0.46, size.height * 0.92)
            : min(size.width - 56, size.height * 0.62, 620)
    }

    /// Where each display stands follows from the selected one, so the row can
    /// never rest between two or lose its place when the phone is turned.
    private func carousel(width: CGFloat, page: CGFloat) -> some View {
        let current = store.computers.firstIndex { $0.id == selected?.id } ?? 0
        return ZStack {
            ForEach(Array(store.computers.enumerated()), id: \.element.id) { index, computer in
                let place = CGFloat(index - current) + drag / page
                let turn = min(max(place, -1), 1)
                // Not a button: one would also take a swipe that strays
                // up or down for a press, and connect.
                MacDisplay(preview: previews[computer.id], light: light(of: computer), width: width)
                    .contentShape(Rectangle())
                    .onTapGesture { if !isConnecting { connect(computer) } }
                    .accessibilityElement()
                    .accessibilityLabel("Connect to \(computer.displayName)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { if !isConnecting { connect(computer) } }
                    .accessibilityIdentifier("computer-\(computer.displayName)")
                    .scaleEffect(1 - abs(turn) * 0.18)
                    .rotation3DEffect(.degrees(turn * -28), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                    .opacity(1 - abs(turn) * 0.5)
                    .offset(x: place * page)
            }
        }
        .frame(width: page, height: MacDisplay.height(for: width))
        .contentShape(Rectangle())
        .gesture(turning(from: current, page: page), including: canTurn ? .all : .subviews)
    }

    private var canTurn: Bool { !isConnecting && store.computers.count > 1 }

    private func turning(from current: Int, page: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { value, drag, _ in
                let isPastTheEnd = value.translation.width > 0 ? current == 0 : current == store.computers.count - 1
                drag = value.translation.width * (isPastTheEnd ? 0.25 : 1)
            }
            .onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height),
                      abs(value.predictedEndTranslation.width) > min(page * 0.35, 200) else { return }
                let next = current + (value.translation.width < 0 ? 1 : -1)
                guard store.computers.indices.contains(next) else { return }
                withAnimation(.snappy(duration: 0.38)) { selection = store.computers[next].id }
            }
    }

    // MARK: Words

    @ViewBuilder
    private var details: some View {
        if let selected {
            VStack(spacing: 10) {
                Text(selected.displayName)
                    .font(.system(.largeTitle, design: .default, weight: .semibold))
                    .fontWidth(.expanded)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                status(of: selected)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    // Room for two lines, so nothing moves when the words change.
                    .frame(minHeight: 48, alignment: .top)
                ConnectionGuideButton(title: "How to connect", isOffered: needsHelp)
                if store.computers.count > 1 { pageDots }
            }
            .frame(maxWidth: 460)
            .animation(.smooth, value: selected.id)
        }
    }

    @ViewBuilder
    private func status(of computer: SavedComputer) -> some View {
        if case .connecting(let text) = session.phase, session.computer?.id == computer.id {
            Text(text).contentTransition(.opacity).accessibilityIdentifier("connectingStatus")
        } else if isConnecting {
            Text("Loading the screen…")
        } else if let failure {
            Text(failure).foregroundStyle(.orange).accessibilityIdentifier("connectionError")
        } else {
            switch monitor.state(of: computer) {
            case .checking:
                Text("Looking for it…")
            case .awake(let milliseconds):
                HStack(spacing: 8) {
                    Circle().fill(.green).frame(width: 8, height: 8)
                    Text("Awake").foregroundStyle(.primary)
                    Text("\(milliseconds) ms").monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            case .silent:
                Text("Not answering. It may be asleep or on another network.")
            }
        }
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(store.computers) { computer in
                Capsule()
                    .fill(.white.opacity(computer.id == selected?.id ? 0.9 : 0.25))
                    .frame(width: computer.id == selected?.id ? 20 : 7, height: 7)
            }
        }
        .animation(.snappy, value: selected?.id)
        .accessibilityHidden(true)
    }

    // MARK: Actions

    /// Everything to press sits at the bottom, within reach of a thumb.
    @ViewBuilder
    private var actions: some View {
        if let selected {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    if isConnecting {
                        Button("Cancel") { session.disconnect() }
                            .buttonStyle(QuietButtonStyle())
                            .accessibilityIdentifier("cancelConnectionButton")
                    } else {
                        Button(failure == nil ? "Connect" : "Try again") { connect(selected) }
                            .buttonStyle(ProminentButtonStyle())
                            .accessibilityIdentifier("connectToSelectedButton")
                        Button { edit(selected) } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.title3)
                                .frame(width: 54, height: 54)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit \(selected.displayName)")
                        .accessibilityIdentifier("editComputerButton")
                    }
                }
                .frame(maxWidth: 420)
                .animation(.snappy, value: isConnecting)
                if license.isMetered { freeTimeButton }
            }
        }
    }

    private var freeTimeButton: some View {
        Button(action: onUnlock) {
            HStack(spacing: 6) {
                Text(license.isOver ? "No free time left today" : "\(license.minutesLeft) min free today")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("Unlock").fontWeight(.semibold)
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isConnecting ? 0 : 1)
        .disabled(isConnecting)
        .accessibilityIdentifier("freeTimeButton")
    }

    private var addButton: some View {
        Button(action: add) {
            Image(systemName: "plus")
                .font(.title3.weight(.medium))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.top, 6)
        .opacity(isConnecting ? 0 : 1)
        .accessibilityLabel("Add computer")
        .accessibilityIdentifier("addComputerButton")
    }

    /// Why the last try failed, while its computer is the one on show.
    private var failure: String? {
        guard case .failed(let message) = session.phase, session.computer?.id == selected?.id else { return nil }
        return message
    }

    /// The selected computer can't be reached, so offer the guide.
    private var needsHelp: Bool {
        guard !isConnecting, let selected else { return false }
        return failure != nil || monitor.state(of: selected) == .silent
    }

    private func light(of computer: SavedComputer) -> MacDisplay.Light {
        if isConnecting { return session.computer?.id == computer.id ? .connecting : .off }
        switch monitor.state(of: computer) {
        case .awake: return .on
        case .checking: return .dim
        case .silent: return .off
        }
    }

    private func add() { editor = EditorRequest(computer: SavedComputer(), isNew: true) }

    private func edit(_ computer: SavedComputer) {
        editor = EditorRequest(computer: computer, isNew: false)
    }

    private func start(_ computer: SavedComputer, _ authentication: RFBAuthentication) {
        license.refreshDay()
        guard !license.isBlocked else {
            // The editor has to be gone before another sheet can come up.
            Task {
                if editor != nil { try? await Task.sleep(for: .seconds(0.7)) }
                onUnlock()
            }
            return
        }
        session.connect(to: computer, authentication: authentication)
    }

    private func connect(_ computer: SavedComputer) {
        if let authentication = computer.savedAuthentication {
            start(computer, authentication)
        } else {
            edit(computer)
        }
    }
}


/// The first launch: the app's pointer arrives and draws its tail.
private struct WelcomeView: View {
    let isWide: Bool
    let onAdd: () -> Void
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            PointerMark(progress: progress)
                .frame(maxWidth: 230, maxHeight: isWide ? 230 : .infinity)
                .background {
                    Circle().fill(Color(red: 0.2, green: 0.32, blue: 0.9)).blur(radius: 90).opacity(0.4)
                }
            VStack(spacing: 14) {
                Text("Your Mac,\nwithin reach")
                    .font(.system(.largeTitle, weight: .semibold))
                    .fontWidth(.expanded)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("On the Mac, open System Settings, then General, then Sharing, and turn on Screen Sharing.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Add your Mac", action: onAdd)
                    .buttonStyle(ProminentButtonStyle())
                    .accessibilityIdentifier("addComputerButton")
                    .padding(.top, 26)
                ConnectionGuideButton(title: "How to connect")
            }
            .frame(maxWidth: 420)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard !reduceMotion else { return progress = 1 }
            withAnimation(.easeOut(duration: 1.1).delay(0.25)) { progress = 1 }
        }
    }
}
