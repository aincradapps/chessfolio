import UIKit
import SwiftUI

@main
struct DuoChessLabApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    init() {
        DuoFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Tells a fresh start from iOS bringing the app back. iOS asks for a scene configuration only
/// when it creates a new scene session: on first launch, or after you swipe the app away in the
/// app switcher. When it reopens an app it closed in the background, it reuses the old session
/// and doesn't ask. A fresh start opens on Home; a reopened app goes back to where you were.
final class AppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var freshStart = false

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if connectingSceneSession.role == .windowApplication {
            MainActor.assumeIsolated { AppDelegate.freshStart = true }
        }
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }
}
