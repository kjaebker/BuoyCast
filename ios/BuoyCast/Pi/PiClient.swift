import Foundation

/// Workout controls on the Pi (`POST /api/workout/...`). Native requests
/// send no Origin header, which the Pi's cross-site guard allows.
struct PiClient {
    enum Command: String {
        case pause, resume, end
    }

    struct Failure: LocalizedError {
        let status: Int
        let detail: String?
        var errorDescription: String? { detail ?? "BuoyCast answered \(status)" }
    }

    let base: URL
    var session: URLSession = .shared

    func send(_ command: Command) async throws {
        var request = URLRequest(url: base.appending(path: "api/workout/\(command.rawValue)"))
        request.httpMethod = "POST"
        request.timeoutInterval = 5
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw Failure(status: status, detail: detail)
        }
    }
}
