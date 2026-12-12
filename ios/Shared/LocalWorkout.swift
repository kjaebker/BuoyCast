import Foundation
import HealthKit
import os

/// An indoor rowing `HKWorkoutSession` + `HKLiveWorkoutBuilder` running on
/// this device. The Watch uses it (mirrored to the iPhone); the iPhone and
/// iPad use it directly to read AirPods heart rate.
@MainActor
final class LocalWorkout: NSObject {
    private let store: HKHealthStore
    private nonisolated let log = Logger(subsystem: "BuoyCast", category: "LocalWorkout")
    private(set) var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    /// Called with each new heart-rate reading.
    var onHeartRate: ((Int) -> Void)?
    /// Called with data the companion device sent (Watch only).
    var onRemoteData: ((Data) -> Void)?
    /// Called when the session stops for good.
    var onFinished: (() -> Void)?

    init(store: HKHealthStore) {
        self.store = store
    }

    var isRunning: Bool { session != nil }

    nonisolated static var rowingConfiguration: HKWorkoutConfiguration {
        let c = HKWorkoutConfiguration()
        c.activityType = .rowing
        c.locationType = .indoor
        return c
    }

    func start(configuration: HKWorkoutConfiguration = LocalWorkout.rowingConfiguration,
               mirrorToCompanion: Bool = false) async throws {
        guard session == nil else { return }
        let s = try HKWorkoutSession(healthStore: store, configuration: configuration)
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        s.delegate = self
        b.delegate = self
        session = s
        builder = b

        #if os(watchOS)
        if mirrorToCompanion {
            do {
                try await s.startMirroringToCompanionDevice()
            } catch {
                // Still useful on its own (rings, Health), just not relayed.
                log.error("Mirroring to iPhone failed: \(error.localizedDescription)")
            }
        }
        #endif

        let startDate = Date()
        s.startActivity(with: startDate)
        try await b.beginCollection(at: startDate)
        log.info("Rowing workout started")
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    /// Ends the workout. With `save`, it goes to Apple Health with the
    /// rowed distance; otherwise it is discarded and nothing is stored.
    func end(save: Bool, distanceMeters: Double?) async {
        guard let s = session, let b = builder else { return }
        session = nil
        builder = nil
        let endDate = Date()
        s.end()
        do {
            try await b.endCollection(at: endDate)
            if save {
                if let d = distanceMeters, d > 0, let start = b.startDate {
                    let sample = HKQuantitySample(
                        type: HKQuantityType(.distanceRowing),
                        quantity: HKQuantity(unit: .meter(), doubleValue: d),
                        start: start,
                        end: endDate
                    )
                    try await b.addSamples([sample])
                }
                _ = try await b.finishWorkout()
                log.info("Workout saved to Apple Health")
            } else {
                b.discardWorkout()
                log.info("Workout discarded (Save to Apple Health is off)")
            }
        } catch {
            log.error("Ending workout failed: \(error.localizedDescription)")
        }
        onFinished?()
    }

    /// Sends data to the companion device's mirrored session (Watch → iPhone).
    func sendToCompanion(_ data: Data) {
        session?.sendToRemoteWorkoutSession(data: data) { [log] ok, error in
            if !ok { log.debug("Send to companion failed: \(error?.localizedDescription ?? "unknown")") }
        }
    }
}

extension LocalWorkout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                        didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState,
                        date: Date) {
        log.debug("Session state \(fromState.rawValue) → \(toState.rawValue)")
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        log.error("Workout session failed: \(error.localizedDescription)")
        Task { @MainActor in
            self.session = nil
            self.builder = nil
            self.onFinished?()
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                        didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        Task { @MainActor in
            for d in data { self.onRemoteData?(d) }
        }
    }
}

extension LocalWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                        didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hrType = HKQuantityType(.heartRate)
        guard collectedTypes.contains(hrType),
              let q = workoutBuilder.statistics(for: hrType)?.mostRecentQuantity() else { return }
        let bpm = Int(q.doubleValue(for: .count().unitDivided(by: .minute())).rounded())
        Task { @MainActor in self.onHeartRate?(bpm) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

enum HealthAccess {
    /// What both apps ask for. Reading heart rate needs permission even when
    /// workouts aren't saved, because the session can't run without it.
    static let share: Set<HKSampleType> = [
        HKObjectType.workoutType(),
        HKQuantityType(.heartRate),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.distanceRowing),
    ]
    static let read: Set<HKObjectType> = [
        HKQuantityType(.heartRate),
        HKQuantityType(.activeEnergyBurned),
        HKObjectType.activitySummaryType(),
    ]

    static func request(_ store: HKHealthStore) async throws {
        try await store.requestAuthorization(toShare: share, read: read)
    }
}
