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
    /// Right side for unilateral exercises, nil otherwise.
    let right: SideEffort?
    let increment: Double
    let bodyweight: Bool
    var warmup = false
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
    @State private var showPartners = false

    private var range: RepRange { RepRange(lower: repMin, upper: repMax) }

    /// Partners from earlier sessions, most recent first.
    private var knownPartners: [String] {
        var seen = Set<String>()
        return finished.reversed().flatMap(\.partners).filter { seen.insert($0).inserted }
    }

    /// The note left on this exercise the last time it was trained, if any.
    private func lastNote(for exercise: Exercise?) -> String? {
        guard let exercise else { return nil }
        for past in finished.reversed() where past.startedAt < session.startedAt {
            if let entry = past.entries.first(where: { $0.exercise == exercise && !$0.workingSets.isEmpty }) {
                return entry.note.isEmpty ? nil : entry.note
            }
        }
        return nil
    }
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
            SetEditor(target: target) { input in
                save(target, input)
            } onDelete: {
                if let existing = target.existing { delete(existing, from: target.entry) }
            }
            .presentationDetents([.height(target.warmup ? 380 : target.right == nil ? 470 : 600)])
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
        .sheet(isPresented: $showPartners) {
            PartnerPicker(selected: $session.partners, known: knownPartners)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .onDisappear { try? context.save() }
        }
        .sensoryFeedback(.success, trigger: loggedCount)
    }

    private func exerciseList(log: TrainingLog) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                partnerRow
                Divider()
                ForEach(session.orderedEntries) { entry in
                    let history = entry.exercise.map { log.exposures(for: $0) } ?? []
                    let suggestion = entry.exercise.map { log.suggestion(for: $0, range: range) }
                    let plan = warmupPlan(for: entry, history: history, suggestion: suggestion)
                    ExerciseCard(
                        entry: entry,
                        history: history,
                        suggestion: suggestion,
                        lastNote: lastNote(for: entry.exercise),
                        warmupPlan: plan,
                        onLogWarmups: { logWarmups(plan, to: entry) },
                        onAddWarmup: { addWarmup(to: entry, plan: plan) },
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

    private var partnerRow: some View {
        Button { showPartners = true } label: {
            HStack {
                Text("With")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(session.partners.isEmpty ? "Alone" : session.partnersText)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .font(.subheadline)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Suggested ramp for an exercise, based on today's working weight.
    private func warmupPlan(for entry: SessionExercise, history: [Exposure], suggestion: Suggestion?) -> [SetValue] {
        guard let exercise = entry.exercise, !exercise.isBodyweight,
              let working = suggestion?.weight ?? history.last?.topWeight else { return [] }
        let earlier = session.orderedEntries.prefix { $0 != entry }
        let muscleWarm = earlier.contains { $0.exercise?.muscle == exercise.muscle }
        return Warmup.plan(working: working, increment: exercise.increment, kind: exercise.warmupKind,
                           muscleWarm: muscleWarm, minimum: exercise.equipment == .barbell ? 20 : 0)
    }

    // MARK: Actions

    private func logWarmups(_ plan: [SetValue], to entry: SessionExercise) {
        var position = (entry.sets.map(\.position).max() ?? -1) + 1
        for value in plan {
            let set = SetEntry(position: position, weight: value.weight, reps: value.reps, rir: value.rir)
            set.isWarmup = true
            context.insert(set)
            set.entry = entry
            position += 1
        }
        loggedCount += 1
        try? context.save()
    }

    private func addWarmup(to entry: SessionExercise, plan: [SetValue]) {
        let done = entry.warmupSets
        let next = done.last.map { SetValue(weight: $0.weight, reps: $0.reps, rir: 5) }
            ?? plan.first
            ?? SetValue(weight: 0, reps: 8, rir: 5)
        editor = SetEditorTarget(
            entry: entry, existing: nil,
            title: "\(entry.displayName) · Warm-up \(done.count + 1)",
            weight: next.weight, reps: next.reps, rir: 5, right: nil,
            increment: entry.exercise?.increment ?? 2.5,
            bodyweight: entry.exercise?.isBodyweight ?? false,
            warmup: true
        )
    }


    private func addSet(to entry: SessionExercise, history: [Exposure], suggestion: Suggestion?) {
        let done = entry.workingSets
        let weight: Double
        let reps: Int
        let rir: Int
        var right: SideEffort?
        if let previous = done.last {
            weight = previous.weight
            reps = previous.reps
            rir = previous.rir
            right = previous.value.sides?.right
        } else if let suggested = suggestion?.weight {
            weight = suggested
            reps = suggestion?.targetReps.first ?? range.lower + 1
            rir = Progression.targetRIR
        } else if let lastTime = history.last?.sets.first {
            weight = lastTime.weight
            reps = lastTime.sides?.left.reps ?? lastTime.reps
            rir = Progression.targetRIR
            right = lastTime.sides.map { SideEffort(reps: $0.right.reps, rir: Progression.targetRIR) }
        } else {
            weight = 0
            reps = range.lower + 1
            rir = Progression.targetRIR
        }
        let unilateral = entry.exercise?.isUnilateral ?? false
        editor = SetEditorTarget(
            entry: entry, existing: nil,
            title: "\(entry.displayName) · Set \(done.count + 1)",
            weight: weight, reps: reps, rir: rir,
            right: unilateral ? (right ?? SideEffort(reps: reps, rir: rir)) : nil,
            increment: entry.exercise?.increment ?? 2.5,
            bodyweight: entry.exercise?.isBodyweight ?? false
        )
    }

    private func edit(_ set: SetEntry, in entry: SessionExercise) {
        let group = set.isWarmup ? entry.warmupSets : entry.workingSets
        let index = (group.firstIndex(of: set) ?? 0) + 1
        editor = SetEditorTarget(
            entry: entry, existing: set,
            title: "\(entry.displayName) · \(set.isWarmup ? "Warm-up" : "Set") \(index)",
            weight: set.weight, reps: set.reps, rir: set.rir,
            right: set.isWarmup ? nil : set.value.sides?.right
                ?? ((entry.exercise?.isUnilateral ?? false) ? SideEffort(reps: set.reps, rir: set.rir) : nil),
            increment: entry.exercise?.increment ?? 2.5,
            bodyweight: entry.exercise?.isBodyweight ?? false,
            warmup: set.isWarmup
        )
    }

    private func save(_ target: SetEditorTarget, _ input: SetInput) {
        if let existing = target.existing {
            existing.weight = input.weight
            existing.reps = input.reps
            existing.rir = input.rir
            existing.repsRight = input.right?.reps
            existing.rirRight = input.right?.rir
        } else {
            let position = (target.entry.sets.map(\.position).max() ?? -1) + 1
            let set = SetEntry(position: position, weight: input.weight, reps: input.reps, rir: input.rir)
            set.repsRight = input.right?.reps
            set.rirRight = input.right?.rir
            set.isWarmup = target.warmup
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
        for entry in session.entries where entry.workingSets.isEmpty {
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
    @Bindable var entry: SessionExercise
    let history: [Exposure]
    let suggestion: Suggestion?
    let lastNote: String?
    let warmupPlan: [SetValue]
    let onLogWarmups: () -> Void
    let onAddWarmup: () -> Void
    let onAddSet: () -> Void
    let onEditSet: (SetEntry) -> Void
    let onRemove: () -> Void

    @State private var expanded = false
    @State private var writingNote = false
    @FocusState private var noteFocused: Bool

    private var isBodyweight: Bool { entry.exercise?.isBodyweight ?? false }
    private var isUnilateral: Bool { entry.exercise?.isUnilateral ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.displayName)
                    .font(.headline)
                if isUnilateral {
                    Text("L|R")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("Add warm-up set", systemImage: "flame", action: onAddWarmup)
                    if entry.note.isEmpty {
                        Button("Add note", systemImage: "square.and.pencil") {
                            writingNote = true
                        }
                    }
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

            if writingNote || !entry.note.isEmpty {
                TextField("Note, e.g. shoulder felt off", text: $entry.note, axis: .vertical)
                    .font(.subheadline)
                    .focused($noteFocused)
                    .onAppear { if writingNote { noteFocused = true } }
                    .onChange(of: noteFocused) { _, focused in
                        if !focused {
                            entry.note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
                            writingNote = false
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if let lastNote {
                Text("Last note  " + lastNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            if let gap = Balance.gap(history) {
                Text("\(gap.weaker.label) side \(gap.reps.formatted(.number.precision(.fractionLength(0...1)))) reps behind. Start with it, stop the \(gap.weaker.other.rawValue) at the same reps.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let last = history.last {
                Text("Last  " + last.sets.map { "\(weightText($0.weight, bodyweight: isBodyweight))×\(repsText($0))" }.joined(separator: "  "))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if entry.sets.isEmpty, !warmupPlan.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Warm-up")
                        .foregroundStyle(.secondary)
                    Text(warmupPlan.map { "\($0.weight.kg)×\($0.reps)" }.joined(separator: "  ") + " kg")
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Button("Log", action: onLogWarmups)
                        .fontWeight(.semibold)
                }
                .font(.footnote)
            }

            if !entry.warmupSets.isEmpty {
                VStack(spacing: 0) {
                    ForEach(entry.warmupSets) { set in
                        Button { onEditSet(set) } label: {
                            HStack {
                                Text("W")
                                    .frame(width: 24, alignment: .leading)
                                Text(weightText(set.weight, bodyweight: isBodyweight))
                                    .frame(minWidth: 84, alignment: .leading)
                                Text("× \(set.reps)")
                                Spacer()
                            }
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !entry.workingSets.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(entry.workingSets.enumerated()), id: \.element.id) { index, set in
                        Button { onEditSet(set) } label: {
                            HStack {
                                Text("\(index + 1)")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .leading)
                                Text(weightText(set.weight, bodyweight: isBodyweight))
                                    .frame(minWidth: 84, alignment: .leading)
                                Text("× \(repsText(set.value))")
                                Spacer()
                                Text("RIR \(rirsText(set.value))")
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
                        Text("\(entry.workingSets.count)/\(entry.targetSets)")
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

/// Multi-select list of training partners. Names come from earlier sessions plus any typed here.
struct PartnerPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selected: [String]
    let known: [String]

    @State private var added: [String] = []
    @State private var newName = ""
    @FocusState private var typing: Bool

    private var names: [String] {
        var seen = Set<String>()
        return (selected + added + known).filter { seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(names, id: \.self) { name in
                        Button { toggle(name) } label: {
                            HStack {
                                Text(name)
                                Spacer()
                                if selected.contains(name) {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        Image(systemName: "plus")
                            .foregroundStyle(.secondary)
                        TextField("Add name", text: $newName)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .focused($typing)
                            .onSubmit {
                                add()
                                typing = true
                            }
                    }
                } footer: {
                    if selected.isEmpty { Text("Nobody selected means you trained alone.") }
                }
            }
            .navigationTitle("Trained with")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !selected.isEmpty {
                        Button("Clear") { selected = [] }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        add()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(.primary)
    }

    private func toggle(_ name: String) {
        if let index = selected.firstIndex(of: name) {
            selected.remove(at: index)
        } else {
            selected.append(name)
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        newName = ""
        guard !name.isEmpty else { return }
        if !names.contains(name) { added.append(name) }
        if !selected.contains(name) { selected.append(name) }
    }
}
