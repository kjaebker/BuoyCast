import SwiftUI

struct WatchView: View {
    @EnvironmentObject private var manager: WatchWorkoutManager

    var body: some View {
        if manager.isRunning {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "heart.fill").foregroundStyle(.red)
                        Text(manager.bpm.map(String.init) ?? "--")
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("bpm").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let start = manager.startDate {
                        Text(start, style: .timer)
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(.yellow)
                    }
                    Text(manager.isPaused ? "Paused" : "Sending to BuoyCast")
                        .font(.footnote)
                        .foregroundStyle(manager.isPaused ? .orange : .green)
                    Button("End", role: .destructive) { Task { await manager.stopFromWatch() } }
                        .padding(.top, 4)
                }
                .id(context.date)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "figure.rower")
                    .font(.system(size: 40))
                    .foregroundStyle(.cyan)
                Text("Starts when you row").font(.headline)
                Text("BuoyCast on your iPhone starts this when the rower does.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if let problem = manager.problem {
                    Text(problem).font(.footnote).foregroundStyle(.red)
                }
                Button("Start now") { Task { await manager.start() } }
            }
            .padding()
        }
    }
}
