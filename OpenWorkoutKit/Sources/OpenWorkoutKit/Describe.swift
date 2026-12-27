import Foundation

/// Plain wording for targets and results.
public enum Describe {
    public static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }

    /// 90 becomes "1:30".
    public static func clock(_ seconds: Double) -> String {
        let total = Int(min(max(0, seconds), 1e9).rounded())
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    public static func distance(_ metres: Double) -> String {
        metres >= 1000 ? "\(number(metres / 1000)) km" : "\(number(metres)) m"
    }

    private static func range(_ value: Double?, _ min: Double?, _ max: Double?, _ text: (Double) -> String) -> String {
        if let value { return text(value) }
        switch (min, max) {
        case let (min?, max?): return min == max ? text(min) : "\(text(min))–\(text(max))"
        case let (min?, nil): return "at least \(text(min))"
        case let (nil, max?): return "up to \(text(max))"
        case (nil, nil): return ""
        }
    }

    public static func volume(_ volume: Volume) -> String {
        let amount = { (text: (Double) -> String) in range(volume.value, volume.min, volume.max, text) }
        let text = switch volume.type {
        case .reps: "\(amount(number)) \(volume.goal == 1 ? "rep" : "reps")"
        case .duration: amount(clock)
        case .distance: amount(distance)
        case .calories: "\(amount(number)) kcal"
        case .toFailure: "to failure"
        case .open: "as much as you like"
        }
        return volume.perSide == true ? "\(text) each side" : text
    }

    public static func load(_ load: Load) -> String {
        let weight = "\(number(load.value)) \(load.unit.rawValue)"
        return switch load.basis ?? .total {
        case .total: weight
        case .perImplement: "\(weight) each"
        case .added: "+\(weight)"
        case .assistance: "\(weight) assistance"
        }
    }

    public static func intensity(_ intensity: Intensity, unit: WeightUnit? = nil) -> String {
        let amount = { (text: (Double) -> String) in range(intensity.value, intensity.min, intensity.max, text) }
        switch intensity.type {
        case .load:
            let from = intensity.unit ?? .kg
            let to = unit ?? from
            let weight = amount { number(Load(value: $0, unit: from).converted(to: to).value) }
            return "\(weight) \(to.rawValue)\(intensity.basis == .perImplement ? " each" : "")"
        case .rir: return "\(amount(number)) left in reserve"
        case .rpe: return "effort \(amount(number)) of 10"
        case .bodyweight: return "bodyweight"
        case .percent1RM: return "\(amount(number))% of one-rep max"
        case .heartRate: return "\(amount(number)) bpm"
        case .heartRatePercentMax: return "\(amount(number))% of max heart rate"
        case .pace: return "\(amount(clock)) per km"
        case .power: return "\(amount(number)) W"
        case .percentFTP: return "\(amount(number))% of FTP"
        }
    }

    public static func condition(_ condition: Condition) -> String {
        let amount = range(condition.value, condition.min, condition.max, number)
        return condition.type == .incline ? "\(amount)% incline" : "\(amount) per minute cadence"
    }

    /// The main target on one line, such as "6–8 reps, 2 left in reserve".
    public static func target(_ step: Step, unit: WeightUnit? = nil) -> String {
        ([volume(step.volume)] + (step.intensity?.first.map { [intensity($0, unit: unit)] } ?? []) + (step.conditions ?? []).map(condition)).joined(separator: ", ")
    }

    public static func structure(_ structure: Structure) -> String {
        let count = structure.count ?? 1
        return switch structure.type {
        case .rounds: count == 1 ? "1 round" : "\(count) rounds"
        case .amrap: "As many rounds as possible in \(clock(Double(structure.durationSeconds ?? 0)))"
        case .emom: "\(count) intervals of \(clock(Double(structure.intervalSeconds ?? 0)))"
        case .forTime: "\(count == 1 ? "1 round" : "\(count) rounds") for time" + (structure.timeCapSeconds.map { ", \(clock(Double($0))) cap" } ?? "")
        }
    }

    public static func result(_ set: LoggedSet, unit: WeightUnit? = nil) -> String {
        var parts: [String] = []
        if let logged = set.load { parts.append(load(unit.map(logged.converted) ?? logged)) }
        if let reps = set.reps { parts.append(reps == 1 ? "1 rep" : "\(reps) reps") }
        if let seconds = set.durationSeconds { parts.append(clock(seconds)) }
        if let metres = set.distanceMetres { parts.append(distance(metres)) }
        if let calories = set.calories { parts.append("\(number(calories)) kcal") }
        if let rir = set.rir { parts.append("\(number(rir)) in reserve") }
        return parts.joined(separator: ", ")
    }

    /// Such as "60 kg: 8, 8, 8".
    public static func last(_ performance: LastPerformance, unit: WeightUnit) -> String {
        let sets = performance.sets
        let loads = Set(sets.map(\.load))
        let amount = { (set: LoggedSet) -> String in
            if let reps = set.reps { return "\(reps)" }
            if let metres = set.distanceMetres { return distance(metres) }
            if let seconds = set.durationSeconds { return clock(seconds) }
            return set.calories.map { "\(number($0)) kcal" } ?? ""
        }
        guard loads.count == 1 else {
            return sets.map { set in (set.load.map { "\(load($0.converted(to: unit))) × " } ?? "") + amount(set) }.joined(separator: ", ")
        }
        let amounts = sets.map(amount).joined(separator: ", ")
        return loads.first.flatMap { $0 }.map { "\(load($0.converted(to: unit))): \(amounts)" } ?? amounts
    }

    public static func score(_ result: WorkoutLog.BlockResult) -> String {
        var parts: [String] = []
        if let rounds = result.rounds { parts.append(rounds == 1 ? "1 round" : "\(rounds) rounds") }
        if let reps = result.extraReps { parts.append("\(reps) extra reps") }
        if let seconds = result.durationSeconds { parts.append(clock(seconds)) }
        return parts.joined(separator: ", ")
    }

    /// Equipment IDs such as "pull-up-bar" as words.
    public static func equipment(_ ids: [String]) -> String {
        ids.isEmpty ? "No equipment" : ids.map { $0.replacingOccurrences(of: "-", with: " ") }.joined(separator: ", ").capitalizedFirst
    }

    /// What a progressed step asks for next time, such as "62.5 kg".
    public static func change(_ targets: StepTargets, unit: WeightUnit) -> String {
        var parts: [String] = []
        if let load = targets.intensity?.first(where: { $0.type == .load }) { parts.append(intensity(load, unit: unit)) }
        if let sets = targets.sets { parts.append("\(sets) sets") }
        if let volume = targets.volume { parts.append(self.volume(volume)) }
        return parts.joined(separator: ", ")
    }
}

/// Numbers the person types, in their own locale.
public enum Numbers {
    public static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let separator = locale.decimalSeparator ?? "."
        let plain = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: separator, with: ".")
        guard !plain.isEmpty, let digits = plain.applyingTransform(.toLatin, reverse: false), let number = Double(digits), number.isFinite, number >= 0 else { return nil }
        return number
    }

    public static func text(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(locale))
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
