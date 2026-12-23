import Foundation

struct HomeApp: Identifiable {
    let id: String
    let name: String
    let desc: String
    var lan: String?
    var ext: String?
    var ts: String?
    var symbol: String?          // 没有自带图标时用的系统符号
    var container: String?       // 控制台没单独探测它时，看 NAS 上同名容器
    var wide = false             // 有几个大数字，卡片占两格
    var video = false            // 外面地址不能放视频
    var statKey: String?         // 数字在 app_stats 里的名字，不写就是 id
    var counts: [(String, String)] = []     // 探测结果的 stats 里有现成的数时，显示哪几个：[["song_count", "首歌"]]
    var darkIcon = false         // 图标是深色的，要垫浅底

    /// 按现在走的路挑地址
    func address(_ route: RouteKind?) -> String? {
        switch route {
        case .tailscale: ts ?? ext
        case .outside: ext ?? ts
        default: lan ?? ext
        }
    }
    var addresses: [(name: String, symbol: String, url: String)] {
        [("家里", "house", lan), ("外面", "globe", ext), ("Tailscale", "point.3.connected.trianglepath.dotted", ts)]
            .compactMap { n, s, u in u.map { (n, s, $0) } }
    }
}

struct AppGroup: Identifiable {
    let name: String
    let apps: [HomeApp]
    var id: String { name }
}

/// 应用和页面都写在配置里（Home.json 的 apps、sites）
enum Catalog {
    static let groups: [AppGroup] = Home.c.apps.arr.compactMap { g in
        g.name.str.map { n in
            AppGroup(name: n, apps: g.apps.arr.compactMap { a in
                guard let id = a.id.str, let name = a.name.str else { return nil }
                return HomeApp(id: id, name: name, desc: a.desc.str ?? "", lan: a.lan.str, ext: a.ext.str, ts: a.ts.str, symbol: a.symbol.str, container: a.container.str,
                               wide: a.wide.bool ?? false, video: a.video.bool ?? false, statKey: a.stats.str, counts: Home.pairs(a.counts), darkIcon: a.darkIcon.bool ?? false)
            })
        }
    }
    static let allApps = groups.flatMap(\.apps)
}

// MARK: 控制台的各个页面（网页版是 <地址>/#<id>）

struct Site: Identifiable {
    let id: String
    let name: String
    let groups: [WebPageGroup]
}

struct WebPageItem: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let native: String          // 用哪种原生页，不写就是 id
}

struct WebPageGroup: Identifiable {
    let name: String
    let pages: [WebPageItem]
    var id: String { name }
}

enum Pages {
    static let sites: [Site] = Home.c.sites.arr.compactMap { s in
        guard let id = s.id.str, let name = s.name.str else { return nil }
        return Site(id: id, name: name, groups: s.groups.arr.compactMap { g in
            g.name.str.map { WebPageGroup(name: $0, pages: g.pages.arr.compactMap { p in
                guard let k = p.id.str, let n = p.name.str else { return nil }
                return WebPageItem(id: k, name: n, symbol: p.symbol.str ?? "doc", native: p.native.str ?? k)
            }) }
        })
    }
    private static let all = sites.flatMap(\.groups).flatMap(\.pages)
    static func groups(_ site: String) -> [WebPageGroup] { (sites.first { $0.id == site } ?? sites.first)?.groups ?? [] }
    static func item(_ key: String) -> WebPageItem? { all.first { $0.id == key } }
    /// 某种原生页在配置里的 id
    static func key(_ native: String) -> String { all.first { $0.native == native }?.id ?? native }
}
