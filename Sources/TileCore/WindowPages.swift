import CoreGraphics

/// One monitor's session-local layouts. Changes to one page leave its neighbors intact.
public struct WindowPages: Equatable, Sendable {
    public static let capacity = 4

    private var pages: [Layout] = []
    public private(set) var active = 0
    public var count: Int { pages.count }
    public var current: Layout? { pages.indices.contains(active) ? pages[active] : nil }
    public var ids: [Int] { pages.flatMap(\.ids) }

    public init() {}

    public func contains(_ id: Int) -> Bool { page(of: id) != nil }

    private func page(of id: Int) -> Int? {
        pages.firstIndex { $0.ids.contains(id) }
    }

    public mutating func insert(_ id: Int, focused: Int?, previous: Int?, area: CGRect,
                                gap: Double, manualAxis: Axis?) {
        guard !contains(id) else { return }
        let hasRoom: (Layout) -> Bool = { $0.ids.count < Self.capacity }
        let index = current.map(hasRoom) == true ? active : pages.firstIndex(where: hasRoom)
        guard let index else { pages.append(.leaf(id)); return }

        let layout = pages[index]
        let preferred = Placement.anchor(existing: layout.ids, focused: focused, previous: previous)
        let frames = layout.frames(in: area.insetBy(dx: gap, dy: gap), gap: gap)
        let anchor = manualAxis == nil ? Placement.target(frames: frames, preferred: preferred, gap: gap) : preferred
        let region = anchor.flatMap { frames[$0] } ?? area
        pages[index] = layout.inserting(id, beside: anchor, axis: manualAxis ?? Placement.axis(for: region))
    }

    public mutating func remove(_ id: Int) {
        guard let index = page(of: id) else { return }
        if let remaining = pages[index].removing(id) {
            pages[index] = remaining
        } else {
            pages.remove(at: index)
            if index < active || active == pages.count { active = max(0, active - 1) }
        }
    }

    @discardableResult public mutating func select(_ id: Int) -> Bool {
        guard let index = page(of: id), index != active else { return false }
        active = index
        return true
    }

    public mutating func turn(forward: Bool) -> Int? {
        guard count > 1 else { return nil }
        active = (active + (forward ? 1 : count - 1)) % count
        return forward ? current?.ids.first : current?.ids.last
    }

    public mutating func editCurrent(_ edit: (Layout) -> Layout) {
        guard let current else { return }
        pages[active] = edit(current)
    }
}
