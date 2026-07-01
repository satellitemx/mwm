import Cocoa
import ApplicationServices

// MARK: - AX Observer Management & Window Tracking

extension AppDelegate {

    func observeApp(pid: pid_t) {
        removeObserver()
        trackedPID = pid

        let appElement = AXUIElementCreateApplication(pid)
        currentAppElement = appElement

        updateMenuItems(for: appElement)

        var observerOut: AXObserver?
        let result = AXObserverCreate(pid, observerCallback, &observerOut)
        if result == .success, let observer = observerOut {
            axObserver = observer

            AXObserverAddNotification(observer, appElement, kAXMainWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
            AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())

            CFRunLoopAddSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)

            updateMainWindow(appElement: appElement)
        }
    }

    func removeObserver() {
        if let observer = axObserver {
            CFRunLoopRemoveSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)
            axObserver = nil
        }
        currentAppElement = nil
        currentMainWindow = nil
        DispatchQueue.main.async {
            self.menuItems = []
        }
    }

    func updateMainWindow(appElement: AXUIElement) {
        var mainWindowOut: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowOut) == .success {
            let windowElement = mainWindowOut as! AXUIElement
            currentMainWindow = windowElement

            if let observer = axObserver {
                AXObserverAddNotification(observer, windowElement, kAXMovedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
                AXObserverAddNotification(observer, windowElement, kAXResizedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
                AXObserverAddNotification(observer, windowElement, kAXUIElementDestroyedNotification as CFString, Unmanaged.passUnretained(self).toOpaque())
            }
            syncWindowPosition(forceShow: true)
        } else {
            currentMainWindow = nil
            syncWindowPosition(forceShow: false)
        }
    }

    func handleNotification(element: AXUIElement, notification: String) {
        switch notification {
        case kAXMainWindowChangedNotification, kAXFocusedWindowChangedNotification:
            if let app = currentAppElement {
                updateMainWindow(appElement: app)
            }
        case kAXUIElementDestroyedNotification:
            currentMainWindow = nil
            overlayWindow?.orderOut(nil)
            if let app = currentAppElement {
                updateMainWindow(appElement: app)
            }
        case kAXMovedNotification, kAXResizedNotification:
            syncWindowPosition()
        default:
            break
        }
    }

    func updateMenuItems(for appElement: AXUIElement) {
        func resetToDefault() {
            DispatchQueue.main.async {
                self.menuItems = []
                self.menuBarWidth = 200
                self.syncWindowPosition(forceShow: false)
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

        DispatchQueue.main.async {
            self.menuItems = items
            self.menuBarWidth = calculatedWidth
            self.syncWindowPosition(forceShow: false)
        }
    }
}

// MARK: - AX Observer C Callback

func observerCallback(observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?) {
    guard let refcon = refcon else { return }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    delegate.handleNotification(element: element, notification: notification as String)
}
