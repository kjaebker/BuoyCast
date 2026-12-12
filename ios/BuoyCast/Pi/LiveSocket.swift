import Foundation
import os

/// The app's own `WS /ws/live` connection (separate from the web view's),
/// used to follow the workout state. Reads `/api/status` on every
/// (re)connect so a missed event can't leave it out of step.
final class LiveSocket {
    private let base: URL
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var pingTimer: Timer?
    private var stopped = true
    private let log = Logger(subsystem: "BuoyCast", category: "LiveSocket")

    /// Called on the main queue.
    var onEvent: ((LiveEvent) -> Void)?
    /// Called on the main queue: true once connected, false when it drops.
    var onConnected: ((Bool) -> Void)?
    /// Called on the main queue with `/api/status` after every (re)connect.
    var onStatus: ((PiSystemStatus) -> Void)?

    init(base: URL, session: URLSession = .shared) {
        self.base = base
        self.session = session
    }

    func start() {
        guard stopped else { return }
        stopped = false
        connect()
    }

    func stop() {
        stopped = true
        pingTimer?.invalidate()
        pingTimer = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
    }

    private func connect() {
        guard !stopped, let wsURL = PiAddress.webSocketURL(base: base, path: "/ws/live") else { return }
        let t = session.webSocketTask(with: wsURL)
        task = t
        t.resume()
        receive(on: t)
        readStatus()
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            t.sendPing { error in
                if error != nil { DispatchQueue.main.async { self?.dropped(t) } }
            }
        }
    }

    private func readStatus() {
        let url = base.appending(path: "api/status")
        session.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let status = try? PiAPI.decoder.decode(PiSystemStatus.self, from: data) else { return }
            DispatchQueue.main.async {
                self?.onConnected?(true)
                self?.onStatus?(status)
                self?.onEvent?(.workoutState(status.workoutState))
            }
        }.resume()
    }

    private func receive(on t: URLSessionWebSocketTask) {
        t.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.task === t else { return }
                switch result {
                case .success(.string(let text)):
                    if let event = LiveMessage.parse(text) { self.onEvent?(event) }
                    self.receive(on: t)
                case .success:
                    self.receive(on: t)
                case .failure(let error):
                    self.log.debug("/ws/live dropped: \(error.localizedDescription)")
                    self.dropped(t)
                }
            }
        }
    }

    private func dropped(_ t: URLSessionWebSocketTask) {
        guard task === t else { return }
        task = nil
        t.cancel()
        onConnected?(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.connect() }
    }
}
