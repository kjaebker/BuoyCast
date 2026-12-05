import Charts
import SwiftUI

/// A finished workout's chart: heart rate, pace or stroke rate over time.
struct StrokesChart: View {
    enum Series: String, CaseIterable, Identifiable {
        case heart = "Heart"
        case pace = "Pace"
        case stroke = "Stroke"
        var id: String { rawValue }

        var color: Color {
            switch self {
            case .heart: Theme.heart
            case .pace: Theme.primary
            case .stroke: Theme.teal
            }
        }
    }

    let strokes: [StrokeRecord]
    var height: CGFloat = 180
    @State private var series: Series = .heart

    private var available: [Series] {
        Series.allCases.filter { s in strokes.contains { value(s, $0) != nil } }
    }

    private func value(_ s: Series, _ r: StrokeRecord) -> Double? {
        switch s {
        case .heart: r.heartRateBpm.map(Double.init)
        case .pace: r.paceSPer500m.flatMap { $0 > 0 && $0 < 600 ? $0 : nil }
        case .stroke: r.strokeRate > 0 ? r.strokeRate : nil
        }
    }

    var body: some View {
        let shown = available.contains(series) ? series : (available.first ?? .heart)
        let start = strokes.first?.ts ?? .now
        let pts: [(x: Double, y: Double)] = strokes.compactMap { r in
            value(shown, r).map { (r.ts.timeIntervalSince(start) / 60, $0) }
        }
        VStack(alignment: .leading, spacing: 10) {
            if available.count > 1 {
                Picker("Chart", selection: $series) {
                    ForEach(available) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } else {
                Eyebrow(shown.rawValue == "Heart" ? "Heart rate" : shown.rawValue)
            }
            if pts.count < 2 {
                Text("Not enough data for a chart")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                let yRange = ChartRange.values(pts.map(\.y), below: 0.05, above: 0.03)
                let lo = yRange.lowerBound, hi = yRange.upperBound
                Chart(pts, id: \.x) { p in
                    AreaMark(x: .value("Minutes", p.x), yStart: .value("Min", shown == .pace ? hi : lo),
                             yEnd: .value(shown.rawValue, p.y))
                        .foregroundStyle(LinearGradient(colors: [shown.color.opacity(0.3), .clear],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Minutes", p.x), y: .value(shown.rawValue, p.y))
                        .foregroundStyle(shown.color)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                // Faster pace is lower; flip so better is up.
                .modifier(YScale(range: yRange, reversed: shown == .pace))
                .chartXScale(domain: ChartRange.minutes(pts.map(\.x), from: 0))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { v in
                        AxisValueLabel { if let m = v.as(Double.self) { Text(Format.time(Int(m * 60))) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine().foregroundStyle(Theme.muted)
                        AxisValueLabel {
                            if let y = v.as(Double.self) { Text(shown == .pace ? Format.pace(y) : Format.whole(y)) }
                        }
                    }
                }
                .frame(height: height)
            }
        }
        .padding(14)
        .background(Card())
    }
}

/// The stats grid for a finished workout.
struct WorkoutStatsGrid: View {
    let workout: WorkoutRecord

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(label: "Time", value: Format.time(workout.elapsedSeconds), icon: "stopwatch")
            StatTile(label: "Distance", value: Format.meters(workout.totalDistanceM), unit: "m",
                     icon: "point.topleft.down.to.point.bottomright.curvepath", tint: Theme.teal)
            StatTile(label: "Avg pace", value: Format.pace(workout.avgPaceSPer500m), unit: "/500m",
                     icon: "speedometer", tint: Theme.primary)
            StatTile(label: "Avg stroke", value: workout.avgStrokeRate.map { String(format: "%.1f", $0) } ?? "--",
                     unit: "spm", icon: "metronome", tint: Theme.teal)
            StatTile(label: "Avg power", value: Format.whole(workout.avgPowerWatts), unit: "W",
                     icon: "bolt.fill", tint: Theme.gold)
            StatTile(label: "Calories", value: "\(workout.calories)", unit: "kcal", icon: "flame.fill",
                     tint: Theme.primary)
            if let avg = workout.avgHeartRate {
                StatTile(label: "Avg / max HR", value: "\(avg) / \(workout.maxHeartRate.map(String.init) ?? "-")",
                         unit: "bpm", icon: "heart.fill", tint: Theme.heart)
            }
        }
    }
}

/// A row describing one destination (export or Strava) and its state.
struct DestinationRow<Trailing: View>: View {
    let icon: String
    let title: String
    let detail: String
    let tint: Color
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(14)
        .background(Card())
    }
}

/// Chart axis ranges that are never inverted (`lo...hi` traps when lo > hi)
/// or zero-width (Charts then lays out NaN frames).
enum ChartRange {
    static func values(_ ys: [Double], below: Double, above: Double) -> ClosedRange<Double> {
        let finite = ys.filter(\.isFinite)
        guard let mn = finite.min(), let mx = finite.max() else { return 0...1 }
        let lo = mn * (1 - below), hi = mx * (1 + above)
        return hi > lo ? lo...hi : (mn - 1)...(mx + 1)
    }

    /// Elapsed minutes; at least one second wide.
    static func minutes(_ xs: [Double], from start: Double? = nil) -> ClosedRange<Double> {
        let finite = xs.filter(\.isFinite)
        let lo = start ?? finite.min() ?? 0
        let hi = max(finite.max() ?? lo, lo + 1.0 / 60)
        return lo...hi
    }
}

/// A y scale over `range`, optionally upside down.
struct YScale: ViewModifier {
    let range: ClosedRange<Double>
    let reversed: Bool

    func body(content: Content) -> some View {
        if reversed {
            content.chartYScale(domain: .automatic(includesZero: false, reversed: true))
        } else {
            content.chartYScale(domain: range)
        }
    }
}
