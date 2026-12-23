import SwiftUI

/// 渲染机：现在在渲什么、显卡、最近的片子、蓝屏和重启
struct GpuPage: View {
    @State private var page = PageData()
    @Environment(\.openURL) private var openURL
    private let path = Home.path("api/x/gpu")
    private let states: [String: (Health, String)] = ["rendering": (.good, "正在渲"), "testing": (.good, "稳定性测试"), "post": (.good, "后期处理"), "busy": (.warn, "显卡在忙"), "starting": (.warn, "准备开渲"),
                                                      "idle": (.good, "空闲"), "crashed": (.crit, "上一条被打断"), "gpu_lost": (.crit, "显卡掉了"), "offline": (.crit, "电脑连不上"), "error": (.warn, "读数出错")]

    var body: some View {
        PageShell(key: "gpu", main: path, paths: [path], every: 10, page: page) { n in
            let d = page[path], st = states[d.status.str ?? ""] ?? (.unknown, d.status.str ?? "没数据"), g = d.gpu
            ForEach(warnings(d), id: \.self) { NoteBar(text: $0, level: d.status.str == "offline" ? .crit : .warn) }
            SpanGrid(columns: n) {
                StatTile(label: "状态", value: st.1, note: "\(Fmt.span(d.age.num))前采的", level: st.0)
                StatTile(label: "显卡占用", value: Fmt.pct(g.util.num), note: "\(Fmt.watt(g.power.num)) / 上限 \(Fmt.watt(g.limit.num))", bar: g.util.num)
                StatTile(label: "显存", value: g.mem_used.num.map { String(format: "%.1f GB", $0 / 1024) } ?? Fmt.none, note: g.mem_total.num.map { String(format: "共 %.0f GB", $0 / 1024) },
                     bar: g.mem_total.num.flatMap { t in g.mem_used.num.map { $0 / t * 100 } })
                StatTile(label: "显卡温度", value: Fmt.temp(g.temp.num), note: "风扇 \(Fmt.pct(g.fan.num))", level: (g.temp.num ?? 0) >= 85 ? .warn : .good)
            }
            if d.job.exists { job(d.job) }
            if d.stress.on.bool == true { stress(d.stress) }
            runs(d)
            machine(d)
            timeline(d)
        }
    }

    private func warnings(_ d: J) -> [String] {
        var w: [String] = []
        if let e = d.err.str { w.append(e) }
        if d.stale.bool == true { w.append("读数是 \(Fmt.span(d.age.num))前的，Mac 上的采集可能停了") }
        if d.status.str == "offline" { w.append("从 \(Fmt.hm(d.offline_since.num)) 起连不上，下面是最后一次读到的") }
        if d.job.stall_warn.bool == true { w.append("\(d.job.stage_t.str ?? "这一步")已经 \(Fmt.span(d.job.stall.num))没有进展，可能卡住了") }
        let from = max(Date().timeIntervalSince1970 - 86400, d.mark.t.num ?? 0)
        let n = d.events.arr.filter { $0.kind.str == "bsod" && ($0.t.num ?? 0) > from }.count
        if n > 0 { w.append("最近 24 小时蓝屏 \(n) 次") }
        return w
    }

    private func job(_ j: J) -> some View {
        Panel(title: j.name.str ?? "正在渲的片子", sub: j.stage_t.str) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.pct(j.pct.num)).font(.largeTitle.weight(.semibold)).foregroundStyle(Ink.text).digits()
                Spacer()
                if let e = j.eta.num { Text("约还要 \(Fmt.span(e))").font(.footnote).foregroundStyle(Ink.sub).digits() }
            }
            if let p = j.pct.num { Bar(value: p) }
            Line(name: "已经跑了", value: Fmt.span(j.elapsed.num))
            Line(name: "上次有进展", value: j.stall.num.map { $0 < 45 ? "刚刚" : Fmt.span($0) + "前" } ?? Fmt.none)
            Line(name: "规格", value: spec(j))
            if let e = j.err.str { NoteBar(text: e, level: .crit) }
        }
    }
    private func spec(_ r: J) -> String {
        let p = [r.w.int.flatMap { w in r.h.int.map { "\(w)×\($0)" } }, r.frames.int.map { "\($0) 帧" }, r.steps.int.map { "\($0) 步" }].compactMap { $0 }
        return p.isEmpty ? Fmt.none : p.joined(separator: " · ")
    }
    private func stress(_ s: J) -> some View {
        Panel(title: "稳定性测试", sub: s.round.str) {
            Line(name: "通过", value: "\(s.ok.int ?? 0) 轮")
            Line(name: "没过", value: "\(s.bad.int ?? 0) 轮", health: (s.bad.int ?? 0) > 0 ? .crit : .good)
            Line(name: "满载累计", value: Fmt.span(s.active.num))
        }
    }

    private func runs(_ d: J) -> some View {
        let res: [String: (Color, String)] = ["ok": (Ink.good, "完成"), "running": (Ink.mint, "在渲"), "crash": (Ink.crit, "被打断"), "fail": (Ink.crit, "出错"), "stopped": (Ink.sub, "停掉了"), "aborted": (Ink.warn, "没跑完")]
        let list = d.runs.arr
        return Panel(title: "最近的片子", sub: "\(list.count) 条") {
            if list.isEmpty { Text("还没有渲过").font(.footnote).foregroundStyle(Ink.sub) }
            ForEach(Array(list.prefix(15).enumerated()), id: \.offset) { i, r in
                let s = res[r.result.str ?? ""] ?? (Ink.sub, "?")
                if i > 0 { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name.str ?? "?").font(.footnote.weight(.medium)).foregroundStyle(Ink.text)
                        Text([Fmt.hm(r.start.num), r.result.str == "running" ? "进行中" : "用时 " + Fmt.span(r.dur.num), spec(r) == Fmt.none ? nil : spec(r)].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.sub).digits()
                        if let w = r.why.str, w != "完成" { Text(w).font(.caption).foregroundStyle(Ink.sub) }
                    }
                    Spacer(minLength: 4)
                    if let u = r.link.str.flatMap(URL.init) { Button("打开") { openURL(u) }.font(.footnote).buttonStyle(.borderless) }
                    Pill(text: s.1, color: s.0)
                }
            }
        }
    }

    private func machine(_ d: J) -> some View {
        let s = d.sys, lim = s.commit_limit.num, free = s.commit_free.num
        return Panel(title: "电脑", sub: d.boot.num.map { "已开机 " + Fmt.span(Date().timeIntervalSince1970 - $0) }) {
            if let lim, let free { Meter(label: "能用的内存（含硬盘上的）", value: (lim - free) / lim * 100, text: "用了 \(Fmt.gib(lim - free))，共 \(Fmt.gib(lim))") }
            ForEach(Array(s.vols.arr.enumerated()), id: \.offset) { _, v in
                if let t = v.size.num, let f = v.free.num, t > 0 { Meter(label: "\(v.l.str ?? "?") 盘", value: (t - f) / t * 100, text: "剩 " + Fmt.size(f)) }
            }
            Line(name: "驱动", value: d.gpu.driver.str ?? Fmt.none)
        }
    }

    private struct Event: Identifiable { let id: Int; let t: Double; let title: String; let note: String?; let health: Health }
    private func timeline(_ d: J) -> some View {
        let kinds: [String: (String, Health)] = ["bsod": ("蓝屏", .crit), "unexpected": ("意外重启", .crit), "restart": ("重启", .unknown), "boot": ("开机", .unknown)]
        var l: [(Double, String, String?, Health)] = d.events.arr.compactMap { e in e.t.num.map { let k = kinds[e.kind.str ?? ""] ?? (e.kind.str ?? "?", .unknown); return ($0, k.0, e.code.str == "0x00000116" ? "显卡卡住没响应" : e.why.str ?? e.code.str, k.1) } }
        l += d.offline.arr.compactMap { o in o.from.num.map { f in (f, "Mac 连不上它", o.to.num.map { Fmt.span($0 - f) }, .warn) } }
        let ev = l.sorted { $0.0 > $1.0 }.prefix(15).enumerated().map { Event(id: $0.offset, t: $0.element.0, title: $0.element.1, note: $0.element.2, health: $0.element.3) }
        return Panel(title: "蓝屏和重启", sub: d.mark.what.str.map { "\(Fmt.hm(d.mark.t.num)) \($0)" }) {
            if ev.isEmpty { Text("最近 14 天没有").font(.footnote).foregroundStyle(Ink.sub) }
            ForEach(ev) { Line(name: $0.title, value: Fmt.hm($0.t), note: $0.note, health: $0.health) }
        }
    }
}
