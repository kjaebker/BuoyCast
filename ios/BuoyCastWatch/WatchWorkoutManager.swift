import Foundation
import HealthKit
import os

/// Runs the rowing workout on the Watch, mirrors it to the iPhone, sends
/// heart rate about once a second, and follows the iPhone's pause/resume/end.
@MainActor
final class WatchWorkoutManager: ObservableObject {
    static let shared = WatchWorkoutManager()

    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false
    @Published private(set) var bpm: Int?
    @Published private(set) var startDate: Date?
    @Published private(set) var problem: String?

    private let store = HKHealthStore()
    private lazy var workout = LocalWorkout(store: store)
    private let log = Logger(subsystem: "BuoyCast", category: "Watch")

    private init() {}

    func start(_ configuration: HKWorkoutConfiguration = LocalWorkout.rowingConfiguration) async {
        guard !workout.isRunning else { return }
        problem = nil
        do {
            try await HealthAccess.request(store)
            workout.onHeartRate = { [weak self] bpm in self?.heartRate(bpm) }
            workout.onRemoteData = { [weak self] data in self?.received(data) }
            workout.onFinished = { [weak self] in self?.finished() }
            try await workout.start(configuration: configuration, mirrorToCompanion: true)
            isRunning = true
            isPaused = false
            startDate = Date()
        } catch {
            log.error("Couldn't start workout: \(error.localizedDescription)")
            problem = "Couldn't start the workout."
        }
    }

    /// Ending from the Watch itself: the Pi doesn't know, so don't save
    /// unless the iPhone asks (it sends `.end(save:)` when the Pi ends).
    func stopFromWatch() async {
        await workout.end(save: false, distanceMeters: nil)
    }

    private func heartRate(_ value: Int) {
        bpm = value
        if let data = try? WatchMessage.heartRate(bpm: value).encoded() {
            workout.sendToCompanion(data)
        }
    }

    private func received(_ data: Data) {
        guard let message = try? WatchMessage.decode(data) else { return }
        switch message {
        case .pause:
            workout.pause()
            isPaused = true
        case .resume:
            workout.resume()
            isPaused = false
        case .end(let save, let distance):
            Task { await workout.end(save: save, distanceMeters: distance) }
        case .heartRate:
            break
        }
    }

    private func finished() {
        isRunning = false
        isPaused = false
        bpm = nil
        startDate = nil
    }
}
