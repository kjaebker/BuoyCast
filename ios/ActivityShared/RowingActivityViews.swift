import SwiftUI

// Live Activity views, shared so the app's tests can render them.

/// Counts up on its own while rowing; frozen while paused or finished.
struct ElapsedText: View {
    let state: RowingActivityAttributes.ContentState

    var body: some View {
        if state.isPaused || state.isFinished {
            Text(Format.time(state.elapsedSeconds))
        } else {
            Text(timerInterval: state.timerStart...Date.distantFuture, countsDown: false)
        }
    }
}

struct LockScreenView: View {
    let state: RowingActivityAttributes.ContentState
    let rower: String

    private var status: (String, Color) {
        if state.isFinished { return ("FINISHED", Theme.green) }
        if state.isPaused { return ("PAUSED", Theme.gold) }
        return ("ROWING", Theme.primary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(status.0, systemImage: state.isFinished ? "flag.checkered" : "figure.rower")
                    .font(.caption.weight(.heavy))
                    .tracking(1.5)
                    .foregroundStyle(status.1)
                Spacer()
                Text("BuoyCast").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedForeground)
            }
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(state.isFinished ? "TIME" : "PACE /500M")
                        .font(.caption2.weight(.bold)).foregroundStyle(Theme.mutedForeground)
                    Group {
                        if state.isFinished {
                            Text(Format.time(state.elapsedSeconds))
                        } else {
                            Text(Format.pace(state.paceSPer500m))
                        }
                    }
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.primary)
                }
                Spacer()
                if let hr = state.heartRate {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(state.heartRateSourceLabel?.uppercased() ?? "HEART")
                            .font(.caption2.weight(.bold)).foregroundStyle(Theme.mutedForeground)
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill").font(.title3)
                            Text("\(hr)").monospacedDigit()
                        }
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.heart)
                    }
                }
            }
            HStack(spacing: 18) {
                if !state.isFinished {
                    Label { ElapsedText(state: state) } icon: { Image(systemName: "stopwatch") }
                }
                Label("\(Format.meters(state.distanceMeters)) m", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                if state.isFinished, let d = state.distanceMeters, d > 0, state.elapsedSeconds > 0 {
                    Label("\(Format.pace(Double(state.elapsedSeconds) / d * 500)) avg /500m", systemImage: "speedometer")
                        .foregroundStyle(Theme.primary)
                }
                if !state.isFinished, state.strokeRate != nil {
                    Label("\(Format.whole(state.strokeRate)) spm", systemImage: "metronome")
                        .foregroundStyle(Theme.teal)
                }
            }
            .font(.headline.monospacedDigit())
            .foregroundStyle(Theme.foreground)
        }
        .padding(16)
    }
}
