import ApplicationServices
import XCTest

@testable import LogicProMCP

final class StatePollerTests: XCTestCase {
    func testAdaptiveIntervalBoundaries() {
        let cases: [(Double, StatePoller.PollMode, UInt64)] = [
            (0, .active, 500_000_000),
            (4.999, .active, 500_000_000),
            (5, .light, 2_000_000_000),
            (29.999, .light, 2_000_000_000),
            (30, .idle, 5_000_000_000),
            (300, .idle, 5_000_000_000),
            (300.001, .stopped, 5_000_000_000),
            (10_000, .stopped, 5_000_000_000),
        ]
        for (idle, mode, nanoseconds) in cases {
            let interval = StatePoller.intervalForIdleTime(idle)
            XCTAssertEqual(interval.mode, mode, "idle=\(idle)")
            XCTAssertEqual(interval.nanoseconds, nanoseconds, "idle=\(idle)")
        }
        XCTAssertEqual(ServerConfig.pollStopThreshold, 300)
    }

    func testTextEditingSkipsStateReads() {
        XCTAssertTrue(StatePoller.shouldSkipForFocusedRole(kAXTextFieldRole))
        XCTAssertTrue(StatePoller.shouldSkipForFocusedRole(kAXTextAreaRole))
        XCTAssertFalse(StatePoller.shouldSkipForFocusedRole(kAXButtonRole))
        XCTAssertFalse(StatePoller.shouldSkipForFocusedRole(kAXSliderRole))
        XCTAssertFalse(StatePoller.shouldSkipForFocusedRole(nil))
    }

    func testNewCacheIsSuspendedAndToolAccessResumesPolling() async {
        let cache = StateCache()
        let initialIdle = await cache.timeSinceLastToolAccess()
        XCTAssertEqual(StatePoller.intervalForIdleTime(initialIdle).mode, .stopped)
        let initialSnapshot = await cache.snapshot()
        XCTAssertEqual(initialSnapshot.pollMode, "stopped")

        await cache.recordToolAccess()
        let resumedIdle = await cache.timeSinceLastToolAccess()
        XCTAssertEqual(StatePoller.intervalForIdleTime(resumedIdle).mode, .active)
        let resumedSnapshot = await cache.snapshot()
        XCTAssertEqual(resumedSnapshot.pollMode, "active")
    }
}
