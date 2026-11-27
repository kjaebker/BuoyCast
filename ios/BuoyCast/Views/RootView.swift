import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var prefs: Preferences

    var body: some View {
        Group {
            if let url = prefs.piURL {
                DashboardView(url: url)
            } else {
                ConnectView()
            }
        }
        .sheet(isPresented: $model.showingSettings) {
            AppSettingsView()
        }
    }
}
