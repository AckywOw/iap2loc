import XCTest

/// Default CI checks only startup and the three main destinations; detailed cases require debug.
final class LaunchSmokeTests: XCTestCase {
    func testAppLaunchAndMainDestinations() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-appLanguage", "system"]
        app.launch()
        XCTAssertTrue(app.buttons["console.status"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["console.start"].exists)
        XCTAssertFalse(app.buttons["console.start"].isEnabled)
        app.tabBars.buttons["日志"].tap()
        XCTAssertTrue(app.buttons["logs.follow"].waitForExistence(timeout: 5))
        app.tabBars.buttons["设置"].tap()
        XCTAssertTrue(app.buttons["settings.mfi"].waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "smoke-settings"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testLanguageSwitchAndPersistence() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-appLanguage", "system"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Logs"].tap()
        XCTAssertTrue(app.segmentedControls["logs.filter"].buttons["All"].isSelected)
        app.tabBars.buttons["Settings"].tap()
        let language = app.buttons["settings.language"]
        for _ in 0..<4 where !language.isHittable { app.swipeUp() }
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        language.tap()
        app.buttons["language.zh-Hans"].tap()
        XCTAssertTrue(app.navigationBars["语言"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["控制台"].exists)
        app.tabBars.buttons["日志"].tap()
        XCTAssertTrue(app.segmentedControls["logs.filter"].buttons["全部"].isSelected)
        app.tabBars.buttons["设置"].tap()
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "localization-chinese"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        app.terminate()
        // Remove the launch-time override: read the actual persisted selection this time.
        app.launchArguments = ["-onboardingDone", "YES", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["设置"].waitForExistence(timeout: 15))
        app.tabBars.buttons["设置"].tap()
        for _ in 0..<4 where !language.isHittable { app.swipeUp() }
        language.tap()
        app.buttons["language.en"].tap()
        XCTAssertTrue(app.navigationBars["Language"].waitForExistence(timeout: 5))
        let english = XCTAttachment(screenshot: app.screenshot())
        english.name = "localization-english"
        english.lifetime = .keepAlways
        add(english)
        app.buttons["language.system"].tap()
        XCTAssertTrue(app.tabBars.buttons["Console"].exists)
        app.tabBars.buttons["Console"].tap()
        XCTAssertTrue(app.buttons["console.start"].label.contains("Start Location"))
        let mode = app.segmentedControls["console.mode"]
        XCTAssertTrue(mode.buttons["Point"].exists)
        XCTAssertTrue(mode.buttons["Route"].exists)
        mode.buttons["Route"].tap()
        XCTAssertLessThanOrEqual(app.buttons["console.status"].frame.height, 54)
        let points = app.descendants(matching: .any)["console.metric.points"]
        XCTAssertTrue(points.waitForExistence(timeout: 5))
        let separated = NSPredicate { _, _ in points.frame.minY >= mode.frame.maxY - 1 }
        expectation(for: separated, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        let console = XCTAttachment(screenshot: app.screenshot())
        console.name = "localization-english-console"
        console.lifetime = .keepAlways
        add(console)
    }
}
