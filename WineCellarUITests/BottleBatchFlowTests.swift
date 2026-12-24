import XCTest

final class BottleBatchFlowTests: XCTestCase {
    func testAddCaseRestockAndDrinkOne() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        app.buttons["editor.quantity.6"].tap()
        let field = app.textFields["editor.name"]
        field.tap()
        field.typeText("Rioja")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(app.staticTexts["6 bottles"].waitForExistence(timeout: 5))
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rioja")).firstMatch
        group.tap()
        app.buttons["inventory.addMore"].tap()
        XCTAssertEqual(field.value as? String, "Rioja")
        app.buttons["editor.quantity.12"].tap()
        app.buttons["editor.save"].tap()
        XCTAssertTrue(app.staticTexts["18 bottles"].waitForExistence(timeout: 5))
        let individual = app.buttons["inventory.bottle"].firstMatch
        if !individual.exists { group.tap() }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Grouped wine"
        shot.lifetime = .keepAlways
        add(shot)
        individual.tap()
        app.buttons["bottle.drink"].tap()
        app.buttons["tasting.save"].tap()
        XCTAssertTrue(app.staticTexts["17 bottles"].waitForExistence(timeout: 6))
        app.buttons["cellar.history"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rioja")).firstMatch.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["17 bottles"].waitForExistence(timeout: 5))
        XCTAssertTrue(group.exists)
    }
}
