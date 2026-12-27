import XCTest

extension XCTestCase {
    /// Starts with no saved data and one of the format's examples ready to import.
    @MainActor
    func launch(importing example: String) throws -> XCUIApplication {
        // The simulator can read files on the Mac that runs it.
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "OpenWorkoutKit/Tests/OpenWorkoutKitTests/Fixtures/\(example).json")
        let app = XCUIApplication()
        addUIInterruptionMonitor(withDescription: "Notifications") { alert in
            alert.buttons["Allow"].tap()
            return true
        }
        app.launchArguments = ["--reset", "-weightUnit", "kg"]
        app.launchEnvironment["IMPORT_TEXT"] = try String(contentsOf: file, encoding: .utf8)
        app.launch()
        return app
    }

    @MainActor
    func done(_ app: XCUIApplication, _ exercise: String) {
        XCTAssertTrue(app.staticTexts[exercise].waitForExistence(timeout: 5), "expected \(exercise)")
        app.buttons["Done"].tap()
    }

    @MainActor
    func scroll(_ app: XCUIApplication, to element: XCUIElement) {
        for _ in 1...6 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    @MainActor
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
