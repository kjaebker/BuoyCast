import Foundation
import HealthKit
import os

/// Runs the heart-rate side of a workout on iPhone/iPad:
/// - With a Watch: starts the Watch app, receives its mirrored session and
///   forwards the heart rate it sends.
/// - Otherwise (or on iPad): runs a local workout session, which gets
///   heart rate from AirPods Pro 3.
/// Either way, samples go to the Pi's `/ws/hr` through `sink`.
@MainActor
final class HeartRateCoordinator: NSObject, ObservableObject {
    @Published private(set) var activeSource: HeartRateSample.Source?
    @Published private(set) var lastBPM: Int?
    @Published private(set) var problem: String?

    let store = HKHealthStore()
    var sink: HeartRateSink?

    private let prefs: Preferences
    private let local: LocalWorkout
    private var mirrored: HKWorkoutSession?
    private var watchFallback: Task<Void, Never>?
    private var running = false
    private let log = Logger(subsystem: "BuoyCast", category: "HeartRate")

    /// How long to wait for the Watch before using AirPods (Automatic).
    static let watchTimeout: Duration = .seconds(10)

    init(prefs: Preferences) {
        self.prefs = prefs
        self.local = LocalWorkout(store: store)
        super.init()
        local.onHeartRate = { [weak self] bpm in self?.forward(bpm, from: .airpods) }
        local.onFinished = { [weak self] in
            if self?.activeSource == .airpods { self?.activeSource = nil }
        }
        // Must be set at launch: iOS may launch the app in the background
        // just to hand it the Watch's session.
        store.workoutSessionMirroringStartHandler = { [weak self] session in
            Task { @MainActor in self?.attachMirrored(session) }
        }
    }

    func handle(_ action: WorkoutAction, distanceMeters: Double?) {
        switch action {
        case .start: Task { await start() }
        case .pause:
            send(.pause)
            local.pause()
        case .resume:
            send(.resume)
            local.resume()
        case .end:
            running = false
            watchFallback?.cancel()
            send(.end(save: prefs.saveToHealth, distanceMeters: distanceMeters))
            let save = prefs.saveToHealth
            Task { await local.end(save: save, distanceMeters: distanceMeters) }
        }
    }

    private func start() async {
        guard prefs.sendHeartRate, !running, HKHealthStore.isHealthDataAvailable() else { return }
        running = true
        problem = nil
        do {
            try await HealthAccess.request(store)
        } catch {
            problem = "Apple Health access is needed for heart rate."
            running = false
            return
        }
        switch prefs.heartRateDevice {
        case .airpods:
            await startLocal()
        case .watch, .automatic:
            do {
                try await store.startWatchApp(toHandle: LocalWorkout.rowingConfiguration)
                guard prefs.heartRateDevice == .automatic else { return }
                watchFallback = Task { [weak self] in
                    try? await Task.sleep(for: Self.watchTimeout)
                    guard !Task.isCancelled, let self, self.running, self.mirrored == nil else { return }
                    self.log.info("Watch didn't start; using AirPods")
                    await self.startLocal()
                }
            } catch {
                log.info("Watch app not started: \(error.localizedDescription)")
                if prefs.heartRateDevice == .automatic {
                    await startLocal()
                } else {
                    problem = "Couldn't start BuoyCast on your Apple Watch."
                }
            }
        }
    }

    private func startLocal() async {
        guard running, !local.isRunning else { return }
        do {
            try await local.start()
        } catch {
            log.error("Local workout failed: \(error.localizedDescription)")
            problem = "Couldn't start a workout for AirPods heart rate."
        }
    }

    private func attachMirrored(_ session: HKWorkoutSession) {
        log.info("Watch session mirrored")
        watchFallback?.cancel()
        mirrored = session
        session.delegate = self
        activeSource = .watch
        // The Watch wins; stop the AirPods session if the fallback already ran.
        if local.isRunning { Task { await local.end(save: false, distanceMeters: nil) } }
    }

    private func send(_ message: WatchMessage) {
        guard let s = mirrored, let data = try? message.encoded() else { return }
        s.sendToRemoteWorkoutSession(data: data) { [log] ok, error in
            if !ok { log.error("Send to Watch failed: \(error?.localizedDescription ?? "unknown")") }
        }
    }

    private func forward(_ bpm: Int, from source: HeartRateSample.Source) {
        let sample = HeartRateSample(bpm: bpm, rrIntervalsMs: nil, source: source)
        guard sample.isPlausible else { return }
        activeSource = source
        lastBPM = bpm
        sink?.send(sample)
    }

    fileprivate func mirroredEnded(_ session: HKWorkoutSession) {
        guard mirrored === session else { return }
        mirrored = nil
        if activeSource == .watch { activeSource = nil }
    }

    fileprivate func received(_ data: [Data]) {
        for d in data {
            if case .heartRate(let bpm)? = try? WatchMessage.decode(d) { forward(bpm, from: .watch) }
        }
    }
}

extension HeartRateCoordinator: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.mirroredEnded(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.mirroredEnded(workoutSession) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in self.received(data) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didDisconnectFromRemoteDeviceWithError error: Error?) {
        Task { @MainActor in self.mirroredEnded(workoutSession) }
    }
}
