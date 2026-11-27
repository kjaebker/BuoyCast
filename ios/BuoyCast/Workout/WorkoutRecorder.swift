import Foundation

/// One point per elapsed second, for the live chart.
struct WorkoutSample: Identifiable, Equatable {
    let elapsed: Int
    let heartRate: Int?
    let strokeRate: Double?
    let watts: Double?
    var id: Int { elapsed }
}

/// A completed 500 m split.
struct Split: Identifiable, Equatable {
    let number: Int
    let seconds: Double
    let averageStrokeRate: Double?
    var id: Int { number }
}

/// Keeps the live chart's points and works out 500 m splits from the Pi's
/// metrics. Joining a workout midway skips the partial split.
struct WorkoutRecorder {
    static let splitMeters = 500.0
    static let maxSamples = 3600

    private(set) var samples: [WorkoutSample] = []
    private(set) var splits: [Split] = []

    private var lastDistance: Double?
    private var lastElapsed: Double?
    private var nextBoundary: Double?
    private var splitStart: Double?
    private var splitStrokeRates: [Double] = []

    mutating func reset() { self = WorkoutRecorder() }

    /// Adds a reading. Returns the split it completed, if any.
    mutating func add(_ m: LiveMetrics) -> Split? {
        guard let elapsedInt = m.elapsedSeconds else { return nil }
        let elapsed = Double(elapsedInt)

        let sample = WorkoutSample(elapsed: elapsedInt, heartRate: m.heartRateBpm,
                                   strokeRate: m.strokeRate, watts: m.powerWatts)
        if samples.last?.elapsed == elapsedInt {
            samples[samples.count - 1] = sample
        } else if (samples.last?.elapsed ?? -1) < elapsedInt {
            samples.append(sample)
            if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
        }
        if let sr = m.strokeRate, sr > 0 { splitStrokeRates.append(sr) }

        guard let d = m.distanceM else { return nil }
        defer {
            lastDistance = d
            lastElapsed = elapsed
        }
        guard let boundary = nextBoundary else {
            nextBoundary = (floor(d / Self.splitMeters) + 1) * Self.splitMeters
            // Near the start: the first split starts at 0:00. Otherwise we
            // joined midway and the current split's start is unknown.
            splitStart = d < 50 ? 0 : nil
            return nil
        }
        guard let pd = lastDistance, let pe = lastElapsed, d > pd else { return nil }

        var newest: Split?
        var b = boundary
        while d >= b {
            let crossing = pd < b ? pe + (b - pd) / (d - pd) * (elapsed - pe) : pe
            if let start = splitStart {
                let avg = splitStrokeRates.isEmpty
                    ? nil : splitStrokeRates.reduce(0, +) / Double(splitStrokeRates.count)
                let split = Split(number: Int((b / Self.splitMeters).rounded()), seconds: crossing - start,
                                  averageStrokeRate: avg)
                splits.append(split)
                newest = split
            }
            splitStart = crossing
            splitStrokeRates.removeAll()
            b += Self.splitMeters
        }
        nextBoundary = b
        return newest
    }
}
