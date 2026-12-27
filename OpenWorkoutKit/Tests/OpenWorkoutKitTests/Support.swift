import Foundation
import Testing
@testable import OpenWorkoutKit

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "json"))
    return try Data(contentsOf: url)
}

func bundleFixture() throws -> PlanBundle { try JSONDecoder().decode(PlanBundle.self, from: fixture("bundles-hybrid-base-4wk")) }
func workoutFixture(_ name: String) throws -> Workout { try JSONDecoder().decode(Workout.self, from: fixture("workouts-\(name)")) }

/// A workout from a few lines of JSON, for shapes the examples do not cover.
func workout(blocks: String) throws -> Workout {
    let json = """
    {"format":"open-workout","formatVersion":"0.1.0","id":"test","version":1,"title":"Test","exercises":{
      "plank":{"name":"Plank","category":"strength","equipment":[]},
      "run":{"name":"Run","category":"cardio","equipment":[]},
      "deadlift":{"name":"Deadlift","category":"strength","equipment":["barbell"]}
    },"blocks":\(blocks)}
    """
    return try JSONDecoder().decode(Workout.self, from: Data(json.utf8))
}

let start = Date(timeIntervalSince1970: 1_797_000_000)
func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
func kg(_ value: Double) -> Load { Load(value: value, unit: .kg) }

/// Accepts everything, for tests of what happens around the validator.
struct AcceptingEngine: RulesEngine {
    var result = ValidationResult(valid: true, errors: [], warnings: [])
    func validate(_ document: String, context: String?) throws -> ValidationResult { result }
    func targets(bundle: Data, logs: [Data], startedOn: String, entry: String, week: Int) throws -> [String: StepTargets] { [:] }
    func progressed(bundle: Data, logs: [Data], log: Data) throws -> [ProgressedStep] { [] }
}
