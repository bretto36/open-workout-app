import Foundation

// Swift versions of the Open Workout documents, for showing and running them.
// Imported files are kept as their original JSON, so anything not listed here is still preserved.

public enum WeightUnit: String, Codable, Hashable, CaseIterable, Sendable {
    case kg, lb

    public func convert(_ value: Double, to unit: WeightUnit) -> Double {
        if self == unit { return value }
        return self == .kg ? value / 0.45359237 : value * 0.45359237
    }
}

public enum LoadBasis: String, Codable, Hashable, Sendable {
    case total
    case perImplement = "per-implement"
    case added, assistance
}

public struct Volume: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case reps, duration, distance, calories, open
        case toFailure = "to-failure"
    }

    public var type: Kind
    public var value: Double?
    public var min: Double?
    public var max: Double?
    public var perSide: Bool?

    public init(type: Kind, value: Double? = nil, min: Double? = nil, max: Double? = nil, perSide: Bool? = nil) {
        self.type = type
        self.value = value
        self.min = min
        self.max = max
        self.perSide = perSide
    }

    /// The single number to aim for: the exact value, or the top of the range.
    public var goal: Double? { value ?? max ?? min }

    /// The goal as a count, kept small enough to be safe to show and step through.
    public var goalCount: Int? { goal.map { Int(Swift.min($0, 9999).rounded()) } }
}

public struct Intensity: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case load, rir, rpe, bodyweight, pace, power
        case percent1RM = "percent-1rm"
        case heartRate = "heart-rate"
        case heartRatePercentMax = "heart-rate-percent-max"
        case percentFTP = "percent-ftp"
    }

    public var type: Kind
    public var value: Double?
    public var min: Double?
    public var max: Double?
    public var unit: WeightUnit?
    public var basis: LoadBasis?

    public init(type: Kind, value: Double? = nil, min: Double? = nil, max: Double? = nil, unit: WeightUnit? = nil, basis: LoadBasis? = nil) {
        self.type = type
        self.value = value
        self.min = min
        self.max = max
        self.unit = unit
        self.basis = basis
    }
}

public struct Condition: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case incline, cadence }

    public var type: Kind
    public var value: Double?
    public var min: Double?
    public var max: Double?
}

public struct Exercise: Codable, Hashable, Sendable {
    public enum Category: String, Codable, Sendable { case strength, cardio, mobility, plyometric, skill }

    public var name: String
    public var category: Category
    public var equipment: [String]
    public var muscles: [String]?
    public var alternatives: [String]?
    public var instructions: String?
}

public struct Step: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case work, rest }

    public var id: String
    public var type: Kind
    public var exercise: String?
    public var sets: Int?
    public var volume: Volume
    public var intensity: [Intensity]?
    public var conditions: [Condition]?
    public var restSeconds: Int?
    public var notes: String?

    public func applying(_ targets: StepTargets?) -> Step {
        guard let targets else { return self }
        var step = self
        step.sets = targets.sets ?? sets
        step.volume = targets.volume ?? volume
        step.intensity = targets.intensity ?? intensity
        step.restSeconds = targets.restSeconds ?? restSeconds
        return step
    }
}

public struct StepTargets: Codable, Hashable, Sendable {
    public var sets: Int?
    public var volume: Volume?
    public var intensity: [Intensity]?
    public var restSeconds: Int?

    public init(sets: Int? = nil, volume: Volume? = nil, intensity: [Intensity]? = nil, restSeconds: Int? = nil) {
        self.sets = sets
        self.volume = volume
        self.intensity = intensity
        self.restSeconds = restSeconds
    }
}

public struct Structure: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case rounds, amrap, emom
        case forTime = "for-time"
    }

    public var type: Kind
    public var count: Int?
    public var restBetweenRoundsSeconds: Int?
    public var durationSeconds: Int?
    public var intervalSeconds: Int?
    public var timeCapSeconds: Int?
}

public struct Block: Codable, Hashable, Sendable {
    public enum Role: String, Codable, Sendable { case warmup, main, accessory, cooldown }

    public var title: String?
    public var role: Role
    public var structure: Structure
    public var steps: [Step]
    public var notes: String?
}

public struct Workout: Codable, Hashable, Sendable {
    public var id: String
    public var version: Int
    public var title: String
    public var description: String?
    public var estimatedMinutes: Int?
    public var exercises: [String: Exercise]
    public var blocks: [Block]

    public func step(_ id: String) -> Step? {
        blocks.lazy.flatMap(\.steps).first { $0.id == id }
    }

    /// Equipment for the exercises as written, leaving out alternatives.
    public var equipment: [String] {
        Set(blocks.flatMap(\.steps).compactMap(\.exercise).flatMap { exercises[$0]?.equipment ?? [] }).sorted()
    }
}

public struct DocumentReference: Codable, Hashable, Sendable {
    public var id: String
    public var version: Int

    public init(id: String, version: Int) {
        self.id = id
        self.version = version
    }
}

public struct Plan: Codable, Hashable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public struct Adjustment: Codable, Hashable, Sendable {
            public var step: String
            public var set: StepTargets
        }

        public var id: String
        public var weeks: [Int]
        public var day: Int
        public var workout: String
        public var optional: Bool?
        public var adjustments: [Adjustment]?
        public var notes: String?
    }

    public var id: String
    public var version: Int
    public var title: String
    public var description: String?
    public var assumptions: [String]?
    public var durationWeeks: Int
    public var workouts: [String: DocumentReference]
    public var schedule: [Entry]
}

public struct PlanBundle: Codable, Hashable, Sendable {
    public var plan: Plan
    public var workouts: [Workout]

    public func workout(for entry: Plan.Entry) -> Workout? {
        guard let reference = plan.workouts[entry.workout] else { return nil }
        return workouts.first { $0.id == reference.id && $0.version == reference.version }
    }
}
