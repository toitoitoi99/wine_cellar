import XCTest

final class CellarFlowTests: XCTestCase {
    func testGiftRecordsGiverAndReceivedDate() {
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.firstBottle"].tap()
        let name = app.textFields["editor.name"]
        name.tap()
        name.typeText("Barolo")
        app.buttons["Done"].tap()
        let acquisition = app.buttons["editor.acquisition"]
        for _ in 0..<3 where !acquisition.isHittable { app.swipeUp() }
        acquisition.tap()
        app.buttons["Gift"].tap()
        let giver = app.textFields["editor.giver"]
        for _ in 0..<3 where !giver.isHittable { app.swipeUp() }
        giver.tap()
        giver.typeText("Camille")
        app.buttons["editor.save"].tap()
        app.buttons["Barolo"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Camille")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Received")).firstMatch.exists)
    }

    func testSaveReopenAndCancelEdit() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        let name = "La Terrasse"
        app.buttons["cellar.add"].tap()
        let nameField = app.textFields["editor.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        let entry = XCTAttachment(screenshot: app.screenshot())
        entry.name = "Bottle entry"
        entry.lifetime = .keepAlways
        add(entry)
        #if targetEnvironment(simulator)
        app.buttons["Take label photo"].tap()
        XCTAssertTrue(app.staticTexts["No camera is available. Choose an existing label photo instead."].waitForExistence(timeout: 5))
        #endif
        if !nameField.isHittable { app.swipeUp() }
        nameField.tap()
        nameField.typeText(name)
        app.buttons["editor.save"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Purchase")).firstMatch.exists)
        app.buttons["bottle.edit"].tap()
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        if !nameField.isHittable { app.swipeUp() }
        nameField.tap()
        nameField.typeText(" unsaved")
        app.buttons["editor.cancel"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[name + " unsaved"].exists)
    }
}
