import Foundation
import SwiftData

/// Finished sessions flattened into per-exercise histories. Built on demand in views;
/// a personal log is small enough that caching is not worth the complexity.
struct TrainingLog {
    struct Item {
        let exercise: Exercise
        var exposures: [Exposure]
    }

    private(set) var byID: [PersistentIdentifier: Item] = [:]
    let bodyweights: [(date: Date, kg: Double)]

    init(sessions: [WorkoutSession], weights: [BodyWeightEntry]) {
        let bodyweights = weights.map { (date: $0.date, kg: $0.kg) }.sorted { $0.date < $1.date }
        self.bodyweights = bodyweights

        let finished = sessions.filter { $0.endedAt != nil }.sorted { $0.startedAt < $1.startedAt }
        for session in finished {
            var grouped: [PersistentIdentifier: (exercise: Exercise, sets: [SetValue])] = [:]
            for entry in session.orderedEntries {
                guard let exercise = entry.exercise else { continue }
                let values = entry.orderedSets.map(\.value)
                guard !values.isEmpty else { continue }
                let id = exercise.persistentModelID
                if grouped[id] == nil { grouped[id] = (exercise, []) }
                grouped[id]?.sets += values
            }
            for (id, group) in grouped {
                let offset = group.exercise.isBodyweight ? (Self.bodyweight(at: session.startedAt, in: bodyweights) ?? 0) : 0
                let exposure = Exposure(date: session.startedAt, sets: group.sets, loadOffset: offset)
                if byID[id] == nil { byID[id] = Item(exercise: group.exercise, exposures: []) }
                byID[id]?.exposures.append(exposure)
            }
        }
    }

    var items: [Item] { Array(byID.values) }
    var histories: [[Exposure]] { byID.values.map(\.exposures) }
    var latestBodyweight: Double? { bodyweights.last?.kg }

    func exposures(for exercise: Exercise) -> [Exposure] {
        byID[exercise.persistentModelID]?.exposures ?? []
    }

    /// The live sets of a session entry as an exposure (for summaries of the current session).
    func exposure(of entry: SessionExercise, at date: Date) -> Exposure {
        let values = entry.orderedSets.map(\.value)
        let offset = (entry.exercise?.isBodyweight ?? false) ? (Self.bodyweight(at: date, in: bodyweights) ?? 0) : 0
        return Exposure(date: date, sets: values, loadOffset: offset)
    }

    /// Hard sets (≤ 4 RIR) per muscle in a date interval.
    func hardSets(for muscle: Muscle, from start: Date, to end: Date) -> Int {
        var count = 0
        for item in byID.values where item.exercise.muscle == muscle {
            for exposure in item.exposures where exposure.date >= start && exposure.date <= end {
                count += exposure.sets.filter { $0.rir <= 4 }.count
            }
        }
        return count
    }

    func suggestion(for exercise: Exercise, range: RepRange) -> Suggestion {
        let history = exposures(for: exercise)
        let bodyweight = latestBodyweight
        var weekly: Int?
        if let lastDate = history.last?.date {
            weekly = hardSets(for: exercise.muscle, from: lastDate.addingTimeInterval(-6.5 * Analytics.day), to: lastDate)
        }
        let context = Progression.Context(
            range: range,
            increment: exercise.increment,
            currentOffset: exercise.isBodyweight ? (bodyweight ?? 0) : 0,
            loadKnown: !exercise.isBodyweight || bodyweight != nil,
            weeklyHardSets: weekly,
            muscle: exercise.muscle.label
        )
        return Progression.suggest(history: history, context: context)
    }

    static func bodyweight(at date: Date, in weights: [(date: Date, kg: Double)]) -> Double? {
        weights.last(where: { $0.date <= date })?.kg ?? weights.first?.kg
    }
}

struct Insight: Identifiable {
    let id = UUID()
    let symbol: String
    let title: String
    let detail: String
}

enum Insights {
    static func build(log: TrainingLog, range: RepRange, weights: [Analytics.WeightPoint], now: Date = .now) -> [Insight] {
        var out: [Insight] = []
        let active = log.items.filter { ($0.exposures.last?.date ?? .distantPast) >= now.addingTimeInterval(-21 * Analytics.day) }

        // Several lifts dropping at once points to fatigue rather than a single bad day.
        let regressing = active.filter { Analytics.isRegressing($0.exposures) }
        if regressing.count >= 2, regressing.count * 3 >= active.count {
            out.append(Insight(
                symbol: "battery.25",
                title: "Consider a lighter week",
                detail: "\(regressing.count) lifts dropped more than 5 % below their recent best. Keep the weights, halve the sets and stop around 3 RIR for a week, then resume."
            ))
        }

        // New bests in the last 7 days.
        var records: [(name: String, value: Double, gain: Double)] = []
        for item in active {
            let history = item.exposures
            for (i, exposure) in history.enumerated() where i > 0 && exposure.date >= now.addingTimeInterval(-7 * Analytics.day) {
                let previous = history[..<i].map(\.bestE1RM).max() ?? 0
                if previous > 0, exposure.bestE1RM > previous {
                    records.append((item.exercise.name, exposure.bestE1RM, exposure.bestE1RM - previous))
                }
            }
        }
        var seen = Set<String>()
        for record in records.sorted(by: { $0.gain > $1.gain }) where seen.insert(record.name).inserted {
            guard seen.count <= 3 else { break }
            out.append(Insight(
                symbol: "star",
                title: "New best: \(record.name)",
                detail: "Estimated 1RM \(record.value.kg) kg (+\(record.gain.kg))"
            ))
        }

        let names = active.sorted { $0.exercise.name < $1.exercise.name }
        let ready = names.filter { log.suggestion(for: $0.exercise, range: range).kind == .increase }.map(\.exercise.name)
        if !ready.isEmpty {
            out.append(Insight(symbol: "arrow.up", title: "Add weight next time", detail: list(ready)))
        }

        let stalled = names.filter { Progression.isStalled($0.exposures) }.map(\.exercise.name)
        if !stalled.isEmpty {
            out.append(Insight(symbol: "pause", title: "Stalled for 3 sessions", detail: list(stalled)))
        }

        let uneven = names.compactMap { item in
            Balance.gap(item.exposures).map { "\(item.exercise.name): \($0.weaker.rawValue) \(Int(($0.percent * 100).rounded())) % behind" }
        }
        if !uneven.isEmpty {
            out.append(Insight(
                symbol: "arrow.left.arrow.right",
                title: "Uneven sides",
                detail: list(uneven) + ". Start with the weaker side and stop the other at the same reps."
            ))
        }

        if let rate = Analytics.weeklyRate(weights), let current = weights.last?.trend, current > 0 {
            let percent = rate / current
            if percent < -0.01 {
                out.append(Insight(
                    symbol: "scalemass",
                    title: "Losing \(abs(rate).kg) kg per week",
                    detail: "Faster than 1 % of body weight per week tends to cost strength and muscle. 0.5–1 % keeps more of both."
                ))
            } else if percent > 0.005 {
                out.append(Insight(
                    symbol: "scalemass",
                    title: "Gaining \(rate.kg) kg per week",
                    detail: "Above ~0.5 % per week most extra weight is fat. 0.25–0.5 % is plenty for building muscle."
                ))
            }
        }
        return out
    }

    private static func list(_ names: [String]) -> String {
        let shown = names.prefix(4).joined(separator: ", ")
        return names.count > 4 ? shown + " +\(names.count - 4)" : shown
    }
}
