import XCTest
@testable import BuoyCast

final class PiAddressTests: XCTestCase {
    func testBareHostGetsHTTPAndDefaultPort() {
        XCTAssertEqual(PiAddress.url(from: "buoycast.local")?.absoluteString, "http://buoycast.local:8080")
    }

    func testIPWithPortKept() {
        XCTAssertEqual(PiAddress.url(from: " 192.168.1.40:9000 ")?.absoluteString, "http://192.168.1.40:9000")
    }

    func testPathDropped() {
        XCTAssertEqual(PiAddress.url(from: "http://buoycast.local:8080/settings")?.absoluteString,
                       "http://buoycast.local:8080")
    }

    func testHTTPSKeepsDefaultPort() {
        XCTAssertEqual(PiAddress.url(from: "https://rower.example.com")?.absoluteString, "https://rower.example.com")
    }

    func testRejectsGarbage() {
        XCTAssertNil(PiAddress.url(from: ""))
        XCTAssertNil(PiAddress.url(from: "ftp://pi"))
    }

    func testWebSocketURL() {
        let base = URL(string: "http://192.168.1.40:8080")!
        XCTAssertEqual(PiAddress.webSocketURL(base: base, path: "/ws/hr")?.absoluteString, "ws://192.168.1.40:8080/ws/hr")
        let secure = URL(string: "https://rower.example.com")!
        XCTAssertEqual(PiAddress.webSocketURL(base: secure, path: "/ws/live")?.absoluteString,
                       "wss://rower.example.com/ws/live")
    }
}

final class WorkoutFollowerTests: XCTestCase {
    func testNormalWorkout() {
        var f = WorkoutFollower()
        XCTAssertEqual(f.update(to: .active), [.start])
        XCTAssertEqual(f.update(to: .paused), [.pause])
        XCTAssertEqual(f.update(to: .active), [.resume])
        XCTAssertEqual(f.update(to: .summary), [.end])
        XCTAssertEqual(f.update(to: .idle), [])
    }

    func testRepeatedStatesDoNothing() {
        var f = WorkoutFollower()
        XCTAssertEqual(f.update(to: .idle), [])
        _ = f.update(to: .active)
        XCTAssertEqual(f.update(to: .active), [])
    }

    func testJoiningAPausedWorkout() {
        var f = WorkoutFollower()
        XCTAssertEqual(f.update(to: .paused), [.start, .pause])
    }

    func testMissedEndAfterReconnect() {
        var f = WorkoutFollower()
        _ = f.update(to: .paused)
        XCTAssertEqual(f.update(to: .idle), [.end])
    }

    func testNextWorkoutFromSummary() {
        var f = WorkoutFollower()
        _ = f.update(to: .active)
        _ = f.update(to: .summary)
        XCTAssertEqual(f.update(to: .active), [.start])
    }
}

final class LiveMessageTests: XCTestCase {
    func testWorkoutEvents() {
        XCTAssertEqual(LiveMessage.parse(#"{"type":"workout_started","data":{}}"#), .workoutState(.active))
        XCTAssertEqual(LiveMessage.parse(#"{"type":"workout_paused","data":{}}"#), .workoutState(.paused))
        XCTAssertEqual(LiveMessage.parse(#"{"type":"workout_resumed","data":{}}"#), .workoutState(.active))
        XCTAssertEqual(LiveMessage.parse(#"{"type":"workout_ended","data":{}}"#), .workoutState(.summary))
    }

    func testMetrics() {
        let msg = #"""
        {"type":"metrics_update","data":{"timestamp":"2026-11-26T12:00:00Z","distance_m":1842.5,
         "elapsed_seconds":420,"pace_s_per_500m":118.2,"stroke_rate":24.5,"stroke_count":170,
         "power_watts":187.0,"calories":61,"drive_length_cm":null,"heart_rate_bpm":150,
         "rr_intervals_ms":null,"hr_source":"watch"}}
        """#
        guard case .metrics(let m)? = LiveMessage.parse(msg) else { return XCTFail("not metrics") }
        XCTAssertEqual(m.distanceM, 1842.5)
        XCTAssertEqual(m.elapsedSeconds, 420)
        XCTAssertEqual(m.paceSPer500m, 118.2)
        XCTAssertEqual(m.heartRateBpm, 150)
        XCTAssertEqual(m.hrSource, "watch")
    }

    func testMetricsWithNulls() {
        let msg = #"{"type":"metrics_update","data":{"distance_m":null,"heart_rate_bpm":null}}"#
        XCTAssertEqual(LiveMessage.parse(msg), .metrics(LiveMetrics()))
    }

    func testIgnoresOtherMessages() {
        XCTAssertNil(LiveMessage.parse(#"{"type":"stroke","data":{"phase":"drive"}}"#))
        XCTAssertNil(LiveMessage.parse("not json"))
    }

    func testDeviceStatus() {
        XCTAssertEqual(LiveMessage.parse(#"{"type":"s4_status","data":{"connected":true,"paused":false}}"#),
                       .s4Connected(true))
        XCTAssertEqual(LiveMessage.parse(#"{"type":"tickr_status","data":{"connected":false,"paused":true}}"#),
                       .tickrConnected(false))
    }
}

final class MessageTests: XCTestCase {
    func testHeartRateSampleMatchesPiContract() throws {
        let sample = HeartRateSample(bpm: 142, rrIntervalsMs: [421, 418], source: .watch)
        let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sample)) as! [String: Any]
        XCTAssertEqual(Set(obj.keys), ["bpm", "rr_intervals_ms", "source"])
        XCTAssertEqual(obj["source"] as? String, "watch")
    }

    func testNilRRIsOmitted() throws {
        let sample = HeartRateSample(bpm: 120, rrIntervalsMs: nil, source: .airpods)
        let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sample)) as! [String: Any]
        XCTAssertEqual(Set(obj.keys), ["bpm", "source"])
    }

    func testPlausibleRange() {
        XCTAssertTrue(HeartRateSample(bpm: 20, rrIntervalsMs: nil, source: .watch).isPlausible)
        XCTAssertFalse(HeartRateSample(bpm: 0, rrIntervalsMs: nil, source: .watch).isPlausible)
        XCTAssertFalse(HeartRateSample(bpm: 251, rrIntervalsMs: nil, source: .watch).isPlausible)
    }

    func testWatchMessagesRoundTrip() throws {
        for m: WatchMessage in [.heartRate(bpm: 150), .pause, .resume, .end(save: true, distanceMeters: 2000)] {
            XCTAssertEqual(try WatchMessage.decode(m.encoded()), m)
        }
    }
}
