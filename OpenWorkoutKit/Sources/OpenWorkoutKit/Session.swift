import Foundation

/// One thing to do in a session: a set, a rest step, or a whole timed block.
public struct SessionItem: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case work, rest, block }
    public enum State: String, Codable, Sendable { case pending, done, skipped }

    public var id: String
    public var kind: Kind
    public var block: Int
    public var step: String?
    public var round = 1
    public var set = 1
    public var state = State.pending
    public var restAfter = 0
}

/// Timers hold when they end rather than counting down, so they stay right while the phone is locked.
public struct SessionTimer: Codable, Hashable, Sendable {
    /// rest: between sets. step: a timed set or rest step. block: an EMOM, AMRAP or for-time block.
    public enum Kind: String, Codable, Sendable { case rest, step, block }

    public var kind: Kind
    public var startedAt: Date
    /// Nil for a stopwatch.
    public var endsAt: Date?
    public var load: Load?

    public func elapsed(at now: Date) -> TimeInterval { max(0, now.timeIntervalSince(startedAt)) }
    public func remaining(at now: Date) -> TimeInterval? { endsAt.map { max(0, $0.timeIntervalSince(now)) } }
}

public struct SessionAlert: Hashable, Sendable {
    public var date: Date
    public var title: String
    public var body: String
}

/// A workout in progress. Saved after every change, so closing the app loses nothing.
///
/// Holds no clock of its own: every change is given the time, and `tick` catches up with whatever
/// happened while the app was closed.
public struct SessionDraft: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let startedAt: Date
    public let offsetSeconds: Int
    public let workout: Workout
    public let plan: WorkoutLog.PlanPosition?
    /// Only what differs from the workout, as saved in the log.
    public let targets: [String: StepTargets]

    public private(set) var items: [SessionItem]
    public private(set) var sets: [LoggedSet] = []
    public private(set) var blockResults: [WorkoutLog.BlockResult] = []
    public private(set) var swaps: [String: String] = [:]
    public private(set) var timer: SessionTimer?
    /// When something was last done, skipped or scored.
    public private(set) var lastActivity: Date?
    /// Rounds counted so far in the current AMRAP or for-time block.
    public private(set) var roundsCounted = 0

    public init(workout: Workout, plan: WorkoutLog.PlanPosition? = nil, targets: [String: StepTargets] = [:], now: Date = .now, timeZone: TimeZone = .current) {
        id = UUID().uuidString.lowercased()
        startedAt = now
        offsetSeconds = timeZone.secondsFromGMT(for: now)
        self.workout = workout
        self.plan = plan
        self.targets = targets
        items = Self.items(for: workout, targets: targets)
    }

    static func items(for workout: Workout, targets: [String: StepTargets]) -> [SessionItem] {
        var items: [SessionItem] = []
        for (index, block) in workout.blocks.enumerated() {
            guard block.structure.type == .rounds else {
                items.append(SessionItem(id: "\(index)", kind: .block, block: index))
                continue
            }
            let rounds = block.structure.count ?? 1
            for round in 1...max(1, rounds) {
                for original in block.steps {
                    let step = original.applying(targets[original.id])
                    let sets = step.type == .work ? min(max(1, step.sets ?? 1), 100) : 1
                    for set in 1...sets {
                        items.append(SessionItem(id: "\(index)/\(step.id)/\(round)/\(set)", kind: step.type == .work ? .work : .rest, block: index,
                                                 step: step.id, round: round, set: set, restAfter: step.type == .work ? step.restSeconds ?? 0 : 0))
                    }
                }
                if round < rounds { items[items.count - 1].restAfter += block.structure.restBetweenRoundsSeconds ?? 0 }
            }
        }
        return items
    }
}

// MARK: - Reading the session

extension SessionDraft {
    private var currentIndex: Int? { items.firstIndex { $0.state == .pending } }

    /// Nil once there is nothing left to do.
    public var current: SessionItem? { currentIndex.map { items[$0] } }

    public var isResting: Bool { timer?.kind == .rest }

    public func block(of item: SessionItem) -> Block { workout.blocks[item.block] }

    /// The step with this session's targets applied.
    public func step(_ id: String) -> Step? { workout.step(id)?.applying(targets[id]) }

    public func step(of item: SessionItem) -> Step? { item.step.flatMap(step) }

    public func exerciseID(for step: Step) -> String? { swaps[step.id] ?? step.exercise }

    public func exercise(for step: Step) -> Exercise? { exerciseID(for: step).flatMap { workout.exercises[$0] } }

    public func isSwapped(_ step: Step) -> Bool { swaps[step.id] != nil }

    /// The step's own exercise followed by its alternatives.
    public func choices(for step: Step) -> [String] {
        guard let exercise = step.exercise else { return [] }
        return [exercise] + (workout.exercises[exercise]?.alternatives ?? [])
    }

    /// Sets of this step in the same round, including any that were added.
    public func setCount(for item: SessionItem) -> Int {
        items.filter { $0.block == item.block && $0.step == item.step && $0.round == item.round }.count
    }

    /// How long a timed step should run, covering both sides if the target is for each.
    public func plannedSeconds(for step: Step) -> TimeInterval? {
        guard step.volume.type == .duration, let goal = step.volume.goal else { return nil }
        // A progression can push a target past what the importer checked.
        return min(step.volume.perSide == true ? goal * 2 : goal, 2 * Double(ImportChecker.maximumSeconds))
    }

    /// Where the weight starts: what was used for the last set of this step, then the target, then last time. Never a guess.
    public func suggestedLoad(for step: Step, lastUsed: Load?) -> Load? {
        let exercise = exerciseID(for: step)
        if let previous = sets.last(where: { $0.step == step.id && $0.exercise == exercise }) { return previous.load }
        if !isSwapped(step), let target = step.intensity?.first(where: { $0.type == .load }), let value = target.value ?? target.min ?? target.max, let unit = target.unit {
            return Load(value: value, unit: unit, basis: target.basis)
        }
        return lastUsed
    }

    /// How to read a weight typed in for this step.
    public func loadBasis(for step: Step, lastUsed: Load?) -> LoadBasis {
        if let load = suggestedLoad(for: step, lastUsed: lastUsed) { return load.basis ?? .total }
        guard let equipment = exercise(for: step)?.equipment else { return .total }
        if equipment.contains("dumbbell") { return .perImplement }
        let bodyweight: Set = ["pull-up-bar", "dip-bars", "suspension-trainer", "ab-wheel", "roman-chair", "nordic-anchor", "bench", "box"]
        return equipment.allSatisfy(bodyweight.contains) ? .added : .total
    }

    /// Where an EMOM has got to. Nil once every interval is over.
    public func emomInterval(at now: Date) -> (number: Int, endsAt: Date)? {
        guard let timer, timer.kind == .block, let item = current else { return nil }
        let structure = block(of: item).structure
        guard structure.type == .emom, let seconds = structure.intervalSeconds, let count = structure.count else { return nil }
        let number = Int(timer.elapsed(at: now)) / seconds + 1
        return number > count ? nil : (number, timer.startedAt.addingTimeInterval(Double(number * seconds)))
    }

    /// Whether every item was done or skipped.
    public var reachedEnd: Bool { current == nil }

    /// Whether there is anything worth saving.
    public var hasResults: Bool { !sets.isEmpty || !blockResults.isEmpty }
}

// MARK: - Doing the session

extension SessionDraft {
    /// Logs the current set and moves on.
    public mutating func complete(_ result: SetResult, now: Date) {
        guard let index = currentIndex, items[index].kind == .work, result.isLoggable, let step = step(of: items[index]) else { return }
        log(result, step: step, round: items[index].round, set: items[index].set, now: now)
        moveOn(from: index, as: .done, now: now)
    }

    /// Ends the current rest step, whether or not its time is up.
    public mutating func finishRestStep(now: Date) {
        guard let index = currentIndex, items[index].kind == .rest else { return }
        moveOn(from: index, as: .done, now: now)
    }

    /// Skips what is left of the current step in this round, or the whole block if it is a timed one.
    public mutating func skipStep(now: Date) {
        guard let index = currentIndex else { return }
        let skipped = items[index]
        for i in items.indices where items[i].state == .pending && items[i].block == skipped.block && items[i].step == skipped.step && items[i].round == skipped.round {
            items[i].state = .skipped
        }
        timer = nil
        roundsCounted = 0
        lastActivity = now
        startNextIfRolling(after: index, now: now)
    }

    public mutating func swap(_ stepID: String, to exercise: String) {
        guard let step = workout.step(stepID), choices(for: step).contains(exercise) else { return }
        swaps[stepID] = exercise == step.exercise ? nil : exercise
    }

    /// Adds a set of a step after its last one in that round, and makes it the current set if the step was already finished.
    public mutating func addSet(like item: SessionItem) {
        guard item.kind == .work, timer?.kind != .step, timer?.kind != .block,
              let last = items.lastIndex(where: { $0.block == item.block && $0.step == item.step && $0.round == item.round }) else { return }
        var added = items[last]
        added.set += 1
        added.id = "\(added.block)/\(added.step ?? "")/\(added.round)/\(added.set)"
        added.state = .pending
        items.insert(added, at: last + 1)
    }

    public mutating func correctSet(at index: Int, to result: SetResult) {
        guard sets.indices.contains(index), result.isLoggable else { return }
        sets[index].result = result
    }

    /// Removes a logged set. It counts as not attempted.
    public mutating func removeSet(at index: Int) {
        guard sets.indices.contains(index) else { return }
        let removed = sets.remove(at: index)
        if let i = items.firstIndex(where: { $0.step == removed.step && $0.round == removed.round && $0.set == removed.set }) { items[i].state = .skipped }
    }

    // MARK: Timers

    /// Starts the current timed step, or a stopwatch if its target is not a time.
    public mutating func startStep(load: Load? = nil, now: Date) {
        guard let item = current, item.kind != .block, let step = step(of: item) else { return }
        timer = SessionTimer(kind: .step, startedAt: now, endsAt: plannedSeconds(for: step).map(now.addingTimeInterval), load: load)
    }

    public mutating func cancelStepTimer() {
        if timer?.kind == .step { timer = nil }
    }

    /// Seconds to log when a timed step is stopped by hand.
    public func timedSeconds(now: Date) -> Double? {
        guard let timer, timer.kind == .step, let item = current, let step = step(of: item) else { return nil }
        let elapsed = max(1, timer.elapsed(at: now).rounded())
        return step.volume.type == .duration && step.volume.perSide == true ? max(1, (elapsed / 2).rounded()) : elapsed
    }

    public mutating func skipRest(now: Date) {
        guard isResting else { return }
        timer = nil
        if let index = currentIndex, index > 0 { startNextIfRolling(after: index - 1, now: now) }
    }

    public mutating func extendRest(by seconds: TimeInterval) {
        guard isResting, let end = timer?.endsAt else { return }
        timer?.endsAt = end.addingTimeInterval(seconds)
    }

    // MARK: Timed blocks

    public mutating func startBlock(now: Date) {
        guard let item = current, item.kind == .block else { return }
        let structure = block(of: item).structure
        let limit: Int? = switch structure.type {
        case .emom: (structure.intervalSeconds ?? 60) * (structure.count ?? 1)
        case .amrap: structure.durationSeconds
        case .forTime: structure.timeCapSeconds
        case .rounds: nil
        }
        roundsCounted = 0
        timer = SessionTimer(kind: .block, startedAt: now, endsAt: limit.map { now.addingTimeInterval(Double($0)) })
    }

    public mutating func countRound(_ change: Int = 1) {
        guard timer?.kind == .block else { return }
        roundsCounted = max(0, roundsCounted + change)
    }

    /// Saves the score of an AMRAP or for-time block and moves on.
    public mutating func finishBlock(rounds: Int?, extraReps: Int?, durationSeconds: Double?, now: Date) {
        guard let index = currentIndex, items[index].kind == .block else { return }
        let duration = durationSeconds.flatMap { $0 > 0 ? $0.rounded() : nil }
        if rounds != nil || duration != nil {
            blockResults.append(.init(block: items[index].block + 1, rounds: rounds, extraReps: (extraReps ?? 0) > 0 ? extraReps : nil, durationSeconds: duration))
        }
        moveOn(from: index, as: .done, now: now)
    }

    /// Saves an EMOM as one set per interval, and moves on.
    /// - Parameter results: What was done in each interval, and in how many intervals, keyed by step.
    public mutating func finishEMOM(_ results: [String: (intervals: Int, result: SetResult)], now: Date) {
        guard let index = currentIndex, items[index].kind == .block else { return }
        let block = block(of: items[index])
        for interval in 1...max(1, block.structure.count ?? 1) {
            for original in block.steps where original.type == .work {
                guard let step = step(original.id), let done = results[step.id], interval <= done.intervals, done.result.isLoggable else { continue }
                for set in 1...min(max(1, step.sets ?? 1), 100) { log(done.result, step: step, round: interval, set: set, now: nil) }
            }
        }
        moveOn(from: index, as: .done, now: now)
    }

    // MARK: Moving on

    /// Catches up with every timer that has run out, including while the app was closed.
    public mutating func tick(now: Date) {
        while let timer, let end = timer.endsAt, end <= now, let index = currentIndex {
            switch timer.kind {
            case .block:
                // The person enters a score before moving on.
                return
            case .rest:
                self.timer = nil
                if index > 0 { startNextIfRolling(after: index - 1, now: end) }
            case .step:
                if items[index].kind == .rest {
                    finishRestStep(now: end)
                } else {
                    complete(SetResult(durationSeconds: step(of: items[index])?.volume.goal, load: timer.load), now: end)
                }
            }
        }
    }

    private mutating func log(_ result: SetResult, step: Step, round: Int, set: Int, now: Date?) {
        guard let exercise = exerciseID(for: step) else { return }
        var logged = LoggedSet(step: step.id, round: round, set: set, exercise: exercise)
        logged.result = result
        if workout.blocks.contains(where: { $0.role == .warmup && $0.steps.contains { $0.id == step.id } }) { logged.warmup = true }
        if step.volume.perSide == true { logged.side = .each }
        logged.completedAt = now.map { Timestamp.string($0, offsetSeconds: offsetSeconds) }
        sets.append(logged)
    }

    private mutating func moveOn(from index: Int, as state: SessionItem.State, now: Date) {
        items[index].state = state
        lastActivity = now
        timer = nil
        roundsCounted = 0
        guard current != nil else { return }
        if items[index].restAfter > 0 {
            timer = SessionTimer(kind: .rest, startedAt: now, endsAt: now.addingTimeInterval(Double(items[index].restAfter)))
        } else {
            startNextIfRolling(after: index, now: now)
        }
    }

    /// Rest steps always start by themselves. So does timed cardio that follows on from the item before it,
    /// so that intervals run hands-free with the phone in a pocket. Everything else waits for the person.
    private mutating func startNextIfRolling(after index: Int, now: Date) {
        guard let next = current, let step = step(of: next), plannedSeconds(for: step) != nil else { return }
        let previous = items[index]
        let followsOn = previous.block == next.block || previous.kind == .rest || (previous.kind == .work && isCardio(previous))
        if next.kind == .rest || (isCardio(next) && followsOn) { startStep(now: now) }
    }

    private func isCardio(_ item: SessionItem) -> Bool {
        step(of: item).flatMap(exercise)?.category == .cardio
    }
}

// MARK: - Alerts

extension SessionDraft {
    /// Every timer alert from now until the person next has to do something. iOS keeps at most 64 per app.
    public func upcomingAlerts(now: Date, limit: Int = 60) -> [SessionAlert] {
        var alerts: [SessionAlert] = []
        var future = self
        future.tick(now: now)
        while alerts.count < limit, let timer = future.timer, let end = timer.endsAt, end > now {
            if timer.kind == .block {
                alerts += future.blockAlerts(timer: timer, end: end, now: now)
                break
            }
            if timer.kind == .step, let item = future.current, let step = future.step(of: item), step.volume.perSide == true {
                let half = timer.startedAt.addingTimeInterval(end.timeIntervalSince(timer.startedAt) / 2)
                if half > now { alerts.append(SessionAlert(date: half, title: "Switch sides", body: future.exercise(for: step)?.name ?? "")) }
            }
            future.tick(now: end)
            alerts.append(SessionAlert(date: end, title: timer.kind == .rest ? "Rest over" : "Time", body: future.nextUp))
        }
        return Array(alerts.prefix(limit))
    }

    private func blockAlerts(timer: SessionTimer, end: Date, now: Date) -> [SessionAlert] {
        guard let item = current else { return [] }
        let structure = block(of: item).structure
        var alerts: [SessionAlert] = []
        if structure.type == .emom, let seconds = structure.intervalSeconds, let count = structure.count, count > 1 {
            alerts = (1..<count).map {
                SessionAlert(date: timer.startedAt.addingTimeInterval(Double($0 * seconds)), title: "Interval \($0 + 1) of \(count)", body: workout.title)
            }
        }
        alerts.append(SessionAlert(date: end, title: "Time", body: "\(block(of: item).title ?? "This block") is over."))
        return alerts.filter { $0.date > now }
    }

    /// A short description of the current item.
    public var nextUp: String {
        guard let item = current else { return "That was the last one." }
        if item.kind == .block { return "Next: \(block(of: item).title ?? Describe.structure(block(of: item).structure))" }
        guard let step = step(of: item) else { return "" }
        let name = item.kind == .rest ? "Rest" : exercise(for: step)?.name ?? ""
        return "Next: \(name), \(Describe.volume(step.volume))"
    }
}

// MARK: - Finishing

extension SessionDraft {
    /// - Parameter completed: False when the person stopped early.
    public func log(endedAt: Date, completed: Bool, rpe: Double? = nil, notes: String? = nil) -> WorkoutLog {
        let used = Set(sets.map(\.exercise))
        let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return WorkoutLog(
            id: id,
            title: workout.title,
            startedAt: Timestamp.string(startedAt, offsetSeconds: offsetSeconds),
            endedAt: Timestamp.string(max(startedAt, endedAt), offsetSeconds: offsetSeconds),
            completed: completed,
            workout: DocumentReference(id: workout.id, version: workout.version),
            plan: plan,
            targets: targets.isEmpty ? nil : targets,
            exercises: workout.exercises.filter { used.contains($0.key) }.mapValues { .init(name: $0.name, category: $0.category) },
            sets: sets,
            blockResults: blockResults.isEmpty ? nil : blockResults,
            rpe: rpe,
            notes: notes.isEmpty ? nil : String(notes.prefix(5000))
        )
    }
}
