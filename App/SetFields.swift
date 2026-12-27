import OpenWorkoutKit
import SwiftUI

/// Which results make sense for a step or logged set.
struct ResultFields {
    var reps = false
    var weight = false
    var duration = false
    var distance = false
    var calories = false

    static let weightOnly = ResultFields(weight: true)

    private init(weight: Bool) { self.weight = weight }

    init(step: Step, category: Exercise.Category?) {
        let isCardio = category == .cardio
        weight = !isCardio && category != .mobility
        switch step.volume.type {
        case .reps: reps = true
        case .toFailure, .open:
            reps = !isCardio && category != .mobility
            duration = !reps
            distance = isCardio
        case .duration: duration = true; distance = isCardio; calories = isCardio
        case .distance: distance = true; duration = true
        case .calories: calories = true; duration = true
        }
    }

    init(set: LoggedSet, category: Exercise.Category?) {
        let isCardio = category == .cardio
        reps = set.reps != nil
        weight = !isCardio || set.load != nil
        duration = set.durationSeconds != nil || isCardio
        distance = set.distanceMetres != nil || isCardio
        calories = set.calories != nil || isCardio
    }
}

/// What has been typed so far. The weight is in the preferred unit, and nothing is filled in by guessing.
struct SetEntry: Equatable {
    var reps: Double?
    var weight: Double?
    var rir: Double?
    var seconds: Double?
    var metres: Double?
    var calories: Double?

    /// The load it started from, so that an unchanged weight keeps the unit it was saved in.
    private var original: Load?
    private var basis: LoadBasis
    private var unit: WeightUnit

    init(result: SetResult, basis: LoadBasis, unit: WeightUnit) {
        reps = result.reps.map(Double.init)
        weight = result.load?.converted(to: unit).value
        rir = result.rir
        seconds = result.durationSeconds
        metres = result.distanceMetres
        calories = result.calories
        original = result.load
        self.basis = result.load?.basis ?? basis
        self.unit = unit
    }

    var weightLabel: String {
        switch basis {
        case .total: "Weight"
        case .perImplement: "Weight each"
        case .added: "Added weight"
        case .assistance: "Assistance"
        }
    }

    var load: Load? {
        guard let weight, weight > 0 else { return nil }
        if let original, original.converted(to: unit).value == weight { return original }
        return Load(value: weight, unit: unit, basis: basis)
    }

    func result(_ fields: ResultFields) -> SetResult {
        SetResult(reps: fields.reps ? reps.map { Int($0) } : nil,
                  durationSeconds: fields.duration ? seconds : nil,
                  distanceMetres: fields.distance ? metres : nil,
                  calories: fields.calories ? calories : nil,
                  load: fields.weight ? load : nil,
                  rir: fields.reps ? rir : nil)
    }
}

struct SetFieldsView: View {
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @Binding var entry: SetEntry
    let fields: ResultFields

    var body: some View {
        VStack(spacing: 14) {
            if fields.weight { AdjustRow(label: entry.weightLabel, suffix: unit.rawValue, value: $entry.weight, step: unit == .kg ? 2.5 : 5, maximum: 2000) }
            if fields.reps { AdjustRow(label: "Reps", value: $entry.reps, step: 1, maximum: 9999, wholeNumbers: true) }
            if fields.distance { DistanceRow(metres: $entry.metres) }
            if fields.duration { DurationRow(seconds: $entry.seconds) }
            if fields.calories { AdjustRow(label: "Calories", suffix: "kcal", value: $entry.calories, step: 1, maximum: 99_999) }
            if fields.reps { AdjustRow(label: "Reps in reserve (optional)", value: $entry.rir, step: 1, maximum: 10) }
        }
    }
}

/// A number with large buttons either side, for use mid-set. Tap the number to type it.
private struct AdjustRow: View {
    let label: String
    var suffix = ""
    @Binding var value: Double?
    let step: Double
    let maximum: Double
    var wholeNumbers = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            HStack(spacing: 12) {
                button("minus", "Less", -step)
                HStack(spacing: 4) {
                    NumberField(label: label, value: limited, wholeNumbers: wholeNumbers)
                        .multilineTextAlignment(.center)
                        .font(.title.bold().monospacedDigit())
                    if !suffix.isEmpty { Text(suffix).foregroundStyle(.secondary) }
                }
                button("plus", "More", step)
            }
        }
    }

    private var limited: Binding<Double?> {
        Binding { value } set: { new in
            value = new.map { min(max(0, wholeNumbers ? $0.rounded(.down) : $0), maximum) }
        }
    }

    private func button(_ symbol: String, _ name: String, _ change: Double) -> some View {
        Button { limited.wrappedValue = (value ?? 0) + change } label: {
            Image(systemName: symbol).font(.title2.bold()).frame(width: 64, height: 56)
        }
        .buttonStyle(.bordered)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel("\(name) \(label.lowercased())")
    }
}

/// Saves the number on every keystroke, so tapping Done straight after typing never logs an old value.
private struct NumberField: View {
    let label: String
    @Binding var value: Double?
    var wholeNumbers = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(wholeNumbers ? .numberPad : .decimalPad)
            .focused($isFocused)
            .accessibilityLabel(label)
            .accessibilityIdentifier(label)
            .onChange(of: text) { if isFocused { value = Numbers.parse(text) } }
            .onChange(of: value, initial: true) {
                // Leave the text alone while it already means this number, so "62." can become "62.5".
                let shown = Numbers.parse(text)
                if (shown == nil) != (value == nil) || abs((shown ?? 0) - (value ?? 0)) > 0.0001 { text = value.map { Numbers.text($0) } ?? "" }
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { notification in
                // Typing replaces the old number instead of adding to it.
                if isFocused { (notification.object as? UITextField)?.selectAll(nil) }
            }
    }
}

private struct DistanceRow: View {
    @Binding var metres: Double?
    @State private var usesKilometres: Bool

    init(metres: Binding<Double?>) {
        _metres = metres
        _usesKilometres = State(initialValue: (metres.wrappedValue ?? 1000) >= 1000)
    }

    var body: some View {
        let scale = usesKilometres ? 1000.0 : 1
        HStack {
            Text("Distance")
            Spacer()
            NumberField(label: "Distance", value: Binding { metres.map { $0 / scale } } set: { new in metres = new.map { min(max(0, $0 * scale), 1_000_000) } })
                .multilineTextAlignment(.trailing).font(.title2.bold().monospacedDigit())
            Picker("Unit", selection: $usesKilometres) {
                Text("km").tag(true)
                Text("m").tag(false)
            }
            .labelsHidden()
        }
        .frame(minHeight: 44)
    }
}

private struct DurationRow: View {
    @Binding var seconds: Double?

    var body: some View {
        let total = Int(min(seconds ?? 0, 359_999).rounded())
        HStack {
            Text("Time")
            Spacer()
            field("Minutes", total / 60) { set($0 * 60 + total % 60) }
            Text("min")
            field("Seconds", total % 60) { set(total / 60 * 60 + min($0, 59)) }
            Text("s")
        }
        .frame(minHeight: 44)
    }

    private func set(_ total: Int) { seconds = total > 0 ? Double(total) : nil }

    private func field(_ label: String, _ value: Int, change: @escaping (Int) -> Void) -> some View {
        NumberField(label: label, value: Binding { seconds == nil ? nil : Double(value) } set: { change(Int(min(max(0, $0 ?? 0), 5999))) }, wholeNumbers: true)
            .multilineTextAlignment(.trailing).font(.title2.bold().monospacedDigit())
            .frame(width: 64)
    }
}

struct EditedSet: Identifiable {
    let index: Int
    let set: LoggedSet
    var category: Exercise.Category?
    var id: Int { index }
}

struct EditSetView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.unitKey) private var unit = Preferences.defaultUnit
    @State private var entry: SetEntry?
    let edited: EditedSet
    var onRemove: (() -> Void)?
    let onSave: (SetResult) -> Void

    init(edited: EditedSet, onRemove: (() -> Void)? = nil, onSave: @escaping (SetResult) -> Void) {
        self.edited = edited
        self.onRemove = onRemove
        self.onSave = onSave
    }

    var body: some View {
        let fields = ResultFields(set: edited.set, category: edited.category)
        let current = Binding { entry ?? SetEntry(result: edited.set.result, basis: .total, unit: unit) } set: { entry = $0 }
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    SetFieldsView(entry: current, fields: fields)
                    if let onRemove {
                        Button("Remove this set", role: .destructive) {
                            onRemove()
                            dismiss()
                        }
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Correct set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(current.wrappedValue.result(fields))
                        dismiss()
                    }
                    .disabled(!current.wrappedValue.result(fields).isLoggable)
                }
            }
        }
    }
}
