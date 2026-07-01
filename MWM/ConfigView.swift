import SwiftUI
import Combine

struct ConfigView: View {
    @EnvironmentObject var appDelegate: AppDelegate
    @State private var hasAccessibility = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Permissions Setup")
                .font(.largeTitle)

            HStack {
                Circle()
                    .fill(hasAccessibility ? Color.green : Color.red)
                    .frame(width: 15, height: 15)
                Text("Accessibility Permission")
                Spacer()
                Button("Request") {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                    AXIsProcessTrustedWithOptions(options as CFDictionary)
                    refreshPermissionStatus()
                }
                .disabled(hasAccessibility)
            }

            Divider()

            Button(appDelegate.isEnabled ? "Stop Tracking" : "Start Tracking") {
                appDelegate.toggleTracker()
            }
            .disabled(!hasAccessibility)
        }
        .padding()
        .frame(width: 400, height: 180)
        .onAppear { refreshPermissionStatus() }
        .onReceive(Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()) { _ in
            refreshPermissionStatus()
        }
    }

    private func refreshPermissionStatus() {
        hasAccessibility = AXIsProcessTrusted()
    }
}
