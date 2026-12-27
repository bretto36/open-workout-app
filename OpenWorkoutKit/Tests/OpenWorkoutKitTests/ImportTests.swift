import Foundation
import Testing
@testable import OpenWorkoutKit

@Suite struct ImportTests {
    let checker = ImportChecker(engine: AcceptingEngine())

    func rejection(_ text: String) -> ImportRejection? {
        if case .failure(let rejection) = checker.check(Data(text.utf8)) { rejection } else { nil }
    }

    @Test func acceptsBundlesAndWorkouts() throws {
        #expect(try checker.check(fixture("bundles-hybrid-base-4wk")).get().document.title == "4-Week Hybrid Base")
        #expect(try checker.check(fixture("workouts-bike-climb")).get().document.workouts.count == 1)
    }

    @Test func readsAPastedCodeFence() throws {
        let json = String(decoding: try fixture("workouts-long-run"), as: UTF8.self)
        for text in ["```json\n\(json)\n```\n", "\u{FEFF}\(json)", "```\r\n\(json)```"] {
            let file = try checker.check(Data(text.utf8)).get()
            #expect(ImportChecker.fingerprint(file.json) == ImportChecker.fingerprint(Data(json.utf8)))
        }
    }

    @Test func explainsWhatElseAFileIs() throws {
        #expect(rejection(String(decoding: try fixture("plans-hybrid-base-4wk"), as: UTF8.self))?.message == "This plan is missing its workouts. Ask for a bundle.")
        #expect(rejection(String(decoding: try fixture("logs-conditioning-mix"), as: UTF8.self))?.message.contains("finished workout") == true)
        #expect(rejection(#"{"format":"open-exercise-catalogue"}"#)?.message.contains("list of exercises") == true)
        for text in ["", "hello", "[1]", "{"] { #expect(rejection(text)?.message.contains("needs to be JSON") == true) }
        #expect(rejection(String(repeating: " ", count: ImportChecker.maximumBytes + 1))?.message.contains("too big") == true)
    }

    @Test func asksForAnUpdateForNewerFormats() {
        for version in ["0.2.0", "0.1.1", "1.0.0", "0.10.0"] {
            #expect(rejection(#"{"format":"open-training-bundle","formatVersion":"\#(version)"}"#)?.message == "Update the app to use this plan.")
        }
        #expect(!ImportChecker.isNewer("0.1.0"))
        #expect(!ImportChecker.isNewer("0.0.9"))
    }

    @Test func errorsCanBePastedBackIntoChat() {
        let issues = (1...60).map { OpenWorkoutKit.Issue(path: "/blocks/\($0)", message: "is wrong") }
        let rejection = ImportChecker(engine: AcceptingEngine(result: .init(valid: false, errors: issues, warnings: []))).check(Data(#"{"format":"open-workout"}"#.utf8))
        guard case .failure(let failure) = rejection else { Testing.Issue.record("expected a rejection"); return }
        #expect(failure.message.contains("60 problems"))
        #expect(failure.detailsForAI?.contains("- /blocks/50: is wrong\n- and 10 more") == true)
    }

    @Test(arguments: [
        #"{"type":"rounds","count":1000000000}"#,
        #"{"type":"emom","count":2,"intervalSeconds":9000000000000000000}"#,
        #"{"type":"rounds","count":2,"restBetweenRoundsSeconds":9000000000000000000}"#,
    ])
    func refusesHostileSizes(structure: String) {
        let text = #"{"format":"open-workout","id":"x","version":1,"title":"X","exercises":{"a":{"name":"A","category":"cardio","equipment":[]}},"blocks":[{"role":"main","structure":\#(structure),"steps":[{"id":"s","type":"work","exercise":"a","volume":{"type":"reps","value":1}}]}]}"#
        #expect(rejection(text) != nil)
    }

    @Test func fingerprintIgnoresLayoutOnly() {
        let print = { ImportChecker.fingerprint(Data(($0 as String).utf8)) }
        #expect(print(#"{"a":1,"b":[1,2]}"#) == print(#"{ "b": [1, 2], "a": 1 }"#))
        #expect(print(#"{"a":1}"#) != print(#"{"a":2}"#))
    }
}
