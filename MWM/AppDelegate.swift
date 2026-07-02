import Cocoa
import Combine
import SwiftUI

class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    var statusItem: NSStatusItem!
    var overlayWindow: OverlayPanel?
    @Published var isEnabled: Bool = false

    var axObserver: AXObserver?
    var currentAppElement: AXUIElement?
    var workspaceObservers: [Any] = []
    var trackingTimer: Timer?
    var lastSyncTime: Date = Date.distantPast
    var pendingSyncWorkItem: DispatchWorkItem?

    var currentMainWindow: AXUIElement?
    var trackedPID: pid_t = 0

    @Published var menuItems: [TopLevelMenuItem] = []
    @Published var activeMenuItemID: UUID?
    var menuBarWidth: CGFloat = 200

    // MARK: - App Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "MWM")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle MWM", action: #selector(toggleTrackerFromMenu), keyEquivalent: "t"))
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        setupOverlayWindow()
    }

    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.title == "MWM Setup" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: - Tracking Toggle

    @objc func toggleTrackerFromMenu() {
        toggleTracker()
    }

    func toggleTracker() {
        isEnabled.toggle()
        if isEnabled {
            statusItem.button?.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "MWM Active")
            startTracking()
        } else {
            statusItem.button?.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "MWM")
            stopTracking()
        }
    }

    private func startTracking() {
        let nc = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notif in
                guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                self?.observeApp(pid: app.processIdentifier)
            }
        )

        workspaceObservers.append(
            nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self = self, self.isEnabled else { return }
                // Small delay to let the window list update after the Space transition
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self.syncWindowPosition(forceShow: true)
                }
            }
        )

        if let front = NSWorkspace.shared.frontmostApplication {
            observeApp(pid: front.processIdentifier)
        }
        startTimer()
    }

    private func stopTracking() {
        let nc = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            nc.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        stopTimer()
        removeObserver()
        overlayWindow?.orderOut(nil)
    }

}
