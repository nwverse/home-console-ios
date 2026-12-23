import SwiftUI

/// 概览：外网、流量、DNS、NAS、另一个家、延迟、服务、要留意的
struct OverviewPage: View {
    @State private var page = PageData()
    @Environment(Router.self) private var router
    private let ov = "api/overview", nas = "api/x/nas?part=ov", rt = "api/x/router?part=summary", sh = Home.path("api/x/second?part=summary")

    var body: some View {
        PageShell(key: "ov", main: ov, paths: [ov, nas, rt] + (Home.second == nil ? [] : [sh]), page: page) { n in
            let d = page[ov], x = page[nas]
            SpanGrid(columns: n) { stats(d, x) }
            wan(d)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                summary(page[rt], fallback: "软路由", go: Pages.key("rt"))
                if let s = Home.second { summary(page[sh], fallback: s, go: Pages.key("s2-ov")) }
                alerts(d)
                ping(d.nas.ping)
                services(d)
                devices(d)
            }
        }
    }

    @ViewBuilder private func stats(_ d: J, _ x: J) -> some View {
        let w = d.wan, s = d.nas.ping[Home.c.secondPing.str ?? "second"], disks = x.nas.disks.arr
        StatTile(label: "公网 IP", value: w.ip.str ?? Fmt.none, note: w.up.bool == false ? "外网断了" : "已连 \(Fmt.span(w.uptime.num))", level: w.up.bool == false ? .crit : .good)
        StatTile(label: "外网流量 今天", value: "↓ " + Fmt.size(x.wan.today.down.num), note: "↑ \(Fmt.size(x.wan.today.up.num)) · 24 小时 ↓ \(Fmt.size(x.wan.h24.down.num))")
        StatTile(label: "DNS 今天", value: Fmt.big(x.dns_today.queries.int) + " 次", note: "拦了 \(Fmt.count(x.dns_today.blocked.int)) 次")
        if let other = Home.second { StatTile(label: "\(Home.site) ↔ \(other)", value: s.avg.num.map { String(format: "%.0f 毫秒", $0) } ?? "不通", note: "丢包 \(Fmt.pct(s.loss.num))", level: s.avg.num == nil ? .crit : (s.loss.num ?? 0) > 0 ? .warn : .good) }
        StatTile(label: "NAS", value: "CPU " + Fmt.pct(d.nas.cpu.num), note: "内存 \(Fmt.pct(d.nas.mem.num)) · \(Fmt.temp(d.nas.temps.coretemp.num))", bar: d.nas.cpu.num)
        StatTile(label: "NAS 硬盘", value: x.nas.st.str == "good" ? "正常" : x.nas.st.str == nil ? Fmt.none : "要留意",
             note: x.nas.issues.arr.compactMap(\.str).first ?? disks.map { "\($0.name.str ?? "?") \(Fmt.temp($0.temp.num))" }.joined(separator: " · "),
             level: x.nas.st.str == "good" ? .good : x.nas.st.str == "crit" ? .crit : x.nas.st.str == nil ? .unknown : .warn)
        StatTile(label: "全家流量 24 小时", value: "↓ " + Fmt.size(d.traffic.down.num), note: "↑ \(Fmt.size(d.traffic.up.num)) · \(d.traffic.devices.arr.count) 台设备")
        StatTile(label: "连接数", value: Fmt.count(d.router.conntrack.int), note: "上限 \(Fmt.count(d.router.conntrack_max.int))")
    }

    private func wan(_ d: J) -> some View {
        let s = d.wan.series.arr
        return CurveCard(title: "外网速度", unit: "最近 1 小时，Mbps", times: s.compactMap { $0[0].num }, curves: [
            .init(id: "下行", color: Ink.down, values: s.map { $0[1].num }), .init(id: "上行", color: Ink.up, values: s.map { $0[2].num })]) { Fmt.mbps($0) }
    }

    private func health(_ s: String?) -> Health { switch s { case "good": .good; case "warn": .warn; case "crit": .crit; default: .unknown } }

    @ViewBuilder private func summary(_ s: J, fallback: String, go: String) -> some View {
        if s.exists {
            Panel(title: s.title.str ?? fallback, sub: s.sub.str) {
                ForEach(Array(s["items"].arr.enumerated()), id: \.offset) { _, i in Line(name: i.k.str ?? "", value: i.v.str ?? Fmt.none, health: health(i.st.str)) }
                Button("看详细") { router.go(page: go) }.font(.footnote)
            }
        }
    }

    private func alerts(_ d: J) -> some View {
        let l = d.alerts.arr.sorted { ($0.resolved.bool == true ? 1 : 0, -($0.t.num ?? 0)) < ($1.resolved.bool == true ? 1 : 0, -($1.t.num ?? 0)) }
        let open = l.filter { $0.resolved.bool != true }.count
        return Panel(title: "要留意的", sub: l.isEmpty ? "最近 24 小时没有" : open == 0 ? "都恢复了" : "\(open) 条没恢复") {
            ForEach(Array(l.prefix(8).enumerated()), id: \.offset) { _, a in
                let ok = a.resolved.bool == true
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: ok ? "checkmark.circle" : "exclamationmark.triangle.fill").foregroundStyle(ok ? Ink.sub : a.level.str == "crit" ? Ink.crit : Ink.warn).font(.caption)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.msg.str ?? "").foregroundStyle(ok ? Ink.sub : Ink.text).fixedSize(horizontal: false, vertical: true)
                        Text([a.src.str, Fmt.hm(a.t.num), ok ? a.why.str : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.sub)
                    }
                }
                .font(.footnote).accessibilityElement(children: .combine)
            }
        }
    }

    private func ping(_ p: J) -> some View {
        Panel(title: "延迟和丢包", sub: "NAS 每 30 秒测一次") {
            ForEach(Home.pairs("pings"), id: \.0) { k, n in
                if p[k].exists {
                    let loss = p[k].loss.num ?? 0
                    Line(name: n, value: (p[k].avg.num.map { String(format: $0 < 10 ? "%.1f 毫秒" : "%.0f 毫秒", $0) } ?? "不通") + (loss > 0 ? " · 丢 \(Fmt.pct(loss))" : ""), health: p[k].avg.num == nil || loss >= 100 ? .crit : loss > 0 ? .warn : .good)
                }
            }
        }
    }

    private func services(_ d: J) -> some View {
        let names = Home.names("services")
        let l = d.nas.services.dict.sorted { ($0.value.bool == true ? 1 : 0, $0.key) < ($1.value.bool == true ? 1 : 0, $1.key) }
        let bad = l.filter { $0.value.bool == false }.count
        return Panel(title: "NAS 上的服务", sub: bad == 0 ? "都正常" : "\(bad) 个没开或不通") {
            ForEach(l, id: \.key) { k, v in Line(name: names[k] ?? k, value: v.bool == true ? "正常" : "没开或不通", health: v.bool == true ? .good : .warn) }
            ForEach(Array(d.nas.playing.arr.enumerated()), id: \.offset) { _, p in Line(name: p.playing.str ?? "正在播放", value: p.user.str ?? "") }
        }
    }

    private func devices(_ d: J) -> some View {
        let l = d.traffic.devices.arr.sorted { ($0.down.num ?? 0) + ($0.up.num ?? 0) > ($1.down.num ?? 0) + ($1.up.num ?? 0) }.prefix(8), top = l.first.map { ($0.down.num ?? 0) + ($0.up.num ?? 0) } ?? 1
        return Panel(title: "用流量最多的设备", sub: "24 小时") {
            ForEach(Array(l.enumerated()), id: \.offset) { _, v in
                VStack(alignment: .leading, spacing: 4) {
                    Line(name: v.name.str ?? v.dev.str ?? "?", value: "↓ \(Fmt.size(v.down.num)) · ↑ \(Fmt.size(v.up.num))")
                    Bar(value: ((v.down.num ?? 0) + (v.up.num ?? 0)) / max(top, 1) * 100, color: Ink.down)
                }
            }
        }
    }
}
