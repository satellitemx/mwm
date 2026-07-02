import Cocoa
import ApplicationServices

// MARK: - AX Observer Management & Window Tracking

extension AppDelegate {

    private func createAXObserver(for pid: pid_t, appElement: AXUIElement) -> AXObserver? {
        var observerOut: AXObserver?
        let result = AXObserverCreate(pid, observerCallback, &observerOut)
        guard result == .success, let observer = observerOut else { return nil }

        AXObserverAddNotification(observer, appElement, kAXMainWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())

        CFRunLoopAddSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)
        return observer
    }

    func observeApp(pid: pid_t, retryCount: Int = 0) {
        guard trackedPID == pid || retryCount == 0 else { return }

        if retryCount == 0 {
            removeObserver()
            trackedPID = pid
        }

        let appElement = AXUIElementCreateApplication(pid)
        currentAppElement = appElement

        if axObserver == nil {
            axObserver = createAXObserver(for: pid, appElement: appElement)
        }

        if currentMainWindow == nil {
            updateMainWindow(appElement: appElement, syncPosition: false)
        }

        if menuItems.isEmpty {
            updateMenuItems(for: appElement, syncPosition: false)
        }

        syncWindowPosition(forceShow: true)

        // If observer creation failed, or if we don't have a main window / menu items yet,
        // retry with the exact schedule: immediately, 0.1s, 0.2s, 0.5s.
        // After that, the 1-second repeating background timer takes over.
        if (axObserver == nil || currentMainWindow == nil || menuItems.isEmpty) && retryCount < 3 {
            let delays = [0.1, 0.2, 0.5]
            let delay = delays[retryCount]
            
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.isEnabled, self.trackedPID == pid else { return }
                self.observeApp(pid: pid, retryCount: retryCount + 1)
            }
        }
    }

    func removeObserver() {
        if let observer = axObserver {
            CFRunLoopRemoveSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)
            axObserver = nil
        }
        currentAppElement = nil
        currentMainWindow = nil
        self.menuItems = []
    }

    private func observeWindowNotifications(for windowElement: AXUIElement) {
        guard let observer = axObserver else { return }
        AXObserverAddNotification(observer, windowElement, kAXMovedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        AXObserverAddNotification(observer, windowElement, kAXResizedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
        AXObserverAddNotification(observer, windowElement, kAXUIElementDestroyedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
    }

    func updateMainWindow(appElement: AXUIElement, syncPosition: Bool = true) {
        var mainWindowOut: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowOut) == .success {
            let windowElement = mainWindowOut as! AXUIElement
            currentMainWindow = windowElement

            observeWindowNotifications(for: windowElement)
            if syncPosition {
                syncWindowPosition(forceShow: true)
            }
        } else {
            currentMainWindow = nil
            if syncPosition {
                syncWindowPosition(forceShow: false)
            }
        }
    }

    func handleNotification(element: AXUIElement, notification: String) {
        switch notification {
        case kAXMainWindowChangedNotification, kAXFocusedWindowChangedNotification:
            if let app = currentAppElement {
                updateMainWindow(appElement: app, syncPosition: false)
                updateMenuItems(for: app, syncPosition: false)
                syncWindowPosition(forceShow: true)
            }
        case kAXUIElementDestroyedNotification:
            currentMainWindow = nil
            overlayWindow?.orderOut(nil)
            if let app = currentAppElement {
                updateMainWindow(appElement: app, syncPosition: false)
                updateMenuItems(for: app, syncPosition: false)
                syncWindowPosition(forceShow: true)
            }
        case kAXMovedNotification, kAXResizedNotification:
            syncWindowPositionThrottled()
        default:
            break
        }
    }

    private func parseTopLevelMenuItems(from children: [AXUIElement]) -> (items: [TopLevelMenuItem], totalWidth: CGFloat) {
        var items: [TopLevelMenuItem] = []
        var calculatedWidth: CGFloat = 8.0 // Horizontal padding: 4px on each side
        for child in children {
            var titleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &titleRef)
            let title = (titleRef as? String) ?? ""

            // Exclude Apple logo menu item
            if !title.isEmpty && title != "Apple" && title != "" {
                var itemWidth: CGFloat = 40.0
                var szVal: CFTypeRef?
                if AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &szVal) == .success {
                    var sz = CGSize.zero
                    AXValueGetValue(szVal as! AXValue, .cgSize, &sz)
                    itemWidth = sz.width
                }

                items.append(TopLevelMenuItem(title: title, element: child, width: itemWidth))
                calculatedWidth += itemWidth
            }
        }
        return (items, calculatedWidth)
    }

    func updateMenuItems(for appElement: AXUIElement, syncPosition: Bool = true) {
        func runOnMainThread(_ block: @escaping () -> Void) {
            if Thread.isMainThread {
                block()
            } else {
                DispatchQueue.main.async(execute: block)
            }
        }

        func resetToDefault() {
            if self.menuItems.isEmpty {
                runOnMainThread {
                    self.menuItems = []
                    self.menuBarWidth = 200
                    if syncPosition {
                        self.syncWindowPosition(forceShow: false)
                    }
                }
            } else {
                print("[MWM] Preserving existing menu items during transient query failure.")
            }
        }

        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success else {
            resetToDefault()
            return
        }
        let menuBar = menuBarRef as! AXUIElement

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            resetToDefault()
            return
        }

        let (items, calculatedWidth) = parseTopLevelMenuItems(from: children)

        runOnMainThread {
            if self.menuItems != items {
                self.menuItems = items
                self.menuBarWidth = calculatedWidth
                if syncPosition {
                    self.syncWindowPosition(forceShow: false)
                }
            }
        }
    }

    func startTimer() {
        trackingTimer?.invalidate()
        trackingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isEnabled, let app = self.currentAppElement else { return }
            self.tickTracking(appElement: app)
        }
    }

    func stopTimer() {
        trackingTimer?.invalidate()
        trackingTimer = nil
    }

    func tickTracking(appElement: AXUIElement) {
        updateMenuItems(for: appElement, syncPosition: false)

        if currentMainWindow == nil {
            updateMainWindow(appElement: appElement, syncPosition: false)
        }

        syncWindowPosition(forceShow: false)
    }
}

// MARK: - AX Observer C Callback

func observerCallback(observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?) {
    guard let refcon = refcon else { return }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    delegate.handleNotification(element: element, notification: notification as String)
}
