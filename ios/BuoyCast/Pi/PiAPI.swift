import Foundation

/// The Pi's HTTP API. Native requests send no Origin header, which the Pi's
/// cross-site guard allows (see SECURITY.md).
struct PiAPI: Sendable {
    struct Failure: LocalizedError {
        let status: Int
        let detail: String?
        var errorDescription: String? { detail ?? "BuoyCast answered \(status)" }
    }

    let base: URL
    var session: URLSession = .shared

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = parseDate(s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "Bad date \(s)"))
            }
            return date
        }
        return d
    }()

    /// Python's isoformat: microseconds, "Z" or "+00:00", sometimes no zone.
    static func parseDate(_ raw: String) -> Date? {
        var s = raw.replacing(/\.(\d{3})\d+/) { ".\($0.1)" }
        if !s.contains("Z"), s.range(of: #"[+-]\d{2}:?\d{2}$"#, options: .regularExpression) == nil {
            s += "Z"
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    // MARK: Transport

    private func request(_ method: String, _ path: String, query: [URLQueryItem] = [],
                         body: (any Encodable)? = nil, timeout: TimeInterval = 8) async throws -> Data {
        var c = URLComponents(url: base.appending(path: "api/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        var r = URLRequest(url: c.url!)
        r.httpMethod = method
        r.timeoutInterval = timeout
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let e = JSONEncoder()
            e.keyEncodingStrategy = .convertToSnakeCase
            r.httpBody = try e.encode(body)
        }
        let (data, response) = try await session.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw Failure(status: status, detail: detail)
        }
        return data
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try Self.decoder.decode(T.self, from: await request("GET", path, query: query))
    }

    private func call(_ method: String, _ path: String, body: (any Encodable)? = nil) async throws {
        _ = try await request(method, path, body: body)
    }

    // MARK: Status and workout control

    func status() async throws -> PiSystemStatus { try await get("status") }

    /// Starts a workout, clearing a stuck state first if the Pi refuses (409).
    func startWorkout() async throws {
        do {
            try await call("POST", "workout/start")
        } catch let e as Failure where e.status == 409 {
            try await call("POST", "workout/force-reset")
            try await call("POST", "workout/start")
        }
    }

    func pauseWorkout() async throws { try await call("POST", "workout/pause") }
    func resumeWorkout() async throws { try await call("POST", "workout/resume") }
    func endWorkout() async throws { try await call("POST", "workout/end") }
    /// SUMMARY → IDLE after the completion screen.
    func resetWorkout() async throws { try await call("POST", "workout/reset") }
    func forceResetWorkout() async throws { try await call("POST", "workout/force-reset") }

    // MARK: Workouts

    func workouts(limit: Int = 20, offset: Int = 0) async throws -> [WorkoutRecord] {
        try await get("workouts", query: [.init(name: "limit", value: "\(limit)"),
                                          .init(name: "offset", value: "\(offset)")])
    }

    func workout(_ id: String) async throws -> WorkoutRecord { try await get("workouts/\(id)") }
    func strokes(_ id: String) async throws -> [StrokeRecord] { try await get("workouts/\(id)/strokes") }
    func deleteWorkout(_ id: String) async throws { try await call("DELETE", "workouts/\(id)") }

    func uploadToStrava(_ id: String, includeHR: Bool) async throws {
        struct Body: Encodable { let includeHr: Bool }
        try await call("POST", "workouts/\(id)/upload", body: Body(includeHr: includeHR))
    }

    func skipStrava(_ id: String) async throws { try await call("POST", "workouts/\(id)/skip") }
    func export(_ id: String) async throws { try await call("POST", "workouts/\(id)/export") }

    func recoveryWorkout() async throws -> WorkoutRecord? {
        struct R: Decodable { let workout: WorkoutRecord? }
        let r: R = try await get("recovery")
        return r.workout
    }

    func discardRecovery(_ id: String) async throws { try await call("POST", "recovery/\(id)/discard") }

    // MARK: Integrations and settings

    func stravaStatus() async throws -> StravaStatus { try await get("strava/status") }

    func stravaAuthURL() async throws -> URL {
        struct R: Decodable { let authUrl: URL }
        let r: R = try await get("strava/auth")
        return r.authUrl
    }

    func disconnectStrava() async throws { try await call("DELETE", "strava/auth") }
    func exportInfo() async throws -> ExportInfo { try await get("export/status") }
    func settings() async throws -> PiSettings { try await get("settings") }

    func updateSettings(includeHR: Bool? = nil, preferredHRSource: String? = nil) async throws {
        struct Body: Encodable { let includeHrInStravaUpload: Bool?; let preferredHrSource: String? }
        try await call("PUT", "settings", body: Body(includeHrInStravaUpload: includeHR,
                                                     preferredHrSource: preferredHRSource))
    }

    // MARK: Devices and system

    func resetS4() async throws { try await call("POST", "s4/reset") }
    func connectTICKR() async throws { try await call("POST", "hr/connect") }
    func disconnectTICKR() async throws { try await call("POST", "hr/disconnect") }

    func checkForUpdate() async throws -> UpdateInfo {
        try Self.decoder.decode(UpdateInfo.self,
                                from: await request("GET", "system/update/check", timeout: 20))
    }

    func installUpdate() async throws { try await call("POST", "system/update") }
    func restartService() async throws { try await call("POST", "system/restart-service") }
    func reboot() async throws { try await call("POST", "system/restart") }

    func logs(lines: Int = 200) async throws -> String {
        struct R: Decodable { let logs: String }
        let r: R = try await get("logs", query: [.init(name: "lines", value: "\(lines)")])
        return r.logs
    }
}
