import Cocoa

// MARK: - SF Symbol Icon Mapping

extension AppDelegate {

    func iconForMenuItem(title: String, hasAXImage: Bool) -> NSImage? {
        let lower = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // Edit operations
        if lower.hasPrefix("undo") { return sfSymbol("arrow.uturn.backward") }
        if lower.hasPrefix("redo") { return sfSymbol("arrow.uturn.forward") }
        if lower.hasPrefix("cut") { return sfSymbol("scissors") }
        if lower.hasPrefix("copy") { return sfSymbol("doc.on.doc") }
        if lower.hasPrefix("paste") { return sfSymbol("doc.on.clipboard") }
        if lower.hasPrefix("delete") || lower.hasPrefix("trash") { return sfSymbol("trash") }
        if lower.hasPrefix("select all") { return sfSymbol("selection.pin.in.out") }
        if lower.contains("find") || lower.contains("search") { return sfSymbol("magnifyingglass") }

        // File operations
        if lower.hasPrefix("new") { return sfSymbol("plus") }
        if lower.hasPrefix("open") { return sfSymbol("folder") }
        if lower.hasPrefix("save") { return sfSymbol("square.and.arrow.down") }
        if lower.hasPrefix("print") { return sfSymbol("printer") }
        if lower.hasPrefix("share") { return sfSymbol("square.and.arrow.up") }

        // View operations
        if lower.contains("zoom in") || lower.contains("actual size") { return sfSymbol("plus.magnifyingglass") }
        if lower.contains("zoom out") { return sfSymbol("minus.magnifyingglass") }
        if lower.contains("reload") || lower.contains("refresh") { return sfSymbol("arrow.clockwise") }
        if lower.contains("full screen") { return sfSymbol("arrow.up.left.and.arrow.down.right") }

        // App operations
        if lower.contains("preferences") || lower.contains("settings") { return sfSymbol("gearshape") }
        if lower.contains("help") { return sfSymbol("questionmark.circle") }
        if lower.contains("close") { return sfSymbol("xmark") }
        if lower.contains("quit") { return sfSymbol("power") }

        // Browsing
        if lower.contains("info") || lower.contains("get info") { return sfSymbol("info.circle") }
        if lower.contains("history") { return sfSymbol("clock") }
        if lower.contains("bookmark") { return sfSymbol("bookmark") }
        if lower.contains("downloads") { return sfSymbol("arrow.down.circle") }

        if hasAXImage { return sfSymbol("doc.text.image") }

        return nil
    }

    func sfSymbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }
}
