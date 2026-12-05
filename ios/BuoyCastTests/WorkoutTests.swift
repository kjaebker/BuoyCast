import SwiftUI
import XCTest
@testable import BuoyCast

private func reading(_ elapsed: Int, _ distance: Double?, spm: Double? = 24, hr: Int? = 140) -> LiveMetrics {
    var m = LiveMetrics()
    m.elapsedSeconds = elapsed
    m.distanceM = distance
    m.strokeRate = spm
    m.heartRateBpm = hr
    return m
}

final class WorkoutRecorderTests: XCTestCase {
    func testSplitsFromTheStart() {
        var r = WorkoutRecorder()
        XCTAssertNil(r.add(reading(0, 0)))
        XCTAssertNil(r.add(reading(100, 400)))
        // 400 → 800 m over 100 → 140 s: 500 m is a quarter of the way, at 110 s.
        let first = r.add(reading(140, 800))
        XCTAssertEqual(first?.number, 1)
        XCTAssertEqual(first?.seconds ?? 0, 110, accuracy: 0.01)
    }

    func testInterpolatedCrossing() {
        var r = WorkoutRecorder()
        _ = r.add(reading(0, 0))
        _ = r.add(reading(100, 400))
        let split = r.add(reading(150, 600))  // 500 m halfway: 125 s
        XCTAssertEqual(split?.seconds ?? 0, 125, accuracy: 0.01)
        let second = r.add(reading(250, 1000))  // 1000 m exactly at 250 s
        XCTAssertEqual(second?.number, 2)
        XCTAssertEqual(second?.seconds ?? 0, 125, accuracy: 0.01)
        XCTAssertEqual(r.splits.count, 2)
    }

    func testJoiningMidwaySkipsPartialSplit() {
        var r = WorkoutRecorder()
        XCTAssertNil(r.add(reading(300, 1200)))
        XCTAssertNil(r.add(reading(360, 1500)))  // first boundary after joining: start unknown
        let split = r.add(reading(480, 2000))
        XCTAssertEqual(split?.number, 4)
        XCTAssertEqual(split?.seconds ?? 0, 120, accuracy: 0.01)
    }

    func testJumpOverSeveralBoundaries() {
        var r = WorkoutRecorder()
        _ = r.add(reading(0, 0))
        _ = r.add(reading(10, 10))
        let last = r.add(reading(310, 1210))
        XCTAssertEqual(r.splits.map(\.number), [1, 2])
        XCTAssertEqual(last?.number, 2)
    }

    func testAverageStrokeRatePerSplit() {
        var r = WorkoutRecorder()
        _ = r.add(reading(0, 0, spm: 20))
        _ = r.add(reading(60, 250, spm: 24))
        let split = r.add(reading(120, 500, spm: 28))
        XCTAssertEqual(split?.averageStrokeRate ?? 0, 24, accuracy: 0.01)
    }

    func testSamplesOnePerSecond() {
        var r = WorkoutRecorder()
        _ = r.add(reading(1, 5, hr: 100))
        _ = r.add(reading(1, 6, hr: 101))
        _ = r.add(reading(2, 10, hr: 102))
        XCTAssertEqual(r.samples.map(\.heartRate), [101, 102])
    }

    func testIgnoresReadingsWithoutElapsed() {
        var r = WorkoutRecorder()
        XCTAssertNil(r.add(LiveMetrics()))
        XCTAssertTrue(r.samples.isEmpty)
    }
}

final class LiveActivityPlannerTests: XCTestCase {
    typealias Planner = LiveActivityPlanner
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testTimerStartIsNowMinusElapsed() {
        let s = Planner.state(from: reading(90, 300), paused: false, now: now, previous: nil)
        XCTAssertEqual(s.timerStart, now.addingTimeInterval(-90))
        XCTAssertEqual(s.elapsedSeconds, 90)
    }

    func testTimerStartDoesNotJitter() {
        let a = Planner.state(from: reading(90, 300), paused: false, now: now, previous: nil)
        let b = Planner.state(from: reading(95, 320), paused: false, now: now.addingTimeInterval(5.6), previous: a)
        XCTAssertEqual(b.timerStart, a.timerStart)
    }

    func testPausedHidesPaceAndStrokeRate() {
        var m = reading(90, 300)
        m.paceSPer500m = 120
        let s = Planner.state(from: m, paused: true, now: now, previous: nil)
        XCTAssertNil(s.paceSPer500m)
        XCTAssertNil(s.strokeRate)
        XCTAssertEqual(s.heartRate, 140)
    }

    func testThrottle() {
        let a = Planner.state(from: reading(1, 5), paused: false, now: now, previous: nil)
        let b = Planner.state(from: reading(2, 10), paused: false, now: now, previous: a)
        XCTAssertTrue(Planner.shouldSend(a, last: nil, lastSent: nil, now: now))
        XCTAssertFalse(Planner.shouldSend(b, last: a, lastSent: now, now: now.addingTimeInterval(2)))
        XCTAssertTrue(Planner.shouldSend(b, last: a, lastSent: now, now: now.addingTimeInterval(5)))
    }

    func testPauseSendsImmediately() {
        let a = Planner.state(from: reading(1, 5), paused: false, now: now, previous: nil)
        let p = Planner.state(from: reading(1, 5), paused: true, now: now, previous: a)
        XCTAssertTrue(Planner.shouldSend(p, last: a, lastSent: now, now: now.addingTimeInterval(0.5)))
    }
}

final class FormatTests: XCTestCase {
    func testPace() {
        XCTAssertEqual(Format.pace(118.4), "1:58")
        XCTAssertEqual(Format.pace(119.6), "2:00")
        XCTAssertEqual(Format.pace(nil), "--:--")
        XCTAssertEqual(Format.pace(0), "--:--")
    }

    func testTime() {
        XCTAssertEqual(Format.time(65), "1:05")
        XCTAssertEqual(Format.time(3725), "1:02:05")
        XCTAssertEqual(Format.time(nil), "--:--")
    }

    func testMeters() {
        XCTAssertEqual(Format.meters(1842.9), "1,842")
        XCTAssertEqual(Format.meters(nil), "--")
    }
}

@MainActor
final class LiveActivityViewTests: XCTestCase {
    /// Renders the Lock Screen view so it can be looked at; set
    /// BUOYCAST_SNAPSHOT_DIR to keep the PNGs.
    func testLockScreenRenders() throws {
        let rowing = RowingActivityAttributes.ContentState(
            isPaused: false, timerStart: .now.addingTimeInterval(-754), elapsedSeconds: 754,
            distanceMeters: 3125, paceSPer500m: 118, strokeRate: 24, heartRate: 152, heartRateSource: "watch")
        var finished = rowing
        finished.isFinished = true
        finished.isPaused = true
        finished.heartRate = nil
        for (name, state) in [("rowing", rowing), ("finished", finished)] {
            let view = LockScreenView(state: state, rower: "buoycast")
                .frame(width: 370)
                .background(Theme.background)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            let image = try XCTUnwrap(renderer.uiImage)
            XCTAssertGreaterThan(image.size.height, 100)
            if let dir = ProcessInfo.processInfo.environment["BUOYCAST_SNAPSHOT_DIR"], let png = image.pngData() {
                try png.write(to: URL(fileURLWithPath: dir).appending(path: "lock-\(name).png"))
            }
        }
    }
}

final class ChartRangeTests: XCTestCase {
    func testPaddedRange() {
        let r = ChartRange.values([100, 120], below: 0.05, above: 0.03)
        XCTAssertEqual(r.lowerBound, 95, accuracy: 1e-9)
        XCTAssertEqual(r.upperBound, 123.6, accuracy: 1e-9)
    }

    func testFlatZeroSeriesIsNotZeroWidth() {
        let r = ChartRange.values([0, 0, 0], below: 0.08, above: 0.05)
        XCTAssertLessThan(r.lowerBound, r.upperBound)
    }

    func testIgnoresNonFiniteAndEmpty() {
        XCTAssertEqual(ChartRange.values([.nan, .infinity], below: 0.1, above: 0.1), 0...1)
        XCTAssertEqual(ChartRange.values([.nan, 50, 60], below: 0, above: 0), 50...60)
    }

    func testMinutesNeverInverted() {
        // Out of order (elapsed went backwards) and a single point.
        let r = ChartRange.minutes([5, 2, 3])
        XCTAssertEqual(r, 2...5)
        XCTAssertLessThan(ChartRange.minutes([3]).lowerBound, ChartRange.minutes([3]).upperBound)
        XCTAssertEqual(ChartRange.minutes([-0.5, 1], from: 0), 0...1)
        XCTAssertGreaterThan(ChartRange.minutes([-2], from: 0).upperBound, 0)
    }
}
