import Foundation
import Network

/// Finds the Macs on this network that have Screen Sharing on, so nobody has to
/// type an address at home. Macs announce themselves; nothing is scanned.
@MainActor
final class NearbyMacs: NSObject, ObservableObject {
    struct Mac: Identifiable, Equatable {
        let name: String
        let host: String
        let port: UInt16

        var id: String { name }
    }

    enum Search: Equatable {
        case looking
        /// Nothing has turned up after a while. The search goes on.
        case quiet
        /// Local Network is turned off for the app.
        case blocked
    }

    @Published private(set) var macs: [Mac] = []
    @Published private(set) var search = Search.looking

    private let type: String
    private let patience: Duration
    private var browser: NWBrowser?
    private var services: [String: NetService] = [:]
    private var patienceTask: Task<Void, Never>?

    init(type: String = "_rfb._tcp", patience: Duration = .seconds(5)) {
        self.type = type
        self.patience = patience
    }

    /// Starts, or starts again after the app was away.
    func start() {
        stop()
        search = .looking
        patienceTask = Task { [patience] in
            try? await Task.sleep(for: patience)
            if !Task.isCancelled, search == .looking { search = .quiet }
        }
        // Screen tests bring their own Macs instead of finding real ones.
        if ProcessInfo.processInfo.arguments.contains("-ui-testing") {
            macs = (UserDefaults.standard.string(forKey: "nearbyMacs") ?? "").split(separator: ",").map {
                Mac(name: String($0), host: $0.replacingOccurrences(of: " ", with: "-") + ".test", port: 5900)
            }
            return
        }

        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.update(state) }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.update(results) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        patienceTask?.cancel()
        browser?.cancel()
        browser = nil
        services.values.forEach { $0.stop() }
        services = [:]
    }

    private func update(_ state: NWBrowser.State) {
        switch state {
        case .waiting(.dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))):
            search = .blocked
        case .ready where search == .blocked:
            search = .looking
        default:
            break
        }
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var found: [String: String] = [:]
        for case .service(let name, _, let domain, _) in results.map(\.endpoint) { found[name] = domain }
        macs.removeAll { found[$0.name] == nil }
        for (name, service) in services where found[name] == nil {
            service.stop()
            services[name] = nil
        }
        // The announcement has only the name. The address, which is what gets saved
        // because it stays the same from day to day, takes one more question.
        for (name, domain) in found where services[name] == nil {
            let service = NetService(domain: domain, type: type, name: name)
            service.delegate = self
            services[name] = service
            service.resolve(withTimeout: 10)
        }
    }

    private func add(_ mac: Mac) {
        guard services[mac.name] != nil else { return }
        macs = (macs.filter { $0.name != mac.name } + [mac])
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension NearbyMacs: NetServiceDelegate {
    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        guard var host = sender.hostName, let port = UInt16(exactly: sender.port), port > 0 else { return }
        if host.hasSuffix(".") { host.removeLast() }
        let mac = Mac(name: sender.name, host: host, port: port)
        MainActor.assumeIsolated { add(mac) }
    }
}
