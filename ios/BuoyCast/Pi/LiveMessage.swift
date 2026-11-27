import Foundation

/// The Pi's workout states (src/models.py WorkoutState).
enum PiWorkoutState: String, Codable, Sendable {
    case idle = "IDLE"
    case active = "ACTIVE"
    case paused = "PAUSED"
    case summary = "SUMMARY"

    var isRunning: Bool { self == .active || self == .paused }
}

/// What the app needs from the Pi's `WS /ws/live` stream.
enum LiveEvent: Equatable, Sendable {
    case workoutState(PiWorkoutState)
    /// Distance rowed in the current workout, from `metrics_update`.
    case distance(Double)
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
        case "metrics_update":
            guard let d = (obj["data"] as? [String: Any])?["distance_m"] as? Double else { return nil }
            return .distance(d)
        default: return nil
        }
    }
}

/// The part of `GET /api/status` the app reads.
struct PiStatus: Decodable, Sendable {
    let workoutState: PiWorkoutState

    enum CodingKeys: String, CodingKey { case workoutState = "workout_state" }
}
