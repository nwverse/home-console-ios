import SwiftUI

/// 手机上能接手某个服务的 App
struct NativeApp: Identifiable, Hashable {
    enum Source: Hashable { case store(Int), testflight }     // 从哪装
    let id: String          // 也是用来查装没装的 scheme
    let name: String
    let open: String        // 点开时用的链接
    let source: Source
    var setup: String?      // 能带上服务器地址的链接，{url} 换成地址
    var note: String?
}

enum NativeCatalog {
    // 链接格式都查过各 App 的源码（2026-12-23）；没有公开入口的（Panels、Möbius Sync、Deco、Moonlight…）不列，免得点了没反应
    private static let dashboarr = { (page: String) in NativeApp(id: "dashboarr", name: "Dashboarr", open: "dashboarr:///" + page, source: .store(6_762_170_117), note: "一个 App 管好几个服务，每个要各填一次地址") }
    /// 自己写的 App 在配置的 openers 里加，scheme 还要写进 Private/Local.xcconfig 的 EXTRA_SCHEME_1、2
    static let byService = known.merging(Home.c.openers.dict.mapValues { $0.arr.compactMap { a in
        a.id.str.map { NativeApp(id: $0, name: a.name.str ?? $0, open: a.open.str ?? $0 + "://", source: a.store.int.map { .store($0) } ?? .testflight, note: a.note.str) }
    } }) { $1 + $0 }
    private static let known: [String: [NativeApp]] = [
        "jellyfin": [
            NativeApp(id: "swiftfin", name: "Swiftfin", open: "swiftfin://", source: .store(1_604_098_728)),
            NativeApp(id: "infuse", name: "Infuse", open: "infuse://", source: .store(1_136_220_934)),
            NativeApp(id: "streamyfin", name: "Streamyfin", open: "streamyfin://", source: .store(6_593_660_679), setup: "streamyfin://login?apiUrl={url}", note: "能自动填好服务器地址"),
        ],
        "qbittorrent": [NativeApp(id: "qremote", name: "qRemote", open: "qremote://", source: .store(6_756_276_747))],
        "sonarr": [NativeApp(id: "ruddarr", name: "Ruddarr", open: "ruddarr://calendar", source: .store(6_476_240_130)), dashboarr("calendar")],
        "prowlarr": [dashboarr("indexers")],
        "bazarr": [dashboarr("bazarr")],
        "adguard": [dashboarr("adguard")],
        "unraid": [dashboarr("unraid")],
        "vaultwarden": [NativeApp(id: "bitwarden", name: "Bitwarden", open: "bitwarden://", source: .store(1_137_397_744), note: "登录前先在「自托管」里填地址")],
    ]
    static var schemes: Set<String> { Set(byService.values.joined().map(\.id)) }
}

/// 装了哪些、每个服务点开时用哪个
@MainActor @Observable
final class AppLinks {
    private(set) var installed: Set<String> = []
    private var chosen: [String: String] = UserDefaults.standard.dictionary(forKey: "openWith") as? [String: String] ?? [:]
    static let web = "web"

    init() { scan() }
    func scan() {
        var s = Set(NativeCatalog.schemes.filter { URL(string: $0 + "://").map(UIApplication.shared.canOpenURL) == true })
        #if DEBUG
        if let e = ProcessInfo.processInfo.environment["KC_APPS"] { s = Set(e.split(separator: ",").map(String.init)) }
        #endif
        if s != installed { installed = s }
    }
    func options(_ service: String) -> [NativeApp] { NativeCatalog.byService[service] ?? [] }
    func ready(_ service: String) -> [NativeApp] { options(service).filter { installed.contains($0.id) } }
    /// 点一下会跳去的 App；nil 就开网页。没选过时用装了的第一个
    func target(_ service: String) -> NativeApp? {
        let c = chosen[service]
        if c == Self.web { return nil }
        let r = ready(service)
        return r.first { $0.id == c } ?? r.first
    }
    func choice(_ service: String) -> String { target(service)?.id ?? Self.web }
    func choose(_ service: String, _ id: String) {
        chosen[service] = id
        UserDefaults.standard.set(chosen, forKey: "openWith")
    }
    func launch(_ a: NativeApp, orElse web: @escaping @MainActor () -> Void) {
        guard let u = URL(string: a.open) else { return web() }
        UIApplication.shared.open(u) { ok in if !ok { Task { @MainActor in self.scan(); web() } } }
    }
    func install(_ a: NativeApp) {
        switch a.source {
        case .store(let n): if let u = URL(string: "https://apps.apple.com/app/id\(n)") { UIApplication.shared.open(u) }
        case .testflight: if let u = URL(string: "itms-beta://") { UIApplication.shared.open(u) { ok in if !ok { UIApplication.shared.open(URL(string: "https://apps.apple.com/app/id899247664")!) } } }
        }
    }
    /// 带着服务器地址打开
    func setUp(_ a: NativeApp, url: String) {
        guard let t = a.setup, let e = url.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let u = URL(string: t.replacingOccurrences(of: "{url}", with: e)) else { return }
        UIApplication.shared.open(u)
    }
}

/// 设置里的「对应的 App」：装没装、点开用哪个、把地址配过去
struct AppLinksView: View {
    @Environment(AppLinks.self) private var links
    @Environment(\.scenePhase) private var phase
    private var services: [HomeApp] { Catalog.allApps.filter { !links.options($0.id).isEmpty } }

    var body: some View {
        List {
            Section {} footer: { Text("手机上装了对应的 App，点一下就直接跳过去；没装就开网页。第一次用要在那个 App 里填一次服务器地址，下面能直接复制。") }
            ForEach(services) { s in
                Section(s.name) {
                    if !links.ready(s.id).isEmpty {
                        Picker("点开时用", selection: Binding(get: { links.choice(s.id) }, set: { links.choose(s.id, $0) })) {
                            ForEach(links.ready(s.id)) { Text($0.name).tag($0.id) }
                            Text("网页").tag(AppLinks.web)
                        }
                    }
                    ForEach(links.options(s.id)) { a in row(a, s) }
                    if links.options(s.id).contains(where: { $0.source != .testflight }) { address(s) }
                }
                .listRowBackground(Ink.card)
            }
        }
        .scrollContentBackground(.hidden).background(Ink.page)
        .navigationTitle("对应的 App").navigationBarTitleDisplayMode(.inline)
        .onAppear { links.scan() }
        .onChange(of: phase) { _, p in if p == .active { links.scan() } }
    }
    private func row(_ a: NativeApp, _ s: HomeApp) -> some View {
        let has = links.installed.contains(a.id)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.name).foregroundStyle(Ink.text)
                if let n = a.note { Text(n).font(.caption).foregroundStyle(Ink.sub) }
            }
            Spacer(minLength: 8)
            if has {
                if a.setup != nil, let u = home(s) { Button("填好地址打开") { links.setUp(a, url: u) }.buttonStyle(.bordered).font(.footnote) }
                Text("已装").font(.footnote).foregroundStyle(Ink.good)
            } else { Button(a.source == .testflight ? "去 TestFlight" : "去装") { links.install(a) }.buttonStyle(.bordered).font(.footnote).accessibilityLabel("去装 \(a.name)") }
        }
    }
    /// 给别的 App 填的地址：外面的地址有登录页挡着，它们过不去，只给家里和 Tailscale 的
    private func home(_ s: HomeApp) -> String? { [s.lan, s.ts].compactMap { $0 }.first { !Home.gated($0) } }
    @ViewBuilder private func address(_ s: HomeApp) -> some View {
        let l = [("家里的地址", s.lan), ("Tailscale 地址", s.ts)].compactMap { n, u in u.map { (n, $0) } }.filter { !Home.gated($0.1) }
        ForEach(l, id: \.0) { n, u in CopyRow(name: n, value: u) }
    }
}

struct CopyRow: View {
    let name: String
    let value: String
    @State private var done = false
    var body: some View {
        Button {
            UIPasteboard.general.string = value
            done = true
            Task { try? await Task.sleep(for: .seconds(1.6)); done = false }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(name).font(.caption).foregroundStyle(Ink.sub); Text(value).font(.footnote).foregroundStyle(Ink.text).digits() }
                Spacer()
                Label(done ? "已复制" : "复制", systemImage: done ? "checkmark" : "doc.on.doc").font(.footnote).foregroundStyle(Ink.mint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
