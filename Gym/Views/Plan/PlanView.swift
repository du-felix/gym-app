import SwiftUI
import SwiftData

struct PlanView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SplitDay.position) private var days: [SplitDay]
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(days) { day in
                        NavigationLink {
                            DayEditor(day: day)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(day.name)
                                Text(day.orderedItems.compactMap { $0.exercise?.name }.joined(separator: ", "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onMove(perform: move)
                    .onDelete(perform: delete)
                    Button("Add day", systemImage: "plus") { addDay() }
                } header: {
                    Text("Split")
                } footer: {
                    Text("Today suggests the day after the one you trained last.")
                }

                if days.isEmpty {
                    Section("Start from a template") {
                        ForEach(Seed.Template.allCases) { template in
                            Button(template.rawValue) { Seed.apply(template, context: context) }
                        }
                    }
                }

                Section {
                    Stepper(value: $repMin, in: 3...max(3, repMax - 1)) {
                        LabeledContent("Lowest", value: "\(repMin) reps")
                    }
                    Stepper(value: $repMax, in: (repMin + 1)...30) {
                        LabeledContent("Highest", value: "\(repMax) reps")
                    }
                } header: {
                    Text("Rep range")
                } footer: {
                    Text("Weight goes up once every working set reaches the top of the range.")
                }

                Section {
                    NavigationLink("Exercises") { ExerciseLibraryView() }
                    NavigationLink("How suggestions work") { AboutView() }
                    NavigationLink("Export data") { ExportView() }
                }
            }
            .navigationTitle("Plan")
            .toolbar { EditButton() }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = days
        ordered.move(fromOffsets: source, toOffset: destination)
        for (i, day) in ordered.enumerated() { day.position = i }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { context.delete(days[index]) }
    }

    private func addDay() {
        let day = SplitDay(name: "Day \(days.count + 1)", position: (days.map(\.position).max() ?? -1) + 1)
        context.insert(day)
    }
}

struct DayEditor: View {
    @Environment(\.modelContext) private var context
    @Bindable var day: SplitDay
    @State private var showPicker = false

    var body: some View {
        List {
            Section("Name") {
                TextField("Name", text: $day.name)
            }
            Section {
                ForEach(day.orderedItems) { item in
                    Stepper(value: Binding(get: { item.targetSets }, set: { item.targetSets = $0 }), in: 1...10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.exercise?.name ?? "Removed exercise")
                            Text("\(item.targetSets) sets")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onMove(perform: move)
                .onDelete(perform: delete)
                Button("Add exercise", systemImage: "plus") { showPicker = true }
            } header: {
                Text("Exercises")
            } footer: {
                Text("10–20 hard sets per muscle per week is the range most research supports for growth.")
            }
        }
        .navigationTitle(day.name.isEmpty ? "Day" : day.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(isPresented: $showPicker) {
            ExercisePicker { exercise in add(exercise) }
        }
    }

    private func add(_ exercise: Exercise) {
        let item = PlanItem(position: (day.items.map(\.position).max() ?? -1) + 1, targetSets: 3)
        context.insert(item)
        item.exercise = exercise
        item.day = day
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = day.orderedItems
        ordered.move(fromOffsets: source, toOffset: destination)
        for (i, item) in ordered.enumerated() { item.position = i }
    }

    private func delete(at offsets: IndexSet) {
        let ordered = day.orderedItems
        for index in offsets {
            let item = ordered[index]
            day.items.removeAll { $0 == item }
            context.delete(item)
        }
    }
}
