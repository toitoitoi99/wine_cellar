import XCTest

final class DrinkingHistoryTests: XCTestCase {
    private let app = XCUIApplication()
    private let bottleName = "Brunello"

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        let field = app.textFields["editor.name"]
        field.tap()
        field.typeText(bottleName)
        app.buttons["editor.save"].tap()
        app.buttons[bottleName].tap()
    }

    private var historyRow: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", bottleName)).firstMatch
    }

    private func openHistory() {
        XCTAssertTrue(app.buttons["cellar.firstBottle"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons[bottleName].exists)
        app.buttons["cellar.history"].tap()
    }

    private func requestDeletion() {
        let delete = app.buttons["bottle.delete"]
        if !delete.isHittable { app.swipeUp() }
        delete.tap()
    }

    func testRecordedTastingSurvivesRelaunchAndCanBeUndone() {
        app.buttons["bottle.drink"].tap()
        app.buttons["tasting.rating"].tap()
        app.buttons["4 out of 5"].tap()
        let companions = app.textFields["tasting.companions"]
        companions.tap()
        companions.typeText("Camille")
        let notes = app.descendants(matching: .any)["tasting.notes"].firstMatch
        notes.tap()
        notes.typeText("Cherry and plum")
        app.buttons["tasting.save"].tap()
        XCTAssertTrue(app.buttons["cellar.firstBottle"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        openHistory()
        XCTAssertTrue(historyRow.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Drinking history"
        shot.lifetime = .keepAlways
        add(shot)
        historyRow.tap()
        for text in ["Camille", "Cherry and plum", "4/5", "Date drunk"] {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists, text)
        }
        app.buttons["bottle.editTasting"].tap()
        app.buttons["tasting.rating"].tap()
        app.buttons["5 out of 5"].tap()
        app.buttons["tasting.save"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "5/5")).firstMatch.waitForExistence(timeout: 4))
        app.buttons["bottle.restore"].tap()
        app.alerts.buttons["Return to cellar"].tap()
        XCTAssertTrue(app.staticTexts["No tastings yet"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons[bottleName].tap()
        XCTAssertTrue(app.buttons["bottle.drink"].exists)
        XCTAssertFalse(app.staticTexts["Cherry and plum"].exists)
        requestDeletion()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["bottle.drink"].exists)
        requestDeletion()
        app.alerts.buttons["Delete permanently"].tap()
        openHistory()
        XCTAssertTrue(app.staticTexts["No tastings yet"].exists)
    }

    func testDateOnlyTastingCanBeDeletedFromHistory() {
        app.buttons["bottle.drink"].tap()
        app.buttons["tasting.save"].tap()
        openHistory()
        historyRow.tap()
        requestDeletion()
        app.alerts.buttons["Delete permanently"].tap()
        XCTAssertTrue(app.staticTexts["No tastings yet"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        openHistory()
        XCTAssertTrue(app.staticTexts["No tastings yet"].exists)
    }
}
