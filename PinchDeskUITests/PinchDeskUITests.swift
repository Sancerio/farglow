import XCTest

final class PinchDeskUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(remote: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-ui-testing"]
        if remote { app.launchArguments += ["-ui-testing-remote", "-hasSeenLaptopGuide", "YES"] }
        app.launch()
        return app
    }

    func testAddingAComputerNeedsAnAddressAndSignIn() {
        let app = launch(remote: false)

        let add = app.buttons["addComputerButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()

        let host = app.textFields["hostField"]
        XCTAssertTrue(host.waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["usernameField"].exists)
        XCTAssertTrue(app.secureTextFields["passwordField"].exists)
        XCTAssertFalse(app.buttons["connectButton"].isEnabled)
        XCTAssertTrue(app.buttons["connectButton"].isHittable)

        fillIn(app, host: "example.test")
        XCTAssertTrue(app.buttons["computer-example.test"].waitForExistence(timeout: 5))
    }

    func testAMacFoundNearbyNeedsOnlyTheSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-ui-testing", "-nearbyMacs", "Living Room,Studio"]
        app.launch()
        XCTAssertTrue(app.buttons["addComputerButton"].waitForExistence(timeout: 5))
        app.buttons["addComputerButton"].tap()
        let studio = app.buttons["nearby-Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        keepScreenshot("nearby")
        app.buttons["nearby-Living Room"].tap()
        studio.tap()
        XCTAssertEqual(app.textFields["hostField"].value as? String, "Studio.test")
        app.textFields["usernameField"].typeText("demo")
        let isInReach = app.secureTextFields["passwordField"].wait(for: \.isHittable, toEqual: true, timeout: 5)
        keepScreenshot("nearby-picked")
        XCTAssertTrue(isInReach, app.debugDescription)
        app.buttons["saveButton"].tap()
        // It goes by the name the Mac gave itself, and can't be added twice.
        XCTAssertTrue(app.buttons["computer-Studio"].waitForExistence(timeout: 5))
        app.buttons["addComputerButton"].tap()
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        XCTAssertFalse(studio.isEnabled)
        XCTAssertTrue(app.buttons["nearby-Living Room"].isEnabled)
        keepScreenshot("nearby-added")
    }

    func testTheConnectionGuideIsInReachBeforeAndAfterAddingAComputer() {
        let app = launch(remote: false)
        let guide = app.buttons["connectionGuideButton"]
        let done = app.buttons["connectionGuideDone"]
        XCTAssertTrue(guide.waitForExistence(timeout: 5))
        keepScreenshot("welcome")
        guide.tap()
        let wifi = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'same Wi-Fi'")).firstMatch
        XCTAssertTrue(wifi.waitForExistence(timeout: 5))
        // iOS versions disagree on whether a link counts as a link or a button.
        let tailscale = app.descendants(matching: .any)["Get Tailscale"].firstMatch
        XCTAssertFalse(tailscale.exists)
        keepScreenshot("connection-guide-home")
        app.buttons["Away"].tap()
        XCTAssertTrue(tailscale.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(tailscale.isHittable)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'WireGuard'")).firstMatch.exists)
        keepScreenshot("connection-guide-away")
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCUIDevice.shared.orientation = .landscapeLeft
            let vpn = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Install Tailscale'")).firstMatch
            XCTAssertTrue(vpn.wait(for: \.isHittable, toEqual: true, timeout: 5))
            keepScreenshot("connection-guide-sideways")
            XCUIDevice.shared.orientation = .portrait
            // A tap while the screen still turns goes nowhere.
            let isUpright = NSPredicate { _, _ in app.frame.height > app.frame.width }
            wait(for: [expectation(for: isUpright, evaluatedWith: nil)], timeout: 5)
        }
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))

        app.buttons["addComputerButton"].tap()
        XCTAssertTrue(app.textFields["hostField"].waitForExistence(timeout: 5))
        keepScreenshot("editor")
        app.buttons["Where do I find the address?"].tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        fillIn(app, host: "example.test")

        // Nothing answers at that address, so the guide is offered again.
        let help = app.buttons["How to connect"]
        XCTAssertTrue(help.waitForExistence(timeout: 20))
        XCTAssertTrue(help.isHittable)
        keepScreenshot("not-answering")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["connectToSelectedButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(help.isHittable)
        XCTAssertTrue(app.buttons["connectToSelectedButton"].isHittable)
        keepScreenshot("not-answering-sideways")
    }

    func testSwipingTurnsToTheNextComputerWithoutConnecting() {
        let app = launch(remote: false)
        for host in ["one.test", "two.test"] {
            let add = app.buttons["addComputerButton"]
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            XCTAssertTrue(app.textFields["hostField"].waitForExistence(timeout: 5))
            fillIn(app, host: host)
            XCTAssertTrue(app.buttons["computer-\(host)"].waitForExistence(timeout: 5))
        }

        turnPages(app)
        app.buttons["computer-two.test"].swipeUp()
        app.buttons["computer-two.test"].swipeDown()
        XCTAssertFalse(app.buttons["cancelConnectionButton"].exists)

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        turnPages(app)
        XCTAssertTrue(app.buttons["connectToSelectedButton"].isHittable)
        keepScreenshot("computers-sideways")
    }

    func testDisconnectIsInReachSideways() {
        let app = launch(remote: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let collapse = app.buttons["collapseControlsButton"]
        XCTAssertTrue(collapse.waitForExistence(timeout: 5))
        // By position: on iOS 18 the test runner reports menu buttons as untappable,
        // though a touch there opens the menu.
        app.buttons["moreMenu"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let disconnect = app.buttons["Disconnect"]
        // Menus only build the rows that are on screen.
        XCTAssertTrue(disconnect.waitForExistence(timeout: 3))
        XCTAssertTrue(disconnect.isHittable)
        keepScreenshot("menu-sideways")
        disconnect.tap()
        XCTAssertTrue(collapse.waitForNonExistence(timeout: 5))
    }

    private func turnPages(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["two.test"].waitForExistence(timeout: 3))
        for velocity in [XCUIGestureVelocity.fast, .default, .slow] {
            app.buttons["computer-two.test"].swipeRight(velocity: velocity)
            XCTAssertTrue(app.staticTexts["one.test"].waitForExistence(timeout: 3), "\(velocity)")
            app.buttons["computer-one.test"].swipeLeft(velocity: velocity)
            XCTAssertTrue(app.staticTexts["two.test"].waitForExistence(timeout: 3), "\(velocity)")
        }
    }

    private func fillIn(_ app: XCUIApplication, host: String) {
        app.textFields["hostField"].tap()
        app.textFields["hostField"].typeText(host + "\n")
        app.textFields["usernameField"].typeText("demo")
        app.buttons["saveButton"].tap()
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testZoomButtonAndPinchToggleTheFit() {
        let app = launch(remote: true)

        let viewport = app.otherElements["remoteViewport"]
        XCTAssertTrue(viewport.waitForExistence(timeout: 5))
        let zoom = app.buttons["zoomButton"]
        XCTAssertEqual(zoom.label, "Zoom in")

        // The simulated fingers start 6 points apart, so a real pinch is a large scale.
        viewport.pinch(withScale: 12, velocity: 12)
        XCTAssertTrue(zoom.wait(for: \.label, toEqual: "Fit screen", timeout: 3))
        zoom.tap()
        XCTAssertTrue(zoom.wait(for: \.label, toEqual: "Zoom in", timeout: 3))
    }

    func testKeyboardOpensInOneTapWithModifierKeys() {
        let app = launch(remote: true)

        let keyboard = app.buttons["keyboardToggleButton"]
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        keyboard.tap()

        let command = app.buttons["modifier-Command"]
        XCTAssertTrue(command.waitForExistence(timeout: 3))
        command.tap()
        XCTAssertEqual(command.value as? String, "On for next key")

        app.buttons["hideKeyboardButton"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
    }

    func testTrackpadStaysAboveTheKeyboard() {
        let app = launch(remote: true)

        XCTAssertTrue(app.buttons["keyboardToggleButton"].waitForExistence(timeout: 5))
        app.buttons["keyboardToggleButton"].tap()
        let command = app.buttons["modifier-Command"]
        XCTAssertTrue(command.waitForExistence(timeout: 3))

        // The picture, the trackpad and the keys, one under the other.
        let trackpad = app.otherElements["trackpad"]
        let viewport = app.otherElements["remoteViewport"]
        XCTAssertTrue(trackpad.isHittable)
        XCTAssertGreaterThan(trackpad.frame.height, 90)
        XCTAssertGreaterThan(viewport.frame.height, 150)
        XCTAssertLessThanOrEqual(viewport.frame.maxY, trackpad.frame.minY + 1)
        XCTAssertLessThanOrEqual(trackpad.frame.maxY, command.frame.minY)
        keepScreenshot("keyboard-and-trackpad")

        // Using it leaves the keyboard up.
        trackpad.swipeLeft()
        trackpad.tap()
        XCTAssertTrue(command.isHittable)

        app.buttons["typingTrackpadButton"].tap()
        XCTAssertTrue(trackpad.waitForNonExistence(timeout: 3))
        XCTAssertTrue(command.isHittable)
        app.buttons["typingTrackpadButton"].tap()
        XCTAssertTrue(trackpad.waitForExistence(timeout: 3))
    }

    func testKeysAndTrackpadSideBySide() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-ui-testing", "-ui-testing-remote", "-hasSeenLaptopGuide", "YES",
            "-keyboardStyle", "besideTrackpad"
        ]
        app.launch()

        // Held upright, a phone is too narrow and keeps Apple's keyboard.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertTrue(app.buttons["keyboardToggleButton"].waitForExistence(timeout: 5))
            app.buttons["keyboardToggleButton"].tap()
            XCTAssertTrue(app.buttons["modifier-Command"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.descendants(matching: .any)["key-Command"].exists)
            keepScreenshot("upright-keeps-apples-keyboard")
            // Turning the phone changes over with the keyboard still open, and back.
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.descendants(matching: .any)["key-Command"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["modifier-Command"].waitForNonExistence(timeout: 3))
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(app.buttons["modifier-Command"].waitForExistence(timeout: 5))
            keepScreenshot("upright-again")
            app.buttons["hideKeyboardButton"].tap()
        }

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["collapseControlsButton"].waitForExistence(timeout: 5))
        app.buttons["keyboardToggleButton"].tap()

        let command = app.descendants(matching: .any)["key-Command"].firstMatch
        let trackpad = app.otherElements["trackpad"]
        let viewport = app.otherElements["remoteViewport"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 5))
        XCTAssertTrue(command.exists)
        XCTAssertLessThan(command.frame.maxX, trackpad.frame.minX)
        XCTAssertLessThanOrEqual(viewport.frame.maxY, trackpad.frame.minY + 1)
        XCTAssertGreaterThan(viewport.frame.height, 150)
        // Apple's keyboard stays away.
        XCTAssertFalse(app.keyboards.keys["q"].exists)

        command.tap()
        XCTAssertEqual(command.value as? String, "On for next key")
        app.descendants(matching: .any)["key-c"].firstMatch.tap()
        XCTAssertEqual(command.value as? String, "Off")
        keepScreenshot("keys-beside-trackpad")

        app.buttons["hideKeyboardButton"].tap()
        XCTAssertTrue(app.buttons["keyboardToggleButton"].waitForExistence(timeout: 3))
    }

    func testTrackpadPanelHidesAndReturns() {
        let app = launch(remote: true)

        let trackpad = app.otherElements["trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["pointerModeButton"].exists)
        app.buttons["trackpadPanelButton"].tap()
        XCTAssertTrue(app.buttons["pointerModeButton"].waitForExistence(timeout: 3))
        XCTAssertFalse(trackpad.exists)
        app.buttons["trackpadPanelButton"].tap()
        XCTAssertTrue(trackpad.waitForExistence(timeout: 3))
    }

    func testFreeTimeEndsWithAnOfferAndFiveMoreMinutes() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-ui-testing", "-ui-testing-remote", "-hasSeenLaptopGuide", "YES",
            "-free-time", "-free-time-nearly-over"
        ]
        app.launch()

        let title = app.staticTexts["unlockTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 40))
        XCTAssertTrue(app.buttons["unlockButton"].isHittable)
        XCTAssertTrue(app.buttons["restoreButton"].exists)
        keepScreenshot("free-time-over")
        app.buttons["extraTimeButton"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["keyboardToggleButton"].exists)
    }

    func testTheOfferIsReachableFromTheListOfComputers() {
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-ui-testing", "-free-time"]
        app.launch()
        app.buttons["addComputerButton"].tap()
        XCTAssertTrue(app.textFields["hostField"].waitForExistence(timeout: 5))
        fillIn(app, host: "example.test")

        let freeTime = app.buttons["freeTimeButton"]
        XCTAssertTrue(freeTime.waitForExistence(timeout: 20))
        XCTAssertTrue(freeTime.label.contains("30 min"))
        freeTime.tap()
        XCTAssertTrue(app.staticTexts["unlockTitle"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["extraTimeButton"].exists)
        app.buttons["closeUnlockButton"].tap()
        XCTAssertTrue(app.staticTexts["unlockTitle"].waitForNonExistence(timeout: 5))
    }
}
