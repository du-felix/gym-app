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

    @MainActor
    static func ensureLibrary(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        if count == 0 {
            for (name, muscle, equipment) in library {
                let exercise = Exercise(name: name, muscle: muscle, equipment: equipment)
                exercise.isUnilateral = unilateral.contains(name)
                context.insert(exercise)
            }
        } else if !UserDefaults.standard.bool(forKey: "unilateralDefaults") {
            // Libraries created before the unilateral flag existed.
            let existing = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
            for exercise in existing where unilateral.contains(exercise.name) {
                exercise.isUnilateral = true
            }
        }
        UserDefaults.standard.set(true, forKey: "unilateralDefaults")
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
