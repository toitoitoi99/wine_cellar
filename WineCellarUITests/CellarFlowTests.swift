import XCTest

final class CellarFlowTests: XCTestCase {
    #if !targetEnvironment(simulator)
    func testLabelCameraCanReopenAfterCancelling() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)"]
        app.launch()
        app.buttons["cellar.add"].tap()
        let takePhoto = app.buttons["Take label photo"]
        let shutter = app.buttons.matching(NSPredicate(
            format: "identifier == 'PhotoCapture' OR label == 'Take Picture' OR label == 'Take Photo'"
        )).firstMatch
        let cancelCamera = app.buttons.matching(NSPredicate(
            format: "label IN {'Dismiss', 'Cancel'} AND identifier != 'editor.cancel'"
        )).firstMatch
        continueAfterFailure = false
        for _ in 0..<2 {
            XCTAssertTrue(takePhoto.wait(for: \.isHittable, toEqual: true, timeout: 5))
            takePhoto.tap()
            XCTAssertTrue(shutter.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(cancelCamera.wait(for: \.isHittable, toEqual: true, timeout: 5))
            cancelCamera.tap()
            XCTAssertTrue(shutter.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons["editor.save"].isEnabled)
        }
        app.buttons["label.barcode"].tap()
        let scanner = app.navigationBars["Scan barcode"]
        XCTAssertTrue(scanner.waitForExistence(timeout: 8))
        scanner.buttons["Cancel"].tap()
        XCTAssertTrue(scanner.waitForNonExistence(timeout: 5))
        XCTAssertTrue(takePhoto.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }
    #endif

    func testBarcodeSharingCanBeSkippedWithoutChangingBottle() {
        let app = XCUIApplication()
        app.launchEnvironment["CELLAR_TEST_STORE"] = UUID().uuidString
        app.launch()
        app.buttons["cellar.add"].tap()
        let name = app.textFields["editor.name"]
        name.tap()
        name.typeText("Barolo")
        app.buttons["Done"].tap()
        let manual = app.buttons["barcode.manual"]
        if !manual.isHittable { app.swipeUp() }
        manual.tap()
        let field = app.textFields["barcode.number"]
        field.tap()
        field.typeText("841030210769")
        let send = app.buttons["barcode.search"]
        XCTAssertFalse(send.isEnabled)
        field.typeText("7")
        XCTAssertTrue(send.isEnabled)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "IP address")).firstMatch.exists)
        let consent = XCTAttachment(screenshot: app.screenshot())
        consent.name = "Barcode choice"
        consent.lifetime = .keepAlways
        add(consent)
        app.buttons["Close"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        // The form may recycle the wine fields while scrolled to the barcode section.
        for _ in 0..<3 where !name.isHittable { app.swipeDown() }
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Barolo")
        XCTAssertEqual(app.textFields["editor.producer"].value as? String, "Not entered")
    }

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
