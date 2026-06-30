import Cocoa
import ApplicationServices
import ScreenCaptureKit
import Combine

class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    var statusItem: NSStatusItem!
    var overlayWindow: OverlayPanel?
    var videoView: NSView!
    @Published var isEnabled: Bool = false
    
    var axObserver: AXObserver?
    var currentAppElement: AXUIElement?
    var workspaceCancellable: Any?
    
    var currentMainWindow: AXUIElement?
    var trackedPID: pid_t = 0
    
    var scStream: SCStream?
    var streamDelegate: StreamDelegate?
    
    var lastIsWhiteText: Bool? = nil

    func isImageTextWhite(image: CGImage) -> Bool {
        let sampleWidth = min(30, image.width)
        let sampleHeight = min(20, image.height)
        var bitmapData = [UInt8](repeating: 0, count: sampleWidth * sampleHeight * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        
        guard let context = CGContext(data: &bitmapData, width: sampleWidth, height: sampleHeight,
                                       bitsPerComponent: 8, bytesPerRow: sampleWidth * 4,
                                       space: colorSpace,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return true
        }
        
        context.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        
        var totalBrightness: CGFloat = 0
        var count = 0
        
        for i in 0..<(sampleWidth * sampleHeight) {
            let alpha = bitmapData[i * 4 + 3]
            if alpha > 128 {
                let r = CGFloat(bitmapData[i * 4]) / 255.0
                let g = CGFloat(bitmapData[i * 4 + 1]) / 255.0
                let b = CGFloat(bitmapData[i * 4 + 2]) / 255.0
                totalBrightness += (r * 0.299 + g * 0.587 + b * 0.114)
                count += 1
            }
        }
        
        if count == 0 { return true }
        return (totalBrightness / CGFloat(count)) > 0.5
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "Menu Bar Tracker")
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle Menu Bar Tracker", action: #selector(toggleTrackerFromMenu), keyEquivalent: "t"))
        menu.addItem(NSMenuItem(title: "Settings...", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        
        setupOverlayWindow()
    }
    
    @objc func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.title == "Menu Bar Tracker Setup" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func setupOverlayWindow() {
        overlayWindow = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 24),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered,
                                     defer: false)
        overlayWindow?.level = .normal
        overlayWindow?.backgroundColor = .clear
        overlayWindow?.isOpaque = false
        overlayWindow?.hasShadow = true
        overlayWindow?.ignoresMouseEvents = false
        
        let container = OverlayView(frame: overlayWindow!.contentView!.bounds)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        
        if #available(macOS 26.0, *) {
            container.layer?.cornerRadius = 15.0
        } else {
            container.layer?.cornerRadius = 9.0
        }
        
        videoView = NSView(frame: container.bounds)
        videoView.autoresizingMask = [.width, .height]
        videoView.wantsLayer = true
        container.addSubview(videoView)
        
        overlayWindow?.contentView = container
    }

    @objc func toggleTrackerFromMenu() {
        toggleTracker()
    }

    func toggleTracker() {
        isEnabled.toggle()
        if isEnabled {
            statusItem.button?.image = NSImage(systemSymbolName: "menubar.rectangle.fill", accessibilityDescription: "Menu Bar Tracker Active")
            startTracking()
        } else {
            statusItem.button?.image = NSImage(systemSymbolName: "menubar.rectangle", accessibilityDescription: "Menu Bar Tracker")
            stopTracking()
        }
    }

    func startTracking() {
        workspaceCancellable = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notif in
            guard let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.observeApp(pid: app.processIdentifier)
        }
        
        if let front = NSWorkspace.shared.frontmostApplication {
            observeApp(pid: front.processIdentifier)
        }
        
        startStream()
    }
    
    func startStream() {
        Task {
            do {
                let content = try await SCShareableContent.current
                guard let menuWindow = content.windows.first(where: { $0.title == "Menubar" }) else {
                    print("Menubar window not found")
                    return
                }
                
                let filter = SCContentFilter(desktopIndependentWindow: menuWindow)
                let config = SCStreamConfiguration()
                
                let screen = NSScreen.main ?? NSScreen.screens.first!
                let scale = screen.backingScaleFactor
                
                let windowWidth = menuWindow.frame.width
                let windowHeight = menuWindow.frame.height
                
                config.sourceRect = CGRect(x: 0, y: 0, width: windowWidth, height: windowHeight)
                config.width = Int(windowWidth * scale)
                config.height = Int(windowHeight * scale)
                config.showsCursor = false
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                
                streamDelegate = StreamDelegate()
                streamDelegate?.appDelegate = self
                
                scStream = SCStream(filter: filter, configuration: config, delegate: nil)
                try scStream?.addStreamOutput(streamDelegate!, type: .screen, sampleHandlerQueue: DispatchQueue.global(qos: .userInteractive))
                try await scStream?.startCapture()
            } catch {
                print("Failed to start SCStream: \(error)")
            }
        }
    }

    func stopTracking() {
        if let obs = workspaceCancellable {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceCancellable = nil
        }
        removeObserver()
        scStream?.stopCapture()
        scStream = nil
        streamDelegate = nil
        overlayWindow?.orderOut(nil)
    }
    
    func removeObserver() {
        if let observer = axObserver {
            CFRunLoopRemoveSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)
            axObserver = nil
        }
        currentAppElement = nil
        currentMainWindow = nil
    }

    func observeApp(pid: pid_t) {
        removeObserver()
        trackedPID = pid
        
        let appElement = AXUIElementCreateApplication(pid)
        currentAppElement = appElement
        
        var observerOut: AXObserver?
        let result = AXObserverCreate(pid, observerCallback, &observerOut)
        if result == .success, let observer = observerOut {
            axObserver = observer
            
            AXObserverAddNotification(observer, appElement, kAXMainWindowChangedNotification as CFString, bridge(obj: self))
            AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, bridge(obj: self))
            
            CFRunLoopAddSource(RunLoop.current.getCFRunLoop(), AXObserverGetRunLoopSource(observer), .defaultMode)
            
            updateMainWindow(appElement: appElement)
        }
    }
    
    func updateMainWindow(appElement: AXUIElement) {
        var mainWindowOut: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainWindowOut) == .success {
            let windowElement = mainWindowOut as! AXUIElement
            currentMainWindow = windowElement
            
            if let observer = axObserver {
                AXObserverAddNotification(observer, windowElement, kAXMovedNotification as CFString, bridge(obj: self))
                AXObserverAddNotification(observer, windowElement, kAXResizedNotification as CFString, bridge(obj: self))
                AXObserverAddNotification(observer, windowElement, kAXUIElementDestroyedNotification as CFString, bridge(obj: self))
            }
            syncWindowPosition(forceShow: true)
        } else {
            currentMainWindow = nil
            self.overlayWindow?.orderOut(nil)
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
    
    func updateImage(_ cgImage: CGImage) {
        let isWhite = isImageTextWhite(image: cgImage)
        
        DispatchQueue.main.async {
            if self.lastIsWhiteText != isWhite {
                self.lastIsWhiteText = isWhite
                self.overlayWindow?.contentView?.layer?.backgroundColor = (isWhite ? NSColor.black : NSColor.white).cgColor
            }
            
            if let layer = self.videoView.layer {
                layer.contents = cgImage
                layer.contentsGravity = .topLeft
                layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
            }
        }
    }

    func getRightmostMenuX(appElement: AXUIElement) -> CGFloat? {
        var menuBar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBar) == .success else { return nil }
        
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &children) == .success else { return nil }
        
        guard let childrenArray = children as? [AXUIElement] else { return nil }
        
        var maxX: CGFloat = 0
        for child in childrenArray {
            var position: CFTypeRef?
            var size: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &position)
            AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &size)
            
            var cgPoint = CGPoint.zero
            var cgSize = CGSize.zero
            if let pos = position { AXValueGetValue(pos as! AXValue, .cgPoint, &cgPoint) }
            if let sz = size { AXValueGetValue(sz as! AXValue, .cgSize, &cgSize) }
            
            let childMaxX = cgPoint.x + cgSize.width
            if childMaxX > maxX {
                maxX = childMaxX
            }
        }
        return maxX > 0 ? maxX : nil
    }
    
    func getTrackedWindowNumber() -> Int? {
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
    
    func orderOverlayAboveTrackedWindow() {
        guard let win = overlayWindow else { return }
        if let windowNumber = getTrackedWindowNumber() {
            win.order(.above, relativeTo: windowNumber)
        } else {
            win.orderFront(nil)
        }
    }

    func syncWindowPosition(forceShow: Bool = false) {
        guard isEnabled, let windowElement = currentMainWindow, let appElement = currentAppElement else { return }
        
        var position: CFTypeRef?
        var size: CFTypeRef?
        if AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &position) == .success,
           AXUIElementCopyAttributeValue(windowElement, kAXSizeAttribute as CFString, &size) == .success {
            
            var cgPoint = CGPoint.zero
            var cgSize = CGSize.zero
            AXValueGetValue(position as! AXValue, .cgPoint, &cgPoint)
            AXValueGetValue(size as! AXValue, .cgSize, &cgSize)
            
            if let screen = NSScreen.screens.first {
                let cocoaY = screen.frame.height - cgPoint.y + 4.0
                
                let calculatedMaxX = getRightmostMenuX(appElement: appElement)
                let cropMaxX = (calculatedMaxX ?? (cgPoint.x + cgSize.width)) + 15.0
                let widthPoints = max(cropMaxX, 100.0)
                
                let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
                let heightPoints: CGFloat = menuBarHeight > 0 ? menuBarHeight : 24.0
                
                let newFrame = NSRect(x: cgPoint.x, y: cocoaY, width: widthPoints, height: heightPoints)
                
                guard let win = self.overlayWindow else { return }
                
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
        }
    }
}

func observerCallback(observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?) {
    guard let refcon = refcon else { return }
    let delegate = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    delegate.handleNotification(element: element, notification: notification as String)
}

func bridge<T: AnyObject>(obj: T) -> UnsafeMutableRawPointer {
    return Unmanaged.passUnretained(obj).toOpaque()
}
