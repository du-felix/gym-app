import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SplitDay.position) private var days: [SplitDay]
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt == nil }) private var active: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11

    let onOpen: (WorkoutSession) -> Void

    var body: some View {
        let log = TrainingLog(sessions: sessions, weights: weights)
        let trend = Analytics.weightTrend(log.bodyweights)
        let insights = Insights.build(log: log, range: RepRange(lower: repMin, upper: repMax), weights: trend)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    header
                    startSection
                    stats(log: log, trend: trend)
                    highlights(insights)
                    recent
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(active.isEmpty ? (nextDay.map { "Next: \($0.name)" } ?? "Today") : "In progress")
                .font(.largeTitle.weight(.bold))
        }
        .padding(.top, 24)
    }

    private var nextDay: SplitDay? { Sessions.nextDay(days: days, recentFirst: sessions) }

    @ViewBuilder
    private var startSection: some View {
        if let session = active.first {
            VStack(alignment: .leading, spacing: 10) {
                Button("Resume \(session.name)") { onOpen(session) }
                    .buttonStyle(PrimaryButtonStyle())
                Text("Started \(session.startedAt.formatted(date: .omitted, time: .shortened)) · \(session.setCount) sets logged")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            VStack(spacing: 6) {
                Button(nextDay.map { "Start \($0.name)" } ?? "Start workout") { start(nextDay) }
                    .buttonStyle(PrimaryButtonStyle())
                Menu {
                    ForEach(days) { day in
                        Button(day.name) { start(day) }
                    }
                    Divider()
                    Button("Empty session") { start(nil) }
                } label: {
                    Text(days.isEmpty ? "Set up your split in Plan" : "Choose another day")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private func start(_ day: SplitDay?) {
        onOpen(Sessions.start(day: day, context: context))
    }

    private func stats(log: TrainingLog, trend: [Analytics.WeightPoint]) -> some View {
        let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let thisWeek = sessions.filter { $0.startedAt >= weekStart }.count
        let change = Analytics.strengthChange(log.histories, days: 56)
        let rate = Analytics.weeklyRate(trend)

        return HStack(alignment: .top, spacing: 12) {
            Stat(title: "This week", value: "\(thisWeek)", caption: thisWeek == 1 ? "session" : "sessions")
            Stat(title: "Strength", value: change.map(signedPercent) ?? "–", caption: "last 8 weeks")
            Stat(title: "Weight",
                 value: trend.last.map { $0.trend.kg } ?? "–",
                 caption: rate.map { ($0 >= 0 ? "+" : "−") + abs($0).kg + " kg/wk" } ?? "kg")
        }
    }

    private func highlights(_ insights: [Insight]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Highlights")
                .padding(.bottom, 6)
            if insights.isEmpty {
                Text(sessions.count < 3
                     ? "Log a few sessions and suggestions show up here."
                     : "Nothing to flag. Keep beating last time.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            }
            ForEach(insights) { insight in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: insight.symbol)
                        .font(.subheadline)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(insight.title)
                            .font(.subheadline.weight(.medium))
                        Text(insight.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 12)
                Divider()
            }
        }
    }

    @ViewBuilder
    private var recent: some View {
        if let last = sessions.first {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("Last session")
                NavigationLink {
                    HistoryView(onOpen: onOpen)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(last.name)
                                .font(.body.weight(.medium))
                            Text("\(last.startedAt.formatted(.relative(presentation: .named))) · \(last.setCount) sets"
                                 + (last.partners.isEmpty ? "" : " · with \(last.partnersText)"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("History")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]

    let onOpen: (WorkoutSession) -> Void

    var body: some View {
        List {
            ForEach(sessions) { session in
                Button { onOpen(session) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.name)
                            Text(session.startedAt.formatted(date: .abbreviated, time: .shortened)
                                 + (session.partners.isEmpty ? "" : " · with \(session.partnersText)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(session.setCount) sets")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                for index in offsets { context.delete(sessions[index]) }
            }
        }
        .navigationTitle("History")
        .overlay {
            if sessions.isEmpty {
                ContentUnavailableView("No sessions yet", systemImage: "list.bullet")
            }
        }
    }
}
