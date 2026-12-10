import AppKit
import TileCore
import SwiftUI
import Charts

@MainActor final class HydrationStatistics {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 550, height: 545),
                                styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let chart = NSHostingView(rootView: HydrationChart(drinks: [], today: Date(), calendar: .current))
    private let totals = NSTextField(wrappingLabelWithString: "")
    private let history = NSTextView.scrollableTextView()
    private var displayedCount = -1
    private var displayedDay: Date?

    init() {
        panel.title = "Estatísticas de hidratação"
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 460, height: 520)
        panel.center()
        let heading = NSTextField(labelWithString: "Histórico de confirmações")
        heading.font = .boldSystemFont(ofSize: 13)
        let text = history.documentView as! NSTextView
        text.isEditable = false
        text.setAccessibilityLabel(heading.stringValue)
        let stack = NSStackView(views: [chart, totals, heading, history])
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
            chart.widthAnchor.constraint(equalTo: stack.widthAnchor),
            chart.heightAnchor.constraint(equalToConstant: 285),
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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.startOfDay(for: now)
        guard force || day != displayedDay || state.drinks.count != displayedCount else { return }
        chart.rootView = HydrationChart(drinks: state.drinks, today: day, calendar: calendar)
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

private struct HydrationChart: View {
    let drinks: [DesktopReminders.Drink]
    let today: Date
    let calendar: Calendar
    @State private var period = HydrationPeriod.day
    @State private var selection = Calendar.current.startOfDay(for: Date())

    private var date: Date { min(selection, today) }
    private var range: Range<Date> { period.interval(containing: date, calendar: calendar) }

    private func label(for index: Int) -> String {
        if period == .day { return String(format: "%02dh", index) }
        let day = calendar.date(byAdding: .day, value: index, to: range.lowerBound)!
        return day.formatted(.dateTime.day().month(.twoDigits).locale(Locale(identifier: "pt_BR")))
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "pt_BR")))
    }

    var body: some View {
        let values = period.buckets(for: drinks, in: range, calendar: calendar)
        let total = values.reduce(0, +)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: range.upperBound)!
        let caption = period == .day ? dateLabel(date) : "\(dateLabel(range.lowerBound)) – \(dateLabel(lastDay))"
        VStack(alignment: .leading, spacing: 10) {
            Picker("Período", selection: $period) {
                Text("Dia").tag(HydrationPeriod.day)
                Text("Semana").tag(HydrationPeriod.week)
                Text("Mês").tag(HydrationPeriod.month)
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Button { selection = calendar.date(byAdding: .day, value: -1, to: range.lowerBound)! } label: {
                    Image(systemName: "chevron.left")
                }.accessibilityLabel("Período anterior")
                DatePicker("Data do histórico", selection: $selection,
                           in: ...today, displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.compact)
                Button { selection = period.interval(containing: today, calendar: calendar).contains(range.upperBound) ? today : range.upperBound } label: {
                    Image(systemName: "chevron.right")
                }.disabled(range.contains(today)).accessibilityLabel("Próximo período")
                Button("Hoje") { selection = today }
            }
            HStack {
                Text(caption)
                Spacer()
                Text("\(total) mL").bold().monospacedDigit()
            }
            Chart(Array(values.indices), id: \.self) { index in
                BarMark(x: .value("Intervalo", index), y: .value("Volume", values[index]))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(label(for: index))
                    .accessibilityValue("\(values[index]) mL")
            }
            .chartXScale(domain: -0.5...(Double(values.count) - 0.5))
            .chartXAxis {
                let step = period == .day ? 4 : (period == .month ? 5 : 1)
                AxisMarks(values: Array(stride(from: 0, to: values.count, by: step))) { mark in
                    AxisTick()
                    if let index = mark.as(Int.self) { AxisValueLabel { Text(label(for: index)) } }
                }
            }
            .chartYScale(domain: 0...max(1, values.max() ?? 0))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .chartYAxisLabel("mL")
            .overlay { if total == 0 { Text("Nenhuma confirmação neste período").foregroundStyle(.secondary) } }
        }
        .onChange(of: today) { previousDay, newDay in
            if selection >= previousDay || selection > newDay { selection = newDay }
        }
        .environment(\.locale, Locale(identifier: "pt_BR"))
        .environment(\.calendar, calendar)
    }
}
