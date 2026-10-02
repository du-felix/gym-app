import Foundation

enum Analytics {
    static let day: TimeInterval = 86_400

    /// Latest session is more than 5 % below the best of the three sessions before it.
    static func isRegressing(_ history: [Exposure]) -> Bool {
        guard history.count >= 4, let last = history.last else { return false }
        let prior = history.dropLast().suffix(3).map(\.bestE1RM).max() ?? 0
        return prior > 0 && last.bestE1RM < prior * 0.95
    }

    /// Relative e1RM change for one exercise over the last `days` days.
    /// Compares the best of the first two sessions in the window with the best of the last two,
    /// which smooths out a single good or bad day.
    static func change(_ history: [Exposure], days: Int, now: Date = .now) -> Double? {
        let start = now.addingTimeInterval(-Double(days) * day)
        let window = history.filter { $0.date >= start }
        guard window.count >= 4 else { return nil }
        let before = window.prefix(2).map(\.bestE1RM).max() ?? 0
        let after = window.suffix(2).map(\.bestE1RM).max() ?? 0
        guard before > 0 else { return nil }
        return after / before - 1
    }

    struct IndexPoint: Identifiable {
        var id: Date { week }
        let week: Date
        let change: Double
    }

    /// Overall strength over the last `weeks` weeks as one line. Each exercise is compared with
    /// its own baseline (the last session before the window, or its first one inside it), and
    /// each week shows the median change of the exercises trained that week. Weeks without
    /// training are left out.
    static func strengthIndex(_ histories: [[Exposure]], weeks: Int = 12, now: Date = .now) -> [IndexPoint] {
        let calendar = Calendar.current
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
              let start = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisWeek) else { return [] }
        var perWeek: [Date: [Double]] = [:]
        for history in histories {
            let inside = history.filter { $0.date >= start }
            guard let baseline = (history.last { $0.date < start } ?? inside.first)?.bestE1RM, baseline > 0 else { continue }
            var best: [Date: Double] = [:]
            for exposure in inside {
                guard let week = calendar.dateInterval(of: .weekOfYear, for: exposure.date)?.start else { continue }
                best[week] = max(best[week] ?? 0, exposure.bestE1RM)
            }
            for (week, value) in best { perWeek[week, default: []].append(value / baseline - 1) }
        }
        return perWeek.compactMap { week, values in median(values).map { IndexPoint(week: week, change: $0) } }
            .sorted { $0.week < $1.week }
    }

    /// Median change across all exercises with enough data.
    static func strengthChange(_ histories: [[Exposure]], days: Int, now: Date = .now) -> Double? {
        median(histories.compactMap { change($0, days: days, now: now) })
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    // MARK: Body weight

    struct WeightPoint: Identifiable {
        var id: Date { date }
        let date: Date
        let kg: Double
        let trend: Double
    }

    /// Exponentially smoothed trend (10 % per day). Day-to-day scale readings swing by
    /// 1–2 kg from water and food, so the trend is the number that matters.
    static func weightTrend(_ entries: [(date: Date, kg: Double)]) -> [WeightPoint] {
        var points: [WeightPoint] = []
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard let previous = points.last else {
                points.append(WeightPoint(date: entry.date, kg: entry.kg, trend: entry.kg))
                continue
            }
            let days = max(entry.date.timeIntervalSince(previous.date) / day, 1)
            let alpha = 1 - pow(0.9, days)
            let trend = previous.trend + alpha * (entry.kg - previous.trend)
            points.append(WeightPoint(date: entry.date, kg: entry.kg, trend: trend))
        }
        return points
    }

    /// kg per week from a least-squares fit over the last 28 days. Needs at least four
    /// weigh-ins spread over ten days or more.
    static func weeklyRate(_ points: [WeightPoint]) -> Double? {
        guard let end = points.last?.date else { return nil }
        let recent = points.filter { $0.date >= end.addingTimeInterval(-28 * day) }
        guard recent.count >= 4, let start = recent.first?.date,
              end.timeIntervalSince(start) >= 10 * day else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(start) / day }
        let ys = recent.map(\.kg)
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var sxy = 0.0
        var sxx = 0.0
        for (x, y) in zip(xs, ys) {
            sxy += (x - mx) * (y - my)
            sxx += (x - mx) * (x - mx)
        }
        guard sxx > 0 else { return nil }
        return sxy / sxx * 7
    }
}

func signedPercent(_ value: Double) -> String {
    let text = abs(value * 100).formatted(.number.precision(.fractionLength(1)))
    return (value < 0 ? "−" : "+") + text + " %"
}
