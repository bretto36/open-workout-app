import XCTest

/// Stage 5 of the plan: timed blocks and intervals, then the finished workout in History.
final class TimedFlowTests: XCTestCase {
    @MainActor
    func testEMOMRestAndAMRAP() throws {
        continueAfterFailure = false
        let app = try launch(importing: "workouts-conditioning-mix")
        startSavedWorkout(app, "EMOM and AMRAP Conditioning")

        // EMOM: one entry covers every interval done
        tap(app, "Start")
        XCTAssertTrue(app.staticTexts["Interval 1 of 10"].waitForExistence(timeout: 5))
        capture("7 EMOM")
        tap(app, "Stop early")
        tap(app, "Back to the clock")
        tap(app, "Stop early")
        XCTAssertEqual(app.textFields["Weight"].value as? String, "16", "the plan asks for 16 kg")
        capture("8 EMOM score")
        tap(app, "Save")

        // The rest step starts by itself
        tap(app, "Skip rest")

        // AMRAP
        tap(app, "Start")
        tap(app, "Count round")
        tap(app, "Count round")
        capture("9 AMRAP")
        tap(app, "Stop early")
        XCTAssertTrue(app.staticTexts["Full rounds: 2"].waitForExistence(timeout: 5))
        tap(app, "Save")
        tap(app, "Save workout")

        app.tabBars.buttons["History"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'EMOM and AMRAP Conditioning'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '2 rounds'")).firstMatch.waitForExistence(timeout: 5))
        capture("A History")
    }

    @MainActor
    func testIntervalsFollowOn() throws {
        continueAfterFailure = false
        let app = try launch(importing: "workouts-intervals-a")
        startSavedWorkout(app, "4 x 4 min Intervals")
        tap(app, "Start")
        XCTAssertTrue(app.buttons["Stop and save"].waitForExistence(timeout: 5))
        tap(app, "Stop and save")
        // The first hard run starts without another tap.
        XCTAssertTrue(app.staticTexts["Round 1 of 4"].waitForExistence(timeout: 5))
        capture("B Interval")
        tap(app, "Stop and save")
        tap(app, "Skip rest")
        XCTAssertTrue(app.staticTexts["Round 2 of 4"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stop and save"].exists)
    }

    @MainActor
    private func startSavedWorkout(_ app: XCUIApplication, _ title: String) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 20))
        scroll(app, to: app.buttons["Save"])
        app.buttons["Save"].tap()
        app.tabBars.buttons["Plan"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        tap(app, "Start")
    }

    @MainActor
    private func tap(_ app: XCUIApplication, _ button: String, line: UInt = #line) {
        // The player slides over a screen with its own Start button, so wait for one that can be tapped.
        let element = app.buttons.matching(identifier: button).allElementsBoundByIndex.last { $0.isHittable } ?? app.buttons[button]
        XCTAssertTrue(element.waitForExistence(timeout: 5), "expected \(button); saw \(app.buttons.allElementsBoundByIndex.map(\.label))", line: line)
        element.tap()
    }
}
