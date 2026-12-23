import XCTest
@testable import HomeConsole

final class ToleranceTests: XCTestCase {
    func testMissingAndWrongTypes() {
        let j = J.envelope(Data(#"{"user":"","data":{"a":"12.5","b":true,"c":null,"d":[1,"x"],"e":{"f":3},"g":1e400,"h":""}}"#.utf8))
        XCTAssertNil(j?.g.num)
        let k = J.envelope(Data(#"{"user":"","data":{"a":"12.5","b":true,"c":null,"d":[1,"x"],"e":{"f":3},"h":"","n":1}}"#.utf8))!
        XCTAssertEqual(k.a.num, 12.5)
        XCTAssertNil(k.b.num); XCTAssertEqual(k.b.bool, true)
        XCTAssertFalse(k.c.exists); XCTAssertNil(k.h.str)
        XCTAssertNil(k.d[1].num); XCTAssertNil(k.d[9].num); XCTAssertNil(k.a.x.y[3].str)
        XCTAssertEqual(k.e.f.int, 3)
        XCTAssertEqual(k.n.num, 1); XCTAssertNil(k.n.bool)
    }
    func testBadEnvelope() {
        for s in ["", "<html>", "[]", "{}", #"{"data":null}"#, #"{"error":"x"}"#] { XCTAssertNil(J.envelope(Data(s.utf8)), s) }
    }
    func testAlerts() {
        let j = J.envelope(Data(#"{"data":{"alerts":[{"msg":"a","state":"open"},{"msg":"b","state":"recovered"},{"msg":"c","resolved":true},{"msg":"d"},{"x":1},5,{"msg":"e","state":"quiet"}]}}"#.utf8))!
        XCTAssertEqual(AlertItem.list(j).map(\.state), [.open, .recovered, .recovered, .open, .quiet])
        XCTAssertTrue(AlertItem.list(J(nil)).isEmpty)
    }
    func testFormat() {
        XCTAssertEqual(Fmt.uptime(4575795), "52 天"); XCTAssertEqual(Fmt.uptime(nil), "—")
        XCTAssertEqual(Fmt.speed(0), "0 B/s"); XCTAssertEqual(Fmt.big(264864), "26.5 万"); XCTAssertEqual(Fmt.count(6868), "6,868")
        XCTAssertEqual(Fmt.mbps(0.25), "250 Kbps")
    }
    func testAddresses() {
        let r = HomeApp(id: "router", name: "软路由", desc: "", lan: "http://192.168.1.1")
        XCTAssertEqual(r.address(.lan), "http://192.168.1.1")
        XCTAssertNil(r.address(.outside)); XCTAssertNil(r.address(.tailscale))
    }
    /// 配置能读出来：id 不重复，地址和图标都有，每条路都是能用的网址
    @MainActor func testConfig() {
        XCTAssertFalse(Catalog.allApps.isEmpty); XCTAssertFalse(Pages.sites.isEmpty); XCTAssertFalse(RouteKind.active.isEmpty)
        XCTAssertEqual(Set(Catalog.allApps.map(\.id)).count, Catalog.allApps.count)
        for a in Catalog.allApps {
            for x in a.addresses { XCTAssertNotNil(URL(string: x.url)) }
            XCTAssertNotNil(a.symbol.map { UIImage(systemName: $0) } ?? UIImage(named: "app-" + a.id), a.id)
        }
        let pages = Pages.sites.flatMap(\.groups).flatMap(\.pages)
        XCTAssertTrue(Set(pages.map(\.native)).isSuperset(of: NativePages.kinds.filter { Home.second != nil || !$0.hasPrefix("s2") }))
        for p in pages { XCTAssertNotNil(UIImage(systemName: p.symbol), p.id) }
        for s in Pages.sites { let k = s.groups.flatMap(\.pages).map(\.id); XCTAssertEqual(Set(k).count, k.count, s.id) }
        XCTAssertEqual(Home.path("api/overview?x=1"), "api/overview?x=1")
    }
    func testLoginHandoff() {
        let exp = Int(Date.now.timeIntervalSince1970) + 86400          // 系统最多只让 cookie 存 400 天，别用太远的日期
        let mid = Data("{\"exp\":\(exp),\"email\":\"a@b.c\"}".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let c = Handoff.cookie(from: URL(string: "kchome://login?token=aa.\(mid).bb-_")!)
        XCTAssertEqual(c?.name, "CF_Authorization"); XCTAssertEqual(c?.value, "aa.\(mid).bb-_"); XCTAssertEqual(c?.domain, RouteKind.outside.base.host())
        XCTAssertEqual(c?.isSecure, true); XCTAssertEqual(c?.expiresDate, Date(timeIntervalSince1970: Double(exp)))
        for bad in ["kchome://login", "kchome://login?token=", "kchome://login?token=a.b", "kchome://login?token=a..b", "https://x/?token=a.b.c"] { XCTAssertNil(Handoff.cookie(from: URL(string: bad)!), bad) }
    }

    /// 每个要查「装没装」的 App 都得登记，不然系统一律答没装；链接要能解析
    @MainActor func testAppLinks() throws {
        let q = Set(try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "LSApplicationQueriesSchemes") as? [String]))
        XCTAssertTrue(q.isSuperset(of: NativeCatalog.schemes), "\(NativeCatalog.schemes.subtracting(q))")
        for l in NativeCatalog.byService.values {
            for a in l { XCTAssertEqual(URL(string: a.open)?.scheme, a.id) }
        }
    }
}
