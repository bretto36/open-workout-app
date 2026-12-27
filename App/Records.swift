import Foundation
import SwiftData

// Each record keeps its document as JSON. The other fields are only what is needed to find it.

@Model final class ImportRecord {
    @Attribute(.unique) var id: UUID
    /// Exactly what was imported, so it can be shared unchanged.
    var json: Data
    var title: String
    var documentID: String
    var version: Int
    var importedAt: Date
    var isArchived = false

    init(json: Data, title: String, documentID: String, version: Int) {
        id = UUID()
        self.json = json
        self.title = title
        self.documentID = documentID
        self.version = version
        importedAt = .now
    }
}

@Model final class PlanRunRecord {
    @Attribute(.unique) var id: UUID
    var importID: UUID
    /// A calendar day, such as 2026-12-14.
    var startedOn: String
    var isActive = true
    var skipped: [String] = []

    init(importID: UUID, startedOn: String) {
        id = UUID()
        self.importID = importID
        self.startedOn = startedOn
    }
}

@Model final class DraftRecord {
    @Attribute(.unique) var id: String
    var json: Data
    var importID: UUID
    var runID: UUID?

    init(id: String, json: Data, importID: UUID, runID: UUID?) {
        self.id = id
        self.json = json
        self.importID = importID
        self.runID = runID
    }
}

@Model final class LogRecord {
    @Attribute(.unique) var id: String
    var json: Data
    var startedAt: Date
    var importID: UUID
    var runID: UUID?
    var exerciseIDs: [String]

    init(id: String, json: Data, startedAt: Date, importID: UUID, runID: UUID?, exerciseIDs: [String]) {
        self.id = id
        self.json = json
        self.startedAt = startedAt
        self.importID = importID
        self.runID = runID
        self.exerciseIDs = exerciseIDs
    }
}
