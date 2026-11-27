import Foundation

/// The app's own settings (the Pi keeps its settings itself).
@MainActor
final class Preferences: ObservableObject {
    enum HeartRateDevice: String, CaseIterable, Identifiable {
        /// The Watch if it starts, otherwise AirPods.
        case automatic
        case watch
        case airpods
        var id: String { rawValue }

        var label: String {
            switch self {
            case .automatic: "Automatic"
            case .watch: "Apple Watch"
            case .airpods: "AirPods"
            }
        }
    }

    private let defaults: UserDefaults

    @Published var piURL: URL? { didSet { defaults.set(piURL?.absoluteString, forKey: "piURL") } }
    /// Send Watch/AirPods heart rate to the Pi during a workout.
    @Published var sendHeartRate: Bool { didSet { defaults.set(sendHeartRate, forKey: "sendHeartRate") } }
    @Published var heartRateDevice: HeartRateDevice {
        didSet { defaults.set(heartRateDevice.rawValue, forKey: "heartRateDevice") }
    }
    /// Show the native workout screen instead of the web dashboard while rowing.
    @Published var nativeWorkoutScreen: Bool {
        didSet { defaults.set(nativeWorkoutScreen, forKey: "nativeWorkoutScreen") }
    }
    /// Show the row on the Lock Screen and in the Dynamic Island.
    @Published var liveActivity: Bool { didSet { defaults.set(liveActivity, forKey: "liveActivity") } }
    /// Off until turned on: each destination is opt-in.
    @Published var saveToHealth: Bool { didSet { defaults.set(saveToHealth, forKey: "saveToHealth") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        piURL = defaults.string(forKey: "piURL").flatMap(URL.init(string:))
        sendHeartRate = defaults.object(forKey: "sendHeartRate") as? Bool ?? true
        heartRateDevice = defaults.string(forKey: "heartRateDevice").flatMap(HeartRateDevice.init) ?? .automatic
        saveToHealth = defaults.bool(forKey: "saveToHealth")
        nativeWorkoutScreen = defaults.object(forKey: "nativeWorkoutScreen") as? Bool ?? true
        liveActivity = defaults.object(forKey: "liveActivity") as? Bool ?? true
    }
}
