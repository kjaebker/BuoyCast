import Foundation
import os

/// Where heart-rate samples go. The real one is `HRSocket`; tests use fakes.
protocol HeartRateSink: AnyObject {
    func send(_ sample: HeartRateSample)
}

/// `WS /ws/hr`: sends one JSON message per reading. Connects on first use
/// and reconnects on the next sample after a failure.
final class HRSocket: HeartRateSink {
    private let url: URL
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private let encoder = JSONEncoder()
    private let log = Logger(subsystem: "BuoyCast", category: "HRSocket")

    init(url: URL, session: URLSession = .shared) {
        self.url = url
        self.session = session
    }

    func send(_ sample: HeartRateSample) {
        guard let data = try? encoder.encode(sample), let text = String(data: data, encoding: .utf8) else { return }
        let t = connectedTask()
        t.send(.string(text)) { [weak self] error in
            if let error {
                self?.log.debug("HR send failed: \(error.localizedDescription)")
                DispatchQueue.main.async { if self?.task === t { self?.task = nil } }
            }
        }
    }

    func close() {
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
    }

    private func connectedTask() -> URLSessionWebSocketTask {
        if let t = task, t.state == .running { return t }
        let t = session.webSocketTask(with: url)
        task = t
        t.resume()
        receive(on: t)
        return t
    }

    /// The Pi only ever replies with errors; log them.
    private func receive(on t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(.string(let text)):
                self.log.error("Pi rejected HR sample: \(text)")
                self.receive(on: t)
            case .success:
                self.receive(on: t)
            case .failure:
                DispatchQueue.main.async { if self.task === t { self.task = nil } }
            }
        }
    }
}
