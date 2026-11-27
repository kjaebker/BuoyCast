import HealthKit
import SwiftUI
import WatchKit

@main
struct BuoyCastWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    var body: some Scene {
        WindowGroup {
            WatchView().environmentObject(WatchWorkoutManager.shared)
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The iPhone app called `startWatchApp(toHandle:)` because the Pi
    /// started a workout.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WatchWorkoutManager.shared.start(workoutConfiguration) }
    }
}
