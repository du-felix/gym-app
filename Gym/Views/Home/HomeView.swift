import SwiftUI
import SwiftData
import Charts

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SplitDay.position) private var days: [SplitDay]
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt, order: .reverse) private var sessions: [WorkoutSession]
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt == nil }) private var active: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11
    @State private var confirmFinish = false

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
                    strengthChart(log: log)
                    consistency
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
                Button("Finish session") { confirmFinish = true }
                    .buttonStyle(SecondaryButtonStyle())
                Text("Started \(session.startedAt.formatted(date: .omitted, time: .shortened)) · \(session.setCount) \(session.setCount == 1 ? "set" : "sets") logged")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .confirmationDialog("Finish \(session.name)?", isPresented: $confirmFinish, titleVisibility: .visible) {
                if session.setCount == 0 {
                    Button("Discard session", role: .destructive) { Sessions.finish(session, context: context) }
                } else {
                    Button("Finish") { Sessions.finish(session, context: context) }
                }
            } message: {
                Text(session.setCount == 0
                     ? "No sets logged, so the session is deleted."
                     : "\(session.setCount) \(session.setCount == 1 ? "set" : "sets") logged. Exercises without sets are left out.")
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

    @ViewBuilder
    private func strengthChart(log: TrainingLog) -> some View {
        let points = Analytics.strengthIndex(log.histories)
        let bests = Insights.newBests(log: log)
        if points.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle("Strength")
                    Spacer()
                    Text("12 weeks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Chart(points) { point in
                    AreaMark(x: .value("Week", point.week, unit: .weekOfYear), y: .value("Change", point.change))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.primary.opacity(0.08))
                    LineMark(x: .value("Week", point.week, unit: .weekOfYear), y: .value("Change", point.change))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Color.primary)
                    if point.id == points.last?.id {
                        PointMark(x: .value("Week", point.week, unit: .weekOfYear), y: .value("Change", point.change))
                            .foregroundStyle(Color.primary)
                            .annotation(position: .top, alignment: .trailing) {
                                Text(signedPercent(point.change))
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(v.formatted(.percent.precision(.fractionLength(0)))) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated), anchor: .topLeading)
                    }
                }
                .chartXScale(range: .plotDimension(endPadding: 8))
                .frame(height: 130)
                if !bests.isEmpty {
                    Text((bests.count == 1 ? "New best this week: " : "\(bests.count) new bests this week: ") + Insights.list(bests))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }

    /// One dot per day for the last 12 weeks, filled on days with a finished session.
    private var consistency: some View {
        let calendar = Calendar.current
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let start = calendar.date(byAdding: .weekOfYear, value: -11, to: thisWeek) ?? thisWeek
        let trained = Set(sessions.filter { $0.startedAt >= start }.map { calendar.startOfDay(for: $0.startedAt) })
        let today = calendar.startOfDay(for: .now)
        let perWeek = Double(trained.count) / 12

        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle("Training days")
            HStack(alignment: .bottom, spacing: 20) {
            HStack(spacing: 3) {
                ForEach(0..<12, id: \.self) { week in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { weekday in
                            let day = calendar.date(byAdding: .day, value: week * 7 + weekday, to: start) ?? start
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(trained.contains(day) ? Color.primary
                                      : day > today ? Color.clear : Color.secondary.opacity(0.15))
                                .overlay {
                                    if day == today {
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .stroke(Color.primary, lineWidth: 1)
                                    }
                                }
                                .frame(width: 13, height: 13)
                        }
                    }
                }
            }
            Stat(title: "12 weeks", value: "\(trained.count)",
                 caption: "\(perWeek.formatted(.number.precision(.fractionLength(1)))) per week")
            }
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
                            Text("\(last.startedAt.formatted(.relative(presentation: .named))) · \(last.setCount) \(last.setCount == 1 ? "set" : "sets")"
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
                                 + (session.duration.map { " · " + durationText($0) } ?? "")
                                 + (session.partners.isEmpty ? "" : " · with \(session.partnersText)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(session.setCount) \(session.setCount == 1 ? "set" : "sets")")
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
