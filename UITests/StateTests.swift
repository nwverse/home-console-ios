import XCTest

/// 断网、接口失败、没登录：要先在 Mac 上开 tools/mock.py，并传 TEST_RUNNER_KC_MOCK=http://地址:端口
final class StateTests: XCTestCase {
    let app = XCUIApplication()
    private let dead = "http://127.0.0.1:9"
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func shot(_ n: String) {
        let d = env["KC_SHOTS"] ?? NSTemporaryDirectory()
        let k = UIDevice.current.userInterfaceIdiom == .pad ? "ipad-" : "iphone-"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: d).appendingPathComponent(k + n + ".png"))
    }
    private func start(_ e: [String: String]) { app.launchEnvironment = e; app.launch() }

    func testOffline() {
        start(["KC_LAN": dead, "KC_TS": dead, "KC_EXT": dead, "KC_NOCACHE": "1"])
        XCTAssertTrue(app.staticTexts["现在连不上家里"].waitForExistence(timeout: 20)); shot("offline-empty")
        start([:]); XCTAssertTrue(app.staticTexts["家里一切正常"].waitForExistence(timeout: 20) || app.staticTexts["机器"].exists); sleep(3)
        start(["KC_LAN": dead, "KC_TS": dead, "KC_EXT": dead])
        XCTAssertTrue(app.staticTexts["现在连不上家里"].waitForExistence(timeout: 20)); XCTAssertTrue(app.staticTexts["机器"].exists)
        app.buttons["retry"].tap(); sleep(2); shot("offline-cached")
        start(["KC_LAN": dead, "KC_TS": dead, "KC_EXT": dead, "KC_PAGE": "topo"]); sleep(4); shot("offline-web")
    }
    /// 走真实的登录页：TEST_RUNNER_KC_GATED=https://一个由 Cloudflare Access 看门的域名
    func testNeedLogin() throws {
        guard let gated = env["KC_GATED"] else { throw XCTSkip("没给 KC_GATED") }
        start(["KC_LAN": dead, "KC_TS": dead, "KC_EXT": gated])
        XCTAssertTrue(app.staticTexts["要先登录一次"].waitForExistence(timeout: 25)); shot("login-needed")
        app.buttons["login"].tap(); XCTAssertTrue(app.buttons["打开登录窗口"].waitForExistence(timeout: 5)); shot("login-choose")
        app.buttons["改用邮箱验证码"].tap(); sleep(8); shot("login-page")
        XCTAssertTrue(app.webViews.textFields.firstMatch.waitForExistence(timeout: 10))
    }
    /// 假的登录页走完整个流程：点登录 → 拿到 cookie → 数据出来；关掉重开还在；退出登录后又要登录
    func testLoginFlow() throws {
        let m = try XCTUnwrap(env["KC_MOCK"])
        let e = ["KC_LAN": dead, "KC_TS": dead, "KC_EXT": m + "/login", "KC_NOCACHE": "1"]
        func logout() {
            app.terminate(); start(e.merging(["KC_TAB": "settings"]) { $1 }); sleep(4)
            if !app.buttons["退出登录"].firstMatch.isHittable { app.swipeUp() }
            app.buttons["退出登录"].firstMatch.tap(); sleep(1); shot("logout")
            app.buttons["确定退出"].firstMatch.tap(); sleep(4)
            if app.tabBars.buttons["首页"].exists { app.tabBars.buttons["首页"].tap() } else { app.staticTexts["首页"].firstMatch.tap() }
            XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 20)); shot("logged-out"); sleep(5)
        }
        start(e)
        if !app.buttons["login"].waitForExistence(timeout: 12) { logout() }     // 上次测试留下的登录
        app.buttons["login"].tap(); app.buttons["改用邮箱验证码"].tap()
        XCTAssertTrue(app.webViews.links["进去"].waitForExistence(timeout: 10)); app.webViews.links["进去"].tap()
        XCTAssertTrue(app.staticTexts["走外面"].waitForExistence(timeout: 20) || app.staticTexts["机器"].exists); sleep(3); shot("login-done")
        XCTAssertFalse(app.buttons["login"].exists)
        app.terminate(); start(e); sleep(6)
        XCTAssertTrue(app.staticTexts["机器"].exists); XCTAssertFalse(app.buttons["login"].exists)
        logout()
        app.terminate(); start(e)
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 20))
    }
    /// 系统登录窗口：点登录 → 系统问「要用某某登录吗」→ 继续 → 网页跳回 App → 数据出来
    func testSystemLogin() throws {
        let m = try XCTUnwrap(env["KC_MOCK"])
        start(["KC_LAN": dead, "KC_TS": dead, "KC_EXT": m + "/login", "KC_NOCACHE": "1"])
        XCTAssertTrue(app.buttons["login"].waitForExistence(timeout: 20)); app.buttons["login"].tap()
        app.buttons["打开登录窗口"].tap()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 15)); shot("system-login"); ask.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["走外面"].waitForExistence(timeout: 20) || app.staticTexts["机器"].exists); sleep(2); shot("system-login-done")
        XCTAssertFalse(app.buttons["login"].exists)
    }
    func testBrokenAPI() throws {
        let m = try XCTUnwrap(env["KC_MOCK"])
        start(["KC_LAN": m + "/partial", "KC_TS": dead, "KC_EXT": dead, "KC_NOCACHE": "1"])
        XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 20)); sleep(3); shot("api-fail")
        for i in 1...4 { app.swipeUp(); sleep(1); if i == 4 { shot("api-fail-end") } }
        // 全部字段缺失 / 类型全乱
        for k in ["empty", "wrong"] {
            start(["KC_LAN": m + "/" + k, "KC_TS": dead, "KC_EXT": dead, "KC_NOCACHE": "1"]); sleep(5); shot("api-" + k)
            for _ in 0..<5 { app.swipeUp() }
            XCTAssertEqual(app.state, .runningForeground)
        }
        // 用着用着断掉：mock 只应答前几次
        start(["KC_LAN": m + "/dies", "KC_TS": dead, "KC_EXT": dead, "KC_NOCACHE": "1"])
        XCTAssertTrue(app.staticTexts["机器"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["现在连不上家里"].waitForExistence(timeout: 60)); shot("dropped")
    }
}
