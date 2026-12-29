import CoreGraphics
import UIKit

@MainActor
final class RemoteSessionModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        case connecting(String)
        case connected
        /// The link dropped. The last picture stays up while a new link is made.
        case reconnecting
        /// Today's free time is over. The last picture stays up.
        case paused
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var hasFrame = false
    @Published private(set) var performanceMode: RFBPerformanceMode
    @Published private(set) var modifiers = StickyModifiers()
    @Published private(set) var computer: SavedComputer?

    // Frames go straight to the canvas. Publishing them would re-evaluate every
    // SwiftUI control on each screen update.
    private(set) var frame: CGImage?
    let light = ScreenLight()
    private(set) var remoteSize: CGSize = .zero
    private(set) var cursor: RemoteCursor?
    var onFrame: (() -> Void)?
    var onCursor: (() -> Void)?

    private var client: RFBClient?
    private var authentication: RFBAuthentication?
    private var hasConnected = false
    private var reconnectAttempt = 0
    private var wheelRemainder: CGPoint = .zero
    private var reconnectTask: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private static let maximumReconnectAttempts = 6
    private static let modeKey = "performanceMode"

    init() {
        performanceMode = UserDefaults.standard.string(forKey: Self.modeKey)
            .flatMap(RFBPerformanceMode.init) ?? .balanced
    }

    var isSessionVisible: Bool {
        switch phase {
        case .connecting, .connected, .reconnecting, .paused: return true
        case .idle, .failed: return false
        }
    }

    // MARK: Connection

    func connect(to computer: SavedComputer, authentication: RFBAuthentication) {
        endSession()
        self.computer = computer
        self.authentication = authentication
        phase = .connecting("Connecting…")
        UIApplication.shared.isIdleTimerDisabled = true
        openClient()
    }

    func disconnect() {
        endSession()
        phase = .idle
    }

    /// The last picture, shown for this computer in the list.
    private func savePreview() {
        guard let frame, let computer else { return }
        ScreenPreview.save(frame, for: computer.id)
    }

    func dismissError() {
        if case .failed = phase { phase = .idle }
    }

    private func endSession() {
        savePreview()
        closeClient()
        reconnectTask?.cancel()
        reconnectTask = nil
        endBackgroundTask()
        hasConnected = false
        reconnectAttempt = 0
        authentication = nil
        frame = nil
        cursor = nil
        hasFrame = false
        remoteSize = .zero
        light.reset()
        modifiers = StickyModifiers()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func closeClient() {
        client?.onStatus = nil
        client?.onFrame = nil
        client?.onCursor = nil
        client?.disconnect()
        client = nil
    }

    private func openClient() {
        guard let computer, let authentication else { return }
        closeClient()
        let client = RFBClient()
        client.onStatus = { [weak self, weak client] status in
            guard let self, let client, client === self.client else { return }
            self.handle(status)
        }
        client.onFrame = { [weak self, weak client] image, size in
            guard let self, let client, client === self.client else { return }
            self.frame = image
            self.remoteSize = size
            self.light.follow(image)
            if !self.hasFrame { self.hasFrame = true }
            self.onFrame?()
        }
        client.onCursor = { [weak self, weak client] cursor in
            guard let self, let client, client === self.client else { return }
            self.cursor = cursor
            self.onCursor?()
        }
        self.client = client
        client.connect(
            host: computer.host,
            port: computer.port,
            authentication: authentication,
            performanceMode: performanceMode
        )
    }

    private func handle(_ status: RFBConnectionStatus) {
        switch status {
        case .idle:
            break
        case .connecting:
            if !hasConnected { phase = .connecting("Connecting…") }
        case .negotiating, .authenticating:
            if !hasConnected { phase = .connecting("Signing in…") }
        case .connected:
            hasConnected = true
            reconnectAttempt = 0
            phase = .connected
        case .disconnected:
            connectionLost(message: "The connection closed.", retryable: true)
        case .failed(let message, let retryable):
            connectionLost(message: message, retryable: retryable)
        }
    }

    private func connectionLost(message: String, retryable: Bool) {
        closeClient()
        guard hasConnected, retryable, reconnectAttempt < Self.maximumReconnectAttempts else {
            endSession()
            phase = .failed(message)
            return
        }
        phase = .reconnecting
        // In the background there is no network to use; `resume` picks this up.
        guard UIApplication.shared.applicationState != .background else { return }
        let delay = min(0.5 * pow(2, Double(reconnectAttempt)), 8)
        reconnectAttempt += 1
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.openClient()
        }
    }

    func reconnect() {
#if DEBUG
        // The UI tests' picture has no computer behind it.
        if phase == .paused, authentication == nil { phase = .connected }
#endif
        guard isSessionVisible, authentication != nil else { return }
        reconnectTask?.cancel()
        reconnectAttempt = 0
        if hasConnected { phase = .reconnecting }
        UIApplication.shared.isIdleTimerDisabled = true
        openClient()
    }

    /// Lets go of the computer but keeps the picture, until `reconnect`.
    func pause() {
        guard hasConnected else { return }
        reconnectTask?.cancel()
        savePreview()
        closeClient()
        phase = .paused
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: App lifecycle

    /// Holds the connection for the short grace period iOS allows, so checking
    /// another app does not interrupt the session.
    func enterBackground() {
        savePreview()
        guard isSessionVisible, authentication != nil, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated {
                self?.suspend()
                self?.endBackgroundTask()
            }
        }
    }

    func enterForeground() {
        endBackgroundTask()
        if isSessionVisible, client == nil, phase != .paused { reconnect() }
    }

    private func suspend() {
        reconnectTask?.cancel()
        closeClient()
        if hasConnected, phase != .paused { phase = .reconnecting }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: Input

    func movePointer(to point: CGPoint, buttons: UInt8 = 0) {
        let (x, y) = wirePoint(point)
        client?.sendPointer(x: x, y: y, buttonMask: buttons)
    }

    func pressButtons(_ buttons: UInt8, at point: CGPoint) {
        withModifiers { movePointer(to: point, buttons: buttons) }
    }

    func click(at point: CGPoint, button: UInt8) {
        withModifiers {
            movePointer(to: point)
            movePointer(to: point, buttons: button)
            movePointer(to: point)
        }
    }

    /// `smooth` uses the Mac's trackpad events; otherwise, or on other computers,
    /// this falls back to wheel clicks.
    func scroll(_ scroll: RemoteScroll, at point: CGPoint, smooth: Bool) {
        guard let client else { return }
        let (x, y) = wirePoint(point)
        if smooth, client.supportsTrackpadScrolling {
            client.sendTrackpadScroll(scroll, x: x, y: y)
            return
        }
        // A click is one pixel on a Mac and usually three lines elsewhere.
        let pixelsPerClick: CGFloat = client.supportsTrackpadScrolling ? 1 : 48
        wheelRemainder.x += CGFloat(scroll.x) / pixelsPerClick
        wheelRemainder.y += CGFloat(scroll.y) / pixelsPerClick
        let horizontal = Int(wheelRemainder.x), vertical = Int(wheelRemainder.y)
        wheelRemainder.x -= CGFloat(horizontal)
        wheelRemainder.y -= CGFloat(vertical)
        client.sendScroll(
            vertical: min(max(vertical, -60), 60),
            horizontal: min(max(horizontal, -60), 60),
            x: x,
            y: y
        )
        if scroll.phase == .ended || scroll.momentum == .ended { wheelRemainder = .zero }
    }

    func sendText(_ text: String) {
        guard !text.isEmpty else { return }
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\n", "\r": sendKey(RemoteKey.returnKey)
            case "\t": sendKey(RemoteKey.tab)
            default: sendKey(RemoteKey.character(scalar))
            }
        }
    }

    func sendKey(_ keysym: UInt32) {
        withModifiers { client?.sendKey(keysym) }
    }

    func sendShortcut(_ held: [RemoteModifier], key: UInt32) {
        hold(held) { client?.sendKey(key) }
    }

    /// For PinchDesk's own keyboard. Shift alone sends the finished character, as Apple's
    /// keyboard does; with ⌘ and the others it is held, as on a real keyboard.
    func type(_ plain: Unicode.Scalar, shifted: Unicode.Scalar) {
        guard modifiers.active == [.shift] else { return sendKey(RemoteKey.character(plain)) }
        client?.sendKey(RemoteKey.character(shifted))
        modifiers.consume()
    }

    func holdModifier(_ modifier: RemoteModifier) { modifiers.hold(modifier) }
    func releaseModifier(_ modifier: RemoteModifier) { modifiers.release(modifier) }

    func tapModifier(_ modifier: RemoteModifier) {
        modifiers.tap(modifier)
    }

    private func withModifiers(_ action: () -> Void) {
        let held = modifiers.active
        hold(held, action)
        if !held.isEmpty { modifiers.consume() }
    }

    private func hold(_ held: [RemoteModifier], _ action: () -> Void) {
        for modifier in held { client?.sendKeyEvent(modifier.keysym, isDown: true) }
        action()
        for modifier in held.reversed() { client?.sendKeyEvent(modifier.keysym, isDown: false) }
    }

    private func wirePoint(_ point: CGPoint) -> (UInt16, UInt16) {
        let x = min(max(point.x, 0), max(remoteSize.width - 1, 0))
        let y = min(max(point.y, 0), max(remoteSize.height - 1, 0))
        return (UInt16(x), UInt16(y))
    }

    func setPerformanceMode(_ mode: RFBPerformanceMode) {
        guard performanceMode != mode else { return }
        performanceMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey)
        if let client, !client.setPerformanceMode(mode) { reconnect() }
    }

    func refreshScreen() {
        client?.requestFullRefresh()
    }

#if DEBUG
    func prepareUITestSession() {
        guard let image = (try? RFBFrameBuffer(width: 1_440, height: 900))?.makeImage() else { return }
        frame = image
        hasFrame = true
        remoteSize = CGSize(width: 1_440, height: 900)
        hasConnected = true
        phase = .connected
    }
#endif
}
