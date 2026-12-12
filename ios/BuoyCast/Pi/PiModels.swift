import Foundation

// Mirrors of the Pi's API models (src/models.py and src/web/routes/).
// Decoded with `PiAPI.decoder` (snake_case keys, Python ISO dates).

struct WorkoutRecord: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let startedAt: Date
    let endedAt: Date?
    let totalDistanceM: Double
    let totalStrokes: Int
    let elapsedSeconds: Int
    let avgPaceSPer500m: Double?
    let avgStrokeRate: Double?
    let avgPowerWatts: Double?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    let calories: Int
    /// PENDING, UPLOADING, UPLOADED, FAILED, SKIPPED
    let stravaUploadStatus: String
    let stravaActivityId: Int?
    let stravaError: String?
    /// PENDING, SENDING, SENT, FAILED, REJECTED, SKIPPED
    let exportStatus: String
    let exportError: String?
    let exportAttempts: Int
    let exportedAt: Date?

    // `.convertFromSnakeCase` turns "_500m" into "500M"; everything else matches.
    enum CodingKeys: String, CodingKey {
        case id, startedAt, endedAt, totalDistanceM, totalStrokes, elapsedSeconds
        case avgPaceSPer500m = "avgPaceSPer500M"
        case avgStrokeRate, avgPowerWatts, avgHeartRate, maxHeartRate, calories
        case stravaUploadStatus, stravaActivityId, stravaError
        case exportStatus, exportError, exportAttempts, exportedAt
    }
}

struct StrokeRecord: Decodable, Equatable, Sendable {
    let ts: Date
    let distanceM: Double
    let strokeRate: Double
    let powerWatts: Double?
    let paceSPer500m: Double?
    let heartRateBpm: Int?

    enum CodingKeys: String, CodingKey {
        case ts, distanceM, strokeRate, powerWatts, heartRateBpm
        case paceSPer500m = "paceSPer500M"
    }
}

struct PiSystemStatus: Decodable, Equatable, Sendable {
    let s4Connected: Bool
    let s4Paused: Bool
    let tickrConnected: Bool
    let tickrPaused: Bool
    let appleHrConnected: Bool?
    let hrSource: String?
    let workoutState: PiWorkoutState
    let uptimeSeconds: Int
}

struct StravaStatus: Decodable, Equatable, Sendable {
    let connected: Bool
    let athleteName: String?
    let reason: String?

    /// Client ID and secret are in config.toml (the account may not be connected).
    var configured: Bool { reason != "not_configured" }
}

struct ExportInfo: Decodable, Equatable, Sendable {
    let configured: Bool
    let targetHost: String
    let format: String
    let autoSend: Bool
    let includeHr: Bool
    let counts: [String: Int]
}

/// The Pi's settings (`/api/settings`), not the app's.
struct PiSettings: Codable, Equatable, Sendable {
    var includeHrInStravaUpload: Bool
    /// "apple" or "tickr"
    var preferredHrSource: String
}

struct UpdateInfo: Decodable, Equatable, Sendable {
    let currentVersion: String
    let latestVersion: String?
    let updateAvailable: Bool
    let releaseNotes: String?
    let canSelfUpdate: Bool
    let error: String?
}

enum StatusText {
    static func export(_ s: String) -> String {
        switch s {
        case "PENDING": "Queued"
        case "SENDING": "Sending"
        case "SENT": "Sent"
        case "FAILED": "Retrying"
        case "REJECTED": "Rejected"
        default: "Not sent"
        }
    }

    static func strava(_ s: String) -> String {
        switch s {
        case "UPLOADING": "Uploading"
        case "UPLOADED": "On Strava"
        case "FAILED": "Failed"
        case "SKIPPED": "Skipped"
        default: "Not uploaded"
        }
    }

    static func exportInFlight(_ s: String) -> Bool { s == "PENDING" || s == "SENDING" }
}
