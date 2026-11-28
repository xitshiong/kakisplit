import XCTest

/// End-to-end flows against the in-memory backend (`-ui-testing`). Seed table 4821 "Mamak Night" has three items.
final class KakiSplitUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"]
    }

    private func launch(openURL: String? = nil) {
        if let openURL { app.launchArguments += ["-open-url", openURL] }
        app.launch()
        addUIInterruptionMonitor(withDescription: "Notifications") { alert in
            alert.buttons["Allow"].exists ? (alert.buttons["Allow"].tap(), true).1 : false
        }
    }

    private func tap(_ id: String, timeout: TimeInterval = 5) {
        let element = app.descendants(matching: .any)[id]
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Missing \(id)")
        if !element.isHittable { app.swipeUp() }
        element.tap()
    }

    func testLandingShowsBrandCurrencyAndActions() {
        launch()
        XCTAssertTrue(app.staticTexts["hero"].waitForExistence(timeout: 5))
        tap("currency-SGD")
        XCTAssertTrue(app.buttons["currency-SGD"].isSelected)
        XCTAssertTrue(app.buttons["hostTable"].exists)
        XCTAssertTrue(app.buttons["joinGuest"].exists)
        let howItWorks = app.descendants(matching: .any)["howItWorks"]
        if !howItWorks.exists { app.swipeUp() }
        XCTAssertTrue(howItWorks.waitForExistence(timeout: 3))
    }

    func testHostCreatesTableManually() {
        launch()
        tap("hostTable")
        tap("enterManually")
        let tableName = app.textFields["tableNameField"]
        XCTAssertTrue(tableName.waitForExistence(timeout: 5))
        tableName.tap()
        tableName.typeText("Friday Mamak")
        tap("detailsNext")

        let name = app.textFields["itemName-0"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Nasi Goreng")
        let price = app.textFields["itemPrice-0"]
        price.tap(); price.typeText("12.00")
        tap("addItem")
        let name2 = app.textFields["itemName-1"]
        name2.tap(); name2.typeText("Service")
        let price2 = app.textFields["itemPrice-1"]
        price2.tap(); price2.typeText("1.20")
        app.switches["billLevel-1"].switches.firstMatch.tap()
        XCTAssertEqual(app.staticTexts["itemsTotal"].label, "RM13.20")
        tap("itemsNext")

        XCTAssertFalse(app.buttons["createTable"].isEnabled)
        tap("useTestQR")
        tap("createTable")

        let code = app.staticTexts["tableCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 10))
        let tableCode = code.label
        XCTAssertEqual(tableCode.count, 4)
        XCTAssertTrue(app.staticTexts["billTotal"].label.contains("13.20"))
        XCTAssertTrue(app.descendants(matching: .any)["overview-Unpaid-Nasi Goreng"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["shareLink"].exists)

        tap("back")
        XCTAssertTrue(app.buttons["savedTable-\(tableCode)"].waitForExistence(timeout: 5))
    }

    func testHostScansReceiptWithEdgeFunction() {
        launch()
        tap("hostTable")
        tap("addSampleReceipt")
        tap("scanReceipts")
        XCTAssertTrue(app.textFields["tableNameField"].waitForExistence(timeout: 5))
        tap("detailsNext")
        XCTAssertEqual(app.textFields["itemName-0"].value as? String, "Char Kway Teow")
        XCTAssertEqual(app.staticTexts["itemsTotal"].label, "RM19.50")
    }

    func testItemValidationBlocksNegativeLine() {
        launch()
        tap("hostTable")
        tap("enterManually")
        tap("detailsNext")
        let name = app.textFields["itemName-0"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Discount")
        let price = app.textFields["itemPrice-0"]
        price.tap(); price.typeText("-5")
        tap("itemsNext")
        XCTAssertTrue(app.staticTexts["Only whole-bill adjustments can be negative."].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["itemName-0"].exists)
    }

    func testGuestJoinsByCodeSplitsAndPays() {
        launch()
        tap("joinGuest")
        let field = app.textFields["codeField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("4821")
        tap("joinTable")
        XCTAssertTrue(app.staticTexts["guestTableName"].waitForExistence(timeout: 5))

        let name = app.textFields["guestName"]
        name.tap(); name.typeText("Ali")
        tap("guestContinue")

        tap("guestItem-Nasi Lemak")
        tap("guestItem-Teh Tarik")
        tap("splitMore-Teh Tarik")
        XCTAssertEqual(app.staticTexts["splitLabel-Teh Tarik"].label, "1 other")
        XCTAssertEqual(app.staticTexts["guestTotal"].label, "RM14.60")

        tap("payHost")
        XCTAssertTrue(app.staticTexts["quoteTotal"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["quoteTotal"].label, "RM14.60")
        tap("iHavePaid")
        XCTAssertTrue(app.staticTexts["confirmed"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["youPaid"].label, "RM14.60")
    }

    func testUniversalLinkOpensGuestTable() {
        launch(openURL: "https://kakisplit.vercel.app/app/?table=4821")
        XCTAssertTrue(app.staticTexts["guestTableName"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["guestTableName"].label.uppercased(), "MAMAK NIGHT")
    }

    func testUnknownTableShowsNotFound() {
        launch(openURL: "kakisplit://table/0000")
        XCTAssertTrue(app.descendants(matching: .any)["notFound"].waitForExistence(timeout: 5))
    }

    func testSignInWithAppleThenSignOut() {
        launch()
        tap("hostLogin")
        tap("signInApple")
        XCTAssertTrue(app.staticTexts["profileName"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["profileName"].label, "Apple Host")
        tap("back")
        XCTAssertTrue(app.buttons["profileButton"].waitForExistence(timeout: 5))
        tap("profileButton")
        tap("signOut")
        XCTAssertTrue(app.buttons["hostLogin"].waitForExistence(timeout: 5))
    }

    func testGoogleSignInButtonSignsIn() {
        launch()
        tap("hostLogin")
        tap("signInGoogle")
        XCTAssertTrue(app.staticTexts["profileName"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["profileName"].label, "Google Host")
    }
}
