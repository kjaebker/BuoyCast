import Foundation

/// What the heart-rate side should do when the Pi's workout state changes.
enum WorkoutAction: Equatable, Sendable {
    case start
    case pause
    case resume
    case end
}

/// Turns Pi workout states (events, or a status read after reconnecting)
/// into start/pause/resume/end actions. Repeated or skipped states are
/// handled, so a dropped connection can't leave the Watch workout running.
struct WorkoutFollower {
    private(set) var state: PiWorkoutState = .idle

    mutating func update(to new: PiWorkoutState) -> [WorkoutAction] {
        let old = state
        state = new
        switch (old, new) {
        case (.idle, .active), (.summary, .active): return [.start]
        case (.idle, .paused), (.summary, .paused): return [.start, .pause]
        case (.active, .paused): return [.pause]
        case (.paused, .active): return [.resume]
        case (.active, .idle), (.active, .summary), (.paused, .idle), (.paused, .summary): return [.end]
        default: return []
        }
    }
}
