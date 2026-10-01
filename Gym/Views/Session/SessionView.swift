import SwiftUI
import SwiftData

struct SetEditorTarget: Identifiable {
    let id = UUID()
    let entry: SessionExercise
    let existing: SetEntry?
    let title: String
    let weight: Double
    let reps: Int
    let rir: Int
    let increment: Double
    let bodyweight: Bool
}

struct SessionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WorkoutSession

    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt) private var finished: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11

    @State private var editor: SetEditorTarget?
    @State private var showPicker = false
    @State private var confirmDiscard = false
    @State private var summary: SessionSummary?
    @State private var discarded = false
    @State private var loggedCount = 0

    private var range: RepRange { RepRange(lower: repMin, upper: repMax) }
    /// Editing an already finished session from history.
    private var isPast: Bool { session.endedAt != nil && summary == nil }

    var body: some View {
        if discarded {
            Color(.systemBackground)
        } else {
            content(log: TrainingLog(
                sessions: finished.filter { $0.startedAt < session.startedAt },
                weights: weights
            ))
        }
    }

    private func content(log: TrainingLog) -> some View {
        NavigationStack {
            Group {
                if let summary {
                    SessionSummaryView(summary: summary) { dismiss() }
                } else {
                    exerciseList(log: log)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if summary == nil {
                        if isPast {
                            Button("Done") { dismiss() }
                        } else {
                            Menu {
                                Button("Minimize", systemImage: "chevron.down") { dismiss() }
                                Button("Discard session", systemImage: "trash", role: .destructive) { confirmDiscard = true }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    }
                }
                ToolbarItem(placement: .principal) {
                    if summary == nil {
                        VStack(spacing: 0) {
                            Text(session.name).font(.headline)
                            if isPast {
                                Text(session.startedAt.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(session.startedAt, style: .timer)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if summary == nil && !isPast {
                        Button("Finish") { finish(log: log) }
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .sheet(item: $editor) { target in
            SetEditor(target: target) { weight, reps, rir in
                save(target, weight: weight, reps: reps, rir: rir)
            } onDelete: {
                if let existing = target.existing { delete(existing, from: target.entry) }
            }
            .presentationDetents([.height(470)])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPicker) {
            ExercisePicker { exercise in
                Sessions.add(exercise, to: session, context: context)
            }
        }
        .confirmationDialog("Discard this session?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { discard() }
        } message: {
            Text("All sets logged in it are deleted.")
        }
        .sensoryFeedback(.success, trigger: loggedCount)
    }

    private func exerciseList(log: TrainingLog) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(session.orderedEntries) { entry in
                    let history = entry.exercise.map { log.exposures(for: $0) } ?? []
                    let suggestion = entry.exercise.map { log.suggestion(for: $0, range: range) }
                    ExerciseCard(
                        entry: entry,
                        history: history,
                        suggestion: suggestion,
                        onAddSet: { addSet(to: entry, history: history, suggestion: suggestion) },
                        onEditSet: { edit($0, in: entry) },
                        onRemove: { remove(entry) }
                    )
                    Divider()
                }
                Button {
                    showPicker = true
                } label: {
                    Label("Add exercise", systemImage: "plus")
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.vertical, 24)
            }
            .padding(.horizontal, 20)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: Actions

    private func addSet(to entry: SessionExercise, history: [Exposure], suggestion: Suggestion?) {
        let done = entry.orderedSets
        let weight: Double
        let reps: Int
        let rir: Int
        if let previous = done.last {
            weight = previous.weight
            reps = previous.reps
            rir = previous.rir
        } else if let suggested = suggestion?.weight {
            weight = suggested
            reps = suggestion?.targetReps.first ?? range.lower + 1
            rir = Progression.targetRIR
        } else if let lastTime = history.last?.sets.first {
            weight = lastTime.weight
            reps = lastTime.reps
            rir = Progression.targetRIR
        } else {
            weight = 0
            reps = range.lower + 1
            rir = Progression.targetRIR
        }
        editor = SetEditorTarget(
            entry: entry, existing: nil,
            title: "\(entry.displayName) · Set \(done.count + 1)",
            weight: weight, reps: reps, rir: rir,
            increment: entry.exercise?.increment ?? 2.5,
            bodyweight: entry.exercise?.isBodyweight ?? false
        )
    }

    private func edit(_ set: SetEntry, in entry: SessionExercise) {
        let index = (entry.orderedSets.firstIndex(of: set) ?? 0) + 1
        editor = SetEditorTarget(
            entry: entry, existing: set,
            title: "\(entry.displayName) · Set \(index)",
            weight: set.weight, reps: set.reps, rir: set.rir,
            increment: entry.exercise?.increment ?? 2.5,
            bodyweight: entry.exercise?.isBodyweight ?? false
        )
    }

    private func save(_ target: SetEditorTarget, weight: Double, reps: Int, rir: Int) {
        if let existing = target.existing {
            existing.weight = weight
            existing.reps = reps
            existing.rir = rir
        } else {
            let position = (target.entry.sets.map(\.position).max() ?? -1) + 1
            let set = SetEntry(position: position, weight: weight, reps: reps, rir: rir)
            context.insert(set)
            set.entry = target.entry
            loggedCount += 1
        }
        try? context.save()
    }

    private func delete(_ set: SetEntry, from entry: SessionExercise) {
        entry.sets.removeAll { $0 == set }
        context.delete(set)
        for (i, remaining) in entry.orderedSets.enumerated() { remaining.position = i }
        try? context.save()
    }

    private func remove(_ entry: SessionExercise) {
        session.entries.removeAll { $0 == entry }
        context.delete(entry)
        try? context.save()
    }

    private func finish(log: TrainingLog) {
        for entry in session.entries where entry.sets.isEmpty {
            remove(entry)
        }
        guard !session.entries.isEmpty else {
            discard()
            return
        }
        summary = SessionSummary(session: session, log: log)
        session.endedAt = .now
        try? context.save()
    }

    private func discard() {
        discarded = true
        dismiss()
        let session = session
        let context = context
        // Delete after the cover is gone so no view reads a deleted model.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            context.delete(session)
            try? context.save()
        }
    }
}

struct ExerciseCard: View {
    let entry: SessionExercise
    let history: [Exposure]
    let suggestion: Suggestion?
    let onAddSet: () -> Void
    let onEditSet: (SetEntry) -> Void
    let onRemove: () -> Void

    @State private var expanded = false

    private var isBodyweight: Bool { entry.exercise?.isBodyweight ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.displayName)
                    .font(.headline)
                Spacer()
                Menu {
                    Button("Remove exercise", systemImage: "trash", role: .destructive, action: onRemove)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 32, height: 24)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(.secondary)
            }

            if let suggestion {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: suggestion.symbol)
                                .font(.caption.weight(.bold))
                            Text(target(suggestion))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text(suggestion.headline)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Image(systemName: expanded ? "chevron.up" : "info.circle")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        if expanded {
                            Text(suggestion.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if let last = history.last {
                Text("Last  " + last.sets.map { "\(weightText($0.weight, bodyweight: isBodyweight))×\($0.reps)" }.joined(separator: "  "))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !entry.sets.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(entry.orderedSets.enumerated()), id: \.element.id) { index, set in
                        Button { onEditSet(set) } label: {
                            HStack {
                                Text("\(index + 1)")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .leading)
                                Text(weightText(set.weight, bodyweight: isBodyweight))
                                    .frame(minWidth: 84, alignment: .leading)
                                Text("× \(set.reps)")
                                Spacer()
                                Text("RIR \(rirText(set.rir))")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.body.monospacedDigit())
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button(action: onAddSet) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("Set")
                    if entry.targetSets > 0 {
                        Text("\(entry.sets.count)/\(entry.targetSets)")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.vertical, 20)
    }

    private func target(_ suggestion: Suggestion) -> String {
        guard let weight = suggestion.weight else { return "–" }
        let load = weightText(weight, bodyweight: isBodyweight)
        guard !suggestion.targetReps.isEmpty else { return load }
        return load + " × " + suggestion.targetReps.map(String.init).joined(separator: "·")
    }
}
