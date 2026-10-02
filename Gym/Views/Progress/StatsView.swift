import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]
    @State private var mode = Mode.strength

    enum Mode: String, CaseIterable {
        case strength = "Strength"
        case volume = "Volume"
    }

    var body: some View {
        let log = TrainingLog(sessions: sessions, weights: weights)

        NavigationStack {
            List {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if mode == .strength {
                    strength(log)
                } else {
                    volume(log)
                }
            }
            .navigationTitle("Progress")
        }
    }

    @ViewBuilder
    private func strength(_ log: TrainingLog) -> some View {
        let items = log.items
            .filter { !$0.exposures.isEmpty }
            .sorted { ($0.exposures.last?.date ?? .distantPast) > ($1.exposures.last?.date ?? .distantPast) }

        Section {
            if items.isEmpty {
                Text("Finish a session to see your lifts here.")
                    .foregroundStyle(.secondary)
            }
            ForEach(items, id: \.exercise.persistentModelID) { item in
                NavigationLink {
                    ExerciseDetailView(exercise: item.exercise)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.exercise.name)
                            Text("e1RM \((item.exposures.last?.bestE1RM ?? 0).kg) kg")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if item.exposures.count >= 2 {
                            Sparkline(values: item.exposures.suffix(12).map(\.bestE1RM))
                        }
                        Text(Analytics.change(item.exposures, days: 28).map(signedPercent) ?? "")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
        } footer: {
            Text("e1RM is your estimated one-rep max from weight, reps and RIR. The percentage is the change over the last 4 weeks.")
        }
    }

    @ViewBuilder
    private func volume(_ log: TrainingLog) -> some View {
        let now = Date.now
        let muscles = Muscle.allCases.filter { $0 != .other }
        let counts = muscles.map { (muscle: $0, sets: log.hardSets(for: $0, from: now.addingTimeInterval(-7 * Analytics.day), to: now)) }

        Section {
            Chart {
                RuleMark(x: .value("Low", 10))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(Color.secondary)
                RuleMark(x: .value("High", 20))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(Color.secondary)
                ForEach(counts, id: \.muscle) { row in
                    BarMark(x: .value("Sets", row.sets), y: .value("Muscle", row.muscle.label))
                        .foregroundStyle(Color.primary)
                        .annotation(position: .trailing) {
                            Text("\(row.sets)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .chartXScale(domain: 0...max(24, (counts.map(\.sets).max() ?? 0) + 4))
            .frame(height: CGFloat(muscles.count) * 28)
            .padding(.vertical, 8)
        } header: {
            Text("Hard sets, last 7 days")
        } footer: {
            Text("Sets within 4 reps of failure, counted for the main muscle only. Dashed lines mark 10–20 sets per week, the range most research supports for growth.")
        }

        Section("Sessions per week") {
            Chart(weeklySessions(), id: \.week) { row in
                BarMark(x: .value("Week", row.week, unit: .weekOfYear), y: .value("Sessions", row.count))
                    .foregroundStyle(Color.primary)
            }
            .frame(height: 140)
            .padding(.vertical, 8)
        }
    }

    private func weeklySessions() -> [(week: Date, count: Int)] {
        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        return (0..<12).reversed().map { offset -> (week: Date, count: Int) in
            let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) ?? thisWeek
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? start
            return (start, sessions.filter { $0.startedAt >= start && $0.startedAt < end }.count)
        }
    }
}

struct ExerciseDetailView: View {
    let exercise: Exercise

    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11

    var body: some View {
        let log = TrainingLog(sessions: sessions, weights: weights)
        let history = log.exposures(for: exercise)
        let suggestion = log.suggestion(for: exercise, range: RepRange(lower: repMin, upper: repMax))
        let best = history.map(\.bestE1RM).max() ?? 0

        List {
            Section("Next session") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: suggestion.symbol)
                            .font(.caption.weight(.bold))
                        Text(suggestion.headline)
                            .font(.headline)
                        Spacer()
                        if let weight = suggestion.weight {
                            Text(weightText(weight, bodyweight: exercise.isBodyweight))
                                .font(.headline.monospacedDigit())
                        }
                    }
                    Text(suggestion.detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            if history.count >= 2 {
                Section {
                    Chart(Array(history.enumerated()), id: \.offset) { point in
                        LineMark(x: .value("Date", point.element.date), y: .value("e1RM", point.element.bestE1RM))
                            .foregroundStyle(Color.primary)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", point.element.date), y: .value("e1RM", point.element.bestE1RM))
                            .foregroundStyle(Color.primary)
                            .symbolSize(18)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 200)
                    .padding(.vertical, 8)

                    HStack {
                        Stat(title: "Best", value: best.kg, caption: "kg e1RM")
                        Stat(title: "4 weeks", value: Analytics.change(history, days: 28).map(signedPercent) ?? "–")
                        Stat(title: "12 weeks", value: Analytics.change(history, days: 84).map(signedPercent) ?? "–")
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Estimated 1RM")
                }
            }

            Section("History") {
                if history.isEmpty {
                    Text("Not trained yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(history.reversed().enumerated()), id: \.offset) { _, exposure in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(exposure.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text("\(exposure.bestE1RM.kg) kg")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                        Text(exposure.sets.map {
                            "\(weightText($0.weight, bodyweight: exercise.isBodyweight))×\(repsText($0)) @\(rirsText($0))"
                        }.joined(separator: "   "))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
