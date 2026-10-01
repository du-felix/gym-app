import SwiftUI
import SwiftData
import Charts

struct WeightView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyWeightEntry.date, order: .reverse) private var entries: [BodyWeightEntry]
    @State private var adding = false
    @State private var span = Span.threeMonths

    enum Span: String, CaseIterable, Identifiable {
        case month = "1M", threeMonths = "3M", year = "1Y", all = "All"

        var id: String { rawValue }

        var days: Double? {
            switch self {
            case .month: return 30
            case .threeMonths: return 91
            case .year: return 365
            case .all: return nil
            }
        }
    }

    var body: some View {
        let points = Analytics.weightTrend(entries.map { (date: $0.date, kg: $0.kg) })
        let visible = span.days.map { days in points.filter { $0.date >= .now.addingTimeInterval(-days * Analytics.day) } } ?? points
        let rate = Analytics.weeklyRate(points)

        NavigationStack {
            List {
                Section {
                    HStack(alignment: .top) {
                        Stat(title: "Trend", value: points.last.map { $0.trend.kg } ?? "–", caption: "kg")
                        Stat(title: "Per week",
                             value: rate.map { ($0 >= 0 ? "+" : "−") + abs($0).kg } ?? "–",
                             caption: "kg")
                        Stat(title: "Per week",
                             value: rate.flatMap { r in points.last.map { signedPercent(r / $0.trend) } } ?? "–",
                             caption: "of body weight")
                    }
                    .padding(.vertical, 6)

                    if visible.count >= 2 {
                        Chart {
                            ForEach(visible) { point in
                                PointMark(x: .value("Date", point.date), y: .value("Weight", point.kg))
                                    .foregroundStyle(Color.secondary.opacity(0.5))
                                    .symbolSize(14)
                            }
                            ForEach(visible) { point in
                                LineMark(x: .value("Date", point.date), y: .value("Trend", point.trend))
                                    .foregroundStyle(Color.primary)
                                    .interpolationMethod(.monotone)
                            }
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 200)
                        .padding(.vertical, 8)

                        Picker("Range", selection: $span) {
                            ForEach(Span.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    Text("Dots are weigh-ins, the line is the smoothed trend. Weigh in the morning after the bathroom for the least noise.")
                }

                Section("Entries") {
                    if entries.isEmpty {
                        Text("No entries yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        HStack {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text("\(entry.kg.kg) kg")
                                .monospacedDigit()
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(entries[index]) }
                    }
                }
            }
            .navigationTitle("Weight")
            .toolbar {
                Button("Add", systemImage: "plus") { adding = true }
            }
            .sheet(isPresented: $adding) {
                AddWeightSheet(start: entries.first?.kg ?? 75)
                    .presentationDetents([.height(340)])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

struct AddWeightSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var date = Date.now

    init(start: Double) {
        _input = State(initialValue: start.formatted(.number.grouping(.never).precision(.fractionLength(1))))
    }

    private var value: Double? { parseNumber(input).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        VStack(spacing: 24) {
            Text("Body weight")
                .font(.headline)
                .padding(.top, 24)

            HStack {
                RoundButton(symbol: "minus") { input = max(0, (value ?? 0) - 0.1).formatted(.number.grouping(.never).precision(.fractionLength(1))) }
                Spacer()
                VStack(spacing: 0) {
                    TextField("0", text: $input)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 40, weight: .semibold).monospacedDigit())
                    Text("kg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RoundButton(symbol: "plus") { input = ((value ?? 0) + 0.1).formatted(.number.grouping(.never).precision(.fractionLength(1))) }
            }

            DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)

            Button("Save") {
                guard let value else { return }
                context.insert(BodyWeightEntry(date: date, kg: value))
                try? context.save()
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(value == nil)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
    }
}
