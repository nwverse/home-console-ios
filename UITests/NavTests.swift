import XCTest

/// 侧栏连点不同页面，网页内容要跟着换（12-22：展开的 iPhone Duo 上点了只换标题）
final class NavTests: XCTestCase {
    let app = XCUIApplication()
    private func shot(_ n: String) {
        let d = ProcessInfo.processInfo.environment["KC_SHOTS"] ?? NSTemporaryDirectory()
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: d).appendingPathComponent("nav-" + n + ".png"))
    }
    private func pick(_ name: String) {
        let row = app.cells.staticTexts[name].firstMatch, list = app.collectionViews.firstMatch
        if ["显示边栏", "Show Sidebar", "ToggleSidebar"].contains(where: { app.buttons[$0].firstMatch.exists }) {
            for b in ["显示边栏", "Show Sidebar", "ToggleSidebar"] where app.buttons[b].firstMatch.exists { app.buttons[b].firstMatch.tap(); break }
            sleep(1)
        }
        let ok = { row.exists && row.frame.minY > 110 && row.frame.maxY < self.app.frame.maxY - 20 && row.frame.maxX > 0 }      // 收在标题栏后面的点不到
        for i in 0..<10 where !ok() { if i < 3 { list.swipeDown() } else { list.swipeUp(velocity: .slow) } }
        row.tap(); sleep(3)
    }
    /// 每页独有的字，用来认内容真的换过去了；前两个是原生页，拓扑是网页
    private let marks = ["概览": "公网 IP", "Mac mini": "CPU 每核", "拓扑": "流动光点"]
    private func has(_ n: String) -> Bool {
        let q = n == "拓扑" ? app.webViews.staticTexts : app.staticTexts
        return q.containing(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS '网页版示例：topo'", marks[n]!)).firstMatch.waitForExistence(timeout: 15)
    }
    func testSidebarSwitch() {
        if let h = XCUIDevice.shared.hinge { h.angle = .pi }
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        for t in ["允许", "Allow", "好"] { let b = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons[t]; if b.waitForExistence(timeout: 1) { b.tap(); break } }
        sleep(4); shot("0")
        for (i, n) in ["Mac mini", "拓扑", "概览", "Mac mini"].enumerated() { pick(n); XCTAssertTrue(has(n), n); shot("\(i + 1)") }
    }
    /// 合着打开一页，再展开（横、竖都试），点侧栏后网页要真的换过去；再合上也不能空白
    func testUnfoldThenSwitch() throws {
        guard let h = XCUIDevice.shared.hinge else { throw XCTSkip("没有铰链") }
        for (o, tag) in [(UIDeviceOrientation.portrait, "p"), (.landscapeLeft, "l")] {
            h.angle = 0; XCUIDevice.shared.orientation = .portrait
            app.launchEnvironment = ["KC_PAGE": "mac"]; app.launch(); sleep(3)
            XCTAssertTrue(has("Mac mini"), "合着")
            h.angle = .pi; XCUIDevice.shared.orientation = o; sleep(3)
            XCTAssertTrue(has("Mac mini"), "刚展开 \(tag)"); shot("\(tag)0")
            for (i, n) in ["拓扑", "概览", "Mac mini", "拓扑"].enumerated() {
                pick(n); XCTAssertTrue(has(n), "\(n) \(tag)"); shot("\(tag)\(i + 1)")
            }
            h.angle = 0; sleep(3)
            XCTAssertTrue(has("拓扑"), "合上 \(tag)"); shot("\(tag)9")
        }
        XCUIDevice.shared.orientation = .portrait
    }
}
