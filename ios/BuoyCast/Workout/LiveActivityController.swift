import ActivityKit
import Foundation
import os

/// Decides what the Live Activity shows and when to update it.
enum LiveActivityPlanner {
    typealias State = RowingActivityAttributes.ContentState

    /// Updates more often than this add nothing (the clock ticks on its
    /// own) and count against iOS's update budget.
    static let minInterval: TimeInterval = 5

    static func state(from m: LiveMetrics?, paused: Bool, now: Date, previous: State?) -> State {
        let elapsed = m?.elapsedSeconds ?? previous?.elapsedSeconds ?? 0
        var timerStart = now.addingTimeInterval(-Double(elapsed))
        // Keep the previous start unless it drifted, so the clock doesn't jitter.
        if let p = previous, !p.isPaused, abs(p.timerStart.timeIntervalSince(timerStart)) < 2 {
            timerStart = p.timerStart
        }
        return State(
            isPaused: paused,
            timerStart: timerStart,
            elapsedSeconds: elapsed,
            distanceMeters: m?.distanceM ?? previous?.distanceMeters,
            paceSPer500m: paused ? nil : m?.paceSPer500m,
            strokeRate: paused ? nil : m?.strokeRate,
            heartRate: m?.heartRateBpm,
            heartRateSource: m?.heartRateBpm == nil ? nil : m?.hrSource
        )
    }

    static func shouldSend(_ new: State, last: State?, lastSent: Date?, now: Date) -> Bool {
        guard let last, let lastSent else { return true }
        if new.isPaused != last.isPaused { return true }
        return now.timeIntervalSince(lastSent) >= minInterval && new != last
    }
}

/// Starts, updates and ends the row's Live Activity.
@MainActor
final class LiveActivityController {
    private var activity: Activity<RowingActivityAttributes>?
    private var last: LiveActivityPlanner.State?
    private var lastSent: Date?
    private let log = Logger(subsystem: "BuoyCast", category: "LiveActivity")

    func start(rowerName: String, metrics: LiveMetrics?, paused: Bool) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Leftovers from a crash or a force-quit.
        for old in Activity<RowingActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        let state = LiveActivityPlanner.state(from: metrics, paused: paused, now: .now, previous: nil)
        do {
            activity = try Activity.request(
                attributes: RowingActivityAttributes(rowerName: rowerName),
                content: .init(state: state, staleDate: nil)
            )
            last = state
            lastSent = .now
        } catch {
            log.error("Live Activity not started: \(error.localizedDescription)")
        }
    }

    func update(metrics: LiveMetrics?, paused: Bool) {
        guard let activity else { return }
        let now = Date()
        let state = LiveActivityPlanner.state(from: metrics, paused: paused, now: now, previous: last)
        guard LiveActivityPlanner.shouldSend(state, last: last, lastSent: lastSent, now: now) else { return }
        last = state
        lastSent = now
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    /// Leaves the finished row on the Lock Screen for a while.
    func end(metrics: LiveMetrics?) {
        guard let activity else { return }
        var state = LiveActivityPlanner.state(from: metrics, paused: true, now: .now, previous: last)
        state.heartRate = nil
        state.heartRateSource = nil
        state.isFinished = true
        self.activity = nil
        last = nil
        lastSent = nil
        Task {
            await activity.end(.init(state: state, staleDate: nil),
                               dismissalPolicy: .after(.now.addingTimeInterval(15 * 60)))
        }
    }
}
