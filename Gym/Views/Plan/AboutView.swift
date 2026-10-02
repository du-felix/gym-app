import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AboutView: View {
    @AppStorage("repMin") private var repMin = 8
    @AppStorage("repMax") private var repMax = 11

    var body: some View {
        List {
            Section("Progression") {
                row("Double progression",
                    "Keep the weight until every working set reaches \(repMax) reps, then add weight. Adding reps or adding load both build muscle about equally (Plotkin et al., 2022); this just alternates between them.")
                row("Sized jumps",
                    "Reps + RIR ≈ reps to failure, which gives an estimated 1RM (Epley). The next weight is picked so your first set lands around \(repMin + 1) reps at 2 RIR – never more than about 10 % heavier.")
                row("Too heavy / too light",
                    "Below \(repMin) reps on the first set lowers the weight. Sets that could have gone well past \(repMax) raise it straight away.")
            }
            Section("Effort") {
                row("Aim for 1–3 RIR",
                    "Growth improves the closer sets get to failure, but the gap between failure and 1–3 RIR is small while the fatigue cost is not (Refalo et al., 2023; Robinson et al., 2024). Sets ending 4+ reps short lose a meaningful part of the stimulus.")
                row("RIR is a guess",
                    "People tend to underestimate how many reps they have left, more so far from failure (Zourdos et al., 2016; Halperin et al., 2022). An occasional set to failure recalibrates you.")
            }
            Section("Warm-up") {
                row("Ramp up on the same lift",
                    "A few lighter sets of the exercise itself rehearse the movement and let the first working set reach its normal reps. Reps go down as the weight goes up, so the ramp adds little fatigue.")
                row("How many",
                    "Heavy barbell and dumbbell compounds get the most: 2 sets under 60 kg, 3 sets up to 100 kg (about 50 %, 70 %, 85 %), 4 sets above. Machine compounds get 2, isolation lifts 1. If the muscle was already trained earlier in the session, compounds get one feeler set at about 70 % and isolation lifts none.")
                row("Not counted",
                    "Warm-up sets are logged for the record only. They never count for progression, strength, volume or set totals.")
            }
            Section("One side at a time") {
                row("Weaker side leads",
                    "Unilateral exercises log reps and RIR for each side. Suggestions follow the weaker side, so the stronger one does not run ahead. Start each set with the weaker side and stop the other at the same reps.")
                row("Uneven sides",
                    "Flagged when one side is more than 10 % behind in reps to failure over your last sessions with that exercise. Gaps above 10–15 % are where they are usually considered meaningful (Bishop et al., 2018).")
            }
            Section("Stalls and fatigue") {
                row("Stall",
                    "Three sessions at the same weight without beating the first of them. If the muscle gets under 10 hard sets a week, add a set; otherwise drop about 10 % and work back up.")
                row("Lighter week",
                    "Suggested when several lifts fall more than 5 % below their recent best at once – a fatigue signal rather than a bad day. Evidence for scheduled deloads is thin, so it is triggered by performance, not by the calendar.")
                row("Volume",
                    "10–20 hard sets per muscle per week is where most studies land for growth (Schoenfeld et al., 2017; Pelland et al., 2024). Rest 2–3 minutes between sets (Schoenfeld et al., 2016).")
            }
            Section("Body weight") {
                row("Trend",
                    "A smoothed average that ignores daily water swings. Losing under ~1 % per week preserves strength better; gaining 0.25–0.5 % per week is enough to build muscle (Helms et al., 2014; Iraki et al., 2019).")
            }
        }
        .navigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct CSVFile: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            Data(file.text.utf8)
        }
        .suggestedFileName("gym-export.csv")
    }
}

/// Plain CSV backup of every logged set and weigh-in.
struct ExportView: View {
    @Query(filter: #Predicate<WorkoutSession> { $0.endedAt != nil },
           sort: \WorkoutSession.startedAt) private var sessions: [WorkoutSession]
    @Query(sort: \BodyWeightEntry.date) private var weights: [BodyWeightEntry]

    var body: some View {
        List {
            Section {
                LabeledContent("Sessions", value: "\(sessions.count)")
                LabeledContent("Sets", value: "\(sessions.reduce(0) { $0 + $1.setCount })")
                LabeledContent("Weigh-ins", value: "\(weights.count)")
            } footer: {
                Text("Everything is stored only on this phone. Export now and then if you want a backup.")
            }
            Section {
                ShareLink(item: CSVFile(text: csv()), preview: SharePreview("gym-export.csv")) {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
            }
        }
        .navigationTitle("Export")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func csv() -> String {
        let iso = ISO8601DateFormatter()
        var lines = ["type,date,session,partner,exercise,set,weight_kg,reps,rir,reps_right,rir_right,note"]
        for session in sessions {
            for entry in session.orderedEntries {
                let numbered = entry.warmupSets.enumerated().map { ($0.offset, $0.element) }
                    + entry.workingSets.enumerated().map { ($0.offset, $0.element) }
                for (n, (i, set)) in numbered.enumerated() {
                    lines.append([
                        set.isWarmup ? "warmup" : "set", iso.string(from: session.startedAt), quote(session.name), quote(session.partners.joined(separator: "; ")),
                        quote(entry.displayName), "\(i + 1)", "\(set.weight)", "\(set.reps)", "\(set.rir)",
                        set.repsRight.map(String.init) ?? "", set.rirRight.map(String.init) ?? "",
                        n == 0 ? quote(entry.note) : "",
                    ].joined(separator: ","))
                }
            }
        }
        for weight in weights {
            lines.append(["bodyweight", iso.string(from: weight.date), "", "", "", "", "\(weight.kg)", "", "", "", "", ""].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
