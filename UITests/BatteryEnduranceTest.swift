import XCTest

/// These UI tests drive only the bundled example. Nothing starts an hour-long battery-drain loop.
@MainActor
final class BatteryPerformanceBaselineTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func prepareResults() throws -> XCUIElement {
        app.launch()
        let run = app.buttons["probe.run"]
        XCTAssertTrue(run.waitForExistence(timeout: 10))
        try XCTSkipUnless(run.isEnabled, "The thermal state prevents a measurement.")
        run.tap()
        if !element("probe.success.1").waitForExistence(timeout: 15) {
            try XCTSkipIf(element("probe.unavailable").exists, "Metal is unavailable.")
            XCTFail("The sample did not verify every kernel.")
        }
        return run
    }

    func testCheckedWorkflowPerformance() throws {
        let run = try prepareResults()
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        var completed = 1
        measure(metrics: [
            XCTClockMetric(), XCTCPUMetric(application: app),
            XCTMemoryMetric(application: app), XCTStorageMetric(application: app)
        ], options: options) {
            completed += 1
            run.tap()
            XCTAssertTrue(element("probe.success.\(completed)").waitForExistence(timeout: 15))
        }
    }

    func testScrollPerformance() throws {
        _ = try prepareResults()
        let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.tables.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric], options: options) {
            list.swipeUp(velocity: .fast)
            list.swipeDown(velocity: .fast)
        }
    }

    func testLaunch() {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
            XCTAssertTrue(app.buttons["probe.run"].waitForExistence(timeout: 10))
        }
    }

    func testBatteryAvailability() {
        app.launch()
        let tabs = app.tabBars.buttons
        XCTAssertTrue(tabs.element(boundBy: 1).waitForExistence(timeout: 8))
        tabs.element(boundBy: 1).tap()
        let button = app.buttons["battery.toggle"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        #if targetEnvironment(simulator)
        button.tap()
        XCTAssertTrue(app.staticTexts["battery.reason"].waitForExistence(timeout: 5))
        #endif
    }
}
