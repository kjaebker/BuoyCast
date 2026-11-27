import SwiftUI
import UIKit

/// Wires the pieces together: the Pi connection, the workout follower,
/// heart rate, and keep-awake.
@MainActor
final class AppModel: ObservableObject {
    let prefs = Preferences()
    lazy var heartRate = HeartRateCoordinator(prefs: prefs)

    @Published private(set) var piConnected = false
    @Published private(set) var workoutState: PiWorkoutState = .idle
    @Published var showingSettings = false

    private var follower = WorkoutFollower()
    private var live: LiveSocket?
    private var hrSocket: HRSocket?
    private var distanceMeters: Double?

    init() {
        _ = heartRate  // registers the Watch mirroring handler at launch
        if let url = prefs.piURL { connect(to: url) }
    }

    func choosePi(_ url: URL) {
        prefs.piURL = url
        connect(to: url)
    }

    func forgetPi() {
        live?.stop()
        live = nil
        hrSocket?.close()
        hrSocket = nil
        heartRate.sink = nil
        piConnected = false
        prefs.piURL = nil
    }

    private func connect(to url: URL) {
        live?.stop()
        hrSocket?.close()
        if let hrURL = PiAddress.webSocketURL(base: url, path: "/ws/hr") {
            let s = HRSocket(url: hrURL)
            hrSocket = s
            heartRate.sink = s
        }
        let l = LiveSocket(base: url)
        l.onConnected = { [weak self] up in self?.piConnected = up }
        l.onEvent = { [weak self] event in self?.handle(event) }
        live = l
        l.start()
    }

    private func handle(_ event: LiveEvent) {
        switch event {
        case .distance(let d):
            distanceMeters = d
        case .workoutState(let state):
            let actions = follower.update(to: state)
            workoutState = state
            for action in actions {
                if action == .start { distanceMeters = nil }
                heartRate.handle(action, distanceMeters: distanceMeters)
            }
            // Keep the screen on while rowing (the web Wake Lock is unreliable on iOS).
            UIApplication.shared.isIdleTimerDisabled = state.isRunning
        }
    }
}
