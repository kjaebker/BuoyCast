import Foundation

/// One message on the Pi's `WS /ws/hr`.
///
/// Mirrors `HeartRateSample` in src/models.py; the contract is in
/// docs/architecture-plan.md. The Pi rejects unknown fields, so add fields
/// there first.
struct HeartRateSample: Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case watch
        case airpods
    }

    var bpm: Int
    var rrIntervalsMs: [Int]?
    var source: Source

    enum CodingKeys: String, CodingKey {
        case bpm
        case rrIntervalsMs = "rr_intervals_ms"
        case source
    }

    /// The Pi accepts 20–250 bpm; anything else would only earn an error reply.
    var isPlausible: Bool { (20...250).contains(bpm) }
}

/// Messages between the Watch and the iPhone, carried by the mirrored
/// workout session (`sendToRemoteWorkoutSession(data:)`).
enum WatchMessage: Codable, Equatable, Sendable {
    /// Watch → iPhone, about once a second.
    case heartRate(bpm: Int)
    /// iPhone → Watch, following the Pi's workout state.
    case pause
    case resume
    /// iPhone → Watch. `save` is the app's "Save to Apple Health" setting;
    /// `distanceMeters` is the rowed distance from the Pi.
    case end(save: Bool, distanceMeters: Double?)

    func encoded() throws -> Data { try JSONEncoder().encode(self) }

    static func decode(_ data: Data) throws -> WatchMessage {
        try JSONDecoder().decode(WatchMessage.self, from: data)
    }
}
