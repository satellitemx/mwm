import Cocoa

/// Non-activating panel: accepts mouse events but never steals focus from the tracked application.
class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
