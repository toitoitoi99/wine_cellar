import XCTest

final class LabelSearchFlowTests: XCTestCase {
    func testSwitchingWebsitesKeepsCorrectionsSeparateFromBottle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        app.buttons["International"].tap()
        let name = app.textFields["editor.name"]
        name.tap()
        name.typeText("Clos Blanc")
        app.buttons["Done"].tap()
        let search = app.buttons["search.review"]
        for _ in 0..<3 where !search.isHittable { app.swipeUp() }
        search.tap()
        let query = app.textFields["search.query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        XCTAssertEqual(query.value as? String, "Clos Blanc")
        let open = app.buttons["search.open"]
        XCTAssertEqual(open.label, "Search Vivino")
        app.buttons["Clear search"].tap()
        XCTAssertFalse(open.isEnabled)
        query.typeText("Clos")
        let picker = app.segmentedControls["search.destination"]
        picker.buttons["Vinmonopolet"].tap()
        XCTAssertEqual(open.label, "Search Vinmonopolet")
        XCTAssertEqual(query.value as? String, "Clos Blanc")
        picker.buttons["International"].tap()
        XCTAssertEqual(query.value as? String, "Clos")
        app.buttons["Close"].tap()
        XCTAssertEqual(name.value as? String, "Clos Blanc")
    }
}
