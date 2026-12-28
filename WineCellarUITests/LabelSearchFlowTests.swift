import XCTest

final class LabelSearchFlowTests: XCTestCase {
    private func openSearch(name: String, vintage: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        app.buttons["International"].tap()
        func fill(_ key: String, _ value: String) {
            let field = app.textFields["editor.\(key)"]
            if !field.isHittable { app.swipeUp() }
            field.tap()
            field.typeText(value)
            app.buttons["Done"].tap()
        }
        fill("name", name)
        if let vintage { fill("vintage", vintage) }
        let search = app.buttons["search.review"]
        for _ in 0..<3 where !search.isHittable { app.swipeUp() }
        search.tap()
        XCTAssertTrue(app.textFields["search.query"].waitForExistence(timeout: 5))
        return app
    }

    func testSwitchingSearchKeepsCorrectionsSeparateAndOnlineSearchRequiresConsent() {
        let app = openSearch(name: "Clos Blanc")
        let query = app.textFields["search.query"]
        XCTAssertEqual(query.value as? String, "Clos Blanc")
        let online = app.buttons["search.elid"]
        XCTAssertTrue(online.waitForExistence(timeout: 5))
        online.tap()
        XCTAssertTrue(app.alerts.buttons["Send search"].waitForExistence(timeout: 3))
        app.alerts.buttons["Cancel"].tap()
        app.buttons["Clear search"].tap()
        XCTAssertTrue(online.waitForNonExistence(timeout: 3))
        query.typeText("Clos")
        let picker = app.segmentedControls["search.destination"]
        picker.buttons["Vinmonopolet"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["search.open"].label, "Search Vinmonopolet")
        XCTAssertEqual(query.value as? String, "Clos Blanc")
        picker.buttons["International"].tap()
        XCTAssertEqual(query.value as? String, "Clos")
        app.buttons["Close"].tap()
        XCTAssertEqual(app.textFields["editor.name"].value as? String, "Clos Blanc")
    }

    func testOfflineMatchKeepsVintageAndSavesProducerAndRegion() {
        let app = openSearch(name: "Campo Viejo Reserva", vintage: "2015")
        let match = app.buttons["search.match.1399662"]
        XCTAssertTrue(match.waitForExistence(timeout: 6))
        match.tap()
        let apply = app.buttons["search.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        if !apply.isHittable { app.swipeUp() }
        apply.tap()
        XCTAssertTrue(app.buttons["editor.save"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        app.buttons["editor.save"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Campo Viejo' AND label CONTAINS '2015' ")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["bottle.edit"].tap()
        XCTAssertTrue(app.textFields["editor.producer"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["editor.producer"].value as? String, "Campo Viejo")
        XCTAssertEqual(app.textFields["editor.vintage"].value as? String, "2015")
        XCTAssertTrue((app.textFields["editor.region"].value as? String)?.contains("Rioja") == true)
    }
}
