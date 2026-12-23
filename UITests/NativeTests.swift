import XCTest

/// 原生页面：每页从头滑到底截图；扫地机的按钮只对假的操作接口按（KC_MOCK_ACT），不会让真机器动
final class NativeTests: XCTestCase {
    let app = XCUIApplication()
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: env["KC_SHOTS"] ?? NSTemporaryDirectory()).appendingPathComponent(n + ".png")) }

    func testPages() {
        let marks = ["ov": "公网 IP", "mac": "CPU 每核", "ci": "正在跑和排队", "gpu": "最近的片子", "jobs": "正在进行", "vac": "耗材",
                     "apps": "看片和看书", "dev": "全部设备", "rt": "拿着地址的设备", "res": "CPU 温度", "ev": "最近 3 天一共",
                     "dns": "24 小时查询", "tr": "每小时流量", "mon": "外网速度", "s2-ov": "QNAP CPU", "s2-dev": "最近上下线"]
        for (fold, tag) in [(CGFloat.pi, "open"), (0, "shut")] {
            if let h = XCUIDevice.shared.hinge { h.angle = fold } else if tag == "shut" { continue }
            for (k, m) in marks.sorted(by: { $0.key < $1.key }) {
                app.launchEnvironment = ["KC_PAGE": k]; app.launch()
                XCTAssertTrue(app.staticTexts[m].firstMatch.waitForExistence(timeout: 25), k)
                XCTAssertFalse(app.staticTexts["没取到"].exists, k)
                sleep(2); shot("\(tag)-\(k)-1")
                for i in 2...4 { app.swipeUp(velocity: .slow); sleep(1); shot("\(tag)-\(k)-\(i)") }
                XCTAssertEqual(app.state, .runningForeground)
            }
        }
    }
    /// 设备能搜、能点开；事件能换筛选
    func testDevicesAndEvents() {
        app.launchEnvironment = ["KC_PAGE": "dev"]; app.launch()
        XCTAssertTrue(app.staticTexts["全部设备"].waitForExistence(timeout: 25))
        if !app.searchFields.firstMatch.isHittable { app.swipeDown() }
        app.searchFields.firstMatch.tap(); app.searchFields.firstMatch.typeText("macmini")
        XCTAssertTrue(app.staticTexts["找到 1 台"].waitForExistence(timeout: 5)); shot("dev-search")
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'macmini'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["MAC"].waitForExistence(timeout: 5)); shot("dev-sheet")
        app.launchEnvironment = ["KC_PAGE": "ev"]; app.launch()
        XCTAssertTrue(app.buttons["选路"].waitForExistence(timeout: 25)); app.buttons["选路"].tap(); sleep(1); shot("ev-filter")
        XCTAssertTrue(app.buttons["选路"].isSelected); XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Tailscale '")).firstMatch.exists)
    }
    /// 流量：换成按设备、点一台设备看网站；大盘换时间范围
    func testTrafficAndMonitor() {
        app.launchEnvironment = ["KC_PAGE": "tr"]; app.launch()
        XCTAssertTrue(app.staticTexts["每小时流量"].waitForExistence(timeout: 25)); app.buttons["按设备"].tap(); sleep(2); shot("tr-dev")
        XCTAssertTrue(app.staticTexts["哪台设备"].waitForExistence(timeout: 30) || app.swipeUpUntil("哪台设备"))
        let d = app.buttons.containing(NSPredicate(format: "label CONTAINS 'macmini'")).firstMatch
        for _ in 0..<4 where !(d.exists && d.isHittable) { app.swipeUp(velocity: .slow) }
        d.tap(); XCTAssertTrue(app.staticTexts["去过的网站，按流量排"].waitForExistence(timeout: 5)); shot("tr-sheet")
        app.launchEnvironment = ["KC_PAGE": "mon"]; app.launch()
        XCTAssertTrue(app.buttons["7 天"].waitForExistence(timeout: 25)); app.buttons["7 天"].tap(); sleep(4); shot("mon-7d")
        XCTAssertTrue(app.staticTexts["外网速度"].waitForExistence(timeout: 20)); app.buttons["24 小时"].tap()
    }
    func testVacuumAsksFirst() throws {
        let mock = try XCTUnwrap(env["KC_MOCK_ACT"])
        app.launchEnvironment = ["KC_PAGE": "vac", "KC_EXT": mock]; app.launch()
        let b = app.buttons["响一声"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 25))
        for _ in 0..<4 where !b.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(b.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        b.tap(); XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5)); shot("ask")
        app.alerts.buttons["取消"].tap(); XCTAssertFalse(app.staticTexts["假接口收到"].waitForExistence(timeout: 2))
        b.tap(); app.alerts.buttons["响一声"].tap()
        XCTAssertTrue(app.staticTexts["假接口收到"].waitForExistence(timeout: 10)); shot("done")
    }
    /// 帮忙编译的 Mac：暂停要先问；取消不发，确认才发
    func testWorkerAsksFirst() throws {
        let mock = try XCTUnwrap(env["KC_MOCK_ACT"])
        app.launchEnvironment = ["KC_PAGE": "ci", "KC_EXT": mock]; app.launch()
        let b = app.buttons.matching(NSPredicate(format: "label IN {'暂停接活', '继续接活'}")).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 25)); XCTAssertTrue(b.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        b.tap(); XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5)); shot("ci-ask")
        app.alerts.buttons["取消"].tap(); XCTAssertFalse(app.staticTexts["假接口收到"].waitForExistence(timeout: 2))
        b.tap(); app.alerts.buttons.matching(NSPredicate(format: "label IN {'暂停', '继续'}")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["假接口收到"].waitForExistence(timeout: 10)); shot("ci-done")
    }
}

private extension XCUIApplication {
    func swipeUpUntil(_ t: String) -> Bool { for _ in 0..<4 { if staticTexts[t].exists { return true }; swipeUp(velocity: .slow) }; return staticTexts[t].exists }
}
