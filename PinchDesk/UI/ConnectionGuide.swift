import SwiftUI

/// What has to be in place before the first connection, at home and away.
struct ConnectionGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    step("On your Mac", systemImage: "desktopcomputer") {
                        Text("Open System Settings, then General, then Sharing, and turn on Screen Sharing.")
                        Text("Keep the Mac awake. A sleeping Mac may not answer.")
                    }
                    step("At home", systemImage: "wifi") {
                        Text("Put this device and the Mac on the same Wi-Fi or home network. You don’t need anything else.")
                        Text("For the address, use the Mac’s local name. It ends in **.local**, and it’s at the bottom of the same Sharing settings.")
                    }
                    step("Away from home", systemImage: "globe") {
                        Text("You need a private network (VPN) that links this device to your Mac. PinchDesk doesn’t include one.")
                        Text("**Tailscale** is an easy way to start. Install it on the Mac and on this device, and sign in to the same account on both. For the address, use the Mac’s name in Tailscale, or its number starting with 100.")
                        Text("**WireGuard** or your own VPN works too. Use the address the Mac has on that network.")
                        Link(destination: URL(string: "https://tailscale.com/download")!) {
                            Label("Get Tailscale", systemImage: "arrow.up.right")
                        }
                        .frame(minHeight: 44)
                        Link(destination: URL(string: "https://www.wireguard.com/install/")!) {
                            Label("Get WireGuard", systemImage: "arrow.up.right")
                        }
                        .frame(minHeight: 44)
                    }
                    step("Sign in", systemImage: "person.crop.circle") {
                        Text("Use the name and password you log in to the Mac with.")
                    }
                    step("Keep it private", systemImage: "lock") {
                        Text("Never open your Mac’s VNC port (5900) to the internet. VNC doesn’t encrypt the picture, so use a VPN instead.")
                    }
                }
                .padding(20)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.045, green: 0.05, blue: 0.085))
            .navigationTitle("How to connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("connectionGuideDone")
                }
            }
        }
        .tint(.white)
        .presentationDragIndicator(.visible)
    }

    private func step(
        _ title: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Color(red: 0.3, green: 0.8, blue: 1))
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 8) { content() }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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
