import Charts
import SwiftUI

/// 一条进度：名字、数值、细条
struct Meter: View {
    let label: String
    let value: Double?
    var text: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { name; Spacer(minLength: 6); number }
                VStack(alignment: .leading, spacing: 1) { name; number }
            }
            GeometryReader { g in
                Capsule().fill(Ink.track)
                if let v = value, (0...100.5).contains(v) {
                    Capsule().fill(Health.load(v)).frame(width: max(5, g.size.width * min(max(v, 0), 100) / 100))
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text ?? Fmt.pct(value))
    }
    private var name: some View { Text(label).font(.caption).foregroundStyle(Ink.sub).lineLimit(1) }
    private var number: some View {
        Text(text ?? Fmt.pct(value)).font(.footnote.weight(.semibold)).foregroundStyle(Ink.text).digits().lineLimit(1)
    }
}

/// 机器卡片的外壳：图标、名字、状态点、一句话
struct MachineCard<Content: View>: View {
    let name: String
    let symbol: String
    let health: Health
    var foot: [String] = []
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Ink.mint).frame(minWidth: 24).accessibilityHidden(true)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                StatusDot(health: health)
            }
            content
            Spacer(minLength: 0)
            if let note {
                Text(note).font(.caption).foregroundStyle(health == .good ? Ink.sub : Ink.warn).fixedSize(horizontal: false, vertical: true)
            }
            if !foot.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        ForEach(Array(foot.enumerated()), id: \.offset) { i, s in
                            if i > 0 { Spacer(minLength: 0) }
                            Text(s).lineLimit(1).fixedSize()
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) { ForEach(foot, id: \.self) { Text($0) } }
                }
                .font(.caption).foregroundStyle(Ink.sub).digits()
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}

struct MachinesSection: View {
    @Environment(HomeStore.self) private var store
    let columns: Int

    var body: some View {
        SpanGrid(columns: columns) {
            nas
            macmini
            router.span(columns == 2 ? 2 : 1)
            gpu
            storage.span(columns == 3 ? 2 : 1)
        }
    }

    /// 某一路数据这次没取到时的提示
    private func stale(_ f: Feed) -> String? {
        guard store.phase == .ok, let e = store.errors[f] else { return nil }
        guard let t = store.times[f] else { return "没取到：\(e)" }
        return "这次没取到，显示的是 \(Fmt.clock(t)) 的"
    }

    private func judge(cpu: Double?, mem: Double?, temp: Double?, hot: Double) -> Health {
        let sane = [cpu, mem].compactMap { $0 }.allSatisfy { (0...100.5).contains($0) }
        if !sane || (cpu == nil && mem == nil && temp == nil) { return .unknown }
        if (mem ?? 0) >= 95 || (temp ?? 0) >= hot || (cpu ?? 0) >= 98 { return .warn }
        return .good
    }

    private var nas: some View {
        let n = store.overview.nas, h = store.resources.nas.host
        let temp = n.temps.coretemp.num ?? h.temps.coretemp.num
        let age = n.age.num ?? 0
        let cpu = n.cpu.num ?? h.cpu_pct.num
        let old = age > 300 ? "NAS 有 \(Int(age / 60)) 分钟没上报了" : nil
        return MachineCard(name: "NAS", symbol: "externaldrive.connected.to.line.below",
                           health: old != nil ? .warn : judge(cpu: cpu, mem: n.mem.num, temp: temp, hot: 88),
                           foot: [Fmt.temp(temp), "已开 " + Fmt.uptime(n.uptime.num ?? h.uptime.num)],
                           note: stale(.overview) ?? old) {
            Meter(label: "CPU", value: cpu)
            Meter(label: "内存", value: n.mem.num)
        }
    }

    private var macmini: some View {
        let m = store.mac
        let mem: Double? = if let u = m.mem.used.num, let t = m.mem.total.num, t > 0 { u / t * 100 } else { nil }
        return MachineCard(name: "Mac mini", symbol: "macmini", health: judge(cpu: m.cpu.busy.num, mem: mem.map { min($0, 94) }, temp: m.temp.cpu.num, hot: 100),
                           foot: [Fmt.temp(m.temp.cpu.num), "已开 " + Fmt.uptime(m.uptime.num)], note: stale(.mac)) {
            Meter(label: "CPU", value: m.cpu.busy.num)
            Meter(label: "内存", value: mem)
        }
    }

    private var router: some View {
        let w = store.overview.wan, r = store.overview.router
        let up = w.up.bool
        return MachineCard(name: "软路由", symbol: "wifi.router", health: up == nil ? .unknown : up == true ? .good : .crit,
                           foot: ["连接 " + Fmt.count(r.conntrack.int), "拨号在线 " + Fmt.uptime(w.uptime.num)],
                           note: stale(.overview) ?? (up == false ? "外网断了：\(w.err.str ?? "拨号没连上")" : nil)) {
            HStack(alignment: .top, spacing: 12) {
                rate("下行", "arrow.down", Ink.down, w.now_mbps[0].num)
                rate("上行", "arrow.up", Ink.up, w.now_mbps[1].num)
            }
            WanChart(series: w.series)
        }
    }
    private func rate(_ label: String, _ icon: String, _ c: Color, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption2.weight(.bold)).foregroundStyle(c)
                Text(label).font(.caption).foregroundStyle(Ink.sub)
            }
            Text(Fmt.mbps(v)).font(.headline).foregroundStyle(Ink.text).digits().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var gpu: some View {
        let g = store.gpu, on = g.reachable.bool, c = g.gpu
        let mem: Double? = if let u = c.mem_used.num, let t = c.mem_total.num, t > 0 { u / t * 100 } else { nil }
        let live = on == true
        return MachineCard(name: Home.c.gpuName.str ?? "显卡电脑", symbol: "cpu", health: on == nil ? .unknown : live ? .good : .warn,
                           foot: live ? [Fmt.temp(c.temp.num), c.power.num.map { String(format: "%.0f 瓦", $0) } ?? Fmt.none] : [],
                           note: stale(.gpu) ?? (on == false ? "连不上，可能关机或在重启" + (g.last_ok.num.map { "。上次在线：\(Fmt.ago($0))" } ?? "") : live ? g.status_t.str : nil)) {
            if live || on == nil {
                Meter(label: "显卡", value: c.util.num)
                Meter(label: "显存", value: mem)
            }
        }
    }

    private struct Volume: Identifiable { let id: String; let used: Double; let free: Double }
    private var volumes: [Volume] {
        let nas = store.resources.nas.array.mounts.arr.compactMap { m -> Volume? in
            guard let path = m.path.str, path != "/boot", let s = m.size.num, s > 0, let f = m.free.num else { return nil }
            let short = "NAS " + (Home.names("pools")[path.split(separator: "/").last.map(String.init) ?? ""] ?? path.split(separator: "/").last.map(String.init) ?? path)
            return Volume(id: short, used: (s - f) / s * 100, free: f)
        }
        let mac = store.mac.vols.arr.compactMap { v -> Volume? in
            guard let t = v.total.num, t > 0, let a = v.avail.num else { return nil }
            return Volume(id: "Mac " + (v.name.str ?? "硬盘"), used: (t - a) / t * 100, free: a)
        }
        var seen = Set<String>()
        return (nas + mac).filter { seen.insert($0.id).inserted }
    }
    private var storage: some View {
        let v = volumes, top = v.map(\.used).max()
        return MachineCard(name: "存储", symbol: "internaldrive", health: top == nil ? .unknown : top! >= 95 ? .crit : top! >= 90 ? .warn : .good,
                           note: stale(.resources) ?? (v.isEmpty ? "没有硬盘数据" : nil)) {
            ForEach(v) { Meter(label: $0.id, value: $0.used, text: "剩 " + Fmt.size($0.free)) }
        }
    }
}

/// 外网最近一小时左右的上下行小图
struct WanChart: View {
    let series: J
    private struct P: Identifiable { let id: Int; let t: Date; let down: Double; let up: Double }
    private var points: [P] {
        series.arr.enumerated().compactMap { i, p in
            guard let t = p[0].num, let d = p[1].num, let u = p[2].num else { return nil }
            return P(id: i, t: Date(timeIntervalSince1970: t), down: d, up: u)
        }
    }
    var body: some View {
        let ps = points
        if ps.count > 2 {
            VStack(spacing: 3) {
                chart(ps).frame(height: 46)
                HStack { Text("\(max(1, Int(ps.last!.t.timeIntervalSince(ps.first!.t) / 60))) 分钟前"); Spacer(); Text("现在") }
                    .font(.caption2).foregroundStyle(Ink.sub).digits().accessibilityHidden(true)
            }
        } else {
            RoundedRectangle(cornerRadius: 8).fill(Ink.track.opacity(0.5)).frame(height: 46).overlay(Text("还没有走势").font(.caption).foregroundStyle(Ink.sub))
        }
    }
    private func chart(_ ps: [P]) -> some View {
            Chart {
                ForEach(ps) { p in
                    AreaMark(x: .value("时间", p.t), y: .value("下行", p.down)).foregroundStyle(Ink.down.opacity(0.14))
                    LineMark(x: .value("时间", p.t), y: .value("速度", p.down), series: .value("方向", "下行")).foregroundStyle(Ink.down)
                    LineMark(x: .value("时间", p.t), y: .value("速度", p.up), series: .value("方向", "上行")).foregroundStyle(Ink.up)
                }
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
            .chartXScale(domain: ps.first!.t...ps.last!.t)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("最近的外网速度走势，最高下行 \(Fmt.mbps(ps.map(\.down).max()))")
    }
}
