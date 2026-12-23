import Foundation

/// 三条连回家的路，按这个顺序挑第一条通的
enum RouteKind: String, CaseIterable, Identifiable {
    case lan, tailscale, outside
    var id: String { rawValue }
    var name: String {
        switch self {
        case .lan: "家里局域网"
        case .tailscale: "Tailscale"
        case .outside: "外面"
        }
    }
    var symbol: String {
        switch self {
        case .lan: "house"
        case .tailscale: "point.3.connected.trianglepath.dotted"
        case .outside: "globe"
        }
    }
    /// 没配的路给一个永远连不上的地址，挑路时会跳过
    var base: URL { Config.bases[self] ?? URL(string: "https://not-set.invalid")! }
    static var active: [RouteKind] { allCases.filter { Config.bases[$0] != nil } }
    var timeout: TimeInterval {
        switch self {
        case .lan: 2.5
        case .tailscale: 5
        case .outside: 10
        }
    }
}

enum Config {
    static let bases: [RouteKind: URL] = {
        var b: [RouteKind: String] = [:]
        for k in RouteKind.allCases { b[k] = Home.c.routes[k.rawValue].str }
        #if DEBUG
        // 只给模拟器测试用：换成假地址来试断网、接口失败、没登录
        let env = ProcessInfo.processInfo.environment
        for (k, v) in [(RouteKind.lan, "KC_LAN"), (.tailscale, "KC_TS"), (.outside, "KC_EXT")] { if let s = env[v] { b[k] = s } }
        #endif
        return b.compactMapValues(URL.init(string:))
    }()
}

enum NetError: Error, Equatable {
    case needLogin, http(Int), badData, unreachable(String)
    var text: String {
        switch self {
        case .needLogin: "需要登录"
        case .http(let c): "控制台报错（\(c)）"
        case .badData: "返回的内容看不懂"
        case .unreachable(let s): s
        }
    }
}

struct ActError: Error { let text: String }

final class Net: NSObject, URLSessionTaskDelegate {
    static let shared = Net()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        c.httpCookieStorage = .shared
        c.waitsForConnectivity = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// 只读 GET。外面的地址没登录时，Cloudflare 会返回 401 或跳到登录页
    func get(_ kind: RouteKind, _ path: String, timeout: TimeInterval) async throws -> (J, Data) {
        var r = URLRequest(url: URL(string: kind.base.absoluteString + "/" + path) ?? kind.base, timeoutInterval: timeout)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: r) }
        catch let e as URLError {
            switch e.code {
            case .timedOut: throw NetError.unreachable("没有回应")
            case .notConnectedToInternet, .dataNotAllowed: throw NetError.unreachable("手机没联网，或没给本地网络权限")
            case .cancelled: throw CancellationError()
            default: throw NetError.unreachable("连不上")
            }
        }
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if kind == .outside {
            let html = http?.mimeType?.contains("html") == true
            if code == 401 || code == 403 || (300..<400).contains(code) || (code == 200 && html) { throw NetError.needLogin }
        }
        guard code == 200 else { throw NetError.http(code) }
        guard let j = J.envelope(data) else { throw NetError.badData }
        return (j, data)
    }

    /// 会改东西的操作：控制台只认外面的域名（在家也是），其他地址只能看
    func act(_ body: [String: Any]) async throws -> String {
        var r = URLRequest(url: RouteKind.outside.base.appending(path: "api/action"), timeoutInterval: 110)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("1", forHTTPHeaderField: "X-KC-Action")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: r) } catch { throw ActError(text: "没有收到回应，机器可能已经执行了，先看一下状态") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = J(try? JSONSerialization.jsonObject(with: data))
        if (300..<400).contains(code) || code == 401 { throw NetError.needLogin }
        guard code == 200, j.ok.bool == true else { throw ActError(text: j.error.str ?? "控制台报错（\(code)）") }
        return j.message.str ?? "好了"
    }

    // 不跟着跳到登录页，直接把跳转本身交回去判断
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse,
                    newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
