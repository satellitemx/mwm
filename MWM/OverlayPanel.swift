import Cocoa

// Non-activating panel: accepts mouse events but never steals focus
class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

class OverlayView: NSView {
    override var isFlipped: Bool { return true }
    
    override func mouseDown(with event: NSEvent) {
        let locationInWindow = event.locationInWindow
        let cgPoint = CGPoint(x: locationInWindow.x, y: 12)
        
        if let mouseEvent = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: cgPoint, mouseButton: .left) {
            mouseEvent.post(tap: .cghidEventTap)
        }
        Thread.sleep(forTimeInterval: 0.05)
        if let mouseUpEvent = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: cgPoint, mouseButton: .left) {
            mouseUpEvent.post(tap: .cghidEventTap)
        }
    }
}
