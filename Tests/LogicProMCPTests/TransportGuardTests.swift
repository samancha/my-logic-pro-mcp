import Foundation
import MCP
import XCTest

@testable import LogicProMCP

final class TransportGuardTests: XCTestCase {
    func testResourceProviderIncludesTransportGuardResource() {
        let resource = ResourceProvider.resources.first { $0.uri == "logic://transport/guard" }

        XCTAssertNotNil(resource)
        XCTAssertEqual(resource?.name, "Transport Guard")
        XCTAssertEqual(resource?.description, "Read-only stop-safety snapshot for sensitive Logic work")
        XCTAssertEqual(resource?.mimeType, "application/json")
    }

    func testTransportGuardResourceReportsSafeWhenTransportIsStoppedAndCacheIsFresh() async throws {
        let cache = StateCache()
        var transport = TransportState()
        transport.isPlaying = false
        transport.isRecording = false
        transport.isPaused = false
        transport.position = "9.1.1.1"
        transport.tempo = 128.0
        transport.lastUpdated = Date()
        await cache.updateTransport(transport)

        let result = try await ResourceHandlers.read(
            uri: "logic://transport/guard",
            cache: cache,
            router: ChannelRouter()
        )

        let decoded = try decodeGuard(result)
        XCTAssertFalse(decoded.shouldStopTransport)
        XCTAssertEqual(decoded.freshness, .fresh)
        XCTAssertEqual(decoded.reason, "Transport is stopped and the cache is fresh.")
        XCTAssertEqual(decoded.transport.position, "9.1.1.1")
        XCTAssertEqual(decoded.transport.tempo, 128.0)
    }

    func testTransportGuardResourceRequestsStopWhenTransportIsPlaying() async throws {
        let cache = StateCache()
        var transport = TransportState()
        transport.isPlaying = true
        transport.position = "17.2.1.1"
        transport.tempo = 92.0
        transport.lastUpdated = Date()
        await cache.updateTransport(transport)

        let result = try await ResourceHandlers.read(
            uri: "logic://transport/guard",
            cache: cache,
            router: ChannelRouter()
        )

        let decoded = try decodeGuard(result)
        XCTAssertTrue(decoded.shouldStopTransport)
        XCTAssertEqual(decoded.freshness, .fresh)
        XCTAssertTrue(decoded.reason.contains("Transport is playing"))
        XCTAssertTrue(decoded.reason.contains("stop before sensitive work"))
    }

    func testTransportGuardResourceMarksStaleCache() async throws {
        let cache = StateCache()
        var transport = TransportState()
        transport.lastUpdated = Date(timeIntervalSinceNow: -10)
        await cache.updateTransport(transport)

        let result = try await ResourceHandlers.read(
            uri: "logic://transport/guard",
            cache: cache,
            router: ChannelRouter()
        )

        let decoded = try decodeGuard(result)
        XCTAssertTrue(decoded.shouldStopTransport)
        XCTAssertEqual(decoded.freshness, .stale)
        XCTAssertTrue(decoded.reason.contains("cache is stale"))
        XCTAssertTrue(decoded.reason.contains("refresh before sensitive work"))
    }

    private func decodeGuard(_ result: ReadResource.Result) throws -> TransportGuardSnapshot {
        guard let content = result.contents.first else {
            XCTFail("Expected a single resource content item")
            throw NSError(domain: "TransportGuardTests", code: 1)
        }

        guard let text = content.text else {
            XCTFail("Expected text resource content")
            throw NSError(domain: "TransportGuardTests", code: 2)
        }

        guard let data = text.data(using: .utf8) else {
            XCTFail("Expected UTF-8 resource content")
            throw NSError(domain: "TransportGuardTests", code: 3)
        }

        return try JSONDecoder().decode(TransportGuardSnapshot.self, from: data)
    }
}
