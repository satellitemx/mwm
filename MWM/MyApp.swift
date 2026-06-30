import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("Menu Bar Tracker Setup") {
            ConfigView()
                .environmentObject(appDelegate)
        }
    }
}
