import Charts
import SwiftUI

/// The native live workout screen, shown instead of the web dashboard while
/// a workout is ACTIVE or PAUSED. Built for a glance between strokes at arm's
/// length: pace biggest, then time and distance, then the rest.
struct WorkoutScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var confirmingEnd = false
    @State private var splitBanner: Split?
    @State private var busy = false

    private var m: LiveMetrics? { model.metrics }
    private var paused: Bool { model.workoutState == .paused }

    var body: some View {
        ZStack(alignment: .top) {
            Background(paused: paused)

            VStack(spacing: 16) {
                Header(paused: paused, metrics: m) {
                    withAnimation(.snappy) { model.showWebDuringWorkout = true }
                }
                if sizeClass == .regular {
                    GeometryReader { geo in
                        if geo.size.width > geo.size.height * 1.2 {
                            // Landscape: metrics left, chart and splits right.
                            HStack(alignment: .top, spacing: 20) {
                                VStack(spacing: 16) {
                                    hero
                                    tiles
                                }
                                .frame(maxWidth: .infinity)
                                VStack(spacing: 16) {
                                    ChartCard(samples: model.recorder.samples, height: nil)
                                    SplitsCard(splits: model.recorder.splits)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            // Portrait: one column, chart and splits share the bottom.
                            VStack(spacing: 16) {
                                hero
                                tiles
                                HStack(alignment: .top, spacing: 16) {
                                    ChartCard(samples: model.recorder.samples, height: nil)
                                        .frame(maxWidth: .infinity)
                                    SplitsCard(splits: model.recorder.splits)
                                        .frame(width: geo.size.width * 0.34)
                                }
                                .frame(maxHeight: .infinity)
                            }
                        }
                    }
                } else {
                    hero
                    tiles
                    ChartCard(samples: model.recorder.samples, height: 130)
                    Spacer(minLength: 0)
                }
                controls
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            if let split = splitBanner {
                SplitBanner(split: split)
                    .padding(.top, 2)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: model.lastSplit)
        .onChange(of: model.lastSplit) { _, split in
            guard let split else { return }
            withAnimation(.spring(duration: 0.4)) { splitBanner = split }
            Task {
                try? await Task.sleep(for: .seconds(6))
                withAnimation(.easeOut) { if splitBanner == split { splitBanner = nil } }
            }
        }
        .confirmationDialog("End this workout?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("End workout", role: .destructive) { run(.end) }
        } message: {
            Text("It's saved and sent wherever you've set up.")
        }
    }

    // MARK: Sections

    private var hero: some View {
        VStack(spacing: 6) {
            Label("PACE /500M", systemImage: "speedometer")
                .font(.caption.weight(.semibold))
                .tracking(2)
                .foregroundStyle(Theme.mutedForeground)
            Text(Format.pace(paused ? nil : m?.paceSPer500m))
                .font(.system(size: sizeClass == .regular ? 140 : 112, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(paused ? Theme.mutedForeground : Theme.primary)
                .contentTransition(.numericText())
                .animation(.snappy, value: m?.paceSPer500m)
            HStack(spacing: 0) {
                BigStat(value: Format.time(m?.elapsedSeconds), unit: nil, label: "TIME")
                Divider().frame(height: 52).overlay(Theme.muted)
                BigStat(value: Format.meters(m?.distanceM), unit: "m", label: "DISTANCE")
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Card())
    }

    private var tiles: some View {
        HStack(spacing: 12) {
            Tile(label: "STROKE", value: Format.whole(paused ? nil : m?.strokeRate), unit: "spm",
                 icon: "metronome", tint: Theme.teal)
            Tile(label: "POWER", value: Format.whole(paused ? nil : m?.powerWatts), unit: "W",
                 icon: "bolt.fill", tint: Theme.gold)
            Tile(label: hrLabel, value: Format.whole(m?.heartRateBpm), unit: "bpm",
                 icon: "heart.fill", tint: Theme.heart, pulse: m?.heartRateBpm != nil)
        }
    }

    private var hrLabel: String {
        switch m?.hrSource {
        case "watch": "WATCH"
        case "airpods": "AIRPODS"
        case "tickr": "TICKR"
        default: "HEART"
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if let error = model.commandError {
                Text(error).font(.footnote).foregroundStyle(Theme.heart)
            }
            HStack(spacing: 12) {
                Button {
                    run(paused ? .resume : .pause)
                } label: {
                    Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                        .font(.title2.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 72)
                }
                .buttonStyle(FilledButton(fill: paused ? Theme.primary : Theme.muted,
                                          text: paused ? Theme.background : Theme.foreground))
                .sensoryFeedback(.impact(weight: .medium), trigger: paused)

                Button {
                    confirmingEnd = true
                } label: {
                    Label("End", systemImage: "stop.fill")
                        .font(.title2.weight(.bold))
                        .frame(minWidth: 120, minHeight: 72)
                }
                .buttonStyle(FilledButton(fill: Theme.heart.opacity(0.18), text: Theme.heart))
            }
            .disabled(busy)
        }
    }

    private func run(_ command: PiClient.Command) {
        busy = true
        Task {
            await model.send(command)
            busy = false
        }
    }
}

// MARK: - Pieces

private struct Background: View {
    let paused: Bool

    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [(paused ? Theme.mutedForeground : Theme.primary).opacity(0.22), .clear],
                           center: .top, startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: paused)
    }
}

private struct Header: View {
    let paused: Bool
    let metrics: LiveMetrics?
    let showDashboard: () -> Void
    @State private var blink = false

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(paused ? Theme.gold : Theme.green)
                    .frame(width: 10, height: 10)
                    .opacity(blink ? 0.35 : 1)
                Text(paused ? "PAUSED" : "ROWING")
                    .font(.footnote.weight(.bold))
                    .tracking(2)
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(Theme.card))
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever()) { blink = true }
            }

            Spacer()

            Button(action: showDashboard) {
                Image(systemName: "rectangle.grid.1x2")
                    .font(.title3.weight(.semibold))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.card))
            }
            .foregroundStyle(Theme.foreground)
            .accessibilityLabel("Show dashboard")
        }
        .padding(.top, 4)
    }
}

private struct BigStat: View {
    let value: String
    let unit: String?
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                if let unit {
                    Text(unit).font(.headline).foregroundStyle(Theme.mutedForeground)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(label)
                .font(.caption2.weight(.semibold))
                .tracking(2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Tile: View {
    let label: String
    let value: String
    let unit: String
    let icon: String
    let tint: Color
    var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .symbolEffect(.pulse, options: .repeating, isActive: pulse)
                Text(label).tracking(1.5)
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                Text(unit).font(.subheadline).foregroundStyle(Theme.mutedForeground)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(Card(tint: tint))
    }
}

private struct Card: View {
    var tint: Color? = nil

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Theme.card.opacity(0.9))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder((tint ?? Theme.mutedForeground).opacity(tint == nil ? 0.15 : 0.3), lineWidth: 1)
            )
    }
}

private struct ChartCard: View {
    enum Series: String, CaseIterable, Identifiable {
        case heart = "Heart"
        case stroke = "Stroke"
        case power = "Power"
        var id: String { rawValue }

        var color: Color {
            switch self {
            case .heart: Theme.heart
            case .stroke: Theme.teal
            case .power: Theme.gold
            }
        }
    }

    let samples: [WorkoutSample]
    /// nil: fill the space available.
    let height: CGFloat?
    @State private var series: Series = .heart

    /// The last five minutes.
    private var points: [(x: Double, y: Double)] {
        guard let last = samples.last?.elapsed else { return [] }
        return samples.filter { $0.elapsed >= last - 300 }.compactMap { s in
            let y: Double? = switch series {
            case .heart: s.heartRate.map(Double.init)
            case .stroke: s.strokeRate
            case .power: s.watts
            }
            return y.map { (Double(s.elapsed) / 60, $0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Chart", selection: $series) {
                ForEach(Series.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            let pts = points
            if pts.count < 2 {
                Text("Builds up as you row")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: height ?? 120, maxHeight: height == nil ? .infinity : nil)
            } else {
                let ys = pts.map(\.y)
                let lo = (ys.min() ?? 0) * 0.92
                let hi = (ys.max() ?? 1) * 1.05
                Chart(pts, id: \.x) { p in
                    AreaMark(x: .value("Minutes", p.x), yStart: .value("Min", lo), yEnd: .value(series.rawValue, p.y))
                        .foregroundStyle(LinearGradient(colors: [series.color.opacity(0.35), .clear],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Minutes", p.x), y: .value(series.rawValue, p.y))
                        .foregroundStyle(series.color)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: lo...hi)
                .chartXScale(domain: (pts.first?.x ?? 0)...(pts.last?.x ?? 1))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisValueLabel { if let m = v.as(Double.self) { Text(Format.time(Int(m * 60))) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                        AxisGridLine().foregroundStyle(Theme.muted)
                        AxisValueLabel()
                    }
                }
                .frame(minHeight: height ?? 160, maxHeight: height ?? .infinity)
                .frame(height: height)
                .animation(.easeInOut, value: series)
            }
        }
        .padding(14)
        .frame(maxHeight: height == nil ? .infinity : nil, alignment: .top)
        .background(Card())
    }
}

private struct SplitsCard: View {
    let splits: [Split]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SPLITS /500M")
                .font(.caption.weight(.semibold))
                .tracking(2)
                .foregroundStyle(Theme.mutedForeground)
            if splits.isEmpty {
                Text("A split shows up every 500 m")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                let best = splits.map(\.seconds).min()
                ForEach(splits.suffix(8).reversed()) { s in
                    HStack {
                        Text("#\(s.number)").foregroundStyle(Theme.mutedForeground).frame(width: 44, alignment: .leading)
                        Text(Format.pace(s.seconds))
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(s.seconds == best ? Theme.primary : Theme.foreground)
                        Spacer()
                        if let sr = s.averageStrokeRate {
                            Text("\(Format.whole(sr)) spm").foregroundStyle(Theme.teal)
                        }
                    }
                    .font(.body.monospacedDigit())
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Card())
    }
}

private struct SplitBanner: View {
    let split: Split

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "flag.checkered")
                .font(.title2.weight(.bold))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(split.number * 500) m").font(.caption.weight(.bold)).tracking(1.5)
                Text("Split \(Format.pace(split.seconds))")
                    .font(.title2.weight(.heavy))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(Theme.background)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(Capsule().fill(Theme.primary).shadow(color: Theme.primary.opacity(0.5), radius: 18))
    }
}

private struct FilledButton: ButtonStyle {
    let fill: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(text)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
