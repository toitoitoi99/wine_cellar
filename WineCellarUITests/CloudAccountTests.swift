import XCTest

final class CloudAccountTests: XCTestCase {
    func testAccountStatusCanBeCheckedWithoutBlockingTheCellar() {
        let app = XCUIApplication()
        app.launch()
        let cloud = app.buttons["cellar.icloud"]
        guard cloud.waitForExistence(timeout: 8) else {
            XCTFail("Could not open the CloudKit-backed cellar: \(app.debugDescription)")
            return
        }
        cloud.tap()
        let status = app.staticTexts.matching(NSPredicate(format: "label IN %@", [
            "iCloud is available", "Sign in to iCloud in Settings to sync your cellar.",
            "iCloud access is restricted on this device.", "Can’t check iCloud right now. Try again later."
        ])).firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 15))
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "iCloud account"
        image.lifetime = .keepAlways
        add(image)
        app.buttons["Privacy policy"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Open Food Facts")).firstMatch.waitForExistence(timeout: 5))
        let policy = XCTAttachment(screenshot: app.screenshot())
        policy.name = "Bundled policy"
        policy.lifetime = .keepAlways
        add(policy)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["cellar.add"].waitForExistence(timeout: 5))
    }
}
