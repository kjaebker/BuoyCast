import SwiftUI
import UIKit

/// Wires the pieces together: the Pi connection, the workout follower,
/// heart rate, the Live Activity, the native workout screen and keep-awake.
@MainActor
final class AppModel: ObservableObject {
    let prefs = Preferences()
    lazy var heartRate = HeartRateCoordinator(prefs: prefs)

    @Published private(set) var piConnected = false
    @Published private(set) var workoutState: PiWorkoutState = .idle
    @Published private(set) var metrics: LiveMetrics?
    @Published private(set) var recorder = WorkoutRecorder()
    /// The split completed most recently (drives the banner and haptic).
    @Published private(set) var lastSplit: Split?
    @Published private(set) var commandError: String?
    @Published var showingSettings = false
    /// The rower chose the web dashboard during this workout.
    @Published var showWebDuringWorkout = false

    private var follower = WorkoutFollower()
    private var live: LiveSocket?
    private var hrSocket: HRSocket?
    private var client: PiClient?
    private let liveActivity = LiveActivityController()

    init() {
        _ = heartRate  // registers the Watch mirroring handler at launch
        if let url = prefs.piURL { connect(to: url) }
    }

    var showNativeWorkout: Bool {
        prefs.nativeWorkoutScreen && workoutState.isRunning && !showWebDuringWorkout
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
        client = nil
        piConnected = false
        prefs.piURL = nil
    }

    func send(_ command: PiClient.Command) async {
        guard let client else { return }
        commandError = nil
        do {
            try await client.send(command)
        } catch {
            commandError = error.localizedDescription
        }
    }

    private func connect(to url: URL) {
        live?.stop()
        hrSocket?.close()
        client = PiClient(base: url)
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
        case .metrics(let m):
            metrics = m
            guard workoutState.isRunning else { return }
            if let split = recorder.add(m) { lastSplit = split }
            liveActivity.update(metrics: m, paused: workoutState == .paused)
        case .workoutState(let state):
            let actions = follower.update(to: state)
            workoutState = state
            for action in actions { apply(action) }
            // Keep the screen on while rowing (the web Wake Lock is unreliable on iOS).
            UIApplication.shared.isIdleTimerDisabled = state.isRunning
        }
    }

    private func apply(_ action: WorkoutAction) {
        switch action {
        case .start:
            recorder.reset()
            lastSplit = nil
            showWebDuringWorkout = false
            if prefs.liveActivity {
                liveActivity.start(rowerName: prefs.piURL?.host() ?? "BuoyCast", metrics: nil, paused: false)
            }
        case .pause, .resume:
            liveActivity.update(metrics: metrics, paused: action == .pause)
        case .end:
            liveActivity.end(metrics: metrics)
        }
        heartRate.handle(action, distanceMeters: metrics?.distanceM)
    }
}
