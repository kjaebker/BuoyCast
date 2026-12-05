import UIKit

/// The "Lock to portrait" setting. iOS asks the app delegate which
/// orientations are allowed; this answers from the saved preference.
enum OrientationLock {
    static let key = "portraitLock"

    static var mask: UIInterfaceOrientationMask {
        return UserDefaults.standard.bool(forKey: key) ? .portrait : .all
    }

    /// Rotate now if the setting changed while the app is on screen.
    @MainActor
    static func apply() {
        let mask = mask
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
