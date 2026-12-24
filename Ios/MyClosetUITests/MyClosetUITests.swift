//
//  MyClosetUITests.swift
//  MyClosetUITests
//
//  Created by chan22 on 4/29/26.
//

import XCTest

final class MyClosetUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testEnglishOnboardingAndSignedOutRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let next = app.buttons["Next"]
        // Run on a new simulator to exercise onboarding. A returning user goes straight to login.
        if next.waitForExistence(timeout: 5) {
            next.tap()
            XCTAssertTrue(app.staticTexts["Your wardrobe at a glance"].waitForExistence(timeout: 5))
            next.tap()
            let finish = app.buttons["Get Started"]
            XCTAssertTrue(finish.waitForExistence(timeout: 5))
            finish.tap()
        }
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(app.state, .runningForeground)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Sign in with email"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields.firstMatch.exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testSignedOutLoginForm() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"]
        app.launch()
        let skip = app.buttons["건너뛰기"]
        if skip.waitForExistence(timeout: 2) { skip.tap() }
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields.firstMatch.exists)
        let login = app.buttons["이메일로 로그인"]
        XCTAssertTrue(login.exists)
        XCTAssertFalse(login.isEnabled)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
