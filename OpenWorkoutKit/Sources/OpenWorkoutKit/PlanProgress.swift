import Foundation

/// One workout in one week of a plan.
public struct PlannedSession: Hashable, Identifiable, Sendable {
    public var entry: Plan.Entry
    public var week: Int
    public var workout: Workout

    public var id: String { Self.id(entry: entry.id, week: week) }
    public static func id(entry: String, week: Int) -> String { "\(entry)@\(week)" }
}

public struct PlanProgress {
    public enum Status: String, Sendable { case done, skipped, next, upcoming }

    /// Every session, in the order to do them.
    public let sessions: [PlannedSession]
    private let done: Set<String>
    private let skipped: Set<String>

    public init(bundle: PlanBundle, logs: [WorkoutLog], skipped: Set<String>) {
        sessions = Self.sessions(in: bundle)
        done = Set(logs.compactMap { log in log.plan.map { PlannedSession.id(entry: $0.scheduleEntry, week: $0.week) } })
        self.skipped = skipped
    }

    public static func sessions(in bundle: PlanBundle) -> [PlannedSession] {
        bundle.plan.schedule.enumerated()
            .flatMap { index, entry in entry.weeks.map { (week: $0, day: entry.day, index: index, entry: entry) } }
            .sorted { ($0.week, $0.day, $0.index) < ($1.week, $1.day, $1.index) }
            .compactMap { item in bundle.workout(for: item.entry).map { PlannedSession(entry: item.entry, week: item.week, workout: $0) } }
    }

    public var next: PlannedSession? {
        sessions.first { !done.contains($0.id) && !skipped.contains($0.id) }
    }

    public func status(of session: PlannedSession) -> Status {
        if done.contains(session.id) { return .done }
        if skipped.contains(session.id) { return .skipped }
        return session.id == next?.id ? .next : .upcoming
    }

    /// A guide only. Missing it changes nothing.
    public static func date(of session: PlannedSession, startedOn: String) -> Date? {
        Day.adding((session.week - 1) * 7 + session.entry.day - 1, to: startedOn)
    }

    /// Such as "3" or "2–3" when weeks differ.
    public static func sessionsPerWeek(in plan: Plan) -> ClosedRange<Int> {
        let counts = (1...plan.durationWeeks).map { week in plan.schedule.filter { $0.weeks.contains(week) }.count }
        return (counts.min() ?? 0)...(counts.max() ?? 0)
    }
}

/// What the person did last time, across every plan and workout.
public struct LastPerformance: Hashable, Sendable {
    public var sets: [LoggedSet]

    public init?(exercise: String, warmup: Bool = false, logs: [WorkoutLog]) {
        for log in logs.sorted(by: { $0.startDate > $1.startDate }) {
            let sets = log.sets.filter { $0.exercise == exercise && ($0.warmup ?? false) == warmup }
            if !sets.isEmpty {
                self.sets = sets
                return
            }
        }
        return nil
    }

    public var load: Load? { sets.last { $0.load != nil }?.load }
}
