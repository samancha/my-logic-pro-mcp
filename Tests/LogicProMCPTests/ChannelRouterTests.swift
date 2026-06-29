import Foundation
import XCTest

@testable import LogicProMCP

final class ChannelRouterTests: XCTestCase {
    func testStartAllDoesNotBlockOnSlowChannelStart() async {
        let router = ChannelRouter()
        await router.register(SlowStartChannel())

        let startedAt = Date()
        await router.startAll()
        let elapsed = Date().timeIntervalSince(startedAt)

        XCTAssertLessThan(elapsed, 0.25)
    }
}

private actor SlowStartChannel: Channel {
    let id: ChannelID = .osc

    func start() async throws {
        try await Task.sleep(nanoseconds: 10_000_000_000)
    }

    func stop() async {}

    func execute(operation: String, params: [String: String]) async -> ChannelResult {
        .success("unused")
    }

    func healthCheck() async -> ChannelHealth {
        .unavailable("unused")
    }
}
