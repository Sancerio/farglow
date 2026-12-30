import SwiftUI

/// Adds or edits a computer. Only the address and the sign-in are asked for; the
/// rest waits under More options.
struct ComputerEditor: View {
    let preview: PreviewStore.Preview?
    @State var computer: SavedComputer
    let isNew: Bool
    /// Addresses that are already in the list.
    let addedHosts: Set<String>
    let onConnect: (SavedComputer, RFBAuthentication) -> Void
    let onSave: (SavedComputer) -> Void
    let onDelete: (SavedComputer) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @StateObject private var nearby = NearbyMacs()
    @AppStorage("rememberPassword") private var rememberPassword = true
    @State private var password = ""
    @State private var portText = ""
    @State private var saveError: String?
    @State private var showsOptions = false
    @State private var confirmsDelete = false
    @State private var isAnswering: Bool?
    @State private var settling: Task<Void, Never>?
    @FocusState private var focus: Field?

    private enum Field { case host, name, username, password, port }

    private var cleaned: SavedComputer? {
        var result = computer
        result.host = computer.host.trimmingCharacters(in: .whitespacesAndNewlines)
        result.name = computer.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.username = computer.signIn == .macAccount
            ? computer.username.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        guard !result.host.isEmpty, let port = UInt16(portText), port > 0 else { return nil }
        if result.signIn == .macAccount, result.username.isEmpty { return nil }
        result.port = port
        return result
    }

    private var hasPassword: Bool { !password.isEmpty }

    /// Changes whenever the address does, which starts a new check.
    private var typedAddress: String {
        "\(computer.host.trimmingCharacters(in: .whitespacesAndNewlines)):\(portText)"
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 14) {
                        if height != .compact {
                            MacDisplay(preview: preview, light: isAnswering == true ? .on : .off, width: 132)
                                .padding(.bottom, 14)
                                .accessibilityHidden(true)
                        }
                        if isNew { nearbyGroup }
                        addressGroup
                        signInGroup.id("signIn")
                        options
                        if let saveError {
                            Label(saveError, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                        }
                        if height == .compact { connectButton }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                // Below a list of Macs the keyboard, or the hint under the address, would
                // hide the password while the user name is typed.
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    showSignIn(scroll)
                }
                .onChange(of: focus) { showSignIn(scroll) }
                .onChange(of: isAnswering) { showSignIn(scroll) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .background(Color(red: 0.045, green: 0.05, blue: 0.085))
            // Stays above the keyboard, so connecting never needs a scroll first.
            // Sideways there is no room for that next to the fields.
            .safeAreaInset(edge: .bottom) {
                if height != .compact {
                    connectButton
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Color(red: 0.045, green: 0.05, blue: 0.085))
                }
            }
            .navigationTitle(isNew ? "Add your Mac" : computer.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(cleaned == nil)
                        .accessibilityIdentifier("saveButton")
                }
            }
        }
        .tint(.white)
        .onAppear {
            portText = String(computer.port)
            loadPassword()
            showsOptions = !isNew && computer.port != 5900
            // A new computer starts with the ones found nearby, which the keyboard would hide.
            if !isNew, password.isEmpty { focus = .password }
        }
        // Also starts again after a visit to Settings.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if isNew, phase == .active { nearby.start() }
        }
        .onDisappear { nearby.stop() }
        .onChange(of: computer.signIn) { loadPassword() }
        // Tells a wrong address from a wrong password before connecting.
        .task(id: typedAddress) {
            isAnswering = nil
            let host = computer.host.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, let port = UInt16(portText) else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let time = await HostMonitor.measure(host: host, port: port)
            if !Task.isCancelled { isAnswering = time != nil }
        }
    }

    private func showSignIn(_ scroll: ScrollViewProxy) {
        guard focus == .username || focus == .password, height != .compact else { return }
        settling?.cancel()
        settling = Task {
            // Again once the keyboard has its room: iOS 18 may still measure without it.
            for pause in [0, 400] {
                try? await Task.sleep(for: .milliseconds(pause))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 0.3)) { scroll.scrollTo("signIn", anchor: .bottom) }
            }
        }
    }

    private var connectButton: some View {
        Button("Connect", action: connect)
            .buttonStyle(ProminentButtonStyle())
            .disabled(cleaned == nil || !hasPassword)
            .accessibilityIdentifier("connectButton")
            .frame(maxWidth: 480)
    }

    // MARK: Nearby

    /// Always at least one row high, so the fields below stay put while it looks.
    private var nearbyGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On your Wi-Fi")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            FieldGroup {
                if nearby.macs.isEmpty {
                    switch nearby.search {
                    case .looking:
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Looking for Macs…")
                        }
                        .nearbyRow()
                    case .quiet:
                        Text("No Macs found").nearbyRow()
                    case .blocked:
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            (Text("To find Macs nearby, allow Local Network in ") + Text("Settings").bold().foregroundStyle(.white))
                                .nearbyRow()
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    ForEach(nearby.macs) { mac in
                        if mac != nearby.macs.first { Divider().overlay(.white.opacity(0.08)) }
                        nearbyRow(mac)
                    }
                }
            }
        }
        .animation(.snappy, value: nearby.macs)
        .animation(.snappy, value: nearby.search)
    }

    private func nearbyRow(_ mac: NearbyMacs.Mac) -> some View {
        let isAdded = addedHosts.contains(mac.host.lowercased())
        let isPicked = computer.host == mac.host
        return Button { pick(mac) } label: {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
                Text(mac.name).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 0)
                if isAdded {
                    Text("Added").foregroundStyle(.secondary)
                } else if isPicked {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            }
            .frame(minHeight: 24)
            // Fills the space between the lines, so the whole row can be tapped.
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .padding(.vertical, -12)
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("nearby-\(mac.name)")
    }

    private func pick(_ mac: NearbyMacs.Mac) {
        // Keep a name someone typed, but not the one of a Mac picked before.
        if computer.name.isEmpty || nearby.macs.contains(where: { $0.name == computer.name }) { computer.name = mac.name }
        computer.host = mac.host
        portText = String(mac.port)
        focus = computer.signIn == .macAccount ? .username : .password
    }

    private var addressGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldGroup {
                HStack(spacing: 10) {
                    TextField("Address", text: $computer.host, prompt: Text("My-Mac.local or 100.x.x.x"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .focused($focus, equals: .host)
                        .submitLabel(.next)
                        .onSubmit { focus = computer.signIn == .macAccount ? .username : .password }
                        .accessibilityIdentifier("hostField")
                    if computer.host.isEmpty {
                        PasteButton(payloadType: String.self) { strings in
                            guard let text = strings.first else { return }
                            Task { @MainActor in
                                computer.host = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                focus = computer.signIn == .macAccount ? .username : .password
                            }
                        }
                        .labelStyle(.titleOnly)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .tint(Color(white: 0.25))
                    } else if isAnswering == true {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("This computer is answering")
                    }
                }
            }
            if isAnswering == false {
                Text("Nothing answers here yet. Check the address, that the Mac is awake with Screen Sharing on, and that both are on the same Wi-Fi or VPN.")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("addressHint")
            }
            // A Mac from the list brought its own address, and the keyboard needs the room.
            if !nearby.macs.contains(where: { $0.host == computer.host }) {
                ConnectionGuideButton(title: "Where do I find the address?", isOffered: isAnswering != true)
                    .padding(.horizontal, 16)
            }
        }
        .animation(.snappy, value: isAnswering)
    }

    private var signInGroup: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldGroup {
                if computer.signIn == .macAccount {
                    TextField("Mac username", text: $computer.username)
                        .textContentType(.username)
                        .focused($focus, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .accessibilityIdentifier("usernameField")
                    Divider().overlay(.white.opacity(0.08))
                }
                SecureField(
                    computer.signIn == .macAccount ? "Mac password" : "VNC password",
                    text: $password
                )
                .textContentType(.password)
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit(connect)
                .accessibilityIdentifier("passwordField")
            }
            Text(computer.signIn == .macAccount
                 ? "The name and password you log in to the Mac with."
                 : "VNC passwords use only the first 8 characters and can’t unlock a locked Mac.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
    }

    private var options: some View {
        VStack(spacing: 14) {
            Button {
                withAnimation(.snappy) { showsOptions.toggle() }
            } label: {
                HStack {
                    Text("More options")
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(showsOptions ? 180 : 0))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("moreOptionsButton")

            if showsOptions {
                Picker("Sign in with", selection: $computer.signIn) {
                    ForEach(SavedComputer.SignIn.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("authenticationPicker")
                FieldGroup {
                    TextField("Name (optional)", text: $computer.name)
                        .textInputAutocapitalization(.words)
                        .focused($focus, equals: .name)
                        .accessibilityIdentifier("nameField")
                    Divider().overlay(.white.opacity(0.08))
                    LabeledContent("Port") {
                        TextField("5900", text: $portText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .focused($focus, equals: .port)
                            .accessibilityIdentifier("portField")
                    }
                    Divider().overlay(.white.opacity(0.08))
                    Toggle("Remember password", isOn: $rememberPassword).tint(.green)
                }
                if !isNew {
                    Button("Delete this computer", role: .destructive) { confirmsDelete = true }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .confirmationDialog(
                            "Delete \(computer.displayName)?", isPresented: $confirmsDelete, titleVisibility: .visible
                        ) {
                            Button("Delete", role: .destructive) {
                                dismiss()
                                onDelete(computer)
                            }
                        } message: {
                            Text("Its saved password and picture are removed from this device.")
                        }
                }
            }
        }
    }

    private func loadPassword() {
        switch computer.savedAuthentication {
        case .macAccount(_, let saved), .vncPassword(let saved): password = saved
        case nil: password = ""
        }
    }

    private func connect() {
        guard let computer = cleaned, !password.isEmpty, storePassword(for: computer) else { return }
        dismiss()
        onConnect(computer, computer.signIn == .macAccount
            ? .macAccount(username: computer.username, password: password)
            : .vncPassword(password))
    }

    private func save() {
        guard let computer = cleaned, storePassword(for: computer) else { return }
        onSave(computer)
        dismiss()
    }

    private func storePassword(for computer: SavedComputer) -> Bool {
        do {
            switch computer.signIn {
            case .macAccount:
                if rememberPassword, !password.isEmpty {
                    try KeychainStore.save(
                        macCredentials: MacCredentials(username: computer.username, password: password),
                        for: computer.endpoint
                    )
                } else {
                    KeychainStore.deleteMacCredentials(for: computer.endpoint)
                }
            case .vncPassword:
                if rememberPassword, !password.isEmpty {
                    try KeychainStore.save(password: password, for: computer.endpoint)
                } else {
                    KeychainStore.deletePassword(for: computer.endpoint)
                }
            }
            return true
        } catch {
            saveError = "The password couldn’t be saved. Turn off Remember password to continue."
            return false
        }
    }
}

private extension View {
    /// What the search says while there is no Mac to show.
    func nearbyRow() -> some View {
        foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityIdentifier("nearbyStatus")
    }
}

/// Fields that belong together, on one rounded surface.
private struct FieldGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 15) { content }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 18))
    }
}

/// The one main action on a screen.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.white, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.25)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

/// A quieter action beside or below the main one.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(.white.opacity(configuration.isPressed ? 0.2 : 0.12), in: Capsule())
            .contentShape(Capsule())
    }
}
