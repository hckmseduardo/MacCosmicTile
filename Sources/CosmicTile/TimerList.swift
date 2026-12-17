import AppKit
import TileCore

@MainActor final class TimerList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = NSTableView()
    private var timers: [ReminderTimer] = []
    private var now: Double = 0

    private enum Column: String, CaseIterable {
        case name = "Nome"
        case time = "Tempo restante"
        case url = "URL"

        var identifier: NSUserInterfaceItemIdentifier { .init(rawValue) }
    }

    var selectedID: Int? {
        timers.indices.contains(table.selectedRow) ? timers[table.selectedRow].id : nil
    }

    override init() {
        super.init()
        for (kind, width) in zip(Column.allCases, [CGFloat(180), 120, 320]) {
            let column = NSTableColumn(identifier: kind.identifier)
            column.title = kind.rawValue
            column.width = width
            column.minWidth = kind == .time ? 108 : 80
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.allowsColumnReordering = false
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.autoresizingMask = [.width]
        table.setAccessibilityLabel("Temporizadores")
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(equalToConstant: 148).isActive = true
    }

    func selectTimer(_ id: Int) {
        guard let row = timers.firstIndex(where: { $0.id == id }) else { return }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    func refresh(_ timers: [ReminderTimer], at now: Double) {
        let selection = table.selectedRow
        let selectedID = self.selectedID
        let structureChanged = !self.timers.lazy.map(\.id).elementsEqual(timers.lazy.map(\.id))
        self.timers = timers
        self.now = now
        if structureChanged {
            table.reloadData()
            if !timers.isEmpty {
                let row = timers.firstIndex { $0.id == selectedID } ?? min(max(0, selection), timers.count - 1)
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            return
        }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        for row in visible.location ..< min(NSMaxRange(visible), timers.count) {
            for (index, kind) in Column.allCases.enumerated() {
                if let view = table.view(atColumn: index, row: row, makeIfNecessary: false) {
                    update(view, for: kind, timer: timers[row])
                }
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { timers.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, let kind = Column(rawValue: column.identifier.rawValue) else { return nil }
        let timer = timers[row]
        let view: NSView
        if kind == .url {
            let id = timer.id
            let link = ActionButton("") { [weak self] in
                guard let timer = self?.timers.first(where: { $0.id == id }),
                      let url = ReminderTimer.webURL(timer.link) else { return }
                NSWorkspace.shared.open(url)
            }
            link.isBordered = false
            link.alignment = .left
            link.lineBreakMode = .byTruncatingTail
            link.isHidden = true
            view = link
        } else {
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            if kind == .time {
                label.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            }
            view = label
        }
        update(view, for: kind, timer: timer)
        return view
    }

    private func update(_ view: NSView, for column: Column, timer: ReminderTimer) {
        switch column {
        case .name, .time:
            guard let label = view as? NSTextField else { return }
            let text = column == .name ? timer.displayName : ReminderControls.clockText(timer.remaining(at: now))
            if label.stringValue != text { label.stringValue = text }
            if column == .time {
                let color: NSColor = timer.countdown == .finished ? .systemOrange : .labelColor
                if label.textColor != color { label.textColor = color }
            }
        case .url:
            guard let link = view as? NSButton else { return }
            let address = ReminderTimer.webURL(timer.link)?.absoluteString
            guard link.toolTip != address else { return }
            link.isHidden = address == nil
            link.toolTip = address
            link.attributedTitle = NSAttributedString(string: address ?? "", attributes: [
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)
            ])
        }
    }
}
