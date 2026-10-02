import SwiftUI

struct SessionSummary {
    struct Record: Identifiable {
        let id = UUID()
        let name: String
        let e1RM: Double
        let previous: Double
    }

    let name: String
    let duration: TimeInterval
    let exercises: Int
    let sets: Int
    let volume: Double
    let records: [Record]

    @MainActor
    init(session: WorkoutSession, log: TrainingLog) {
        let now = Date.now
        name = session.name
        duration = now.timeIntervalSince(session.startedAt)
        let entries = session.orderedEntries.filter { !$0.sets.isEmpty }
        exercises = entries.count
        sets = entries.reduce(0) { $0 + $1.sets.count }
        volume = entries.reduce(0) { total, entry in
            total + entry.sets.reduce(0) { $0 + $1.weight * Double($1.value.totalReps) }
        }

        var records: [Record] = []
        for entry in entries {
            guard let exercise = entry.exercise else { continue }
            let current = log.exposure(of: entry, at: session.startedAt).bestE1RM
            let previous = log.exposures(for: exercise).map(\.bestE1RM).max() ?? 0
            if previous > 0, current > previous {
                records.append(Record(name: exercise.name, e1RM: current, previous: previous))
            }
        }
        self.records = records
    }
}

struct SessionSummaryView: View {
    let summary: SessionSummary
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 36) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Done")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(summary.name)
                    .font(.largeTitle.weight(.bold))
            }
            .padding(.top, 24)

            HStack(alignment: .top, spacing: 12) {
                Stat(title: "Time", value: Duration.seconds(summary.duration).formatted(.time(pattern: .hourMinute)))
                Stat(title: "Sets", value: "\(summary.sets)", caption: "\(summary.exercises) exercises")
                Stat(title: "Volume", value: summary.volume.formatted(.number.precision(.fractionLength(0))), caption: "kg")
            }

            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("New bests")
                    .padding(.bottom, 6)
                if summary.records.isEmpty {
                    Text("No new estimated 1RM today. Consistency is what moves the line.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 10)
                }
                ForEach(summary.records) { record in
                    HStack {
                        Text(record.name)
                        Spacer()
                        Text("\(record.e1RM.kg) kg")
                            .monospacedDigit()
                        Text("+\((record.e1RM - record.previous).kg)")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                    Divider()
                }
            }

            Spacer()

            Button("Close", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }
}
