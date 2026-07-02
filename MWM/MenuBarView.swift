import SwiftUI
import Combine
import AppKit

struct MenuBarView: View {
    @ObservedObject var appDelegate: AppDelegate

    var body: some View {
        HStack(spacing: 0) {
            ForEach(appDelegate.menuItems) { item in
                MenuBarButton(item: item, appDelegate: appDelegate)
            }
        }
        .padding(4)
    }
}

struct MenuBarButton: View {
    let item: TopLevelMenuItem
    @ObservedObject var appDelegate: AppDelegate

    @State private var isHovered = false

    private var isAppName: Bool {
        appDelegate.menuItems.first?.id == item.id
    }

    private var isActive: Bool {
        appDelegate.activeMenuItemID == item.id
    }

    private var cornerRadius: CGFloat {
        if #available(macOS 26.0, *) {
            return 11.0
        } else {
            return 5.0
        }
    }

    private var showBackground: Bool {
        isHovered || isActive
    }

    var body: some View {
        Text(item.title)
            .font(.system(size: 13, weight: isAppName ? .bold : .regular))
            .foregroundColor(.primary)
            .frame(width: item.width, height: 24)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(showBackground ? Color.primary.opacity(isActive ? 0.18 : 0.10) : Color.clear)
            )
            .contentShape(Rectangle())
            .onHover { hover in
                isHovered = hover
            }
            .overlay(
                MouseDownView {
                    appDelegate.triggerMenu(for: item)
                }
            )
    }
}

// MARK: - Mouse-Down Detection

/// Bridges AppKit's mouseDown to SwiftUI, triggering the action on finger press
/// rather than on release — matching native macOS menu bar behavior.
private struct MouseDownView: NSViewRepresentable {
    let onMouseDown: () -> Void

    func makeNSView(context: Context) -> MouseDownNSView {
        MouseDownNSView(onMouseDown: onMouseDown)
    }

    func updateNSView(_ nsView: MouseDownNSView, context: Context) {
        nsView.onMouseDown = onMouseDown
    }
}

private class MouseDownNSView: NSView {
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
