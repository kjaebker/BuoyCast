import SwiftUI

/// Picks the screen: find a rower, then home / workout / completion by the
/// Pi's workout state. History and settings are sheets over any of them.
struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var prefs: Preferences
    @State private var sheet: Sheet?

    enum Sheet: String, Identifiable {
        case history, settings
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if prefs.piURL == nil {
                ConnectView()
            } else {
                switch model.workoutState {
                case .active, .paused:
                    WorkoutScreen()
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                case .summary:
                    CompletionView()
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                case .idle:
                    HomeView(
                        openHistory: { sheet = .history },
                        openSettings: { sheet = .settings }
                    )
                    .transition(.opacity)
                }
            }
        }
        .animation(.snappy, value: model.workoutState)
        .sheet(item: $sheet) { which in
            switch which {
            case .history: HistoryView()
            case .settings: SettingsView()
            }
        }
        #if DEBUG
        // Screenshots: `simctl launch … -BuoyCastSheet history` (or settings).
        .onAppear { sheet = UserDefaults.standard.string(forKey: "BuoyCastSheet").flatMap(Sheet.init) }
        #endif
        .onChange(of: model.workoutState) { _, state in
            // A row starting takes over the screen.
            if state.isRunning { sheet = nil }
        }
    }
}
