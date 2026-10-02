import Foundation
import SwiftData

enum Muscle: String, CaseIterable, Identifiable, Codable {
    case chest, back, shoulders, biceps, triceps, quads, hamstrings, glutes, calves, abs, other

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum Equipment: String, CaseIterable, Identifiable, Codable {
    case barbell, dumbbell, machine, cable, bodyweight, other

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// Smallest sensible jump in load. Dumbbells usually go up in 2 kg steps, plates in 2.5 kg.
    var defaultIncrement: Double {
        switch self {
        case .dumbbell: return 2
        default: return 2.5
        }
    }
}

@Model
final class Exercise {
    var name: String
    var muscleRaw: String
    var equipmentRaw: String
    /// Weight step used when the app suggests more or less load.
    var increment: Double
    var isArchived: Bool = false
    /// One arm or leg at a time. Sets then log reps and RIR per side.
    var isUnilateral: Bool = false
    /// Multi-joint lift (squat, bench, row...). Gets a ramp of warm-up sets.
    var isCompound: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \PlanItem.exercise)
    var planItems: [PlanItem] = []

    @Relationship(deleteRule: .nullify, inverse: \SessionExercise.exercise)
    var sessionEntries: [SessionExercise] = []

    init(name: String, muscle: Muscle, equipment: Equipment, increment: Double? = nil) {
        self.name = name
        self.muscleRaw = muscle.rawValue
        self.equipmentRaw = equipment.rawValue
        self.increment = increment ?? equipment.defaultIncrement
    }

    var muscle: Muscle {
        get { Muscle(rawValue: muscleRaw) ?? .other }
        set { muscleRaw = newValue.rawValue }
    }

    var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .other }
        set { equipmentRaw = newValue.rawValue }
    }

    var isBodyweight: Bool { equipment == .bodyweight }

    var warmupKind: Warmup.Kind {
        guard isCompound else { return .isolation }
        return equipment == .barbell || equipment == .dumbbell ? .freeWeightCompound : .compound
    }
}

/// One day of the split, e.g. "Push".
@Model
final class SplitDay {
    var name: String
    var position: Int

    @Relationship(deleteRule: .cascade, inverse: \PlanItem.day)
    var items: [PlanItem] = []

    @Relationship(deleteRule: .nullify, inverse: \WorkoutSession.splitDay)
    var sessions: [WorkoutSession] = []

    init(name: String, position: Int) {
        self.name = name
        self.position = position
    }

    var orderedItems: [PlanItem] { items.sorted { $0.position < $1.position } }
}

/// An exercise slot inside a split day.
@Model
final class PlanItem {
    var position: Int
    var targetSets: Int
    var day: SplitDay?
    var exercise: Exercise?

    init(position: Int, targetSets: Int) {
        self.position = position
        self.targetSets = targetSets
    }
}

@Model
final class WorkoutSession {
    var name: String
    var startedAt: Date
    /// nil while the session is in progress.
    var endedAt: Date?
    var splitDay: SplitDay?
    /// Who you trained with. Empty means alone.
    var partners: [String] = []

    @Relationship(deleteRule: .cascade, inverse: \SessionExercise.session)
    var entries: [SessionExercise] = []

    init(name: String, startedAt: Date = .now) {
        self.name = name
        self.startedAt = startedAt
    }

    var orderedEntries: [SessionExercise] { entries.sorted { $0.position < $1.position } }
    /// Working sets only, warm-ups are not counted.
    var setCount: Int { entries.reduce(0) { $0 + $1.workingSets.count } }
    var partnersText: String { ListFormatter.localizedString(byJoining: partners) }
    /// When the last set was logged, or the start if nothing was logged yet.
    var lastActivity: Date { entries.flatMap(\.sets).map(\.loggedAt).max() ?? startedAt }
    var duration: TimeInterval? { endedAt.map { $0.timeIntervalSince(startedAt) } }
}

@Model
final class SessionExercise {
    var position: Int
    /// Snapshot of the name, so history stays readable if the exercise is renamed.
    var exerciseName: String
    var targetSets: Int = 0
    /// Free text, e.g. "left shoulder clicked on the last set".
    var note: String = ""
    var session: WorkoutSession?
    var exercise: Exercise?

    @Relationship(deleteRule: .cascade, inverse: \SetEntry.entry)
    var sets: [SetEntry] = []

    init(position: Int, exerciseName: String, targetSets: Int = 0) {
        self.position = position
        self.exerciseName = exerciseName
        self.targetSets = targetSets
    }

    var orderedSets: [SetEntry] { sets.sorted { $0.position < $1.position } }
    var workingSets: [SetEntry] { orderedSets.filter { !$0.isWarmup } }
    var warmupSets: [SetEntry] { orderedSets.filter(\.isWarmup) }
    var displayName: String { exercise?.name ?? exerciseName }
}

@Model
final class SetEntry {
    var position: Int
    /// Bar/machine weight in kg. For bodyweight exercises this is the added weight.
    var weight: Double
    /// Left side for unilateral sets.
    var reps: Int
    /// Reps in reserve. 5 means "5 or more". Left side for unilateral sets.
    var rir: Int
    /// Right side of a unilateral set, nil for sets done with both sides together.
    var repsRight: Int? = nil
    var rirRight: Int? = nil
    /// Ramp-up set. Kept for the record, ignored by every calculation.
    var isWarmup: Bool = false
    var loggedAt: Date = Date()
    var entry: SessionExercise?

    init(position: Int, weight: Double, reps: Int, rir: Int) {
        self.position = position
        self.weight = weight
        self.reps = reps
        self.rir = rir
    }

    var value: SetValue {
        guard let repsRight else { return SetValue(weight: weight, reps: reps, rir: rir) }
        return SetValue(weight: weight,
                        left: SideEffort(reps: reps, rir: rir),
                        right: SideEffort(reps: repsRight, rir: rirRight ?? rir))
    }
}

@Model
final class BodyWeightEntry {
    var date: Date
    var kg: Double

    init(date: Date, kg: Double) {
        self.date = date
        self.kg = kg
    }
}
