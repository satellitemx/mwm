import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup("MWM Setup") {
            ConfigView()
                .environmentObject(appDelegate)
        }
    }
}
