import SwiftUI
import SwiftData

struct ExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var creating = false
    @State private var created = false

    let onPick: (Exercise) -> Void

    private var filtered: [Exercise] {
        search.isEmpty ? exercises : exercises.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(Muscle.allCases) { muscle in
                    let group = filtered.filter { $0.muscle == muscle }
                    if !group.isEmpty {
                        Section(muscle.label) {
                            ForEach(group) { exercise in
                                Button(exercise.name) {
                                    onPick(exercise)
                                    dismiss()
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New") { creating = true }
                }
            }
            .sheet(isPresented: $creating, onDismiss: { if created { dismiss() } }) {
                NavigationStack {
                    ExerciseForm(exercise: nil, initialName: search) { exercise in
                        onPick(exercise)
                        created = true
                    }
                }
            }
        }
    }
}

struct ExerciseLibraryView: View {
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var creating = false

    var body: some View {
        List {
            ForEach(Muscle.allCases) { muscle in
                let group = exercises.filter { $0.muscle == muscle && !$0.isArchived }
                if !group.isEmpty {
                    Section(muscle.label) {
                        ForEach(group) { exercise in
                            NavigationLink(exercise.name) { ExerciseForm(exercise: exercise) }
                        }
                    }
                }
            }
            let archived = exercises.filter(\.isArchived)
            if !archived.isEmpty {
                Section("Archived") {
                    ForEach(archived) { exercise in
                        NavigationLink(exercise.name) { ExerciseForm(exercise: exercise) }
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Exercises")
        .toolbar {
            Button("New", systemImage: "plus") { creating = true }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { ExerciseForm(exercise: nil) }
        }
    }
}

struct ExerciseForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let exercise: Exercise?
    var initialName: String = ""
    var onCreate: ((Exercise) -> Void)? = nil

    @State private var name = ""
    @State private var muscle = Muscle.chest
    @State private var equipment = Equipment.barbell
    @State private var increment = 2.5
    @State private var unilateral = false
    @State private var compound = false
    @State private var loaded = false

    var body: some View {
        Form {
            TextField("Name", text: $name)
            Picker("Muscle", selection: $muscle) {
                ForEach(Muscle.allCases) { Text($0.label).tag($0) }
            }
            Picker("Equipment", selection: $equipment) {
                ForEach(Equipment.allCases) { Text($0.label).tag($0) }
            }
            Section {
                Toggle("Compound lift", isOn: $compound)
            } footer: {
                Text("Multi-joint lifts like squats, deadlifts and presses get a ramp of warm-up sets, longest for heavy barbell and dumbbell work.")
            }
            Section {
                Toggle("One side at a time", isOn: $unilateral)
            } footer: {
                Text("Log reps and RIR for left and right in each set. Suggestions follow the weaker side.")
            }
            Section {
                Stepper(value: $increment, in: 0.25...20, step: 0.25) {
                    LabeledContent("Weight step", value: "\(increment.kg) kg")
                }
            } footer: {
                Text(equipment == .bodyweight
                     ? "Log added weight. With your body weight logged, progress is tracked on body weight + added weight."
                     : "Smallest jump available on your equipment.")
            }
            if let exercise {
                Section {
                    Button(exercise.isArchived ? "Restore" : "Archive") {
                        exercise.isArchived.toggle()
                        dismiss()
                    }
                } footer: {
                    Text("Archived exercises are hidden from pickers. Their history stays.")
                }
            }
        }
        .navigationTitle(exercise == nil ? "New exercise" : "Edit exercise")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: equipment) { _, newValue in
            if exercise == nil { increment = newValue.defaultIncrement }
        }
        .onAppear(perform: load)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if exercise == nil {
                    Button("Cancel") { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let exercise {
            name = exercise.name
            muscle = exercise.muscle
            equipment = exercise.equipment
            increment = exercise.increment
            unilateral = exercise.isUnilateral
            compound = exercise.isCompound
        } else {
            name = initialName
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let exercise {
            exercise.name = trimmed
            exercise.muscle = muscle
            exercise.equipment = equipment
            exercise.increment = increment
            exercise.isUnilateral = unilateral
            exercise.isCompound = compound
            dismiss()
        } else {
            let created = Exercise(name: trimmed, muscle: muscle, equipment: equipment, increment: increment)
            created.isUnilateral = unilateral
            created.isCompound = compound
            context.insert(created)
            try? context.save()
            dismiss()
            onCreate?(created)
        }
    }
}
