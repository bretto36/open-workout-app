import Foundation

/// One finished session, in the Open Workout log format.
public struct WorkoutLog: Codable, Hashable, Identifiable, Sendable {
    public struct PlanPosition: Codable, Hashable, Sendable {
        public var id: String
        public var version: Int
        public var startedOn: String
        public var scheduleEntry: String
        public var week: Int

        public init(id: String, version: Int, startedOn: String, scheduleEntry: String, week: Int) {
            self.id = id
            self.version = version
            self.startedOn = startedOn
            self.scheduleEntry = scheduleEntry
            self.week = week
        }
    }

    public struct LoggedExercise: Codable, Hashable, Sendable {
        public var name: String
        public var category: Exercise.Category
    }

    public struct BlockResult: Codable, Hashable, Sendable {
        /// Position in the workout, starting at 1.
        public var block: Int
        public var rounds: Int?
        public var extraReps: Int?
        public var durationSeconds: Double?
        public var notes: String?

        public init(block: Int, rounds: Int? = nil, extraReps: Int? = nil, durationSeconds: Double? = nil) {
            self.block = block
            self.rounds = rounds
            self.extraReps = extraReps
            self.durationSeconds = durationSeconds
        }
    }

    public var format = "open-workout-log"
    public var formatVersion = "0.1.0"
    public var id: String
    public var title: String?
    public var startedAt: String
    public var endedAt: String?
    public var completed: Bool
    public var workout: DocumentReference?
    public var plan: PlanPosition?
    public var targets: [String: StepTargets]?
    public var exercises: [String: LoggedExercise]
    public var sets: [LoggedSet]
    public var blockResults: [BlockResult]?
    public var rpe: Double?
    public var notes: String?

    public var startDate: Date { Timestamp.date(startedAt) ?? .distantPast }
    public var endDate: Date? { endedAt.flatMap(Timestamp.date) }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

public struct Load: Codable, Hashable, Sendable {
    public var value: Double
    public var unit: WeightUnit
    public var basis: LoadBasis?

    public init(value: Double, unit: WeightUnit, basis: LoadBasis? = nil) {
        self.value = value
        self.unit = unit
        self.basis = basis == .total ? nil : basis
    }

    /// The same weight in another unit, rounded so it is easy to read.
    public func converted(to unit: WeightUnit) -> Load {
        if unit == self.unit { return self }
        return Load(value: (self.unit.convert(value, to: unit) * 2).rounded() / 2, unit: unit, basis: basis)
    }
}

public struct LoggedSet: Codable, Hashable, Sendable {
    public enum Side: String, Codable, Sendable { case each, left, right }

    public var step: String?
    public var round: Int?
    public var set: Int?
    public var exercise: String
    public var warmup: Bool?
    public var side: Side?
    public var reps: Int?
    public var durationSeconds: Double?
    public var distanceMetres: Double?
    public var calories: Double?
    public var load: Load?
    public var rir: Double?
    public var rpe: Double?
    public var completedAt: String?
    public var notes: String?
}

/// What the person enters for one set.
public struct SetResult: Codable, Hashable, Sendable {
    public var reps: Int?
    public var durationSeconds: Double?
    public var distanceMetres: Double?
    public var calories: Double?
    public var load: Load?
    public var rir: Double?

    public init(reps: Int? = nil, durationSeconds: Double? = nil, distanceMetres: Double? = nil, calories: Double? = nil, load: Load? = nil, rir: Double? = nil) {
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.distanceMetres = distanceMetres
        self.calories = calories
        self.load = load
        self.rir = rir
    }

    /// The format needs at least one of these, and only reps may be zero.
    public var isLoggable: Bool {
        if let reps, reps >= 0 { return true }
        return [durationSeconds, distanceMetres, calories].contains { ($0 ?? 0) > 0 }
    }
}

extension LoggedSet {
    public var result: SetResult {
        get { SetResult(reps: reps, durationSeconds: durationSeconds, distanceMetres: distanceMetres, calories: calories, load: load, rir: rir) }
        set {
            let positive = { (number: Double?) in number.flatMap { $0 > 0 ? $0 : nil } }
            reps = newValue.reps
            durationSeconds = positive(newValue.durationSeconds)
            distanceMetres = positive(newValue.distanceMetres)
            calories = positive(newValue.calories)
            load = newValue.load
            rir = newValue.rir
        }
    }
}

public enum Timestamp {
    public static func string(_ date: Date, offsetSeconds: Int) -> String {
        // The format allows whole minutes only.
        let zone = TimeZone(secondsFromGMT: offsetSeconds / 60 * 60) ?? .gmt
        return date.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day().dateSeparator(.dash)
            .time(includingFractionalSeconds: false).timeSeparator(.colon).timeZone(separator: .colon))
    }

    public static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle().parse(text)) ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
    }
}

/// A calendar day such as 2026-12-14, with no time or time zone.
public enum Day {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    public static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func adding(_ days: Int, to text: String) -> Date? {
        date(text).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }
    }
}
