import SwiftUI

@main
struct BuoyCastApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            LandscapePreview {
                RootView()
            }
            .environmentObject(model)
            .environmentObject(model.prefs)
            .environmentObject(model.heartRate)
            .preferredColorScheme(.dark)
            .tint(Theme.primary)
        }
    }
}

/// Debug builds launched with `-landscape` draw the app in an iPad
/// landscape-sized frame, shrunk to fit. The Simulator can't be rotated from
/// the command line, and iPadOS ignores orientation requests from apps that
/// can be resized, so this is how landscape screenshots get taken.
private struct LandscapePreview<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-landscape") {
            GeometryReader { geo in
                let size = CGSize(width: 1210, height: 834)
                let scale = min(geo.size.width / size.width, geo.size.height / size.height)
                content
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(scale)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .ignoresSafeArea()
        } else {
            content
        }
        #else
        content
        #endif
    }
}
