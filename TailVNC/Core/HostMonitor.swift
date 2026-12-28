import Foundation
import Network

/// Knows which computers answer right now, so the list can show it before
/// anyone waits for a connection.
@MainActor
final class HostMonitor: ObservableObject {
    enum State: Equatable {
        case checking
        case awake(milliseconds: Int)
        case silent
    }

    @Published private(set) var states: [String: State] = [:]

    func state(of computer: SavedComputer) -> State { states[computer.endpoint] ?? .checking }

    /// Checks every computer now and then until the surrounding task ends.
    func watch(_ computers: [SavedComputer]) async {
        while !Task.isCancelled {
            await withTaskGroup(of: (String, Int?).self) { group in
                for computer in computers {
                    group.addTask {
                        (computer.endpoint, await Self.measure(host: computer.host, port: computer.port))
                    }
                }
                for await (endpoint, time) in group where !Task.isCancelled {
                    states[endpoint] = time.map { .awake(milliseconds: $0) } ?? .silent
                }
            }
            try? await Task.sleep(for: .seconds(20))
        }
    }

    /// How long the computer takes to accept a connection, or nil if it does not.
    /// Nothing is sent, and the connection closes at once.
    nonisolated static func measure(host: String, port: UInt16, timeout: TimeInterval = 4) async -> Int? {
        guard !host.isEmpty, let port = NWEndpoint.Port(rawValue: port) else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let queue = DispatchQueue(label: "com.sancerio.tailvnc.probe")
        let start = ContinuousClock.now
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Int?, Never>) in
                let answer = Answer(continuation)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        let elapsed = start.duration(to: .now).components
                        answer.give(max(1, Int(elapsed.seconds) * 1000 + Int(elapsed.attoseconds / 1_000_000_000_000_000)))
                        connection.cancel()
                    case .waiting(.posix(.ECONNREFUSED)), .failed, .cancelled:
                        answer.give(nil)
                        connection.cancel()
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) { connection.cancel() }
            }
        } onCancel: {
            connection.cancel()
        }
    }
}

/// Passes on the first answer only. Used from the connection's own queue.
private final class Answer: @unchecked Sendable {
    private var continuation: CheckedContinuation<Int?, Never>?
    init(_ continuation: CheckedContinuation<Int?, Never>) { self.continuation = continuation }

    func give(_ result: Int?) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
