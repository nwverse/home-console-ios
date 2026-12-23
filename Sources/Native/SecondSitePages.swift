import SwiftUI

/// 另一个家的概览：路由、和这边的线路、QNAP、要留意的
struct SecondSitePage: View {
    @State private var page = PageData()
    private let sum = Home.path("api/x/second?part=summary"), live = Home.path("api/x/second?part=live"), all = Home.path("api/x/second?part=all"), name = Home.second ?? "那边"

    var body: some View {
        PageShell(key: "s2-ov", main: sum, paths: [sum, live], every: 15, slow: [all], page: page) { n in
            let s = page[sum], l = page[live].now, a = page[all], h = page[live].hist, p = a.link.ping
            if page[live].ok.bool == false || (page[live].age.num ?? 0) > 300 { NoteBar(text: "\(name)路由器的读数是 \(Fmt.span(page[live].age.num))前的，可能连不上") }
            SpanGrid(columns: n) {
                let mem = l.mem.total.num.flatMap { t in l.mem.avail.num.map { (1 - $0 / t) * 100 } }
                StatTile(label: "外网", value: a.router.wan.up.bool == false ? "断开" : a.exists ? "在线" : Fmt.none, note: a.router.wan.ip.str, level: a.router.wan.up.bool == false ? .crit : .good)
                StatTile(label: "现在 下行", value: Fmt.mbps(l.wan.down.num), note: "上行 " + Fmt.mbps(l.wan.up.num))
                StatTile(label: "到\(Home.site)", value: p.avg.num.map { String(format: "%.0f 毫秒", $0) } ?? (a.exists ? "不通" : Fmt.none), note: "丢包 \(Fmt.pct(p.loss.num))", level: a.exists && p.avg.num == nil ? .crit : (p.loss.num ?? 0) > 0 ? .warn : .good)
                StatTile(label: "连接数", value: Fmt.count(l.ct.int), note: "上限 \(Fmt.count(a.router.host.ct_max.int))")
                StatTile(label: "路由器 CPU", value: Fmt.pct(l.cpu.num), note: "内存 \(Fmt.pct(mem))", bar: l.cpu.num)
                StatTile(label: "QNAP CPU", value: Fmt.pct(a.qnap.cpu.num), note: "内存 \(Fmt.pct(a.qnap.mem_pct.num)) · \(Fmt.temp(a.qnap.temp.cpu.num))", bar: a.qnap.cpu.num)
                StatTile(label: "在线设备", value: a.exists ? "\(a.devices.arr.filter { $0.online.bool == true }.count) 台" : Fmt.none, note: a.exists ? "一共 \(a.devices.arr.count) 台" : nil)
                StatTile(label: "路由器已开机", value: Fmt.uptime(l.uptime.num))
            }
            CurveCard(title: "外网速度", unit: "最近 1 小时，Mbps", times: h.t.arr.compactMap(\.num), curves: [.init(id: "下行", color: Ink.down, values: h.wd.arr.map(\.num)), .init(id: "上行", color: Ink.up, values: h.wu.arr.map(\.num))]) { Fmt.mbps($0) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) { alerts(s); volumes(a); disks(a); lines(a); services(a) }
        }
    }
    private func alerts(_ s: J) -> some View {
        let l = s.alerts.arr
        return Panel(title: "要留意的", sub: l.isEmpty ? "没有" : "\(l.count) 件") {
            ForEach(Array(l.enumerated()), id: \.offset) { _, a in
                Label { Text(a.msg.str ?? "").foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(a.st.str == "crit" ? Ink.crit : Ink.warn) }.font(.footnote)
            }
        }
    }
    private func volumes(_ a: J) -> some View {
        Panel(title: "QNAP 空间") {
            ForEach(Array(a.vols.arr.enumerated()), id: \.offset) { _, v in vol(v.name.str ?? "?", v, v.raid0.bool == true ? "RAID 0，坏一块盘就全没了" : v.raid_type.str) }
            ForEach(Array(a.ext.arr.enumerated()), id: \.offset) { _, v in vol("移动硬盘 " + (v.model.str ?? ""), v, nil) }
        }
    }
    @ViewBuilder private func vol(_ n: String, _ v: J, _ note: String?) -> some View {
        if let s = v.size.num, s > 0, let f = v.free.num {
            VStack(alignment: .leading, spacing: 4) {
                Meter(label: n, value: (s - f) / s * 100, text: "剩 \(Fmt.size(f))，共 \(Fmt.size(s))")
                if let note { Text(note).font(.caption).foregroundStyle(Ink.sub) }
            }
        }
    }
    private func disks(_ a: J) -> some View {
        Panel(title: "QNAP 硬盘") {
            ForEach(Array(a.disks.arr.enumerated()), id: \.offset) { _, d in
                let bad = (d.realloc.int ?? 0) + (d.pending.int ?? 0), ok = d.smart.str == "GOOD"
                Line(name: "\(d.bay.int ?? 0) 号盘 · \(Fmt.size(d.bytes.num))", value: Fmt.temp(d.temp.num), note: [d.model.str, d.poh.num.map { "用了 \(String(format: "%.1f", $0 / 8760)) 年" }, bad > 0 ? "坏扇区 \(bad) 个" : nil].compactMap { $0 }.joined(separator: " · "), health: !ok ? .crit : bad > 0 ? .warn : .good)
            }
        }
    }
    private func lines(_ a: J) -> some View {
        Panel(title: "和中转机的线路", sub: "\(name)这头测的") {
            ForEach(Array(a.link.lines.arr.enumerated()), id: \.offset) { _, l in
                let loss = l.sh.loss.num ?? 0
                Line(name: l.name.str ?? "?", value: (l.sh.avg.num.map { String(format: "%.0f 毫秒", $0) } ?? "不通") + (loss > 0 ? " · 丢 \(Fmt.pct(loss))" : ""), health: l.sh.avg.num == nil ? .crit : loss > 0 ? .warn : .good)
            }
        }
    }
    private func services(_ a: J) -> some View {
        Panel(title: "QNAP 上的服务") {
            ForEach(Array(a.svc.arr.enumerated()), id: \.offset) { _, s in Line(name: s.name.str ?? "?", value: s.running.bool == true ? "在跑" : "没在跑", health: s.running.bool == true ? .good : .unknown) }
            ForEach(Array(a.containers.arr.enumerated()), id: \.offset) { _, c in Line(name: c.name.str ?? "?", value: c.state.str == "running" ? "在跑" : "停着", note: "容器", health: c.state.str == "running" ? .good : .unknown) }
        }
    }
}

/// 另一个家的设备：谁在线、延迟，最近上下线
struct SecondSiteDevicesPage: View {
    @State private var page = PageData()
    private let path = Home.path("api/x/second?part=router")

    var body: some View {
        PageShell(key: "s2-dev", main: path, paths: [path], every: 30, page: page) { n in
            let d = page[path], l = d.devices.arr, on = l.filter { $0.online.bool == true }, off = l.filter { $0.online.bool != true }
            if let a = d.router_age.num, a > 300 { NoteBar(text: "读数是 \(Fmt.span(a))前的，\(Home.second ?? "那边")的路由器可能连不上") }
            SpanGrid(columns: n == 1 ? 1 : 3) {
                StatTile(label: "在线", value: "\(on.count) 台"); StatTile(label: "不在线", value: "\(off.count) 台")
                StatTile(label: "最近上下线", value: "\(d.events.arr.filter { ($0.t.num ?? 0) > Date().timeIntervalSince1970 - 86400 }.count) 次", note: "24 小时")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                Panel(title: "在线的") { ForEach(Array(on.sorted { order($0) < order($1) }.enumerated()), id: \.offset) { _, x in row(x) } }
                VStack(spacing: 12) {
                    Panel(title: "不在线的") {
                        if off.isEmpty { Text("都在线").font(.footnote).foregroundStyle(Ink.sub) }
                        ForEach(Array(off.enumerated()), id: \.offset) { _, x in row(x) }
                    }
                    events(d, l)
                }
            }
        }
    }
    private func order(_ x: J) -> String { "\(["qnap": 0, "pc": 1, "kvm": 2, "ap": 3, "iot": 4, "other": 5][x.kind.str ?? ""] ?? 6)" + name(x) }
    private func name(_ x: J) -> String { x.label.str ?? x.host.str ?? "没认出来的设备" }
    private func row(_ x: J) -> some View {
        let kinds = ["qnap": "NAS", "pc": "电脑", "kvm": "远程控制", "ap": "路由器", "iot": "智能家居", "ct": "QNAP 里的容器"], up = x.online.bool == true, loss = x.loss.num ?? 0
        return Line(name: name(x), value: up ? (x.rtt.num.map { String(format: $0 < 10 ? "%.1f 毫秒" : "%.0f 毫秒", $0) } ?? "在线") + (loss > 0 ? " · 丢 \(Fmt.pct(loss))" : "") : "上次 \(Fmt.ago(x.last_on.num))",
                    note: [kinds[x.kind.str ?? ""], x.ip.str].compactMap { $0 }.joined(separator: " · "), health: up ? (loss > 0 ? .warn : .good) : .unknown)
    }
    private func events(_ d: J, _ l: [J]) -> some View {
        let names = Dictionary(l.compactMap { x in x.key.str.map { ($0, name(x)) } }, uniquingKeysWith: { a, _ in a })
        let all = Dictionary(grouping: d.events.arr) { $0.k.str ?? $0.ip.str ?? "?" }.values.map { $0.sorted { ($0.t.num ?? 0) > ($1.t.num ?? 0) } }
        let e = all.sorted { ($0[0].t.num ?? 0) > ($1[0].t.num ?? 0) }.prefix(15)
        return Panel(title: "上线和下线") {
            ForEach(Array(e.enumerated()), id: \.offset) { _, g in
                let x = g[0], on = x.on.bool == true
                Line(name: names[x.k.str ?? ""] ?? x.name.str ?? x.ip.str ?? "?", value: "\(Fmt.hm(x.t.num)) \(on ? "上线" : "下线")", note: [x.ip.str, g.count > 1 ? "从 \(Fmt.hm(g.last?.t.num)) 起来回 \(g.count) 次" : nil].compactMap { $0 }.joined(separator: " · "), health: on ? .good : .unknown)
            }
        }
    }
}
