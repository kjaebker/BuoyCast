import SwiftUI

/// The idle screen: device status, live numbers from the S4, an unfinished
/// workout to discard, and Start. Starts by itself 10 s after you begin
/// rowing unless you say "Not now".
struct HomeView: View {
    let openHistory: () -> Void
    let openSettings: () -> Void

    @EnvironmentObject private var model: AppModel
    @State private var recovery: WorkoutRecord?
    @State private var promptDismissed = false
    @State private var starting = false

    private var m: LiveMetrics? { model.metrics }
    private var stroking: Bool { (m?.strokeRate ?? 0) > 0 }

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ZStack {
            Background(paused: false)
            GeometryReader { geo in
            // iPad landscape: wider, with the live numbers in one row.
            let wide = sizeClass == .regular && geo.size.width > geo.size.height * 1.2
            VStack(spacing: 16) {
                topBar
                if !model.piConnected {
                    Banner(text: "Connection lost. Reconnecting to the rower…", tint: Theme.heart)
                }
                if let w = recovery {
                    RecoveryCard(workout: w) {
                        await model.perform { try await $0.discardRecovery(w.id) }
                        recovery = nil
                        model.workoutsChanged()
                    }
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Eyebrow(stroking ? "Rowing detected" : "Ready to row", tint: Theme.primary)
                            Text(stroking ? "Nice. Keep it going." : "Row with momentum")
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.foreground)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)

                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: wide ? 4 : 2),
                                  spacing: 12) {
                            StatTile(label: "Pace", value: Format.pace(m?.paceSPer500m), unit: "/500m",
                                     icon: "speedometer", tint: Theme.primary, size: wide ? 48 : 36)
                            StatTile(label: "Stroke", value: Format.whole(m?.strokeRate), unit: "spm",
                                     icon: "metronome", tint: Theme.teal, size: wide ? 48 : 36)
                            StatTile(label: "Power", value: Format.whole(m?.powerWatts), unit: "W",
                                     icon: "bolt.fill", tint: Theme.gold, size: wide ? 48 : 36)
                            StatTile(label: hrLabel, value: Format.whole(m?.heartRateBpm), unit: "bpm",
                                     icon: "heart.fill", tint: Theme.heart, size: wide ? 48 : 36)
                        }
                        .animation(.snappy, value: m)

                        Button(action: openHistory) {
                            Label("Workout history", systemImage: "clock.arrow.circlepath")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 64)
                        }
                        .buttonStyle(FilledButton(fill: Theme.card, text: Theme.foreground))
                    }
                }
                .scrollIndicators(.hidden)

                if let error = model.commandError {
                    Text(error).font(.footnote).foregroundStyle(Theme.heart)
                }
                BigButton(title: "Start workout", systemImage: "play.fill", busy: starting) { start() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: wide ? 1100 : 720)
            .frame(maxWidth: .infinity)
            }

            if stroking && !promptDismissed {
                RowingDetectedPrompt(onStart: start, onDismiss: { promptDismissed = true })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: stroking && !promptDismissed)
        .preferredColorScheme(.dark)
        .onChange(of: stroking) { _, now in if !now { promptDismissed = false } }
        .task(id: model.workoutsVersion) { await loadRecovery() }
        .task(id: model.piConnected) { await loadRecovery() }
    }

    private var hrLabel: String {
        switch m?.hrSource {
        case "watch": "Watch"
        case "airpods": "AirPods"
        case "tickr": "TICKR"
        default: "Heart"
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Pill(text: model.s4Connected ? "S4 live" : "S4 offline",
                 systemImage: model.s4Connected ? "dot.radiowaves.left.and.right" : "wifi.slash",
                 tint: Theme.teal, active: model.s4Connected)
            Pill(text: m?.heartRateBpm.map { "\($0) bpm" } ?? "HR waiting",
                 systemImage: m?.heartRateBpm == nil ? "heart.slash" : "heart.fill",
                 tint: Theme.heart, active: m?.heartRateBpm != nil)
            Spacer(minLength: 0)
            CircleIconButton(systemImage: "gearshape.fill", label: "Settings", action: openSettings)
        }
        .padding(.top, 4)
    }

    private func start() {
        promptDismissed = true
        starting = true
        Task {
            await model.perform { try await $0.startWorkout() }
            starting = false
        }
    }

    private func loadRecovery() async {
        guard let api = model.api else { return }
        recovery = try? await api.recoveryWorkout()
    }
}

struct Banner: View {
    let text: String
    var tint: Color = Theme.primary

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(tint.opacity(0.14)))
    }
}

private struct RecoveryCard: View {
    let workout: WorkoutRecord
    let discard: () async -> Void
    @State private var busy = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 2) {
                Text("Unfinished workout from \(workout.startedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.subheadline.weight(.semibold))
                Text("\(Format.meters(workout.totalDistanceM)) m · \(Format.time(workout.elapsedSeconds)) · \(workout.totalStrokes) strokes")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
            Button {
                busy = true
                Task { await discard(); busy = false }
            } label: {
                Text(busy ? "…" : "Discard").font(.subheadline.weight(.bold)).frame(minWidth: 84, minHeight: 48)
            }
            .buttonStyle(FilledButton(fill: Theme.gold.opacity(0.18), text: Theme.gold))
        }
        .padding(14)
        .background(Card(tint: Theme.gold))
    }
}

/// Counts down and starts the workout unless dismissed.
private struct RowingDetectedPrompt: View {
    static let countdown = 10
    let onStart: () -> Void
    let onDismiss: () -> Void
    @State private var remaining = RowingDetectedPrompt.countdown

    var body: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Rowing detected", systemImage: "waveform.path.ecg")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.foreground)
                    Spacer()
                    Button(action: onDismiss) {
                        Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                    }
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityLabel("Not now")
                }
                Text("Workout starts automatically in \(remaining)s.")
                    .foregroundStyle(Theme.mutedForeground)
                    .contentTransition(.numericText(countsDown: true))
                ProgressView(value: Double(remaining), total: Double(Self.countdown))
                    .tint(Theme.primary)
                    .animation(.linear(duration: 1), value: remaining)
                BigButton(title: "Start now", systemImage: "play.fill", action: onStart)
                Button("Not now", action: onDismiss)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(20)
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.card)
                .shadow(color: .black.opacity(0.5), radius: 30))
            .padding(16)
            .frame(maxWidth: 560)
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                withAnimation { remaining -= 1 }
            }
            onStart()
        }
    }
}
