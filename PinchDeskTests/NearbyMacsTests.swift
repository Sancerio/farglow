import Network
import XCTest
@testable import PinchDesk

@MainActor
final class NearbyMacsTests: XCTestCase {
    func testFindsAComputerThatAnnouncesItselfAndForgetsItWhenItLeaves() async throws {
        let name = "Test \(UUID().uuidString.prefix(8))"
        let listener = try NWListener(using: .tcp)
        listener.service = NWListener.Service(name: name, type: "_rfb._tcp")
        listener.newConnectionHandler = { $0.cancel() }
        listener.start(queue: .main)
        defer { listener.cancel() }

        let nearby = NearbyMacs()
        nearby.start()
        defer { nearby.stop() }
        try await wait { nearby.macs.contains { $0.name == name } }

        let mac = try XCTUnwrap(nearby.macs.first { $0.name == name })
        XCTAssertEqual(mac.port, listener.port?.rawValue)
        XCTAssertTrue(mac.host.hasSuffix(".local"), mac.host)

        listener.cancel()
        try await wait { !nearby.macs.contains { $0.name == name } }
    }

    func testSaysSoWhenNothingTurnsUp() async throws {
        let nearby = NearbyMacs(type: "_pinchdesknone._tcp", patience: .milliseconds(100))
        nearby.start()
        defer { nearby.stop() }
        XCTAssertEqual(nearby.search, .looking)
        try await wait { nearby.search == .quiet }
        XCTAssertTrue(nearby.macs.isEmpty)
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 150 where !condition() { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(condition())
    }
}
