import Foundation

public enum ImportedDocument: Hashable, Sendable {
    case bundle(PlanBundle)
    case workout(Workout)

    public var title: String {
        switch self {
        case .bundle(let bundle): bundle.plan.title
        case .workout(let workout): workout.title
        }
    }

    public var reference: DocumentReference {
        switch self {
        case .bundle(let bundle): DocumentReference(id: bundle.plan.id, version: bundle.plan.version)
        case .workout(let workout): DocumentReference(id: workout.id, version: workout.version)
        }
    }

    public var workouts: [Workout] {
        switch self {
        case .bundle(let bundle): bundle.workouts
        case .workout(let workout): [workout]
        }
    }

    /// What a log is checked against: the workouts and plan in the file it came from.
    public static func validationContext(for json: Data) throws -> String {
        guard let object = try JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw EngineError(message: "The saved plan could not be read.") }
        var context: [String: Any] = ["workouts": object["workouts"] ?? [object]]
        if let plan = object["plan"] { context["plans"] = [plan] }
        return String(decoding: try JSONSerialization.data(withJSONObject: context), as: UTF8.self)
    }

    /// Reads a document that was already checked when it was imported.
    public init(json: Data) throws {
        struct Header: Decodable { var format: String }
        let decoder = JSONDecoder()
        if try decoder.decode(Header.self, from: json).format == "open-training-bundle" {
            self = .bundle(try decoder.decode(PlanBundle.self, from: json))
        } else {
            self = .workout(try decoder.decode(Workout.self, from: json))
        }
    }
}

public struct CheckedFile: Sendable {
    public var json: Data
    public var document: ImportedDocument
    public var warnings: [Issue]
}

public struct ImportRejection: Error, Hashable, Sendable {
    public var message: String
    /// Text to paste back into the chat that wrote the file. Nil when there is nothing for it to fix.
    public var detailsForAI: String?

    public init(message: String, detailsForAI: String? = nil) {
        self.message = message
        self.detailsForAI = detailsForAI
    }
}

public struct ImportChecker {
    public static let maximumBytes = 5 * 1024 * 1024
    static let supportedVersion = [0, 1, 0]
    // Far beyond any real session. Stops a hostile file from asking for billions of sets.
    static let maximumSets = 1000.0
    static let maximumSeconds = 24 * 60 * 60

    let engine: any RulesEngine

    public init(engine: any RulesEngine) {
        self.engine = engine
    }

    public func check(_ data: Data) -> Result<CheckedFile, ImportRejection> {
        do {
            return .success(try checked(data))
        } catch let rejection as ImportRejection {
            return .failure(rejection)
        } catch {
            return .failure(ImportRejection(message: "This file could not be read. \(error.localizedDescription)"))
        }
    }

    private func checked(_ data: Data) throws -> CheckedFile {
        guard data.count <= Self.maximumBytes else { throw ImportRejection(message: "This file is too big. Plans can be up to 5 MB.") }

        let notJSON = ImportRejection(
            message: "This is not a plan file. It needs to be JSON.",
            detailsForAI: "The plan you gave me is not valid JSON. Please send the complete Open Workout bundle again as one JSON file, with nothing before or after it."
        )
        guard let decoded = String(data: data, encoding: .utf8) else { throw notJSON }
        let text = Self.trimmed(decoded)
        let json = Data(text.utf8)
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw notJSON }

        let versions = [object["formatVersion"], (object["plan"] as? [String: Any])?["formatVersion"]].compactMap { $0 as? String }
        if versions.contains(where: Self.isNewer) { throw ImportRejection(message: "Update the app to use this plan.") }

        switch object["format"] as? String {
        case "open-training-plan":
            throw ImportRejection(
                message: "This plan is missing its workouts. Ask for a bundle.",
                detailsForAI: "This plan is missing its workouts. Please send it again as an Open Workout bundle (format \"open-training-bundle\") that holds the plan and every workout it uses."
            )
        case "open-workout-log": throw ImportRejection(message: "This is a record of a finished workout, not a plan.")
        case "open-exercise-catalogue": throw ImportRejection(message: "This is a list of exercises, not a plan.")
        default: break
        }

        let result = try engine.validate(text, context: nil)
        guard result.valid else { throw Self.rejection(for: result.errors) }

        let document = try ImportedDocument(json: json)
        guard Self.largestSession(in: document) <= Self.maximumSets else {
            throw ImportRejection(message: "A workout in this file has too many sets to follow.",
                                  detailsForAI: "A workout in this plan has more than \(Int(Self.maximumSets)) sets. Please check the round, interval and set counts, and send the whole file again.")
        }
        guard Self.longestTime(in: document) <= Self.maximumSeconds else {
            throw ImportRejection(message: "A timer in this file is longer than a day.",
                                  detailsForAI: "A rest, interval, time limit or timed step in this plan is longer than 24 hours. Times are in seconds. Please check them and send the whole file again.")
        }
        return CheckedFile(json: json, document: document, warnings: result.warnings)
    }

    static func rejection(for errors: [Issue]) -> ImportRejection {
        let count = errors.count == 1 ? "1 problem" : "\(errors.count) problems"
        // A file with one mistake can produce thousands of errors, and a chat needs only enough to fix it.
        let lines = errors.prefix(50).map { "- \($0.path): \($0.message)" }
        let more = errors.count > 50 ? ["- and \(errors.count - 50) more"] : []
        return ImportRejection(
            message: "This file has \(count), so nothing was saved. Ask your AI to fix it, then import the new file.",
            detailsForAI: (["The Open Workout file you gave me has \(count). Please fix every one and send the whole file again as JSON.", ""] + lines + more).joined(separator: "\n")
        )
    }

    /// Chats often wrap JSON in a code fence, which comes along when the person copies the message.
    static func trimmed(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        if text.hasPrefix("```"), text.hasSuffix("```"), let firstLine = text.firstIndex(where: \.isNewline) {
            text = String(text[firstLine...].dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    static func isNewer(_ version: String) -> Bool {
        let parts = version.split(separator: ".").map { Int($0) ?? 0 }
        return supportedVersion.lexicographicallyPrecedes(parts)
    }

    static func largestSession(in document: ImportedDocument) -> Double {
        func size(_ workout: Workout, _ adjustments: [Plan.Entry.Adjustment] = []) -> Double {
            workout.blocks.reduce(0) { total, block in
                let sets = block.steps.reduce(0.0) { sum, step in
                    let adjusted = adjustments.last { $0.step == step.id && $0.set.sets != nil }?.set.sets
                    return sum + Double(adjusted ?? step.sets ?? 1)
                }
                return total + sets * Double(block.structure.count ?? 1)
            }
        }
        var sizes = document.workouts.map { size($0) }
        if case .bundle(let bundle) = document {
            sizes += bundle.plan.schedule.compactMap { entry in bundle.workout(for: entry).map { size($0, entry.adjustments ?? []) } }
        }
        return sizes.max() ?? 0
    }

    static func longestTime(in document: ImportedDocument) -> Int {
        func seconds(_ volume: Volume?) -> Int? {
            guard let volume, volume.type == .duration, let goal = volume.goal else { return nil }
            return Int(min(goal.rounded(.up), 1e9))
        }
        var times: [Int?] = []
        for block in document.workouts.flatMap(\.blocks) {
            let structure = block.structure
            times += [structure.restBetweenRoundsSeconds, structure.durationSeconds, structure.intervalSeconds, structure.timeCapSeconds]
            for step in block.steps { times += [step.restSeconds, seconds(step.volume)] }
        }
        if case .bundle(let bundle) = document {
            for adjustment in bundle.plan.schedule.flatMap({ $0.adjustments ?? [] }) { times += [adjustment.set.restSeconds, seconds(adjustment.set.volume)] }
        }
        return times.compactMap { $0 }.max() ?? 0
    }

    /// The same for any two files with the same contents, whatever their spacing or key order.
    public static func fingerprint(_ json: Data) -> Data {
        guard let object = try? JSONSerialization.jsonObject(with: json),
              let sorted = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return json }
        return sorted
    }
}
