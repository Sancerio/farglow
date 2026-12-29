import SwiftUI

/// Offers the one-time purchase, and the last few minutes to someone in the middle
/// of something.
struct UnlockView: View {
    @ObservedObject var license: License
    /// The session is on hold behind this view.
    let isPaused: Bool
    let onContinue: () -> Void
    let onClose: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    static let privacyPolicy = URL(string: "https://github.com/Sancerio/pinchdesk/blob/main/PRIVACY.md")!

    var body: some View {
        let isShort = verticalSizeClass == .compact
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: 30))
        ScrollView {
            layout {
                words
                actions.frame(maxWidth: isShort ? 320 : 420)
            }
            .padding(.horizontal, 24)
            .padding(.top, isShort ? 20 : 36)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.white)
        .tint(.white)
        .task { await license.loadProduct() }
        .onChange(of: license.isUnlocked) { _, isUnlocked in
            if isUnlocked { onContinue() }
        }
        .sensoryFeedback(.success, trigger: license.isUnlocked)
    }

    private var words: some View {
        VStack(spacing: 14) {
            if verticalSizeClass != .compact {
                PointerMark(progress: 1)
                    .frame(width: 104, height: 104)
                    .accessibilityHidden(true)
            }
            Text(license.isOver ? "That’s today’s\nfree time" : "Use it as long\nas you like")
                .font(.system(.largeTitle, weight: .semibold))
                .fontWidth(.expanded)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("unlockTitle")
            Text(license.isOver
                ? "You get 30 minutes free every day, and they’re back tomorrow. Or pay once and never see a limit again."
                : "PinchDesk is free for 30 minutes a day, counted only while you’re connected. Pay once to remove the limit.")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button { Task { await license.buy() } } label: {
                if license.purchase == .working {
                    ProgressView().tint(.black)
                } else if let product = license.product {
                    Text("Unlock for \(product.displayPrice)")
                } else {
                    Text("Unlock for good")
                }
            }
            .buttonStyle(ProminentButtonStyle())
            .accessibilityIdentifier("unlockButton")

            Text("One payment. No subscription.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if license.isOver, license.canTakeExtra {
                Button("5 more minutes") {
                    license.takeExtra()
                    onContinue()
                }
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("extraTimeButton")
            }
            Button(isPaused ? "Disconnect" : "Not now", action: onClose)
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("closeUnlockButton")

            if case .failed(let message) = license.purchase {
                note(message).foregroundStyle(.orange)
            } else if license.purchase == .waitingForApproval {
                note("Waiting for approval. It unlocks by itself once it’s approved.").foregroundStyle(.secondary)
            }

            HStack(spacing: 24) {
                Button("Restore purchase") { Task { await license.restore() } }
                    .accessibilityIdentifier("restoreButton")
                Link("Privacy", destination: Self.privacyPolicy)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
        }
        .disabled(license.purchase == .working)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("purchaseNote")
    }
}
