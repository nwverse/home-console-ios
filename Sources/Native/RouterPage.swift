import SwiftUI

/// 软路由：外网、负载、曲线、端口映射、服务
struct RouterPage: View {
    @State private var page = PageData()
    private let live = "api/x/router?part=live", main = "api/x/router?part=main", all = "api/x/router?part=all", day = "api/x/router?part=rrd"

    var body: some View {
        PageShell(key: "rt", main: main, paths: [live], every: 5, slow: [main, all, day], page: page) { n in
            let d = page[main], l = page[live], w = d.wan
            if w.up.bool == false { NoteBar(text: "外网断了", level: .crit) }
            SpanGrid(columns: n) {
                let mem = l.mem.total.num.flatMap { t in l.mem.avail.num.map { (1 - $0 / t) * 100 } }, ct = l.ct_max.num.flatMap { m in l.ct.num.map { $0 / m * 100 } }
                StatTile(label: "外网", value: w.up.bool == true ? "在线" : w.up.bool == false ? "断开" : Fmt.none, note: "已连 \(Fmt.span(w.uptime.num))", level: w.up.bool == false ? .crit : .good)
                StatTile(label: "公网 IP", value: w.ip.str ?? Fmt.none, note: d.wan6.up.bool == true ? "IPv6 也通" : "没有 IPv6")
                StatTile(label: "现在 下行", value: Fmt.mbps(l["if"]["pppoe-wan"].rx.num), note: "上行 " + Fmt.mbps(l["if"]["pppoe-wan"].tx.num))
                StatTile(label: "连接数", value: Fmt.count(l.ct.int), note: "上限 \(Fmt.count(l.ct_max.int))", level: (ct ?? 0) >= 90 ? .crit : (ct ?? 0) >= 70 ? .warn : .good, bar: ct)
                StatTile(label: "CPU", value: Fmt.pct(l.cpu.num), note: "负载 " + (l.load[0].num.map { String(format: "%.2f", $0) } ?? Fmt.none), level: (l.cpu.num ?? 0) >= 90 ? .warn : .good, bar: l.cpu.num)
                StatTile(label: "内存", value: Fmt.pct(mem), level: (mem ?? 0) >= 90 ? .warn : .good, bar: mem)
                StatTile(label: "拿着地址的设备", value: "\(d.leases4.arr.count) 台", note: "含刚离开、地址没到期的")
                StatTile(label: "已开机", value: Fmt.uptime(l.up.num), note: d.board.release.version.str.map { "iStoreOS " + $0 })
            }
            curves
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                forwards(d); upnp(d); services(d); redials(d)
            }
        }
    }

    @ViewBuilder private var curves: some View {
        let h = page[all].hist, t = h.t.arr.compactMap(\.num), r = page[day].series
        let v = { (k: String) in h[k].arr.map(\.num) }, rows = { (k: String, i: Int) in r[k].rows.arr.map { $0[i].num } }
        if !t.isEmpty || r.exists {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                CurveCard(title: "外网速度", unit: "最近 1 小时，Mbps", times: t, curves: [.init(id: "下行", color: Ink.down, values: v("wr")), .init(id: "上行", color: Ink.up, values: v("wt"))]) { Fmt.mbps($0) }
                CurveCard(title: "连接数", unit: "最近 1 小时", times: t, curves: [.init(id: "连接", color: Ink.series[0], values: v("ct"))]) { Fmt.count(Int($0)) }
                CurveCard(title: "延迟", unit: "24 小时，毫秒", times: r.ping_cf.rows.arr.compactMap { $0[0].num }, curves: [.init(id: "Cloudflare", color: Ink.series[0], values: rows("ping_cf", 1)), .init(id: "Google", color: Ink.series[1], values: rows("ping_g", 1))]) { String(format: "%.1f", $0) }
                CurveCard(title: "CPU", unit: "最近 1 小时，%", times: t, curves: [.init(id: "CPU", color: Ink.series[0], values: v("cpu"))], top: 100) { Fmt.pct($0) }
            }
        } else if let e = page.errors[all] { NoteBar(text: "曲线没取到：\(e)") } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
    }

    private func forwards(_ d: J) -> some View {
        let l = d.fw.redirects.arr.filter { $0.src.str == "wan" }
        return Panel(title: "从外面能进来的端口", sub: "\(l.count) 条，手动开的") {
            ForEach(Array(l.enumerated()), id: \.offset) { _, r in
                Line(name: r.dest_name.str ?? r.dest_ip.str ?? "?", value: "\((r.proto.str ?? "").uppercased()) \(r.src_dport.str ?? "") → \(r.dest_port.str ?? r.src_dport.str ?? "")", note: r.name.str)
            }
        }
    }
    private func upnp(_ d: J) -> some View {
        let g = Dictionary(grouping: d.upnp.arr) { "\($0.name.str ?? $0.intaddr.str ?? "?")|\($0.descr.str ?? "没写名字")" }.sorted { $0.key < $1.key }
        return Panel(title: "设备自己开的端口", sub: "UPnP，\(d.upnp.arr.count) 条") {
            if g.isEmpty { Text("现在没有").font(.footnote).foregroundStyle(Ink.sub) }
            ForEach(g, id: \.key) { k, l in
                let p = k.split(separator: "|").map(String.init)
                Line(name: p[0], value: l.compactMap { $0.extport.str }.joined(separator: "、"), note: p.last)
            }
        }
    }
    private func services(_ d: J) -> some View {
        // 只看这些：停了家里就会出问题的
        let must = Home.pairs("routerServices")
        let s = Dictionary(d.services.arr.compactMap { x in x.name.str.map { ($0, x) } }, uniquingKeysWith: { a, _ in a })
        let l = must.compactMap { k, n in s[k].map { (k, n, ($0.running.int ?? 0) > 0) } }, bad = l.filter { !$0.2 }.count
        return Panel(title: "要紧的服务", sub: bad == 0 ? "都在跑" : "\(bad) 个没在跑") {
            ForEach(l, id: \.0) { k, n, on in Line(name: n, value: on ? "在跑" : "没在跑", note: k, health: on ? .good : .crit) }
        }
    }
    private func redials(_ d: J) -> some View {
        let l = d.ppp_events.arr.sorted { ($0.t.num ?? 0) > ($1.t.num ?? 0) }
        return Panel(title: "重新拨号", sub: l.isEmpty ? "没有记录" : "最近 \(l.count) 次") {
            ForEach(Array(l.prefix(8).enumerated()), id: \.offset) { _, e in
                Line(name: Fmt.hm(e.t.num), value: e.ip.str ?? Fmt.none, note: e.ip.str == e.old_ip.str ? "IP 没变" : "原来是 \(e.old_ip.str ?? "?")")
            }
        }
    }
}
