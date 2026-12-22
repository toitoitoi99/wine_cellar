import XCTest

final class CellarBrowseTests: XCTestCase {
    func testSearchFilterAndResetRevealTheSameBottle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        let name = app.textFields["editor.name"]
        name.tap()
        name.typeText("Chianti")
        app.buttons["editor.save"].tap()
        let row = app.buttons["Chianti"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("rioja")
        let reset = app.buttons["cellar.reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        reset.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.buttons["cellar.filters"].tap()
        app.buttons["Gift"].tap()
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        reset.tap()
        app.buttons["cellar.filters"].tap()
        app.buttons["Ready to drink"].tap()
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()
        row.tap()
        XCTAssertTrue(app.buttons["bottle.edit"].exists)
    }
}
