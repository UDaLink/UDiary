import XCTest

final class UDiarySmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testFirstRunToFirstEntry() throws {
        let app = XCUIApplication()
        app.launch()

        // Onboarding: set a passphrase.
        let fields = app.secureTextFields
        XCTAssertTrue(fields.element(boundBy: 0).waitForExistence(timeout: 10))
        fields.element(boundBy: 0).tap()
        fields.element(boundBy: 0).typeText("diary1234")
        fields.element(boundBy: 1).tap()
        fields.element(boundBy: 1).typeText("diary1234")

        let start = app.buttons["开始写日记"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        // Library should be ready: the compose button appears.
        let compose = app.buttons["写日记"]
        XCTAssertTrue(compose.waitForExistence(timeout: 30), "library did not become ready")
        snapshot(app, "01-notebooks-empty")

        // Write the first entry.
        compose.tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("First entry from the simulator.\nEverything is saved as I type.")
        dismissKeyboardTutorial(app)
        snapshot(app, "02-editor")

        let close = app.buttons["关闭"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()

        // Back to the list: the card should show the text.
        let cardText = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'First entry'")).firstMatch
        XCTAssertTrue(cardText.waitForExistence(timeout: 10), "entry card missing after closing editor")
        snapshot(app, "03-notebooks-with-entry")

        // Search.
        app.buttons["搜索"].tap()
        let searchField = app.textFields["搜索正文、标签、日记本"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("simulator")
        let hit = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'First entry'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), "search returned nothing")
        snapshot(app, "04-search")

        app.buttons["完成"].tap()

        // Management.
        app.buttons["管理"].tap()
        XCTAssertTrue(app.staticTexts["备份与恢复"].waitForExistence(timeout: 5))
        snapshot(app, "05-management")

        app.staticTexts["备份与恢复"].tap()
        XCTAssertTrue(app.buttons["导出加密备份"].waitForExistence(timeout: 5))
        snapshot(app, "06-backup")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["WebDAV 同步"].tap()
        XCTAssertTrue(app.buttons["测试连接"].waitForExistence(timeout: 5))
        snapshot(app, "07-sync")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.staticTexts["最近删除"].tap()
        XCTAssertTrue(app.staticTexts["回收站是空的"].waitForExistence(timeout: 5))
        snapshot(app, "08-trash")

        // Lock the vault and unlock it again with the passphrase.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let lockNow = app.staticTexts["立即锁定日记库"]
        XCTAssertTrue(lockNow.waitForExistence(timeout: 5))
        lockNow.tap()

        let unlockField = app.secureTextFields.firstMatch
        XCTAssertTrue(unlockField.waitForExistence(timeout: 10), "unlock screen did not appear")
        unlockField.tap()
        unlockField.typeText("diary1234")
        app.buttons["解锁"].tap()

        XCTAssertTrue(app.buttons["写日记"].waitForExistence(timeout: 30), "unlock failed")
        snapshot(app, "09-unlocked")
    }

    private func dismissKeyboardTutorial(_ app: XCUIApplication) {
        let cont = app.buttons["Continue"]
        if cont.exists { cont.tap() }
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
