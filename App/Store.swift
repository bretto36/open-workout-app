import Foundation
import Observation
import OpenWorkoutKit
import SwiftData

struct SavedImport: Identifiable, Hashable {
    let id: UUID
    let json: Data
    let document: ImportedDocument
    let isArchived: Bool
    let hasLogs: Bool
}

struct ActiveRun {
    let id: UUID
    let importID: UUID
    let startedOn: String
    let json: Data
    let bundle: PlanBundle
    let progress: PlanProgress
}

/// Everything saved on the phone, and the only place that changes it.
@MainActor @Observable
final class Store {
    private(set) var library: [SavedImport] = []
    private(set) var run: ActiveRun?
    /// Newest first.
    private(set) var logs: [WorkoutLog] = []
    private(set) var draft: SessionDraft?

    var isPlaying = false
    var problem: String?

    let checker: ImportChecker
    private let engine: any RulesEngine
    private let context: ModelContext
    private let alerts = TimerAlerts()
    private var documents: [UUID: ImportedDocument] = [:]

    init() throws {
        engine = try ScriptEngine()
        checker = ImportChecker(engine: engine)
        let container = try ModelContainer(for: ImportRecord.self, PlanRunRecord.self, DraftRecord.self, LogRecord.self)
        context = ModelContext(container)
        context.autosaveEnabled = false
        try reload()
    }

    private func all<Record: PersistentModel>(_ type: Record.Type) throws -> [Record] {
        try context.fetch(FetchDescriptor<Record>())
    }

    /// Saves, or puts everything back as it was if that fails.
    private func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        try reload()
    }

    private func reload() throws {
        let decoder = JSONDecoder()
        let logRecords = try all(LogRecord.self).sorted { $0.startedAt > $1.startedAt }
        logs = try logRecords.map { try decoder.decode(WorkoutLog.self, from: $0.json) }
        let logged = Set(logRecords.map(\.importID))

        library = try all(ImportRecord.self).sorted { $0.importedAt > $1.importedAt }.map { record in
            let document = try documents[record.id] ?? ImportedDocument(json: record.json)
            documents[record.id] = document
            return SavedImport(id: record.id, json: record.json, document: document, isArchived: record.isArchived, hasLogs: logged.contains(record.id))
        }

        run = nil
        if let record = try all(PlanRunRecord.self).first(where: \.isActive), let saved = library.first(where: { $0.id == record.importID }), case .bundle(let bundle) = saved.document {
            let ids = Set(logRecords.filter { $0.runID == record.id }.map(\.id))
            run = ActiveRun(id: record.id, importID: saved.id, startedOn: record.startedOn, json: saved.json, bundle: bundle,
                            progress: PlanProgress(bundle: bundle, logs: logs.filter { ids.contains($0.id) }, skipped: Set(record.skipped)))
        }
        draft = try all(DraftRecord.self).first.map { try decoder.decode(SessionDraft.self, from: $0.json) }
    }

    /// Runs a change and shows a message if it fails.
    @discardableResult
    func attempt(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }
}

// MARK: - Imports and plans

extension Store {
    enum Match {
        case new
        case identical(SavedImport)
        /// The same `id` and `version` but different contents. Replacing it would orphan logs, so it may not be allowed.
        case sameVersion(SavedImport, canReplace: Bool)
    }

    func match(for file: CheckedFile) throws -> Match {
        let fingerprint = ImportChecker.fingerprint(file.json)
        if let same = library.first(where: { ImportChecker.fingerprint($0.json) == fingerprint }) { return .identical(same) }
        let isBundle = if case .bundle = file.document { true } else { false }
        let inProgress = Set(try all(DraftRecord.self).map(\.importID))
        guard let other = library.first(where: { saved in
            let savedIsBundle = if case .bundle = saved.document { true } else { false }
            return !saved.isArchived && savedIsBundle == isBundle && saved.document.reference == file.document.reference
        }) else { return .new }
        return .sameVersion(other, canReplace: !other.hasLogs && !inProgress.contains(other.id))
    }

    @discardableResult
    func add(_ file: CheckedFile, replacing old: SavedImport? = nil) throws -> UUID {
        let reference = file.document.reference
        if let old, let record = try all(ImportRecord.self).first(where: { $0.id == old.id }) {
            record.json = file.json
            record.title = file.document.title
            record.importedAt = .now
            for run in try all(PlanRunRecord.self) where run.importID == old.id { run.skipped = [] }
            documents[old.id] = nil
            try save()
            return old.id
        }
        let record = ImportRecord(json: file.json, title: file.document.title, documentID: reference.id, version: reference.version)
        context.insert(record)
        try save()
        return record.id
    }

    /// Brings back an archived import so it can be used again.
    func restore(_ id: UUID) throws {
        try all(ImportRecord.self).first { $0.id == id }?.isArchived = false
        try save()
    }

    /// Imports with logs are archived, because the logs refer to them.
    func remove(_ saved: SavedImport) throws {
        guard let record = try all(ImportRecord.self).first(where: { $0.id == saved.id }) else { return }
        let inProgress = try all(DraftRecord.self).contains { $0.importID == saved.id }
        for run in try all(PlanRunRecord.self) where run.importID == saved.id {
            if saved.hasLogs || inProgress { run.isActive = false } else { context.delete(run) }
        }
        if saved.hasLogs || inProgress { record.isArchived = true } else { context.delete(record) }
        try save()
    }

    /// Logs tell two runs of a plan apart by start date, so two runs with logs cannot share one.
    func canStart(_ saved: SavedImport, on date: Date) -> Bool {
        let day = Day.string(date)
        let reference = saved.document.reference
        return !logs.contains { $0.plan.map { DocumentReference(id: $0.id, version: $0.version) == reference && $0.startedOn == day } ?? false }
    }

    func startPlan(_ importID: UUID, on date: Date) throws {
        for run in try all(PlanRunRecord.self) { run.isActive = false }
        context.insert(PlanRunRecord(importID: importID, startedOn: Day.string(date)))
        try save()
    }

    func endPlan() throws {
        for run in try all(PlanRunRecord.self) { run.isActive = false }
        try save()
    }

    func setSkipped(_ session: PlannedSession, _ isSkipped: Bool) throws {
        guard let run, let record = try all(PlanRunRecord.self).first(where: { $0.id == run.id }) else { return }
        record.skipped.removeAll { $0 == session.id }
        if isSkipped { record.skipped.append(session.id) }
        try save()
    }
}

// MARK: - Doing a workout

extension Store {
    private func logData(forRun id: UUID) throws -> [Data] {
        try all(LogRecord.self).filter { $0.runID == id }.map(\.json)
    }

    /// This session's targets, holding only what differs from the workout.
    func targets(for session: PlannedSession) throws -> [String: StepTargets] {
        guard let run else { return [:] }
        return try engine.targets(bundle: run.json, logs: logData(forRun: run.id), startedOn: run.startedOn, entry: session.entry.id, week: session.week)
    }

    func start(_ session: PlannedSession) throws {
        guard draft == nil, let run else { return }
        let plan = run.bundle.plan
        let position = WorkoutLog.PlanPosition(id: plan.id, version: plan.version, startedOn: run.startedOn, scheduleEntry: session.entry.id, week: session.week)
        try begin(SessionDraft(workout: session.workout, plan: position, targets: targets(for: session)), importID: run.importID, runID: run.id)
    }

    func start(_ workout: Workout, from saved: SavedImport) throws {
        guard draft == nil else { return }
        try begin(SessionDraft(workout: workout), importID: saved.id, runID: nil)
    }

    private func begin(_ draft: SessionDraft, importID: UUID, runID: UUID?) throws {
        context.insert(DraftRecord(id: draft.id, json: try JSONEncoder().encode(draft), importID: importID, runID: runID))
        try save()
        isPlaying = true
    }

    /// Changes the workout in progress and saves it straight away.
    func update(_ change: (inout SessionDraft) -> Void) {
        guard var changed = draft else { return }
        change(&changed)
        guard changed != draft else { return }
        let timerChanged = changed.timer != draft?.timer
        draft = changed
        attempt {
            guard let record = try all(DraftRecord.self).first else { return }
            record.json = try JSONEncoder().encode(changed)
            try context.save()
        }
        if timerChanged { alerts.schedule(changed.upcomingAlerts(now: .now)) }
    }

    /// Catches up with timers that ran out while nobody was looking.
    func tick() {
        update { $0.tick(now: .now) }
    }

    func progressed(by log: WorkoutLog) -> [ProgressedStep] {
        guard let record = try? all(DraftRecord.self).first, let runID = record.runID,
              let saved = library.first(where: { $0.id == record.importID }) else { return [] }
        return (try? engine.progressed(bundle: saved.json, logs: logData(forRun: runID), log: log.encoded())) ?? []
    }

    /// Turns the draft into a log. The draft is kept if the log is not valid.
    func finish(_ log: WorkoutLog) throws {
        guard let record = try all(DraftRecord.self).first else { return }
        let json = try checked(log, importID: record.importID)
        context.insert(LogRecord(id: log.id, json: json, startedAt: log.startDate, importID: record.importID, runID: record.runID, exerciseIDs: log.exercises.keys.sorted()))
        context.delete(record)
        try save()
        alerts.cancel()
        isPlaying = false
    }

    func discardDraft() throws {
        for record in try all(DraftRecord.self) { context.delete(record) }
        try save()
        alerts.cancel()
        isPlaying = false
    }

    private func checked(_ log: WorkoutLog, importID: UUID) throws -> Data {
        let json = try log.encoded()
        let source = library.first { $0.id == importID }
        let result = try engine.validate(String(decoding: json, as: UTF8.self), context: source.map { try ImportedDocument.validationContext(for: $0.json) })
        guard result.valid else {
            let details = result.errors.prefix(5).map { "\($0.path): \($0.message)" }.joined(separator: "\n")
            throw EngineError(message: "This workout could not be saved, and nothing was lost.\n\n\(details)")
        }
        return json
    }
}

// MARK: - History

extension Store {
    func replace(_ log: WorkoutLog) throws {
        guard let record = try all(LogRecord.self).first(where: { $0.id == log.id }) else { return }
        record.json = try checked(log, importID: record.importID)
        record.exerciseIDs = log.exercises.keys.sorted()
        try save()
    }

    func delete(_ log: WorkoutLog) throws {
        for record in try all(LogRecord.self) where record.id == log.id { context.delete(record) }
        try save()
    }

    func deleteEverything() throws {
        for record in try all(LogRecord.self) { context.delete(record) }
        for record in try all(DraftRecord.self) { context.delete(record) }
        for record in try all(PlanRunRecord.self) { context.delete(record) }
        for record in try all(ImportRecord.self) { context.delete(record) }
        documents = [:]
        try save()
        alerts.cancel()
        Exporting.removeTemporaryFiles()
    }
}
