import Foundation

public struct Issue: Codable, Hashable, Sendable {
    public var path: String
    public var message: String
}

public struct ValidationResult: Codable, Hashable, Sendable {
    public var valid: Bool
    public var errors: [Issue]
    public var warnings: [Issue]
}

/// A step whose targets change next time because of a finished session.
public struct ProgressedStep: Codable, Hashable, Sendable {
    public var step: String
    public var exercise: String
    public var targets: StepTargets
}

/// The shared rules that decide what is valid and how a plan progresses.
/// A protocol so tests can stand in for the script.
public protocol RulesEngine {
    /// `context` is JSON holding `workouts` and `plans` to check links against.
    func validate(_ document: String, context: String?) throws -> ValidationResult
    func targets(bundle: Data, logs: [Data], startedOn: String, entry: String, week: Int) throws -> [String: StepTargets]
    func progressed(bundle: Data, logs: [Data], log: Data) throws -> [ProgressedStep]
}

public struct EngineError: LocalizedError {
    public var message: String
    public init(message: String) { self.message = message }
    public var errorDescription: String? { message }
}

#if canImport(JavaScriptCore)
import JavaScriptCore

/// Runs engine.js, built from the Open Workout repo, in JavaScriptCore.
public final class ScriptEngine: RulesEngine {
    private let context: JSContext
    private let exports: JSValue

    public init() throws {
        guard let context = JSContext(), let url = Bundle.module.url(forResource: "engine", withExtension: "js") else {
            throw EngineError(message: "The workout rules could not be loaded.")
        }
        context.evaluateScript(try String(contentsOf: url, encoding: .utf8), withSourceURL: url)
        if let exception = context.exception { throw EngineError(message: "The workout rules could not be loaded: \(exception)") }
        // A top-level `var` in the script becomes a property of the global object.
        guard let exports = context.objectForKeyedSubscript("OpenWorkout"), exports.isObject else {
            throw EngineError(message: "The workout rules could not be loaded.")
        }
        self.context = context
        self.exports = exports
    }

    public func validate(_ document: String, context: String?) throws -> ValidationResult {
        try call("validate", [document, context ?? "{}"])
    }

    public func targets(bundle: Data, logs: [Data], startedOn: String, entry: String, week: Int) throws -> [String: StepTargets] {
        var input = try Self.planInput(bundle: bundle, logs: logs)
        input["startedOn"] = startedOn
        input["scheduleEntry"] = entry
        input["week"] = week
        return try call("targets", [Self.text(input)])
    }

    public func progressed(bundle: Data, logs: [Data], log: Data) throws -> [ProgressedStep] {
        var input = try Self.planInput(bundle: bundle, logs: logs)
        input["log"] = try JSONSerialization.jsonObject(with: log)
        return try call("progressed", [Self.text(input)])
    }

    private static func planInput(bundle: Data, logs: [Data]) throws -> [String: Any] {
        guard let bundle = try JSONSerialization.jsonObject(with: bundle) as? [String: Any] else {
            throw EngineError(message: "The saved plan could not be read.")
        }
        return ["plan": bundle["plan"] ?? [:], "workouts": bundle["workouts"] ?? [], "logs": try logs.map { try JSONSerialization.jsonObject(with: $0) }]
    }

    private static func text(_ object: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private struct Response<Result: Decodable>: Decodable {
        var result: Result?
        var error: String?
    }

    private func call<Result: Decodable>(_ name: String, _ arguments: [String]) throws -> Result {
        context.exception = nil
        let output = exports.invokeMethod(name, withArguments: arguments)
        if let exception = context.exception { throw EngineError(message: "\(exception)") }
        guard let output, output.isString, let text = output.toString() else { throw EngineError(message: "The workout rules gave no answer.") }
        let response = try JSONDecoder().decode(Response<Result>.self, from: Data(text.utf8))
        guard let result = response.result else { throw EngineError(message: response.error ?? "The workout rules gave no answer.") }
        return result
    }
}
#endif
