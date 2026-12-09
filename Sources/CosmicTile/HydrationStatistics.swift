import AppKit
import TileCore

@MainActor final class HydrationStatistics {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 310),
                                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let totals = NSTextField(wrappingLabelWithString: "")
    private let history = NSTextView.scrollableTextView()
    private var displayedCount = -1
    private var displayedDay: Date?

    init() {
        panel.title = "Estatísticas de hidratação"
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 300, height: 230)
        panel.center()
        let heading = NSTextField(labelWithString: "Histórico de confirmações")
        heading.font = .boldSystemFont(ofSize: 13)
        let text = history.documentView as! NSTextView
        text.isEditable = false
        text.setAccessibilityLabel(heading.stringValue)
        let stack = NSStackView(views: [totals, heading, history])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = panel.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            history.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func show(_ state: DesktopReminders) {
        panel.makeKeyAndOrderFront(nil)
        refresh(state, force: true)
    }

    func refresh(_ state: DesktopReminders, force: Bool = false) {
        guard panel.isVisible else { return }
        let now = Date()
        let day = Calendar.current.startOfDay(for: now)
        guard force || day != displayedDay || state.drinks.count != displayedCount else { return }
        let ml = state.waterTotals(at: now)
        totals.stringValue = "Hoje  ·  \(ml.today) mL\nÚltimos 7 dias  ·  \(ml.week) mL\nTotal registrado  ·  \(ml.all) mL"
        let text = history.documentView as! NSTextView
        text.string = state.drinks.isEmpty ? "Nenhuma confirmação registrada" : state.drinks.reversed().map {
            "\($0.confirmedAt.formatted(date: .numeric, time: .shortened))    ·    \($0.milliliters) mL"
        }.joined(separator: "\n")
        text.scrollRangeToVisible(NSRange(location: 0, length: 0))
        displayedDay = day
        displayedCount = state.drinks.count
    }
}
