import SwiftUI
import AppKit

// MARK: - Mouse-Down Detection

/// Bridges AppKit's mouseDown to SwiftUI, triggering the action on finger press
/// rather than on release — matching native macOS menu bar behavior.
struct MouseDownView: NSViewRepresentable {
    let onMouseDown: () -> Void

    func makeNSView(context: Context) -> MouseDownNSView {
        MouseDownNSView(onMouseDown: onMouseDown)
    }

    func updateNSView(_ nsView: MouseDownNSView, context: Context) {
        nsView.onMouseDown = onMouseDown
    }
}

class MouseDownNSView: NSView {
    var onMouseDown: () -> Void

    init(onMouseDown: @escaping () -> Void) {
        self.onMouseDown = onMouseDown
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        onMouseDown()
    }
}
