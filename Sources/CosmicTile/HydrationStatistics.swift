import AppKit
import Charts
import Combine
import SwiftUI
import TileCore

@MainActor final class HydrationStatistics {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
                                  styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
    private let data = HydrationData()

    init() {
        window.title = "Estatísticas de hidratação"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.contentMinSize = NSSize(width: 580, height: 460)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: HydrationChart(data: data) { [weak window] in
            window?.performClose(nil)
        })
    }

    func show(_ state: DesktopReminders, on screen: NSScreen?) {
        let opening = !window.isVisible
        if opening {
            if let area = screen?.visibleFrame {
                let size = window.frame.size
                window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
            } else {
                window.center()
            }
        }
        refresh(state, force: true)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if opening && !window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
    }

    func refresh(_ state: DesktopReminders, force: Bool = false) {
        guard force || window.isVisible else { return }
        let calendar = HydrationData.localCalendar
        let now = Date()
        let today = calendar.startOfDay(for: now)
        guard force || today != data.today || state.drinks.count != data.drinks.count else { return }
        data.calendar = calendar
        data.today = today
        data.drinks = state.drinks
        data.totals = state.waterTotals(at: now, calendar: calendar)
    }
}

@MainActor private final class HydrationData: ObservableObject {
    @Published var calendar = HydrationData.localCalendar
    @Published var today = HydrationData.localCalendar.startOfDay(for: Date())
    @Published var drinks: [DesktopReminders.Drink] = []
    @Published var totals = (today: 0, week: 0, all: 0)

    static var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

private struct HydrationChart: View {
    @ObservedObject var data: HydrationData
    let close: @MainActor () -> Void
    @State private var period = HydrationPeriod.day
    @State private var selection = HydrationData.localCalendar.startOfDay(for: Date())
    @State private var selectedBucket: Int?
    @State private var showingHistory = false

    private let locale = Locale(identifier: "pt_BR")
    private let cyan = Color(red: 0.35, green: 0.86, blue: 0.98)
    private let mint = Color(red: 0.31, green: 0.90, blue: 0.73)
    private let blue = Color(red: 0.43, green: 0.65, blue: 1)
    private let violet = Color(red: 0.74, green: 0.58, blue: 1)

    private var date: Date { min(selection, data.today) }
    private var range: Range<Date> { period.interval(containing: date, calendar: data.calendar) }

    private func label(for index: Int) -> String {
        if period == .day { return String(format: "%02dh", index) }
        let day = data.calendar.date(byAdding: .day, value: index, to: range.lowerBound)!
        return day.formatted(.dateTime.day().month(.twoDigits).locale(locale))
    }

    private func dateLabel(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
    }

    private func volume(_ amount: Int) -> String {
        "\(amount.formatted(.number.locale(locale))) mL"
    }

    var body: some View {
        let values = period.buckets(for: data.drinks, in: range, calendar: data.calendar)
        let lastDay = data.calendar.date(byAdding: .day, value: -1, to: range.upperBound)!
        let caption = period == .day ? dateLabel(date) : "\(dateLabel(range.lowerBound)) – \(dateLabel(lastDay))"
        VStack(alignment: .leading, spacing: 16) {
            header
            navigation
            chartCard(values: values, caption: caption)
            HStack(spacing: 12) {
                metric("Hoje", value: data.totals.today, color: cyan)
                metric("Últimos 7 dias", value: data.totals.week, color: mint)
                metric("Total registrado", value: data.totals.all, color: violet)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            LinearGradient(colors: [
                Color(red: 0.09, green: 0.16, blue: 0.26),
                Color(red: 0.04, green: 0.07, blue: 0.13),
                Color(red: 0.13, green: 0.10, blue: 0.22)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
        }
        .onChange(of: period) { selectedBucket = nil }
        .onChange(of: selection) { selectedBucket = nil }
        .onChange(of: data.today) { previousDay, newDay in
            if selection >= previousDay || selection > newDay { selection = newDay }
        }
        .sheet(isPresented: $showingHistory) { history }
        .environment(\.locale, locale)
        .environment(\.calendar, data.calendar)
        .environment(\.timeZone, data.calendar.timeZone)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "drop.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(cyan)
                .frame(width: 38, height: 38)
                .background(cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text("Estatísticas de hidratação")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Histórico", systemImage: "clock") { showingHistory = true }
                .help("Histórico de confirmações")
            Button("Fechar", systemImage: "xmark", action: close)
                .keyboardShortcut(.cancelAction)
        }
        .controlSize(.large)
    }

    private var navigation: some View {
        HStack(spacing: 10) {
            Picker("Período", selection: $period) {
                Text("Dia").tag(HydrationPeriod.day)
                Text("Semana").tag(HydrationPeriod.week)
                Text("Mês").tag(HydrationPeriod.month)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 280)
            Spacer(minLength: 12)
            Button {
                selection = data.calendar.date(byAdding: .day, value: -1, to: range.lowerBound)!
            } label: { Image(systemName: "chevron.left") }
            .accessibilityLabel("Período anterior")
            DatePicker("Data do histórico", selection: $selection,
                       in: ...data.today, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .fixedSize()
            Button {
                selection = period.interval(containing: data.today, calendar: data.calendar)
                    .contains(range.upperBound) ? data.today : range.upperBound
            } label: { Image(systemName: "chevron.right") }
            .disabled(range.contains(data.today))
            .accessibilityLabel("Próximo período")
            Button("Hoje") { selection = data.today }
        }
        .controlSize(.large)
    }

    private func chartCard(values: [Int], caption: String) -> some View {
        let total = values.reduce(0, +)
        let palette = [cyan, mint, blue, violet]
        let tickStep = period == .day ? 4 : (period == .month ? 5 : 1)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(caption).font(.subheadline).foregroundStyle(.secondary)
                    Text(volume(total))
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(cyan)
                }
                Spacer()
                if let index = selectedBucket, values.indices.contains(index), total > 0 {
                    Text("\(label(for: index))  ·  \(volume(values[index]))")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(violet.opacity(0.18), in: Capsule())
                }
            }
            Chart(values.indices, id: \.self) { index in
                let color = palette[index * palette.count / values.count]
                BarMark(x: .value("Intervalo", index), y: .value("Volume", values[index]),
                        width: .ratio(0.70))
                    .cornerRadius(5)
                    .foregroundStyle(LinearGradient(colors: [color, color.opacity(0.42)],
                                                    startPoint: .top, endPoint: .bottom))
                    .opacity(selectedBucket == nil || selectedBucket == index ? 1 : 0.42)
                    .accessibilityLabel(label(for: index))
                    .accessibilityValue(volume(values[index]))
            }
            .chartXSelection(value: $selectedBucket)
            .chartXScale(domain: -0.5...(Double(values.count) - 0.5))
            .chartYScale(domain: 0...max(250, Double(values.max() ?? 0) * 1.12))
            .chartXAxis {
                AxisMarks(values: Array(stride(from: 0, to: values.count, by: tickStep))) { mark in
                    AxisTick()
                    if let index = mark.as(Int.self) {
                        AxisValueLabel { Text(label(for: index)).monospacedDigit() }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                        .foregroundStyle(.white.opacity(0.18))
                    AxisValueLabel()
                }
            }
            .chartYAxisLabel("mL")
            .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
            .overlay {
                if total == 0 {
                    Label("Nenhuma confirmação neste período", systemImage: "drop")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(18)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.12)) }
    }

    private func metric(_ label: String, value: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(volume(value)).font(.title3.bold()).monospacedDigit().foregroundStyle(color)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Histórico de confirmações").font(.headline)
                Spacer()
                Button("Fechar") { showingHistory = false }
                    .keyboardShortcut(.cancelAction)
            }
            if data.drinks.isEmpty {
                Text("Nenhuma confirmação registrada").foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            } else {
                List(data.drinks.indices.reversed(), id: \.self) { index in
                    let drink = data.drinks[index]
                    HStack {
                        Text(drink.confirmedAt.formatted(.dateTime.day().month().year().hour().minute()
                            .locale(locale)))
                        Spacer()
                        Text(volume(drink.milliliters)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
                .accessibilityLabel("Histórico de confirmações")
            }
        }
        .padding(20)
        .frame(width: 460, height: 360)
    }
}
