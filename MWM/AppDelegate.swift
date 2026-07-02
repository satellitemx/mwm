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

    // MARK: - Overlay Window Setup

    private func setupOverlayWindow() {
        let panel = OverlayPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .normal
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = false

        let container = NSView(frame: panel.contentView!.bounds)
        container.autoresizingMask = [.width, .height]

        let backgroundView = makeBackgroundView(frame: container.bounds)
        container.addSubview(backgroundView)

        let hostingView = NSHostingView(rootView: MenuBarView(appDelegate: self))
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        container.addSubview(hostingView)

        panel.contentView = container
        overlayWindow = panel
    }

    /// Creates the appropriate background view: Liquid Glass on macOS 26+, NSVisualEffectView otherwise.
    private func makeBackgroundView(frame: NSRect) -> NSView {
        let view: NSView
        if let GlassClass = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            view = GlassClass.init(frame: frame)
        } else {
            let visualEffectView = NSVisualEffectView(frame: frame)
            visualEffectView.blendingMode = .behindWindow
            visualEffectView.material = .menu
            visualEffectView.state = .active
            view = visualEffectView
        }
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        
        let outerRadius: CGFloat
        if #available(macOS 26.0, *) {
            outerRadius = 15.0
        } else {
            outerRadius = 9.0
        }
        view.layer?.cornerRadius = outerRadius
        view.layer?.masksToBounds = true
        return view
    }

    // MARK: - Overlay Window Positioning

    func syncWindowPositionThrottled() {
        pendingSyncWorkItem?.cancel()

        let now = Date()
        let timeSinceLastSync = now.timeIntervalSince(lastSyncTime)
        let throttleInterval: TimeInterval = 0.1

        if timeSinceLastSync >= throttleInterval {
            lastSyncTime = now
            syncWindowPosition()
        } else {
            let remainingTime = throttleInterval - timeSinceLastSync
            let workItem = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.lastSyncTime = Date()
                self.syncWindowPosition()
            }
            pendingSyncWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + remainingTime, execute: workItem)
        }
    }

    func syncWindowPosition(forceShow: Bool = false) {
        guard isEnabled, let windowElement = currentMainWindow, currentAppElement != nil else {
            self.overlayWindow?.orderOut(nil)
            return
        }

        // Hide overlay when tracking our own app
        if trackedPID == NSRunningApplication.current.processIdentifier {
            self.overlayWindow?.orderOut(nil)
            return
        }

        // Hide overlay if there are no menu items to show
        if menuItems.isEmpty {
            self.overlayWindow?.orderOut(nil)
            return
        }

        // Only show for standard windows (not popups, dialogs, etc.)
        var subroleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(windowElement, kAXSubroleAttribute as CFString, &subroleRef) == .success,
           let subrole = subroleRef as? String, subrole != kAXStandardWindowSubrole {
            self.overlayWindow?.orderOut(nil)
            return
        }

        var position: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &position) == .success else { return }

        var cgPoint = CGPoint.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &cgPoint)

        guard let screen = NSScreen.screens.first else { return }

        let systemMenuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        let freeSpace = cgPoint.y - systemMenuBarHeight
        let heightPoints: CGFloat = 32.0

        // Not enough vertical space above the window
        if freeSpace < heightPoints + 4.0 {
            self.overlayWindow?.orderOut(nil)
            return
        }

        let cocoaY = screen.frame.height - cgPoint.y + 4.0
        let newFrame = NSRect(x: cgPoint.x, y: cocoaY, width: menuBarWidth, height: heightPoints)

        guard let win = overlayWindow else { return }

        if forceShow {
            win.setFrame(newFrame, display: true)
            orderOverlayAboveTrackedWindow()
        } else if win.frame != newFrame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                win.animator().setFrame(newFrame, display: true)
            }
        }

        if !win.isVisible {
            orderOverlayAboveTrackedWindow()
        }
    }

    private func orderOverlayAboveTrackedWindow() {
        guard let win = overlayWindow else { return }
        if let windowNumber = getTrackedWindowNumber() {
            win.order(.above, relativeTo: windowNumber)
        } else {
            // Only hide if the tracked app is no longer the active frontmost app
            if trackedPID == NSWorkspace.shared.frontmostApplication?.processIdentifier {
                win.orderFront(nil)
            } else {
                win.orderOut(nil)
            }
        }
    }

    private func getTrackedWindowNumber() -> Int? {
        guard let windowElement = currentMainWindow else { return nil }

        var pos: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &pos) == .success else { return nil }
        var cgPos = CGPoint.zero
        AXValueGetValue(pos as! AXValue, .cgPoint, &cgPos)

        guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return nil }

        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == trackedPID else { continue }
            guard let boundsDict = info[kCGWindowBounds as String],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as! CFDictionary) else { continue }

            if abs(bounds.origin.x - cgPos.x) < 2 && abs(bounds.origin.y - cgPos.y) < 2 {
                return info[kCGWindowNumber as String] as? Int
            }
        }
        return nil
    }
}
