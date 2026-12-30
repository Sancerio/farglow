import StoreKit
import SwiftUI

/// The App Store version is free for a while each day, and unlimited after one
/// purchase. Builds from source have no limit.
@MainActor
final class License: ObservableObject {
    static let productID = "com.sancerio.tailvnc.lifetime"

    enum Purchase: Equatable {
        case idle, working, waitingForApproval
        case failed(String)
    }

    let isLimited: Bool
    @Published private(set) var isUnlocked = false
    @Published private var hasCheckedPurchases = false
    @Published private(set) var product: Product?
    @Published private(set) var isStoreUnavailable = false
    @Published private(set) var purchase: Purchase = .idle
    /// Rounded up, and only published when it changes: it is on screen while the
    /// remote picture is moving.
    @Published private(set) var minutesLeft: Int
    @Published private(set) var isOver: Bool

    private var freeTime: FreeTime
    private var updates: Task<Void, Never>?
    private static let storageKey = "freeTime"
    private static let licenseKey = "hasLicense"

    nonisolated static var isLimitedBuild: Bool {
#if APP_STORE
        true
#elseif DEBUG
        ProcessInfo.processInfo.arguments.contains("-free-time")
#else
        false
#endif
    }

    init(isLimited: Bool = License.isLimitedBuild) {
        self.isLimited = isLimited
        var freeTime = Self.load() ?? FreeTime(on: .now)
        freeTime.refresh(on: .now)
#if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let isNearlyOver = arguments.contains("-free-time-nearly-over")
        if isNearlyOver || arguments.contains("-ui-testing") { freeTime = FreeTime(on: .now) }
        if isNearlyOver { freeTime.use(FreeTime.daily - 10) }
#endif
        self.freeTime = freeTime
        minutesLeft = Self.minutes(freeTime.remaining)
        isOver = freeTime.isOver
        guard isLimited else { return }
        Task { [weak self] in
            // The App Store can take forever to answer. Someone who has paid before
            // gets the benefit of the doubt; for anyone else the clock starts.
            try? await Task.sleep(for: .seconds(5))
            if !UserDefaults.standard.bool(forKey: Self.licenseKey) { self?.hasCheckedPurchases = true }
        }
        updates = Task { [weak self] in
            await self?.checkPurchases()
            await self?.loadProduct()
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.checkPurchases()
            }
        }
    }

    deinit { updates?.cancel() }

    /// Whether time is running: someone who has paid never sees a clock.
    var isMetered: Bool { isLimited && hasCheckedPurchases && !isUnlocked }
    var isBlocked: Bool { isMetered && isOver }
    /// Nobody is locked out while the App Store can't sell them the way in.
    var canTakeExtra: Bool { !freeTime.hasTakenExtra || isStoreUnavailable }

    // MARK: Free time

    /// Runs for as long as a session is on screen.
    func countTime() async {
        let clock = ContinuousClock()
        var last = clock.now
        var unsaved: TimeInterval = 0
        defer { save() }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            let now = clock.now
            // A phone that slept in between was not being used.
            let passed = min(Double((now - last).components.seconds)
                + Double((now - last).components.attoseconds) / 1e18, 3)
            last = now
            guard isMetered else { continue }
            freeTime.refresh(on: .now)
            freeTime.use(passed)
            unsaved += passed
            if unsaved >= 10 {
                save()
                unsaved = 0
            }
            publish()
        }
    }

    func refreshDay() {
        freeTime.refresh(on: .now)
        publish()
    }

    func takeExtra() {
        freeTime.takeExtra(again: isStoreUnavailable)
        save()
        publish()
    }

    private func publish() {
        let minutes = Self.minutes(freeTime.remaining)
        if minutes != minutesLeft { minutesLeft = minutes }
        if freeTime.isOver != isOver { isOver = freeTime.isOver }
    }

    private static func minutes(_ seconds: TimeInterval) -> Int { Int((seconds / 60).rounded(.up)) }

    /// The Keychain outlives deleting the app. The copy in the preferences covers a
    /// phone whose Keychain can't be written.
    private static func load() -> FreeTime? {
        let copies = [KeychainStore.freeTime(), UserDefaults.standard.data(forKey: storageKey)]
            .compactMap { $0.flatMap { try? JSONDecoder().decode(FreeTime.self, from: $0) } }
        let today = FreeTime(on: .now)
        return copies.filter { $0.day == today.day }.max { $0.used < $1.used }
    }

    private func save() {
        guard isLimited, let data = try? JSONEncoder().encode(freeTime) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
        try? KeychainStore.save(freeTime: data)
    }

    // MARK: Purchase

    func loadProduct() async {
        guard product == nil else { return }
        product = try? await Product.products(for: [Self.productID]).first
        isStoreUnavailable = product == nil
    }

    func checkPurchases() async {
        var found = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == Self.productID, transaction.revocationDate == nil {
                found = true
            }
        }
        isUnlocked = found
        UserDefaults.standard.set(found, forKey: Self.licenseKey)
        hasCheckedPurchases = true
        if found { purchase = .idle }
    }

    func buy() async {
        guard purchase != .working else { return }
        purchase = .working
        await loadProduct()
        guard let product else {
            purchase = .failed("The App Store isn’t answering. Try again in a moment.")
            return
        }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await checkPurchases()
                purchase = .idle
            case .success(.unverified):
                purchase = .failed("Apple couldn’t confirm this purchase.")
            case .pending:
                purchase = .waitingForApproval
            case .userCancelled:
                purchase = .idle
            @unknown default:
                purchase = .idle
            }
        } catch {
            purchase = .failed(error.localizedDescription)
        }
    }

    func restore() async {
        guard purchase != .working else { return }
        purchase = .working
        do {
            try await AppStore.sync()
            await checkPurchases()
            purchase = isUnlocked ? .idle : .failed("No purchase was found for this Apple Account.")
        } catch StoreKitError.userCancelled {
            purchase = .idle
        } catch {
            purchase = .failed(error.localizedDescription)
        }
    }
}
