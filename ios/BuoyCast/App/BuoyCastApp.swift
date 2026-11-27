import SwiftUI

@main
struct BuoyCastApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.prefs)
                .environmentObject(model.heartRate)
                .preferredColorScheme(.dark)
                .tint(Theme.primary)
        }
    }
}
