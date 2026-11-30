import XCTest

/// Exercise the production UI and real startup logs. No mock sessions or identity material.
final class InterfaceTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-onboardingDone", "YES", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
    }

    private func launch(accessibilitySize: Bool = false) {
        if accessibilitySize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["控制台"].waitForExistence(timeout: 15))
    }

    private func capture(_ name: String) {
        // A screenshot does not wait for a navigation or rotation transition by itself.
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func reveal(_ element: XCUIElement) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            // Start below the map so its pan gesture does not consume the page scroll.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.28)))
        }
        XCTAssertTrue(element.isHittable)
    }

    func testConsoleModesAndPlaces() {
        launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "console.map").firstMatch.exists)
        XCTAssertTrue(app.buttons["console.apply"].isHittable)
        capture("01-console")
        app.navigationBars.buttons["搜索地点与收藏"].tap()
        XCTAssertTrue(app.textFields["搜索地点或地址"].waitForExistence(timeout: 5))
        capture("02-places")
        app.buttons["完成"].tap()
        let path = app.segmentedControls.buttons["路径回放"]
        reveal(path)
        path.tap()
        let gpx = app.buttons["导入 GPX"]
        reveal(gpx)
        XCTAssertTrue(gpx.exists)
        capture("03-route")
        app.buttons["console.apply"].tap()
        XCTAssertTrue(app.staticTexts["已应用修改"].waitForExistence(timeout: 5))
    }

    func testLogsAndSettings() {
        launch()
        app.tabBars.buttons["日志"].tap()
        XCTAssertTrue(app.buttons["logs.follow"].waitForExistence(timeout: 5))
        capture("04-logs")
        app.buttons["logs.follow"].tap()
        XCTAssertTrue(app.staticTexts["已暂停滚动 · 日志仍在记录"].exists)
        app.buttons["logs.follow"].tap()
        app.segmentedControls.buttons["异常"].tap()
        app.segmentedControls.buttons["全部"].tap()
        let oldEntry = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "log.entry.")).firstMatch
        XCTAssertTrue(oldEntry.exists)
        let oldID = oldEntry.identifier
        app.buttons["日志操作"].tap()
        app.buttons["清空显示"].tap()
        let cleared = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !self.app.descendants(matching: .any).matching(identifier: oldID).firstMatch.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [cleared], timeout: 5), .completed)

        app.tabBars.buttons["设置"].tap()
        capture("05-settings")
        app.buttons["settings.identity"].tap()
        XCTAssertTrue(app.navigationBars["配件身份"].waitForExistence(timeout: 5))
        capture("06-accessory-identity")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["settings.mfi"].tap()
        XCTAssertTrue(app.buttons["settings.importIdentity"].waitForExistence(timeout: 5))
        capture("07-mfi")
        app.buttons["settings.importIdentity"].tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "取消", "Cancel")).firstMatch
        let picker = app.navigationBars["FullDocumentManagerViewControllerNavigationBar"]
        let presented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in cancel.exists || picker.exists }, object: nil)
        let importerAppeared = XCTWaiter.wait(for: [presented], timeout: 20) == .completed
        capture("07-importer")
        XCTAssertTrue(importerAppeared)
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            // Remote Files views can omit the cancel button from AX; the native sheet gesture still cancels.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        }
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            self.app.buttons["settings.importIdentity"].isHittable
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let runtime = app.buttons["settings.runtime"]
        reveal(runtime)
        runtime.tap()
        let verbose = app.switches["详细协议日志"]
        XCTAssertTrue(verbose.waitForExistence(timeout: 5))
        let before = verbose.value as? String
        // A Form toggle's AX frame includes its label. Tap the actual trailing switch control.
        verbose.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (verbose.value as? String) != before
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
        verbose.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (verbose.value as? String) == before
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 5), .completed)
        capture("08-runtime")
    }

    func testAccessibilityTextAndLandscape() {
        launch(accessibilitySize: true)
        XCTAssertTrue(app.buttons["console.apply"].isHittable)
        capture("09-console-accessibility")
        let actionFrame = app.buttons["console.apply"].frame
        XCTAssertGreaterThanOrEqual(actionFrame.minX, 0)
        XCTAssertLessThanOrEqual(actionFrame.maxX, app.windows.firstMatch.frame.maxX)
        XCTAssertLessThanOrEqual(actionFrame.maxY, app.tabBars.firstMatch.frame.minY)
        app.tabBars.buttons["设置"].tap()
        capture("10-settings-accessibility")
        let identity = app.buttons["settings.identity"]
        reveal(identity)
        identity.tap()
        capture("11-identity-accessibility")
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["console.apply"].waitForExistence(timeout: 5))
        capture("12-console-landscape")
    }
}
