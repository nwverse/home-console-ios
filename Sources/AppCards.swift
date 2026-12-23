import SwiftUI

struct Stat: Identifiable {
    let label: String
    let value: String
    var icon: String?
    var tint: Color = Ink.sub
    var id: String { label }
}

/// 一个应用现在的样子（从接口数据里算出来）
struct AppStatus {
    var health: Health = .unknown
    var stats: [Stat] = []
    var line: String = "没有状态数据"
    var lineWarn = false

    @MainActor init(_ app: HomeApp, _ store: HomeStore) {
        let s = store.resources.services.arr.first { $0.key.str == app.id } ?? J(nil)
        let ok = s.ok.bool
        if ok != nil || s.exists { health = ok == true ? .good : ok == false ? .crit : .unknown }
        if ok == true { line = s.ms.int.map { "正常 · \($0) 毫秒" } ?? "正常" } else if ok == false { line = "打不开" }

        if ok == nil, let cn = app.container {
            let c = store.resources.nas.containers.arr.first { $0.name.str == cn } ?? J(nil)
            if let st = c.state.str {
                let run = st == "running", sick = c.status.str?.contains("unhealthy") == true
                health = run ? (sick ? .warn : .good) : .crit
                line = run ? (sick ? "在跑，但自检没过" : "容器在跑") : "容器停了"
            }
        }

        switch app.id {
        case "jellyfin":
            let c = s.counts
            stats = [Stat(label: "电影", value: Fmt.count(c.MovieCount.int)), Stat(label: "剧集", value: Fmt.count(c.SeriesCount.int)), Stat(label: "单集", value: Fmt.count(c.EpisodeCount.int))]
            if ok == true {
                let playing = s.sessions.arr.filter { $0.playing.bool == true || $0.playing.dict.isEmpty == false }.count
                var bits = [playing > 0 ? "\(playing) 个在播放" : "现在没人在看"]
                if s.scanning.bool == true { bits.append("正在扫库 \(Fmt.pct(s.scan_progress.num ?? 0))") }
                line = bits.joined(separator: " · ")
            }
        case "qbittorrent":
            let st = s.states.dict.mapValues { $0.int ?? 0 }
            func n(_ keys: [String]) -> Int? { ok == true ? keys.reduce(0) { $0 + (st[$1] ?? 0) } : nil }
            stats = [
                Stat(label: "下载中", value: Fmt.count(n(["downloading", "stalledDL", "metaDL", "forcedDL", "forcedMetaDL", "queuedDL", "checkingDL", "allocating"]))),
                Stat(label: "做种", value: Fmt.count(n(["uploading", "stalledUP", "forcedUP", "queuedUP", "checkingUP"]))),
                Stat(label: "下行", value: Fmt.speed(s.dl_speed.num), icon: "arrow.down", tint: Ink.down),
                Stat(label: "上行", value: Fmt.speed(s.up_speed.num), icon: "arrow.up", tint: Ink.up),
            ]
            if ok == true {
                line = "一共 \(Fmt.count(s.torrents.int)) 个任务"
                if let m = st["missingFiles"], m > 0 { line += " · \(m) 个找不到文件"; lineWarn = true }
            }
        case "adguard":
            let d = store.overview.dns
            let rate: Double? = if let q = d.queries.num, let b = d.blocked.num, q > 0 { b / q * 100 } else { nil }
            stats = [Stat(label: "查询", value: Fmt.big(d.queries.int)), Stat(label: "拦截", value: Fmt.big(d.blocked.int)), Stat(label: "拦截率", value: rate.map { String(format: "%.1f%%", $0) } ?? Fmt.none)]
            if d.running.bool == false { health = .crit; line = "没在跑" }
            else if d.protection.bool == false { health = .warn; line = "去广告被关掉了"; lineWarn = true }
            else if ok == true { line = "最近 24 小时" }
        case "unraid":
            let n = store.resources.nas, cs = n.containers.arr
            let vms = n.vms.arr
            stats = [
                Stat(label: "在跑的容器", value: cs.isEmpty ? Fmt.none : "\(cs.filter { $0.state.str == "running" }.count)/\(cs.count)"),
                Stat(label: "虚拟机", value: vms.isEmpty ? Fmt.none : "\(vms.filter { $0.state.str == "running" }.count)/\(vms.count)"),
                Stat(label: "阵列", value: n.array.state.str.map { $0 == "STARTED" ? "已启动" : "没启动" } ?? Fmt.none),
            ]
        case "router":
            if ok == true, let c = store.overview.router.conntrack.int { line = "正常 · \(Fmt.count(c)) 个连接" }
        default: break
        }
        if stats.isEmpty { stats = app.counts.map { k, l in Stat(label: l, value: s.stats[k].num.map { $0 >= 100_000 ? Fmt.big(Int($0)) : Fmt.count(Int($0)) } ?? Fmt.none) } }
        if stats.isEmpty { more(store.resources.app_stats[app.statKey ?? app.id]) }
    }

    /// 其他应用的数字由控制台定时取好：{t, s: [{v, l, f?}], note?, warn?}，f 是数字写法。太久没更新的不显示
    @MainActor private mutating func more(_ a: J) {
        if let t = a.t.num, Date().timeIntervalSince1970 - t > 3 * 3600 { return }
        stats = a.s.arr.prefix(3).compactMap { x in
            guard let l = x.l.str else { return nil }
            let v: String = switch x.f.str {
            case "ago": Fmt.ago(x.v.num)
            case "size": Fmt.size(x.v.num)
            case "temp": Fmt.temp(x.v.num)
            default: x.v.num.map { abs($0) >= 100_000 ? Fmt.big(Int($0)) : Fmt.count(Int($0)) } ?? x.v.str ?? Fmt.none
            }
            return Stat(label: l, value: v)
        }
        if let n = a.note.str, health != .crit { line = n; lineWarn = a.warn.bool ?? false }
    }
}

struct AppIcon: View {
    let app: HomeApp
    var body: some View {
        Group {
            if let s = app.symbol { Image(systemName: s).font(.system(size: 19, weight: .medium)).foregroundStyle(Ink.mint) }
            else { Image("app-" + app.id).resizable().scaledToFit().frame(width: 26, height: 26) }
        }
        .frame(width: 40, height: 40)
        .background(app.darkIcon ? Ink.lightTile : Ink.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct AppCard: View {
    let app: HomeApp
    @Environment(HomeStore.self) private var store
    @Environment(Opener.self) private var opener
    @Environment(AppLinks.self) private var links

    private func tap() {
        if let a = links.target(app.id) { links.launch(a) { opener.open(app, route: store.route) } } else { opener.open(app, route: store.route) }
    }
    var body: some View {
        let st = AppStatus(app, store)
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 9) {
                    AppIcon(app: app)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(app.name).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text)
                            if links.target(app.id) != nil { Image(systemName: "arrow.up.forward").font(.caption2.weight(.bold)).foregroundStyle(Ink.mint) }
                        }
                        Text(app.desc).font(.caption).foregroundStyle(Ink.sub)
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                    Spacer(minLength: 0)
                    StatusDot(health: st.health).padding(.top, -3).padding(.trailing, -5).padding(.leading, -7)
                }
                if !st.stats.isEmpty { StatRow(stats: st.stats, tight: !app.wide && st.stats.count > 2).padding(.top, 12) }
                Spacer(minLength: 10)
                Text(st.line).font(.caption).foregroundStyle(st.health == .crit ? Ink.crit : st.lineWarn || st.health == .warn ? Ink.warn : Ink.sub)
                    .digits().lineLimit(2).multilineTextAlignment(.leading)
            }
            .card()
        }
        .buttonStyle(PressStyle())
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contextMenu { menu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(app.name)，\(app.desc)")
        .accessibilityValue(([st.health.word] + st.stats.map { "\($0.label) \($0.value)" } + [st.line]).joined(separator: "，"))
        .accessibilityHint(links.target(app.id).map { "点两下跳到 \($0.name)，长按可以换" } ?? "点两下打开，长按可以换地址")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("app-" + app.id)
    }

    @ViewBuilder private var menu: some View {
        let ready = links.ready(app.id)
        if !ready.isEmpty {
            Section("点一下时用") {
                ForEach(ready) { a in choice(a.id, a.name) }
                choice(AppLinks.web, "网页")
            }
        } else if let a = links.options(app.id).first {
            Section { Button("装 \(a.name)，以后直接跳过去", systemImage: "arrow.down.app") { links.install(a) } }
        }
        Section("选一个地址打开") {
            ForEach(app.addresses, id: \.name) { a in
                Button { opener.open(a.url) } label: {
                    Label(a.name, systemImage: a.symbol)
                    Text(a.url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))
                }
            }
        }
        if app.video {
            Section { Text("在外面看片请用 Tailscale 地址，外面地址只能浏览") }
        }
        if let u = app.address(store.route) {
            Section {
                Button("用 Safari 打开", systemImage: "safari") { opener.safari(u) }
                Button("复制地址", systemImage: "doc.on.doc") { UIPasteboard.general.string = u }
            }
        }
    }
}

private extension AppCard {
    func choice(_ id: String, _ name: String) -> some View {
        Button { links.choose(app.id, id) } label: { if links.choice(app.id) == id { Label(name, systemImage: "checkmark") } else { Text(name) } }
    }
}

struct StatRow: View {
    let stats: [Stat]
    var tight = false          // 窄卡片放三个数，统一用小一号的字
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let l = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        l {
            ForEach(stats) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.value).font(.system(tight ? .subheadline : .title3, design: .rounded, weight: .semibold)).foregroundStyle(Ink.text).digits()
                        .lineLimit(1).minimumScaleFactor(0.55)
                    HStack(spacing: 3) {
                        if let i = s.icon { Image(systemName: i).font(.system(size: 9, weight: .bold)).foregroundStyle(s.tint) }
                        Text(s.label).font(.caption2).foregroundStyle(Ink.sub).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.98 : 1).opacity(c.isPressed ? 0.85 : 1).animation(.easeOut(duration: 0.15), value: c.isPressed)
    }
}
