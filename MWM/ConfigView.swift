import SwiftUI
import Combine

struct ConfigView: View {
    @EnvironmentObject var appDelegate: AppDelegate
    @State private var hasAX: Bool = false
    @State private var hasSC: Bool = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Permissions Setup")
                .font(.largeTitle)
            
            HStack {
                Circle().fill(hasAX ? Color.green : Color.red).frame(width: 15, height: 15)
                Text("Accessibility Permission")
                Spacer()
                Button("Request") {
                    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                    AXIsProcessTrustedWithOptions(options as CFDictionary)
                    checkPerms()
                }.disabled(hasAX)
            }
            
            HStack {
                Circle().fill(hasSC ? Color.green : Color.red).frame(width: 15, height: 15)
                Text("Screen Recording Permission")
                Spacer()
                Button("Request") {
                    CGRequestScreenCaptureAccess()
                    checkPerms()
                }.disabled(hasSC)
            }
            
            Divider()
            
            Button(appDelegate.isEnabled ? "Stop Tracking" : "Start Tracking") {
                appDelegate.toggleTracker()
            }
            .disabled(!hasAX || !hasSC)
        }
        .padding()
        .frame(width: 400, height: 250)
        .onAppear {
            checkPerms()
        }
        .onReceive(Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()) { _ in
            checkPerms()
        }
    }
    
    func checkPerms() {
        hasAX = AXIsProcessTrusted()
        hasSC = CGPreflightScreenCaptureAccess()
    }
}
