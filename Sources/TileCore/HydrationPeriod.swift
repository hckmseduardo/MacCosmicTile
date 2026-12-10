import Foundation

public enum HydrationPeriod: CaseIterable {
    case day, week, month

    /// Local calendar periods, with weeks starting on Monday on both desktops.
    public func interval(containing date: Date, calendar: Calendar) -> Range<Date> {
        let day = calendar.startOfDay(for: date)
        switch self {
        case .day:
            return day..<calendar.date(byAdding: .day, value: 1, to: day)!
        case .week:
            let offset = (calendar.component(.weekday, from: day) + 5) % 7
            let monday = calendar.date(byAdding: .day, value: -offset, to: day)!
            return monday..<calendar.date(byAdding: .day, value: 7, to: monday)!
        case .month:
            let month = calendar.dateInterval(of: .month, for: date)!
            return month.start..<month.end
        }
    }

    public func buckets(for drinks: [DesktopReminders.Drink], in interval: Range<Date>, calendar: Calendar) -> [Int] {
        let count = self == .day ? 24 : calendar.dateComponents([.day], from: interval.lowerBound, to: interval.upperBound).day!
        var result = [Int](repeating: 0, count: count)
        for drink in drinks where interval.contains(drink.confirmedAt) {
            let index = self == .day
                ? calendar.component(.hour, from: drink.confirmedAt)
                : calendar.dateComponents([.day], from: interval.lowerBound, to: calendar.startOfDay(for: drink.confirmedAt)).day!
            result[index] += drink.milliliters
        }
        return result
    }
}
