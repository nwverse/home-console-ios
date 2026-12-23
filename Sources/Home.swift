import Foundation

/// 跟具体某个家有关的东西都从配置里读：地址、应用、页面、设备叫什么。
/// 有 Home.json（自己的，不进仓库）就用它，没有就用 Home.example.json（配 tools/demo.py 的假数据）
enum Home {
    static let c: J = {
        for n in ["Home", "Home.example"] {
            if let u = Bundle.main.url(forResource: n, withExtension: "json"), let d = try? Data(contentsOf: u), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] { return J(o) }
        }
        return J(nil)
    }()

    /// 这边、另一边叫什么；没有第二个家就不显示相关的格子
    static let site = c.site.str ?? "家里", second = c.second.str
    /// 控制台里的接口名跟代码里的不一样时，在 paths 里对上
    static func path(_ p: String) -> String {
        let bare = p.split(separator: "?", maxSplits: 1).map(String.init)
        guard let t = c.paths[bare[0]].str else { return p }
        return bare.count > 1 ? t + "?" + bare[1] : t
    }
    /// 名字对照表，比如 {"192.168.1.1": "路由器"}
    static func names(_ k: String) -> [String: String] { c[k].dict.compactMapValues(\.str) }
    /// 要按顺序显示的名字对照表：[["router", "路由器"], …]
    static func pairs(_ k: String) -> [(String, String)] { pairs(c[k]) }
    static func pairs(_ j: J) -> [(String, String)] { j.arr.compactMap { p in p[0].str.flatMap { a in p[1].str.map { (a, $0) } } } }
    /// 挡着登录页的域名：别的 App 过不去，不拿来给它们填
    static func gated(_ url: String) -> Bool { c.gated.str.map { url.contains($0) } ?? false }
}
