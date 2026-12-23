import XCTest

/// 在模拟器上走一遍并截图，图存到 KC_SHOTS（跑测试时用 TEST_RUNNER_KC_SHOTS 传）
final class ShotTests: XCTestCase {
    let app = XCUIApplication()
    var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func shot(_ n: String) {
        let d = ProcessInfo.processInfo.environment["KC_SHOTS"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: d).appendingPathComponent((pad ? "ipad-" : "iphone-") + n + ".png"))
    }
    private func start(_ env: [String: String] = [:]) {
        app.launchEnvironment = env
        app.launch()
    }
    private func allowNetwork() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for t in ["允许", "Allow", "好", "OK"] where sb.buttons[t].waitForExistence(timeout: 0.5) { sb.buttons[t].tap(); return }
    }
    override func setUp() { continueAfterFailure = true }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func testHomePages() {
        start(); allowNetwork()
        XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 15))
        sleep(4); shot("home-1")
        for i in 2...4 { app.swipeUp(velocity: .slow); sleep(1); shot("home-\(i)") }
        if pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2); app.terminate(); start(); sleep(5); shot("land-1")
            for i in 2...3 { app.swipeUp(velocity: .slow); sleep(1); shot("land-\(i)") }
        }
    }
    /// iPad 窗口拖窄：应该换成底部标签的排版
    func testNarrowWindow() throws {
        try XCTSkipUnless(pad)
        start(); XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 15)); sleep(2)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sb.coordinate(withNormalizedOffset: CGVector(dx: 0.992, dy: 0.994)).press(forDuration: 0.4, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.95)))
        sleep(3); shot("narrow")
        XCTAssertTrue(app.tabBars.firstMatch.exists)
    }
    func testBigText() {
        start(); XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 15)); sleep(3); shot("bigtext-1")
        for i in 2...4 { app.swipeUp(velocity: .slow); sleep(1); shot("bigtext-\(i)") }
    }
    func testMenuAndOpen() {
        start(); allowNetwork()
        let c = app.buttons["app-sonarr"]
        XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 15))
        for _ in 0..<6 where !(c.exists && c.isHittable) { app.swipeUp(velocity: .slow) }
        c.press(forDuration: 1.2); sleep(1); shot("menu")
        XCTAssertTrue(app.buttons["用 Safari 打开"].exists)
        app.terminate(); start(); sleep(3)
        for _ in 0..<6 where !(c.exists && c.isHittable) { app.swipeUp(velocity: .slow) }
        c.tap(); sleep(6); shot("open-app")
    }
    func testWebPages() {
        for k in ["topo", "vac", "s2-ov"] {
            start(["KC_PAGE": k]); allowNetwork(); sleep(9); shot("web-\(k)")
            if pad && k == "topo" { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("web-topo-land"); XCUIDevice.shared.orientation = .portrait }
        }
    }
    func testLists() {
        start(["KC_TAB": "pages"]); allowNetwork(); sleep(3); if !pad { shot("pages") }
        start(["KC_TAB": "settings"]); sleep(8); shot("settings")
    }
}
