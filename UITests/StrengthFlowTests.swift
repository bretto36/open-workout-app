import XCTest

/// Stages 2 to 4 of the plan: import a bundle, do strength-a, close the app halfway, resume, finish, and see week 2's target.
final class StrengthFlowTests: XCTestCase {
    @MainActor
    func testImportTrainResumeAndProgress() throws {
        continueAfterFailure = false
        // The simulator can read files on the Mac that runs it.
        let example = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "OpenWorkoutKit/Tests/OpenWorkoutKitTests/Fixtures/bundles-hybrid-base-4wk.json")

        let app = XCUIApplication()
        addUIInterruptionMonitor(withDescription: "Notifications") { alert in
            alert.buttons["Allow"].tap()
            return true
        }
        app.launchArguments = ["--reset", "-weightUnit", "kg"]
        app.launchEnvironment["IMPORT_TEXT"] = try String(contentsOf: example, encoding: .utf8)
        app.launch()

        // Import
        XCTAssertTrue(app.staticTexts["4-Week Hybrid Base"].waitForExistence(timeout: 20))
        capture("1 Import")
        scroll(app, to: app.buttons["Save"])
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Day 1"].waitForExistence(timeout: 5))
        app.navigationBars["Start plan"].buttons["Start"].tap()

        // Today
        XCTAssertTrue(app.staticTexts["Strength A"].waitForExistence(timeout: 5))
        capture("2 Today")
        app.buttons["Start"].tap()

        // Two warm-up sets, then one working set
        for _ in 1...2 { done(app, "Goblet Squat") }
        XCTAssertTrue(app.staticTexts["Barbell Back Squat"].waitForExistence(timeout: 5))
        let weight = app.textFields["Weight"]
        XCTAssertEqual(weight.value as? String, "–", "the app never guesses a weight")
        weight.tap()
        weight.typeText("60")
        capture("3 Player")
        app.buttons["Hide keyboard"].tap()
        done(app, "Barbell Back Squat")
        XCTAssertTrue(app.staticTexts["Set 2 of 3"].waitForExistence(timeout: 5))

        // Close the app halfway and carry on
        app.terminate()
        app.launchArguments = ["-weightUnit", "kg"]
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 20))
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Set 2 of 3"].waitForExistence(timeout: 5))
        XCTAssertEqual(weight.value as? String, "60")
        for _ in 1...2 { done(app, "Barbell Back Squat") }

        for _ in 1...3 {
            done(app, "Dumbbell Bench Press")
            done(app, "One-Arm Dumbbell Row")
        }

        // Finish
        XCTAssertTrue(app.buttons["Save workout"].waitForExistence(timeout: 5))
        capture("4 Finish")
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(texts.contains { $0.contains("62.5 kg") }, "every set reached 8 reps, so the squat goes up; saw \(texts)")
        app.buttons["Save workout"].tap()

        // The next session is up, and week 2 asks for more
        XCTAssertTrue(app.staticTexts["4 x 4 min Intervals"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Plan"].tap()
        capture("5 Plan")
        let secondWeek = app.staticTexts.matching(identifier: "Strength A").element(boundBy: 1)
        let row = secondWeek.exists ? secondWeek : app.buttons.matching(NSPredicate(format: "label CONTAINS 'Strength A'")).element(boundBy: 1)
        scroll(app, to: row)
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '62.5 kg'")).firstMatch.waitForExistence(timeout: 5))
        capture("6 Week 2")
    }

    @MainActor
    private func done(_ app: XCUIApplication, _ exercise: String) {
        XCTAssertTrue(app.staticTexts[exercise].waitForExistence(timeout: 5), "expected \(exercise)")
        app.buttons["Done"].tap()
    }

    @MainActor
    private func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 1...6 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
