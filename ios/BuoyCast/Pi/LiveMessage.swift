import Foundation

/// The Pi's workout states (src/models.py WorkoutState).
enum PiWorkoutState: String, Codable, Sendable {
    case idle = "IDLE"
    case active = "ACTIVE"
    case paused = "PAUSED"
    case summary = "SUMMARY"

    var isRunning: Bool { self == .active || self == .paused }
}

/// One `metrics_update` from the Pi (src/models.py RowingMetrics, merged).
/// Counters are relative to the current workout.
struct LiveMetrics: Decodable, Equatable, Sendable {
    var elapsedSeconds: Int?
    var distanceM: Double?
    var paceSPer500m: Double?
    var strokeRate: Double?
    var strokeCount: Int?
    var powerWatts: Double?
    var calories: Int?
    var heartRateBpm: Int?
    var hrSource: String?

    enum CodingKeys: String, CodingKey {
        case elapsedSeconds = "elapsed_seconds"
        case distanceM = "distance_m"
        case paceSPer500m = "pace_s_per_500m"
        case strokeRate = "stroke_rate"
        case strokeCount = "stroke_count"
        case powerWatts = "power_watts"
        case calories
        case heartRateBpm = "heart_rate_bpm"
        case hrSource = "hr_source"
    }
}

/// What the app needs from the Pi's `WS /ws/live` stream.
enum LiveEvent: Equatable, Sendable {
    case workoutState(PiWorkoutState)
    case metrics(LiveMetrics)
    case s4Connected(Bool)
    case tickrConnected(Bool)
}

enum LiveMessage {
    static func parse(_ text: String) -> LiveEvent? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return nil }
        switch type {
        case "workout_started", "workout_resumed": return .workoutState(.active)
        case "workout_paused": return .workoutState(.paused)
        case "workout_ended": return .workoutState(.summary)
        case "s4_status", "tickr_status":
            guard let connected = (obj["data"] as? [String: Any])?["connected"] as? Bool else { return nil }
            return type == "s4_status" ? .s4Connected(connected) : .tickrConnected(connected)
        case "metrics_update":
            guard let dataObj = obj["data"],
                  let raw = try? JSONSerialization.data(withJSONObject: dataObj),
                  let m = try? JSONDecoder().decode(LiveMetrics.self, from: raw) else { return nil }
            return .metrics(m)
        default: return nil
        }
    }
}
