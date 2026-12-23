import XCTest

/// 跳到对应 App：给了 KC_JUMP（服务 id,那个 App 的 bundle id）就真跳；其他用 KC_APPS 假装装了，只看菜单和设置
final class LinkTests: XCTestCase {
    let app = XCUIApplication()
    private func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: ProcessInfo.processInfo.environment["KC_SHOTS"] ?? NSTemporaryDirectory()).appendingPathComponent("link-" + n + ".png")) }
    private func card(_ id: String) -> XCUIElement {
        let c = app.buttons["app-" + id].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 25))
        for _ in 0..<6 where !(c.exists && c.isHittable) { app.swipeUp(velocity: .slow) }
        return c
    }
    func testJumpToRealApp() throws {
        let j = (ProcessInfo.processInfo.environment["KC_JUMP"] ?? "").split(separator: ",").map(String.init)
        guard j.count == 2 else { throw XCTSkip("没给 KC_JUMP") }
        let other = XCUIApplication(bundleIdentifier: j[1])
        app.launchEnvironment = ["KC_PAGE": "apps"]; app.launch()
        let c = card(j[0]); shot("cards")
        c.tap()
        let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["打开"]
        if ok.waitForExistence(timeout: 3) { ok.tap() }
        XCTAssertTrue(other.wait(for: .runningForeground, timeout: 15)); sleep(3); shot("jumped")
    }
    func testChooseAndSettings() {
        app.launchEnvironment = ["KC_PAGE": "apps", "KC_APPS": "swiftfin,infuse,streamyfin"]; app.launch()
        let c = card("jellyfin"); c.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Infuse"].waitForExistence(timeout: 5)); shot("menu"); app.buttons["网页"].tap(); sleep(1)
        c.tap(); XCTAssertEqual(app.state, .runningForeground); sleep(3); shot("web")
        app.terminate(); app.launchEnvironment = ["KC_TAB": "settings", "KC_APPS": "swiftfin,infuse,streamyfin"]; app.launch()
        XCTAssertTrue(app.staticTexts["对应的 App"].waitForExistence(timeout: 15))
        for _ in 0..<4 where !app.staticTexts["对应的 App"].isHittable { app.swipeUp(velocity: .slow) }
        app.staticTexts["对应的 App"].tap()
        XCTAssertTrue(app.staticTexts["第一次用"].exists || app.staticTexts.containing(NSPredicate(format: "label CONTAINS '第一次用'")).firstMatch.waitForExistence(timeout: 5)); shot("settings")
        for _ in 0..<5 where !app.buttons["填好地址打开"].exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["填好地址打开"].exists); shot("settings-2")
        // 选回自动，别影响下一次测试
    }
    /// 别的 App 用链接直接到某一页；认不出的不理
    func testOpenPageByLink() {
        app.launch(); app.open(URL(string: "kchome://page/mac")!)
        XCTAssertTrue(app.staticTexts["CPU 每核"].waitForExistence(timeout: 25))
        app.open(URL(string: "kchome://page/nope")!); sleep(2)
        XCTAssertEqual(app.state, .runningForeground); XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 15))      // app.open 会重开 App，认不出的链接就停在首页
    }
}
