import SwiftUI
import UIKit

/// Wires the pieces together: the Pi connection, the workout follower,
/// heart rate, the Live Activity and keep-awake.
@MainActor
final class AppModel: ObservableObject {
    let prefs = Preferences()
    lazy var heartRate = HeartRateCoordinator(prefs: prefs)

    @Published private(set) var api: PiAPI?
    @Published private(set) var piConnected = false
    @Published private(set) var s4Connected = false
    @Published private(set) var tickrConnected = false
    @Published private(set) var workoutState: PiWorkoutState = .idle
    @Published private(set) var metrics: LiveMetrics?
    @Published private(set) var recorder = WorkoutRecorder()
    /// The split completed most recently (drives the banner and haptic).
    @Published private(set) var lastSplit: Split?
    @Published private(set) var commandError: String?
    /// Bumped when workouts change (ended, deleted), so lists reload.
    @Published private(set) var workoutsVersion = 0

    private var follower = WorkoutFollower()
    private var live: LiveSocket?
    private var hrSocket: HRSocket?
    private let liveActivity = LiveActivityController()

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
        api = nil
        piConnected = false
        prefs.piURL = nil
    }

    /// Runs a Pi command, keeping its error for the UI.
    @discardableResult
    func perform(_ command: (PiAPI) async throws -> Void) async -> Bool {
        guard let api else { return false }
        commandError = nil
        do {
            try await command(api)
            return true
        } catch {
            commandError = error.localizedDescription
            return false
        }
    }

    /// Leaves the completion screen: SUMMARY → IDLE (the Pi sends no event for it).
    func finishSummary() async {
        await perform { try await $0.resetWorkout() }
        handle(.workoutState(.idle))
    }

    func workoutsChanged() { workoutsVersion += 1 }

    private func connect(to url: URL) {
        live?.stop()
        hrSocket?.close()
        api = PiAPI(base: url)
        if let hrURL = PiAddress.webSocketURL(base: url, path: "/ws/hr") {
            let s = HRSocket(url: hrURL)
            hrSocket = s
            heartRate.sink = s
        }
        let l = LiveSocket(base: url)
        l.onConnected = { [weak self] up in self?.piConnected = up }
        l.onStatus = { [weak self] status in
            self?.s4Connected = status.s4Connected
            self?.tickrConnected = status.tickrConnected
        }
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
        case .s4Connected(let up):
            s4Connected = up
        case .tickrConnected(let up):
            tickrConnected = up
        case .workoutState(let state):
            let actions = follower.update(to: state)
            workoutState = state
            for action in actions { apply(action) }
            // Keep the screen on while rowing.
            UIApplication.shared.isIdleTimerDisabled = state.isRunning
        }
    }

    private func apply(_ action: WorkoutAction) {
        switch action {
        case .start:
            recorder.reset()
            lastSplit = nil
            if prefs.liveActivity {
                liveActivity.start(rowerName: prefs.piURL?.host() ?? "BuoyCast", metrics: nil, paused: false)
            }
        case .pause, .resume:
            liveActivity.update(metrics: metrics, paused: action == .pause)
        case .end:
            liveActivity.end(metrics: metrics)
            workoutsChanged()
        }
        heartRate.handle(action, distanceMeters: metrics?.distanceM)
    }
}
