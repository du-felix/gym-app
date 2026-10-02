import Foundation
import SwiftData

enum Seed {
    static let library: [(String, Muscle, Equipment)] = [
        ("Bench Press", .chest, .barbell),
        ("Incline Bench Press", .chest, .barbell),
        ("Dumbbell Bench Press", .chest, .dumbbell),
        ("Incline Dumbbell Press", .chest, .dumbbell),
        ("Machine Chest Press", .chest, .machine),
        ("Cable Fly", .chest, .cable),
        ("Pec Deck", .chest, .machine),
        ("Dips", .chest, .bodyweight),

        ("Pull-up", .back, .bodyweight),
        ("Lat Pulldown", .back, .cable),
        ("Barbell Row", .back, .barbell),
        ("Chest-Supported Row", .back, .machine),
        ("Seated Cable Row", .back, .cable),
        ("One-Arm Dumbbell Row", .back, .dumbbell),
        ("Deadlift", .back, .barbell),

        ("Overhead Press", .shoulders, .barbell),
        ("Dumbbell Shoulder Press", .shoulders, .dumbbell),
        ("Lateral Raise", .shoulders, .dumbbell),
        ("Cable Lateral Raise", .shoulders, .cable),
        ("Rear Delt Fly", .shoulders, .machine),
        ("Face Pull", .shoulders, .cable),

        ("Barbell Curl", .biceps, .barbell),
        ("Dumbbell Curl", .biceps, .dumbbell),
        ("Incline Dumbbell Curl", .biceps, .dumbbell),
        ("Hammer Curl", .biceps, .dumbbell),
        ("Cable Curl", .biceps, .cable),

        ("Triceps Pushdown", .triceps, .cable),
        ("Overhead Triceps Extension", .triceps, .cable),
        ("Skull Crusher", .triceps, .barbell),
        ("Close-Grip Bench Press", .triceps, .barbell),

        ("Back Squat", .quads, .barbell),
        ("Hack Squat", .quads, .machine),
        ("Leg Press", .quads, .machine),
        ("Leg Extension", .quads, .machine),
        ("Bulgarian Split Squat", .quads, .dumbbell),

        ("Romanian Deadlift", .hamstrings, .barbell),
        ("Seated Leg Curl", .hamstrings, .machine),
        ("Lying Leg Curl", .hamstrings, .machine),

        ("Hip Thrust", .glutes, .barbell),

        ("Standing Calf Raise", .calves, .machine),
        ("Seated Calf Raise", .calves, .machine),

        ("Cable Crunch", .abs, .cable),
        ("Hanging Leg Raise", .abs, .bodyweight),
    ]

    /// Usually done one side at a time.
    static let unilateral: Set<String> = ["Cable Lateral Raise", "One-Arm Dumbbell Row", "Bulgarian Split Squat"]

    /// Multi-joint lifts, which get a full warm-up ramp.
    static let compound: Set<String> = [
        "Bench Press", "Incline Bench Press", "Dumbbell Bench Press", "Incline Dumbbell Press",
        "Machine Chest Press", "Dips", "Pull-up", "Lat Pulldown", "Barbell Row", "Chest-Supported Row",
        "Seated Cable Row", "One-Arm Dumbbell Row", "Deadlift", "Overhead Press", "Dumbbell Shoulder Press",
        "Close-Grip Bench Press", "Back Squat", "Hack Squat", "Leg Press", "Bulgarian Split Squat",
        "Romanian Deadlift", "Hip Thrust",
    ]

    @MainActor
    static func ensureLibrary(_ context: ModelContext) {
        let defaults = UserDefaults.standard
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        if count == 0 {
            for (name, muscle, equipment) in library {
                let exercise = Exercise(name: name, muscle: muscle, equipment: equipment)
                exercise.isUnilateral = unilateral.contains(name)
                exercise.isCompound = compound.contains(name)
                context.insert(exercise)
            }
        } else {
            // Libraries created before these flags existed.
            let existing = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
            if !defaults.bool(forKey: "unilateralDefaults") {
                for exercise in existing where unilateral.contains(exercise.name) { exercise.isUnilateral = true }
            }
            if !defaults.bool(forKey: "compoundDefaults") {
                for exercise in existing where compound.contains(exercise.name) { exercise.isCompound = true }
            }
        }
        defaults.set(true, forKey: "unilateralDefaults")
        defaults.set(true, forKey: "compoundDefaults")
        try? context.save()
    }

    enum Template: String, CaseIterable, Identifiable {
        case pushPullLegs = "Push / Pull / Legs"
        case upperLower = "Upper / Lower"
        case fullBody = "Full Body"

        var id: String { rawValue }

        var days: [(String, [(String, Int)])] {
            switch self {
            case .pushPullLegs:
                return [
                    ("Push", [("Bench Press", 3), ("Incline Dumbbell Press", 3), ("Overhead Press", 2),
                              ("Lateral Raise", 3), ("Triceps Pushdown", 3), ("Overhead Triceps Extension", 2)]),
                    ("Pull", [("Pull-up", 3), ("Barbell Row", 3), ("Lat Pulldown", 2),
                              ("Face Pull", 2), ("Barbell Curl", 3), ("Hammer Curl", 2)]),
                    ("Legs", [("Back Squat", 3), ("Romanian Deadlift", 3), ("Leg Press", 2),
                              ("Seated Leg Curl", 3), ("Leg Extension", 2), ("Standing Calf Raise", 3)]),
                ]
            case .upperLower:
                return [
                    ("Upper", [("Bench Press", 3), ("Barbell Row", 3), ("Overhead Press", 2), ("Lat Pulldown", 3),
                               ("Lateral Raise", 2), ("Barbell Curl", 2), ("Triceps Pushdown", 2)]),
                    ("Lower", [("Back Squat", 3), ("Romanian Deadlift", 3), ("Leg Press", 2),
                               ("Seated Leg Curl", 3), ("Standing Calf Raise", 3), ("Cable Crunch", 2)]),
                ]
            case .fullBody:
                return [
                    ("Full Body", [("Back Squat", 3), ("Bench Press", 3), ("Barbell Row", 3),
                                   ("Romanian Deadlift", 2), ("Lateral Raise", 2), ("Dumbbell Curl", 2)]),
                ]
            }
        }
    }

    @MainActor
    static func apply(_ template: Template, context: ModelContext) {
        ensureLibrary(context)
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let start = ((try? context.fetch(FetchDescriptor<SplitDay>())) ?? []).map(\.position).max().map { $0 + 1 } ?? 0
        for (i, (dayName, items)) in template.days.enumerated() {
            let day = SplitDay(name: dayName, position: start + i)
            context.insert(day)
            for (j, (exerciseName, sets)) in items.enumerated() {
                guard let exercise = exercises.first(where: { $0.name == exerciseName }) else { continue }
                let item = PlanItem(position: j, targetSets: sets)
                context.insert(item)
                item.exercise = exercise
                item.day = day
            }
        }
        try? context.save()
    }
}

@MainActor
enum Sessions {
    static func start(day: SplitDay?, context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(name: day?.name ?? "Workout")
        context.insert(session)
        session.splitDay = day
        for item in day?.orderedItems ?? [] {
            guard let exercise = item.exercise, !exercise.isArchived else { continue }
            add(exercise, to: session, targetSets: item.targetSets, context: context)
        }
        try? context.save()
        return session
    }

    static func add(_ exercise: Exercise, to session: WorkoutSession, targetSets: Int = 0, context: ModelContext) {
        let position = (session.entries.map(\.position).max() ?? -1) + 1
        let entry = SessionExercise(position: position, exerciseName: exercise.name, targetSets: targetSets)
        context.insert(entry)
        entry.exercise = exercise
        entry.session = session
    }

    /// Ends a session outside the session screen. Exercises without sets are dropped,
    /// and a session with no sets at all is deleted.
    static func finish(_ session: WorkoutSession, at end: Date = .now, context: ModelContext) {
        for entry in session.entries where entry.workingSets.isEmpty {
            session.entries.removeAll { $0 == entry }
            context.delete(entry)
        }
        if session.entries.isEmpty {
            context.delete(session)
        } else {
            session.endedAt = end
        }
        try? context.save()
    }

    /// A session with nothing logged for this long counts as forgotten.
    static let idleLimit: TimeInterval = 60 * 60

    static func idle(context: ModelContext, now: Date = .now) -> [WorkoutSession] {
        let active = (try? context.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.endedAt == nil }))) ?? []
        return active.filter { now.timeIntervalSince($0.lastActivity) >= idleLimit }
    }

    /// Ends forgotten sessions at their last logged set, so the duration reflects the actual
    /// workout rather than the time until the app was opened again.
    static func finishIdle(context: ModelContext, now: Date = .now) {
        for session in idle(context: context, now: now) {
            finish(session, at: session.lastActivity, context: context)
        }
    }

    /// The split day after the one trained most recently.
    static func nextDay(days: [SplitDay], recentFirst sessions: [WorkoutSession]) -> SplitDay? {
        guard !days.isEmpty else { return nil }
        for session in sessions {
            if let day = session.splitDay, let index = days.firstIndex(of: day) {
                return days[(index + 1) % days.count]
            }
        }
        return days.first
    }
}
