import ActivityKit
import Foundation

/// The Lock Screen / Dynamic Island Live Activity for a row.
struct RowingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isPaused: Bool
        /// The workout ended; the activity stays on the Lock Screen a while.
        var isFinished: Bool = false
        /// While rowing, `now - elapsed`: the widget counts up from here with
        /// `Text(timerInterval:)`, so the clock ticks between updates.
        var timerStart: Date
        var elapsedSeconds: Int
        var distanceMeters: Double?
        var paceSPer500m: Double?
        var strokeRate: Double?
        var heartRate: Int?
        /// "watch", "airpods" or "tickr".
        var heartRateSource: String?
    }

    /// The Bonjour/host name of the rower, shown small.
    var rowerName: String
}

extension RowingActivityAttributes.ContentState {
    var heartRateSourceLabel: String? {
        switch heartRateSource {
        case "watch": "Watch"
        case "airpods": "AirPods"
        case "tickr": "TICKR"
        default: nil
        }
    }
}
