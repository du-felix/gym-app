import SwiftUI

struct SetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: SetEditorTarget
    let onSave: (Double, Int, Int) -> Void
    let onDelete: () -> Void

    @State private var weightInput: String
    @State private var reps: Int
    @State private var rir: Int
    @FocusState private var weightFocused: Bool

    init(target: SetEditorTarget,
         onSave: @escaping (Double, Int, Int) -> Void,
         onDelete: @escaping () -> Void) {
        self.target = target
        self.onSave = onSave
        self.onDelete = onDelete
        _weightInput = State(initialValue: target.weight.kg)
        _reps = State(initialValue: target.reps)
        _rir = State(initialValue: target.rir)
    }

    private var weight: Double { max(0, parseNumber(weightInput) ?? target.weight) }

    var body: some View {
        VStack(spacing: 22) {
            Text(target.title)
                .font(.headline)
                .lineLimit(1)
                .padding(.top, 24)

            // Weight
            HStack {
                RoundButton(symbol: "minus") { weightInput = max(0, weight - target.increment).kg }
                Spacer()
                VStack(spacing: 0) {
                    TextField("0", text: $weightInput)
                        .keyboardType(.decimalPad)
                        .focused($weightFocused)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 36, weight: .semibold).monospacedDigit())
                    Text(target.bodyweight ? "kg added" : "kg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RoundButton(symbol: "plus") { weightInput = (weight + target.increment).kg }
            }

            // Reps
            HStack {
                RoundButton(symbol: "minus") { reps = max(0, reps - 1) }
                Spacer()
                VStack(spacing: 0) {
                    Text("\(reps)")
                        .font(.system(size: 36, weight: .semibold).monospacedDigit())
                    Text("reps")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RoundButton(symbol: "plus") { reps += 1 }
            }

            // Reps in reserve
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(0...5, id: \.self) { value in
                        Button { rir = value } label: {
                            Text(rirText(value))
                                .font(.headline.monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(rir == value ? Color(.systemBackground) : Color.primary)
                                .background(rir == value ? Color.primary : Color(.secondarySystemBackground),
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Reps in reserve – how many more you could have done")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                Button(target.existing == nil ? "Log set" : "Save") {
                    onSave(weight, reps, rir)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(reps == 0)

                if target.existing != nil {
                    Button("Delete set", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                    .font(.subheadline)
                    .padding(.vertical, 8)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .sensoryFeedback(.selection, trigger: rir)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { weightFocused = false }
            }
        }
    }
}
