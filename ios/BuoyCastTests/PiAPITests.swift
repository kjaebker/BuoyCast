import XCTest
@testable import BuoyCast

final class PiAPITests: XCTestCase {
    func testPythonDates() throws {
        let micro = try XCTUnwrap(PiAPI.parseDate("2026-11-27T04:09:24.376311Z"))
        let offset = try XCTUnwrap(PiAPI.parseDate("2026-11-27T04:09:24.376+00:00"))
        let naive = try XCTUnwrap(PiAPI.parseDate("2026-11-27T04:09:24"))
        XCTAssertEqual(micro.timeIntervalSince1970, offset.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(naive.timeIntervalSince1970, micro.timeIntervalSince1970 - 0.376311, accuracy: 0.001)
        XCTAssertNil(PiAPI.parseDate("yesterday"))
    }

    func testWorkoutRecordDecodes() throws {
        // Copied from GET /api/workouts on a simulated Pi.
        let json = #"""
        [{"id":"aad52509aed7","started_at":"2026-11-27T04:09:24.376311Z","ended_at":null,"total_distance_m":2104.5,
          "total_strokes":210,"elapsed_seconds":512,"avg_pace_s_per_500m":121.6,"avg_stroke_rate":23.4,
          "avg_power_watts":190.2,"avg_heart_rate":148,"max_heart_rate":161,"calories":88,
          "strava_upload_status":"PENDING","strava_activity_id":null,"strava_error":null,"fit_file_path":null,
          "export_status":"SENT","export_error":null,"export_attempts":1,"exported_at":"2026-11-27T04:20:01.5Z"}]
        """#
        let w = try XCTUnwrap(PiAPI.decoder.decode([WorkoutRecord].self, from: Data(json.utf8)).first)
        XCTAssertEqual(w.avgPaceSPer500m, 121.6)
        XCTAssertEqual(w.maxHeartRate, 161)
        XCTAssertEqual(w.exportStatus, "SENT")
        XCTAssertNotNil(w.exportedAt)
        XCTAssertNil(w.endedAt)
    }

    func testStatusAndIntegrationsDecode() throws {
        let status = #"""
        {"s4_connected":true,"s4_paused":false,"tickr_connected":false,"tickr_paused":false,
         "apple_hr_connected":true,"hr_source":"watch","workout_state":"ACTIVE","uptime_seconds":65,
         "last_metrics_ts":"2026-11-27T03:45:23.674939+00:00"}
        """#
        let s = try PiAPI.decoder.decode(PiSystemStatus.self, from: Data(status.utf8))
        XCTAssertEqual(s.workoutState, .active)
        XCTAssertEqual(s.hrSource, "watch")

        let strava = try PiAPI.decoder.decode(StravaStatus.self, from: Data(#"{"connected":false,"reason":"not_configured"}"#.utf8))
        XCTAssertFalse(strava.configured)

        let export = #"{"configured":true,"target_host":"nas.local","format":"json","auto_send":true,"include_hr":true,"counts":{"SENT":3}}"#
        let e = try PiAPI.decoder.decode(ExportInfo.self, from: Data(export.utf8))
        XCTAssertEqual(e.targetHost, "nas.local")
        XCTAssertEqual(e.counts["SENT"], 3)

        let settings = #"{"include_hr_in_strava_upload":false,"preferred_hr_source":"tickr","updated_at":"2026-11-27T03:45:23Z"}"#
        let p = try PiAPI.decoder.decode(PiSettings.self, from: Data(settings.utf8))
        XCTAssertEqual(p.preferredHrSource, "tickr")
    }

    func testStrokesDecode() throws {
        let json = #"[{"workout_id":"a","ts":"2026-11-27T04:09:24.437509Z","distance_m":17.8,"stroke_rate":18.5,"power_watts":124.8,"pace_s_per_500m":140.0,"heart_rate_bpm":153,"rr_intervals_ms":[414,405]}]"#
        let s = try XCTUnwrap(PiAPI.decoder.decode([StrokeRecord].self, from: Data(json.utf8)).first)
        XCTAssertEqual(s.heartRateBpm, 153)
        XCTAssertEqual(s.paceSPer500m, 140)
    }
}
