import Cocoa
import ApplicationServices

// MARK: - Menu Trigger & Construction

extension AppDelegate {

    func triggerMenu(for item: TopLevelMenuItem) {
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item.element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let itemChildren = childrenRef as? [AXUIElement] else {
            return
        }

        let targetAXMenu = itemChildren.first { child in
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            return (roleRef as? String) == kAXMenuRole
        }

        if let axMenu = targetAXMenu, let contentView = overlayWindow?.contentView {
            let nsMenu = buildNSMenu(from: axMenu, title: item.title)

            // Calculate X from accumulated widths of preceding items + left padding
            var atX: CGFloat = 4.0
            for menuItem in menuItems {
                if menuItem.id == item.id { break }
                atX += menuItem.width
            }

            // Position menu just below the overlay bar (non-flipped: y=0 is bottom)
            let menuOrigin = CGPoint(x: atX, y: -4.0)

            activeMenuItemID = item.id
            nsMenu.popUp(positioning: nil, at: menuOrigin, in: contentView)
            activeMenuItemID = nil
        }
    }

    /// Recursively parses AXMenu elements and constructs an equivalent Cocoa NSMenu.
    private func buildNSMenu(from axMenuElement: AXUIElement, title: String) -> NSMenu {
        let nsMenu = NSMenu(title: title)
        nsMenu.autoenablesItems = false

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axMenuElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return nsMenu
        }

        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard let role = roleRef as? String, role == kAXMenuItemRole else { continue }

            if let menuItem = buildNSMenuItem(from: child) {
                nsMenu.addItem(menuItem)
            }
        }

        return nsMenu
    }

    private func shouldExcludeMenuItem(axElement: AXUIElement) -> Bool {
        var alternateRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axElement, "AXMenuItemAlternate" as CFString, &alternateRef) == .success,
           let isAlternate = alternateRef as? Bool, isAlternate {
            return true
        }
        return false
    }

    private func isSeparatorItem(title: String, subrole: String?) -> Bool {
        return subrole == "AXMenuSeparator" || (title.isEmpty && subrole == nil)
    }

    private func isMenuItemEnabled(axElement: AXUIElement) -> Bool {
        var enabledRef: CFTypeRef?
        AXUIElementCopyAttributeValue(axElement, kAXEnabledAttribute as CFString, &enabledRef)
        return (enabledRef as? Bool) ?? true
    }

    private func buildNSMenuItem(from axElement: AXUIElement) -> NSMenuItem? {
        if shouldExcludeMenuItem(axElement: axElement) {
            return nil
        }

        let itemTitle = axStringAttribute(axElement, kAXTitleAttribute)
        let subrole = axOptionalStringAttribute(axElement, kAXSubroleAttribute)

        if isSeparatorItem(title: itemTitle, subrole: subrole) {
            return NSMenuItem.separator()
        }

        let isItemEnabled = isMenuItemEnabled(axElement: axElement)
        let hasAXImage = axChildrenContainImage(axElement)

        let nsMenuItem = NSMenuItem(title: itemTitle, action: #selector(menuItemTriggered(_:)), keyEquivalent: "")
        nsMenuItem.target = self
        nsMenuItem.isEnabled = isItemEnabled
        nsMenuItem.representedObject = axElement

        if let icon = iconForMenuItem(title: itemTitle, hasAXImage: hasAXImage) {
            nsMenuItem.image = icon
        }

        applyCheckmarkState(to: nsMenuItem, from: axElement)
        applyKeyboardShortcut(to: nsMenuItem, from: axElement)
        attachSubmenu(to: nsMenuItem, from: axElement, title: itemTitle)

        return nsMenuItem
    }

    @objc private func menuItemTriggered(_ sender: NSMenuItem) {
        guard let axElement = sender.representedObject as! AXUIElement? else { return }
        let result = AXUIElementPerformAction(axElement, kAXPressAction as CFString)
        if result != .success {
            print("Failed to perform kAXPressAction: \(result)")
        }
    }
}

// MARK: - AX Attribute Helpers

private extension AppDelegate {

    func axStringAttribute(_ element: AXUIElement, _ attribute: String) -> String {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &ref)
        return (ref as? String) ?? ""
    }

    func axOptionalStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &ref)
        return ref as? String
    }

    func axChildrenContainImage(_ element: AXUIElement) -> Bool {
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return false
        }
        return children.contains { child in
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            return (roleRef as? String) == kAXImageRole
        }
    }
}

// MARK: - Menu Item Properties

private extension AppDelegate {

    func applyCheckmarkState(to menuItem: NSMenuItem, from axElement: AXUIElement) {
        var valueRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axElement, kAXValueAttribute as CFString, &valueRef) == .success {
            if let intVal = valueRef as? Int {
                menuItem.state = intVal == 1 ? .on : .off
            } else if let boolVal = valueRef as? Bool {
                menuItem.state = boolVal ? .on : .off
            }
        }
        var markCharRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axElement, kAXMenuItemMarkCharAttribute as CFString, &markCharRef) == .success,
           let markChar = markCharRef as? String, !markChar.isEmpty {
            menuItem.state = .on
        }
    }

    func applyKeyboardShortcut(to menuItem: NSMenuItem, from axElement: AXUIElement) {
        var cmdCharRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axElement, kAXMenuItemCmdCharAttribute as CFString, &cmdCharRef) == .success,
              let cmdChar = cmdCharRef as? String, !cmdChar.isEmpty else {
            return
        }
        menuItem.keyEquivalent = cmdChar.lowercased()

        var cmdModsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(axElement, kAXMenuItemCmdModifiersAttribute as CFString, &cmdModsRef) == .success,
           let cmdModsInt = cmdModsRef as? Int {
            menuItem.keyEquivalentModifierMask = axModifiersToNSEventModifierFlags(modifiersVal: cmdModsInt)
        } else {
            menuItem.keyEquivalentModifierMask = .command
        }
    }

    func attachSubmenu(to menuItem: NSMenuItem, from axElement: AXUIElement, title: String) {
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return
        }
        if let axSubMenu = children.first(where: {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue($0, kAXRoleAttribute as CFString, &roleRef)
            return (roleRef as? String) == kAXMenuRole
        }) {
            menuItem.submenu = buildNSMenu(from: axSubMenu, title: title)
        }
    }

    func axModifiersToNSEventModifierFlags(modifiersVal: Int) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        let axMods = AXMenuItemModifiers(rawValue: UInt32(modifiersVal))

        if !axMods.contains(.noCommand) { flags.insert(.command) }
        if axMods.contains(.shift) { flags.insert(.shift) }
        if axMods.contains(.option) { flags.insert(.option) }
        if axMods.contains(.control) { flags.insert(.control) }

        return flags
    }
}


