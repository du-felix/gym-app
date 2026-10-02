import SwiftUI

struct SetInput {
    var weight: Double
    var reps: Int
    var rir: Int
    /// Right side, only for unilateral sets.
    var right: SideEffort?
}

struct SetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let target: SetEditorTarget
    let onSave: (SetInput) -> Void
    let onDelete: () -> Void

    @State private var weightInput: String
    @State private var reps: Int
    @State private var rir: Int
    @State private var repsRight: Int
    @State private var rirRight: Int
    @FocusState private var weightFocused: Bool

    init(target: SetEditorTarget,
         onSave: @escaping (SetInput) -> Void,
         onDelete: @escaping () -> Void) {
        self.target = target
        self.onSave = onSave
        self.onDelete = onDelete
        _weightInput = State(initialValue: target.weight.kg)
        _reps = State(initialValue: target.reps)
        _rir = State(initialValue: target.rir)
        _repsRight = State(initialValue: target.right?.reps ?? target.reps)
        _rirRight = State(initialValue: target.right?.rir ?? target.rir)
    }

    private var unilateral: Bool { target.right != nil }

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

            if target.warmup {
                repsRow($reps, label: "reps")
            } else if unilateral {
                VStack(spacing: 12) {
                    repsRow($reps, label: "left reps")
                    rirRow($rir)
                }
                VStack(spacing: 12) {
                    repsRow($repsRight, label: "right reps")
                    rirRow($rirRight)
                }
                rirCaption
            } else {
                repsRow($reps, label: "reps")
                VStack(spacing: 8) {
                    rirRow($rir)
                    rirCaption
                }
            }

            VStack(spacing: 4) {
                Button(target.existing == nil ? "Log set" : "Save") {
                    onSave(SetInput(weight: weight, reps: reps, rir: rir,
                                    right: unilateral ? SideEffort(reps: repsRight, rir: rirRight) : nil))
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(reps == 0 || (unilateral && repsRight == 0))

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
        .sensoryFeedback(.selection, trigger: rirRight)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { weightFocused = false }
            }
        }
    }

    private func repsRow(_ value: Binding<Int>, label: String) -> some View {
        HStack {
            RoundButton(symbol: "minus") { value.wrappedValue = max(0, value.wrappedValue - 1) }
            Spacer()
            VStack(spacing: 0) {
                Text("\(value.wrappedValue)")
                    .font(.system(size: 36, weight: .semibold).monospacedDigit())
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            RoundButton(symbol: "plus") { value.wrappedValue += 1 }
        }
    }

    private func rirRow(_ selection: Binding<Int>) -> some View {
        HStack(spacing: 8) {
            ForEach(0...5, id: \.self) { value in
                let selected = selection.wrappedValue == value
                Button { selection.wrappedValue = value } label: {
                    Text(rirText(value))
                        .font(.headline.monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .background(selected ? Color.primary : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var rirCaption: some View {
        Text("Reps in reserve – how many more you could have done")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
