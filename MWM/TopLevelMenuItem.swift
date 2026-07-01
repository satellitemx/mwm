import ApplicationServices

struct TopLevelMenuItem: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let element: AXUIElement
    let width: CGFloat

    static func == (lhs: TopLevelMenuItem, rhs: TopLevelMenuItem) -> Bool {
        return lhs.title == rhs.title && CFEqual(lhs.element, rhs.element) && lhs.width == rhs.width
    }
}
