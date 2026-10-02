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
    /// Median change in estimated 1RM against the last time each exercise was trained.
    /// nil when none of today's exercises has history.
    let progress: Double?
    let records: [Record]

    @MainActor
    init(session: WorkoutSession, log: TrainingLog) {
        let now = Date.now
        name = session.name
        duration = now.timeIntervalSince(session.startedAt)
        let entries = session.orderedEntries.filter { !$0.workingSets.isEmpty }
        exercises = entries.count
        sets = entries.reduce(0) { $0 + $1.workingSets.count }

        var records: [Record] = []
        var changes: [Double] = []
        for entry in entries {
            guard let exercise = entry.exercise else { continue }
            let current = log.exposure(of: entry, at: session.startedAt).bestE1RM
            let history = log.exposures(for: exercise)
            if let last = history.last?.bestE1RM, last > 0, current > 0 {
                changes.append(current / last - 1)
            }
            let previous = history.map(\.bestE1RM).max() ?? 0
            if previous > 0, current > previous {
                records.append(Record(name: exercise.name, e1RM: current, previous: previous))
            }
        }
        self.records = records
        progress = Analytics.median(changes)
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
                Stat(title: "Sets", value: "\(summary.sets)",
                     caption: "\(summary.exercises) \(summary.exercises == 1 ? "exercise" : "exercises")")
                Stat(title: "Strength",
                     value: summary.progress.map { $0.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())) } ?? "–",
                     caption: summary.progress == nil ? "first time" : "vs last time")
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
                        Text("\(record.e1RM.formatted(.number.precision(.fractionLength(0...1)))) kg")
                            .monospacedDigit()
                        Text("+\((record.e1RM - record.previous).formatted(.number.precision(.fractionLength(1)))) kg")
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
