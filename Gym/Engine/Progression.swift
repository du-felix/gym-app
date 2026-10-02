import Foundation

// Pure training logic. No SwiftUI / SwiftData in here, so it is easy to reason about.
//
// Model in short:
//   * Double progression inside a rep range (default 8–11): add reps at a fixed weight,
//     and add weight once every working set reaches the top of the range.
//   * Effort is logged as reps in reserve (RIR). reps + RIR ≈ reps to failure, which turns
//     every set into an estimated 1RM (Epley). That estimate is used to size weight jumps
//     so the next session lands back inside the range, and to track strength over time.
//   * Stalls and performance drops are detected from the same estimate.

struct SideEffort: Hashable {
    var reps: Int
    var rir: Int

    var repsToFailure: Int { reps + max(rir, 0) }
}

struct SetValue: Hashable {
    struct Sides: Hashable {
        var left: SideEffort
        var right: SideEffort
    }

    var weight: Double
    /// For unilateral sets this is the weaker side, so progression waits for it.
    var reps: Int
    var rir: Int
    /// Both sides of a unilateral set (one arm or leg at a time), nil otherwise.
    var sides: Sides? = nil

    init(weight: Double, reps: Int, rir: Int) {
        self.weight = weight
        self.reps = reps
        self.rir = rir
    }

    init(weight: Double, left: SideEffort, right: SideEffort) {
        let weaker = (left.repsToFailure, left.reps) <= (right.repsToFailure, right.reps) ? left : right
        self.init(weight: weight, reps: weaker.reps, rir: weaker.rir)
        sides = Sides(left: left, right: right)
    }

    /// Reps across both sides, for volume.
    var totalReps: Int { sides.map { $0.left.reps + $0.right.reps } ?? reps }
}

/// All sets of one exercise in one session.
struct Exposure {
    var date: Date
    var sets: [SetValue]
    /// Body weight added to the logged weight for bodyweight exercises, otherwise 0.
    var loadOffset: Double = 0

    var topWeight: Double { sets.map(\.weight).max() ?? 0 }

    /// Sets done at the heaviest weight of the day. Lighter back-off sets are ignored for progression.
    var workingSets: [SetValue] {
        let top = topWeight
        return sets.filter { abs($0.weight - top) < 0.001 }
    }

    var bestE1RM: Double {
        sets.map { Strength.e1RM(load: $0.weight + loadOffset, reps: $0.reps, rir: $0.rir) }.max() ?? 0
    }

    var volume: Double {
        sets.reduce(0) { $0 + ($1.weight + loadOffset) * Double($1.totalReps) }
    }
}

struct RepRange: Equatable {
    var lower: Int
    var upper: Int

    var text: String { "\(lower)–\(upper)" }
}

enum Strength {
    /// Estimated one-rep max, Epley formula with RIR added to the reps.
    /// A set of 10 reps with 2 in reserve is treated like 12 reps to failure.
    static func e1RM(load: Double, reps: Int, rir: Int) -> Double {
        guard load > 0, reps > 0 else { return 0 }
        return load * (1 + Double(reps + max(rir, 0)) / 30)
    }

    /// The load that allows `repsToFailure` reps for a given e1RM.
    static func load(e1RM: Double, repsToFailure: Double) -> Double {
        e1RM / (1 + repsToFailure / 30)
    }

    static func repsToFailure(load: Double, e1RM: Double) -> Double {
        guard load > 0 else { return 0 }
        return 30 * (e1RM / load - 1)
    }

    /// Rounds down to the nearest weight step.
    static func snap(_ value: Double, step: Double) -> Double {
        guard step > 0 else { return value }
        return (value / step + 1e-6).rounded(.down) * step
    }
}

struct Suggestion {
    enum Kind {
        case calibrate, increase, repeatWeight, decrease, pushHarder, plateau
    }

    var kind: Kind
    /// Weight to load. For bodyweight exercises this is the added weight.
    var weight: Double?
    /// Rep targets, one per set. Empty when there is nothing specific to aim for.
    var targetReps: [Int] = []
    var headline: String
    var detail: String

    var symbol: String {
        switch kind {
        case .calibrate: return "scope"
        case .increase: return "arrow.up"
        case .repeatWeight: return "arrow.right"
        case .decrease: return "arrow.down"
        case .pushHarder: return "chevron.up.2"
        case .plateau: return "pause"
        }
    }
}

enum Progression {
    /// RIR the suggestions aim for. 1–3 RIR gives practically the same hypertrophy as failure
    /// with less fatigue, and RIR estimates are most accurate close to failure.
    static let targetRIR = 2

    struct Context {
        var range: RepRange
        var increment: Double
        /// Current body weight for bodyweight exercises, otherwise 0.
        var currentOffset: Double = 0
        /// False for bodyweight exercises when no body weight has been logged.
        var loadKnown: Bool = true
        /// Hard sets (≤ 4 RIR) for this exercise's muscle in the week before the last session.
        var weeklyHardSets: Int? = nil
        var muscle: String = ""
    }

    static func suggest(history: [Exposure], context c: Context) -> Suggestion {
        let lo = c.range.lower
        let hi = c.range.upper

        guard let last = history.last, let first = last.workingSets.first else {
            return Suggestion(
                kind: .calibrate, weight: nil,
                headline: "Find your weight",
                detail: "Pick a weight you could lift for about \(lo + 2) reps with 2–3 left in the tank. Log RIR honestly – the next suggestion is calculated from it."
            )
        }

        let sets = last.workingSets
        let w = last.topWeight
        let step = max(c.increment, 0.25)
        let load = w + last.loadOffset
        let e1 = sets.map { Strength.e1RM(load: load, reps: $0.reps, rir: $0.rir) }.max() ?? 0
        let useModel = c.loadKnown && e1 > 0
        let avgRIR = Double(sets.reduce(0) { $0 + $1.rir }) / Double(sets.count)
        // After a load change, aim the first set at (lower + 1) reps with targetRIR left,
        // i.e. 9 reps @ 2 RIR for 8–11. That leaves room to progress through the range.
        let landing = Double(lo + 1 + targetRIR)

        func barWeight(effective: Double) -> Double {
            Strength.snap(effective - c.currentOffset, step: step)
        }

        func expectedReps(at bar: Double) -> Int {
            guard useModel else { return lo }
            let rtf = Strength.repsToFailure(load: bar + c.currentOffset, e1RM: e1)
            return max(1, Int((rtf - Double(targetRIR)).rounded()))
        }

        func heavier() -> Double {
            let minimum = w + step
            guard useModel else { return minimum }
            let modelled = barWeight(effective: Strength.load(e1RM: e1, repsToFailure: landing))
            // RIR guesses are noisy; never jump more than ~10 % in one go.
            let cap = max(minimum, barWeight(effective: load * 1.10))
            return min(max(modelled, minimum), cap)
        }

        /// When the smallest step is a big relative jump (light dumbbells), adding weight would
        /// drop you below the range and the next suggestion would take it off again. In that case
        /// keep the weight and overshoot the range first.
        func tooBigStep() -> Suggestion? {
            guard useModel else { return nil }
            let minimum = w + step
            guard expectedReps(at: minimum) < lo else { return nil }
            let neededE1 = (minimum + c.currentOffset) * (1 + Double(lo + targetRIR) / 30)
            let neededReps = Int((Strength.repsToFailure(load: load, e1RM: neededE1) - Double(targetRIR)).rounded(.up))
            let jump = Int(((minimum + c.currentOffset) / load - 1) * 100)
            return Suggestion(
                kind: .repeatWeight, weight: w, targetReps: sets.map { $0.reps + 1 },
                headline: "Keep adding reps",
                detail: "\(minimum.kg) kg is a +\(jump) % jump and would put you below \(lo) reps. Stay at \(w.kg) kg and go past \(hi) – add weight once you reach about \(neededReps) reps at 2 RIR. A smaller step (cables, micro plates) avoids this."
            )
        }

        // 1. Every working set reached the top of the range → add weight.
        if sets.allSatisfy({ $0.reps >= hi }) {
            if let hold = tooBigStep() { return hold }
            let next = heavier()
            let expected = min(expectedReps(at: next), hi)
            return Suggestion(
                kind: .increase, weight: next, targetReps: [max(expected, lo)],
                headline: "Add weight",
                detail: "\(sets.count == 1 ? "Your set" : "All \(sets.count) sets") reached \(hi)+ reps. At \(next.kg) kg expect about \(expected) reps – build back up to \(hi), then add again."
            )
        }

        // 2. First set fell below the range.
        if first.reps < lo {
            if first.rir >= 3 {
                return Suggestion(
                    kind: .pushHarder, weight: w, targetReps: sets.map { _ in lo },
                    headline: "Push closer to failure",
                    detail: "You stopped at \(first.reps) reps with \(first.rir) in reserve. Keep \(w.kg) kg and take the sets to 1–2 RIR – that should put you at \(lo)+ reps."
                )
            }
            if w <= 0 {
                return Suggestion(
                    kind: .repeatWeight, weight: 0, targetReps: sets.map { $0.reps + 1 },
                    headline: "Build reps",
                    detail: "Below \(lo) reps at body weight. Add a rep per set each session, or use an easier variation until you reach \(lo)."
                )
            }
            var next = useModel ? barWeight(effective: Strength.load(e1RM: e1, repsToFailure: landing)) : w - step
            next = max(0, min(next, w - step))
            let expected = expectedReps(at: next)
            return Suggestion(
                kind: .decrease, weight: next, targetReps: [max(expected, lo)],
                headline: "Lower the weight",
                detail: "Your first set landed at \(first.reps) reps, below \(c.range.text). At \(next.kg) kg expect about \(expected) reps."
            )
        }

        // 3. So far from failure that the weight is too light for the range → add weight.
        if useModel, first.reps + first.rir - targetRIR > hi + 1, tooBigStep() == nil {
            let next = heavier()
            let expected = min(expectedReps(at: next), hi)
            return Suggestion(
                kind: .increase, weight: next, targetReps: [max(expected, lo)],
                headline: "Add weight",
                detail: "\(first.reps) reps with \(first.rir) in reserve means about \(first.reps + first.rir) were possible – too light for \(c.range.text). Go to \(next.kg) kg."
            )
        }

        // 4. Sets ended far from failure → same weight, more effort.
        if avgRIR >= 4 {
            return Suggestion(
                kind: .pushHarder, weight: w,
                targetReps: sets.map { min(max($0.reps + $0.rir - targetRIR, $0.reps), hi) },
                headline: "Push closer to failure",
                detail: "Sets ended about \(Int(avgRIR.rounded())) reps short of failure. Growth drops off noticeably beyond ~3 RIR. Same weight, finish sets at 1–2 RIR."
            )
        }

        let targets = sets.map { min($0.reps + 1, hi) }

        // 5. Stall: three sessions at this weight without beating the first of them.
        if isStalled(history) {
            if let weekly = c.weeklyHardSets, weekly < 10 {
                return Suggestion(
                    kind: .plateau, weight: w, targetReps: targets + [targets.last ?? lo],
                    headline: "Stalled – add a set",
                    detail: "No progress in 3 sessions at \(w.kg) kg. \(c.muscle) gets \(weekly) hard sets a week; more volume (10–20) tends to restart progress. Add one set here."
                )
            }
            let reset = max(0, barWeight(effective: load * 0.9))
            if reset < w {
                return Suggestion(
                    kind: .plateau, weight: reset, targetReps: [hi - 1],
                    headline: "Stalled – reset",
                    detail: "No progress in 3 sessions at \(w.kg) kg. Drop to \(reset.kg) kg (about −10 %) and work back up. If several lifts stall at once, take a lighter week instead."
                )
            }
        }

        // 6. In range → same weight, more reps.
        var detail = "Same weight, add a rep where you can."
        if sets.count > 1, let lastSet = sets.last, lastSet.reps < lo {
            detail += " Your last set dropped to \(lastSet.reps) reps – rest 2–3 minutes between sets."
        }
        return Suggestion(kind: .repeatWeight, weight: w, targetReps: targets, headline: "Beat last time", detail: detail)
    }

    /// True when the last three sessions used the same top weight and the two most recent
    /// did not beat the first of the three. A weight change (progression or reset) clears it.
    static func isStalled(_ history: [Exposure]) -> Bool {
        guard history.count >= 3 else { return false }
        let window = Array(history.suffix(3))
        let weight = window[0].topWeight
        guard weight > 0 || window[0].loadOffset > 0,
              window.allSatisfy({ abs($0.topWeight - weight) < 0.001 }) else { return false }
        let baseline = window[0].bestE1RM
        let recent = max(window[1].bestE1RM, window[2].bestE1RM)
        return baseline > 0 && recent <= baseline * 1.005
    }
}

extension Double {
    /// 82.5 → "82.5", 80 → "80"
    var kg: String { formatted(.number.grouping(.never).precision(.fractionLength(0...2))) }
}

/// Left/right comparison for unilateral exercises.
enum Balance {
    enum Side: String {
        case left, right
        var label: String { rawValue.capitalized }
        var other: Side { self == .left ? .right : .left }
    }

    struct Gap {
        let weaker: Side
        /// Average reps-to-failure difference per set.
        let reps: Double
        /// Difference relative to the stronger side.
        let percent: Double
    }

    /// Asymmetries above roughly 10–15 % are the usual point where they get flagged
    /// (Bishop et al., 2018). Smaller gaps are within day-to-day noise of RIR estimates.
    static let threshold = 0.10

    /// Gap over the last three sessions with unilateral sets. Needs at least two sessions,
    /// so one off day does not trigger it.
    static func gap(_ history: [Exposure]) -> Gap? {
        let recent = history.filter { $0.sets.contains { $0.sides != nil } }.suffix(3)
        guard recent.count >= 2 else { return nil }
        let pairs = recent.flatMap(\.sets).compactMap(\.sides)
        let left = Double(pairs.reduce(0) { $0 + $1.left.repsToFailure })
        let right = Double(pairs.reduce(0) { $0 + $1.right.repsToFailure })
        let stronger = max(left, right)
        guard stronger > 0 else { return nil }
        let percent = abs(left - right) / stronger
        guard percent >= threshold else { return nil }
        return Gap(weaker: left < right ? .left : .right,
                   reps: abs(left - right) / Double(pairs.count),
                   percent: percent)
    }
}

/// Ramp-up sets before the working sets. They are logged but never count for progression,
/// strength or volume.
///
/// A few sets of the same lift at rising loads prepare the movement and let the first working
/// set reach its usual reps. Reps drop as the load rises so the ramp adds little fatigue.
/// Heavy free-weight compounds (squat, deadlift, bench) get the longest ramp; a muscle already
/// worked earlier in the session needs at most one feeler set.
enum Warmup {
    enum Kind {
        case freeWeightCompound, compound, isolation
    }

    static func plan(working: Double, increment: Double, kind: Kind,
                     muscleWarm: Bool, minimum: Double = 0) -> [SetValue] {
        guard working > 0, increment > 0 else { return [] }
        let steps: [(Double, Int)]
        switch kind {
        case .freeWeightCompound:
            if muscleWarm {
                steps = [(0.7, 4)]
            } else if working >= 100 {
                steps = [(0.4, 8), (0.6, 5), (0.75, 3), (0.9, 1)]
            } else if working >= 60 {
                steps = [(0.5, 8), (0.7, 5), (0.85, 2)]
            } else {
                steps = [(0.5, 8), (0.75, 4)]
            }
        case .compound:
            steps = muscleWarm ? [] : [(0.5, 10), (0.75, 5)]
        case .isolation:
            steps = muscleWarm ? [] : [(0.5, 10)]
        }
        var out: [SetValue] = []
        for (fraction, reps) in steps {
            let rounded = (working * fraction / increment + 1e-9).rounded(.down) * increment
            let weight = max(minimum, rounded)
            guard weight > 0, weight < working - 1e-9, weight > (out.last?.weight ?? 0) + 1e-9 else { continue }
            out.append(SetValue(weight: weight, reps: reps, rir: 5))
        }
        return out
    }
}
