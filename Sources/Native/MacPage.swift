import SwiftUI

/// Mac mini：现在的读数 + 曲线
struct MacPage: View {
    @State private var page = PageData()
    @AppStorage("macRange") private var range = "24h"
    private let now = "api/x/macmini"
    private var hist: String { "api/x/macmini?part=hist&range=\(range)" }
    private let ranges = [("1h", "1 小时"), ("6h", "6 小时"), ("24h", "24 小时"), ("7d", "7 天"), ("30d", "30 天")]

    var body: some View {
        PageShell(key: "mac", main: now, paths: [now, hist], page: page) { n in
            let d = page[now]
            if let e = d.err.str { NoteBar(text: e, level: .crit) }
            if let a = d.age.num, a > 60 { NoteBar(text: "读数是 \(Fmt.span(a))前的，采集可能卡住了") }
            SpanGrid(columns: n) { stats(d) }
            cores(d)
            memory(d.mem)
            services(d)
            busiest(d)
            curves
        }
    }

    @ViewBuilder private func stats(_ d: J) -> some View {
        let vol = d.vols[0], cpu = d.cpu.busy.num, t = max(d.temp.cpu.num ?? 0, d.temp.gpu.num ?? 0)
        StatTile(label: "CPU", value: Fmt.pct(cpu), note: "用户 \(Fmt.pct(d.cpu.user.num)) · 系统 \(Fmt.pct(d.cpu.sys.num))", level: level(cpu, 75, 90), bar: cpu)
        StatTile(label: "内存", value: Fmt.gib(d.mem.used.num), note: "共 \(Fmt.gib(d.mem.total.num)) · 交换 \(Fmt.gib(d.mem.swap_used.num))", level: memLevel(d.mem),
             bar: d.mem.total.num.flatMap { t in d.mem.used.num.map { $0 / t * 100 } })
        StatTile(label: "GPU", value: Fmt.pct(d.gpu.busy.num), note: Fmt.ghz(d.gpu.freq.num), level: level(d.gpu.busy.num, 75, 90), bar: d.gpu.busy.num)
        StatTile(label: "磁盘", value: Fmt.pct(vol.pct.num), note: "剩 \(Fmt.size(vol.avail.num)) · 读 \(Fmt.speed(d.io.r.num)) · 写 \(Fmt.speed(d.io.w.num))", level: level(vol.pct.num, 80, 90), bar: vol.pct.num)
        StatTile(label: "温度", value: Fmt.temp(d.temp.cpu.num), note: "GPU \(Fmt.temp(d.temp.gpu.num)) · 风扇 \(Fmt.count(d.fans[0].rpm.int)) 转", level: level(t == 0 ? nil : t, 85, 95))
        StatTile(label: "功耗", value: Fmt.watt(d.power.sys.num), note: "芯片 \(Fmt.watt(d.power.chip.num)) · CPU \(Fmt.watt(d.power.cpu.num))")
        StatTile(label: "已开机", value: Fmt.uptime(d.uptime.num), note: d.static.os.str)
        // 盯着这台 Mac 上最要紧的那个服务
        if d.kc.exists { StatTile(label: Home.c.macService.str ?? "主服务", value: d.kc.ok.bool == true ? "正常" : "没过检查", note: d.kc.ms.num.map { String(format: "响应 %.1f 毫秒", $0) }, level: d.kc.ok.bool == true ? .good : .crit) }
    }
    private func level(_ v: Double?, _ w: Double, _ c: Double) -> Health { v.map { $0 >= c ? .crit : $0 >= w ? .warn : .good } ?? .unknown }
    /// 系统自己报的内存压力：1 正常、2 偏紧、4 严重
    private func memLevel(_ m: J) -> Health { m.plevel.int.map { $0 >= 4 ? .crit : $0 >= 2 ? .warn : .good } ?? level(m.pressure.num, 70, 90) }

    private func cores(_ d: J) -> some View {
        let names = ["S": "超大核", "P": "性能核", "E": "能效核"], all = d.cpu.cores.arr
        let groups = ["S", "P", "E"].compactMap { k -> (String, [J])? in
            guard let c = d.static.clusters.arr.first(where: { $0[0].str == k }) else { return nil }
            return (k, c[1].arr.compactMap { $0.int }.compactMap { all.indices.contains($0) ? all[$0] : nil })
        }
        return Panel(title: "CPU 每核", sub: "负载 " + d.load.arr.compactMap(\.num).map { String(format: "%.1f", $0) }.joined(separator: " / ")) {
            HStack(alignment: .bottom, spacing: 18) {
                ForEach(groups, id: \.0) { k, cs in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .bottom, spacing: 4) {
                            ForEach(Array(cs.enumerated()), id: \.offset) { i, c in
                                GeometryReader { g in
                                    let u = min(max(c.u.num ?? 0, 0), 100) / 100, s = min(max(c.s.num ?? 0, 0), 100) / 100
                                    VStack(spacing: 0) {
                                        Spacer(minLength: 0)
                                        Rectangle().fill(Ink.up).frame(height: g.size.height * min(s, 1 - u))
                                        Rectangle().fill(Ink.down).frame(height: g.size.height * u)
                                    }
                                    .background(Ink.track).clipShape(RoundedRectangle(cornerRadius: 3))
                                }
                                .frame(maxWidth: 26).accessibilityLabel("\(names[k]!)\(i + 1) 占用 \(Fmt.pct(c.busy.num))")
                            }
                        }
                        .frame(height: 74)
                        Text(names[k]!).font(.caption.weight(.medium)).foregroundStyle(Ink.text).lineLimit(1)
                        Text("\(Fmt.pct(d.cpu.clusters[k].num)) · \(Fmt.ghz(d.freq[k].num))").font(.caption2).foregroundStyle(Ink.sub).digits().lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .layoutPriority(Double(cs.count))
                    .frame(maxWidth: CGFloat(cs.count) * 60, alignment: .leading)
                }
            }
            HStack(spacing: 14) {
                Label("用户", systemImage: "square.fill").foregroundStyle(Ink.down)
                Label("系统", systemImage: "square.fill").foregroundStyle(Ink.up)
            }
            .font(.caption).labelStyle(TintedDot())
        }
    }
    private struct TintedDot: LabelStyle { func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 5) { c.icon.imageScale(.small); c.title.foregroundStyle(Ink.sub) } } }

    private func memory(_ m: J) -> some View {
        let p = [("App", m.app, 0), ("联动", m.wired, 1), ("被压缩", m.comp, 3), ("文件缓存", m.cached, 2)]
        return Panel(title: "内存", sub: "压力 \(Fmt.pct(m.pressure.num))，\(["正常", "偏紧", "严重", ""][memLevel(m) == .good ? 0 : memLevel(m) == .warn ? 1 : memLevel(m) == .crit ? 2 : 3])") {
            Segments(parts: p.map { .init(id: $0.0, value: $0.1.num ?? 0, color: Ink.series[$0.2], text: Fmt.gib($0.1.num)) }, total: m.total.num ?? 1)
        }
    }

    private func services(_ d: J) -> some View {
        Panel(title: "服务") {
            ForEach(Array(d.services.arr.enumerated()), id: \.offset) { _, s in
                let on = s.pid.num != nil, timed = s.periodic.bool == true
                Line(name: s.name.str ?? s.label.str ?? "?", value: on ? "\(Fmt.gib(s.rss.num)) · CPU \(Fmt.pct(s.cpu.num))" : timed ? "到点才跑" : "没在跑",
                     note: on ? "已跑 \(Fmt.span(s.up_s.num))" : s.log_t.num.map { "上次 \(Fmt.ago($0))" },
                     health: s.loaded.bool == false ? .crit : on ? .good : timed ? ((s.last_exit.num ?? 0) == 0 ? .good : .warn) : .crit)
            }
        }
    }

    /// 按「是什么」汇总：名字、在干什么、占整台机器多少。控制台没给汇总时退回单个进程
    private func busiest(_ d: J) -> some View {
        let cores = max(d.static.ncpu.num ?? Double(d.cpu.cores.arr.count), 1), total = max(d.mem.total.num ?? 1, 1)
        let cpu = { (x: J) in (x.cpu.num ?? 0) / cores }, mem = { (x: J) in (x.rss.num ?? 0) / total * 100 }
        return Panel(title: "哪些程序最占资源") {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) { uses("CPU", d.by_job.exists ? d.by_job : d.top_cpu, cpu, percent(cpu)).frame(minWidth: 230); uses("内存", d.by_mem.exists ? d.by_mem : d.top_mem, mem) { Fmt.gib($0.rss.num) }.frame(minWidth: 230) }
                VStack(alignment: .leading, spacing: 18) { uses("CPU", d.by_job.exists ? d.by_job : d.top_cpu, cpu, percent(cpu)); uses("内存", d.by_mem.exists ? d.by_mem : d.top_mem, mem) { Fmt.gib($0.rss.num) } }
            }
            Text("百分比是占整台机器的多少，同一样东西的所有进程加在一起。").font(.caption2).foregroundStyle(Ink.sub)
        }
    }
    private func percent(_ f: @escaping (J) -> Double) -> (J) -> String { { x in String(format: f(x) >= 10 ? "%.0f%%" : "%.1f%%", f(x)) } }
    private func uses(_ t: String, _ l: J, _ share: @escaping (J) -> Double, _ value: @escaping (J) -> String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.caption.weight(.medium)).foregroundStyle(Ink.sub)
            ForEach(Array(l.arr.prefix(6).enumerated()), id: \.offset) { _, x in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(x.job.str ?? x.name.str ?? "?").foregroundStyle(Ink.text)
                        Spacer(minLength: 8)
                        Text(value(x)).fontWeight(.medium).foregroundStyle(Ink.text).digits()
                    }
                    .font(.footnote)
                    Bar(value: share(x))
                    if let w = x.desc.str { Text(w).font(.caption2).foregroundStyle(Ink.sub).fixedSize(horizontal: false, vertical: true) }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var curves: some View {
        Picker("时间范围", selection: $range) { ForEach(ranges, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented).padding(.top, 8)
        let h = page[hist], t = h.t.arr.compactMap(\.num)
        if h.exists {
            let c = { (k: String, n: String, i: Int, f: Double) in CurveCard.Curve(id: n, color: Ink.series[i], values: h.s[k].arr.map { $0.num.map { $0 * f } }) }
            let gb = 1 / 1_073_741_824.0
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                CurveCard(title: "占用", unit: "%", times: t, curves: [c("cpu", "CPU", 0, 1), c("gpu", "GPU", 1, 1)], top: 100) { Fmt.pct($0) }
                CurveCard(title: "温度", unit: "°C", times: t, curves: [c("tc", "CPU", 0, 1), c("tg", "GPU", 1, 1)]) { Fmt.temp($0) }
                CurveCard(title: "内存", unit: "GB", times: t, curves: [c("ma", "App", 0, gb), c("mw", "联动", 1, gb), c("mca", "文件缓存", 2, gb), c("mc", "被压缩", 3, gb)]) { String(format: "%.1f GB", $0) }
                CurveCard(title: "功耗", unit: "W", times: t, curves: [c("pw", "整机", 0, 1), c("pc", "芯片", 1, 1)]) { Fmt.watt($0) }
                CurveCard(title: "磁盘读写", unit: "MB/s", times: t, curves: [c("dr", "读", 0, 1e-6), c("dw", "写", 1, 1e-6)]) { String(format: "%.1f MB/s", $0) }
                CurveCard(title: "网卡", unit: "Mbps", times: t, curves: [c("n_en0_rx", "收", 0, 8e-6), c("n_en0_tx", "发", 1, 8e-6)]) { Fmt.mbps($0) }
            }
        } else if let e = page.errors[hist] { NoteBar(text: "曲线没取到：\(e)") } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
    }
}
