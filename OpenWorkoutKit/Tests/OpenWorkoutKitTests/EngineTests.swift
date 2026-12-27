#if canImport(JavaScriptCore)
import Foundation
import Testing
@testable import OpenWorkoutKit

/// These need JavaScriptCore, so they run on a Mac or iPhone but not on Linux.
@Suite struct EngineTests {
    let engine: ScriptEngine
    init() throws { engine = try ScriptEngine() }

    struct Parity: Decodable {
        struct Case: Decodable {
            var name: String
            var text: String
            var withContext: Bool?
            var expected: ValidationResult
        }
        var context: String
        var cases: [Case]
    }

    @Test func givesTheSameAnswersAsNode() throws {
        let parity = try JSONDecoder().decode(Parity.self, from: fixture("parity"))
        #expect(parity.cases.count > 80)
        for test in parity.cases {
            #expect(try engine.validate(test.text, context: test.withContext == true ? parity.context : nil) == test.expected, "\(test.name)")
        }
    }

    @Test func rejectsTextThatIsNotJSON() throws {
        #expect(try engine.validate("{", context: nil).valid == false)
        #expect(try engine.validate(String(repeating: "[", count: 1_000_000), context: nil).valid == false)
    }

    @Test func aPlayedStrengthSessionProgressesNextWeek() throws {
        let json = try fixture("bundles-hybrid-base-4wk")
        let bundle = try bundleFixture()
        let object = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        let context = String(decoding: try JSONSerialization.data(withJSONObject: ["workouts": object["workouts"]!, "plans": [object["plan"]!]]), as: UTF8.self)

        func play(week: Int, reps: Int, logs: [Data]) throws -> (SessionDraft, Data) {
            let targets = try engine.targets(bundle: json, logs: logs, startedOn: "2026-12-14", entry: "strength-base", week: week)
            var draft = SessionDraft(workout: bundle.workouts[0], plan: .init(id: bundle.plan.id, version: 1, startedOn: "2026-12-14", scheduleEntry: "strength-base", week: week),
                                     targets: targets, now: start.addingTimeInterval(Double(week) * 604_800))
            while let item = draft.current {
                let step = draft.step(of: item)!
                let load = draft.suggestedLoad(for: step, lastUsed: kg(60))
                draft.complete(SetResult(reps: step.id == "squat-work" ? reps : 8, load: load, rir: 2), now: draft.startedAt)
            }
            let log = try draft.log(endedAt: draft.startedAt.addingTimeInterval(2400), completed: true, rpe: 7, notes: "Felt good").encoded()
            #expect(try engine.validate(String(decoding: log, as: UTF8.self), context: context) == .init(valid: true, errors: [], warnings: []))
            return (draft, log)
        }

        let (first, week1) = try play(week: 1, reps: 8, logs: [])
        #expect(first.targets.isEmpty)
        let progressed = try engine.progressed(bundle: json, logs: [], log: week1)
        #expect(progressed.map(\.exercise) == ["back-squat"])
        #expect(Describe.change(try #require(progressed.first).targets, unit: .kg) == "62.5 kg")

        let (second, week2) = try play(week: 2, reps: 7, logs: [week1])
        #expect(second.sets.first { $0.step == "squat-work" }?.load == kg(62.5))
        #expect(try engine.targets(bundle: json, logs: [week1, week2], startedOn: "2026-12-14", entry: "strength-base", week: 3).isEmpty)
        #expect(try engine.targets(bundle: json, logs: [week1, week2], startedOn: "2027-01-01", entry: "strength-base", week: 2).isEmpty)
    }

    @Test(arguments: ["bike-climb", "conditioning-mix", "intervals-a", "long-run"])
    func everyOtherExampleMakesAValidLog(name: String) throws {
        let json = try fixture("workouts-\(name)")
        var draft = SessionDraft(workout: try workoutFixture(name), now: start)
        var now = start
        while let item = draft.current {
            now.addTimeInterval(1000)
            let block = draft.block(of: item)
            switch (item.kind, block.structure.type) {
            case (.rest, _): draft.finishRestStep(now: now)
            case (.block, .emom): draft.finishEMOM(Dictionary(uniqueKeysWithValues: block.steps.map { ($0.id, (10, SetResult(reps: 12, load: kg(16)))) }), now: now)
            case (.block, _): draft.finishBlock(rounds: 5, extraReps: 3, durationSeconds: 600, now: now)
            case (.work, _): draft.complete(SetResult(durationSeconds: 600, distanceMetres: 2000), now: now)
            }
        }
        let log = try draft.log(endedAt: now, completed: true).encoded()
        let context = #"{"workouts":[\#(String(decoding: json, as: UTF8.self))]}"#
        #expect(try engine.validate(String(decoding: log, as: UTF8.self), context: context) == .init(valid: true, errors: [], warnings: []))
    }

    @Test func realRejectionsComeFromTheValidator() throws {
        var object = try JSONSerialization.jsonObject(with: fixture("workouts-long-run")) as! [String: Any]
        object["surprise"] = true
        guard case .failure(let rejection) = ImportChecker(engine: engine).check(try JSONSerialization.data(withJSONObject: object)) else {
            Testing.Issue.record("expected a rejection")
            return
        }
        #expect(rejection.detailsForAI?.contains(#"- /: unknown property "surprise""#) == true)
    }
}
#endif
