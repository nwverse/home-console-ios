import SwiftUI

/// 监控大盘：常看的历史曲线
struct MonitorPage: View {
    @State private var page = PageData()
    @AppStorage("monRange") private var range = "24h"
    private struct Group_: Identifiable { let id: String; let unit: String; let keys: [(String, String)]; let top: Double?; let f: (Double) -> String }
    /// 画哪些线写在配置的 monitor 里；fmt 是数字怎么写
    private let groups: [Group_] = Home.c.monitor.arr.compactMap { g in
        guard let n = g.name.str else { return nil }
        let (unit, f): (String, (Double) -> String) = switch g.fmt.str {
        case "mbps": ("Mbps", { Fmt.mbps($0) })
        case "ms": ("毫秒", { String(format: $0 < 10 ? "%.1f 毫秒" : "%.0f 毫秒", $0) })
        case "loss": ("%", { String(format: "%.1f%%", $0) })
        case "pct": ("%", { Fmt.pct($0) })
        case "temp": ("°C", { Fmt.temp($0) })
        default: ("个", { Fmt.count(Int($0)) })
        }
        return Group_(id: n, unit: unit, keys: Array(Home.pairs(g.lines).prefix(Ink.series.count)), top: g.top.num, f: f)
    }
    /// 接口一次最多给 20 条线
    private var paths: [String] {
        let k = groups.flatMap { $0.keys.map(\.0) }
        return stride(from: 0, to: k.count, by: 20).map { "api/series?keys=\(k[$0..<min($0 + 20, k.count)].joined(separator: ","))&range=\(range)" }
    }

    var body: some View {
        let ps = paths
        PageShell(key: "mon", main: ps.first ?? "", paths: ps, every: 60, page: page) { _ in
            Picker("时间范围", selection: $range) { ForEach([("1h", "1 小时"), ("6h", "6 小时"), ("24h", "24 小时"), ("7d", "7 天"), ("30d", "30 天")], id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented)
            let all = Dictionary(ps.flatMap { page[$0].arr }.compactMap { s in s.key.str.map { ($0, s.points.arr) } }, uniquingKeysWith: { a, _ in a })
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(groups) { g in card(g, all) }
            }
            Text("按住曲线拖动，看某一刻的数。每个点是一小段时间的平均，范围越长越平。").font(.caption).foregroundStyle(Ink.sub)
        }
    }
    private func card(_ g: Group_, _ all: [String: [J]]) -> some View {
        let vals = g.keys.map { k, _ in Dictionary((all[k] ?? []).compactMap { p in p[0].num.flatMap { t in p[1].num.map { (t, $0) } } }, uniquingKeysWith: { a, _ in a }) }
        let t = Array(Set(vals.flatMap(\.keys))).sorted()
        return CurveCard(title: g.id, unit: g.unit, times: t, curves: g.keys.enumerated().map { i, k in .init(id: k.1, color: Ink.series[i], values: t.map { vals[i][$0] }) }, top: g.top, format: g.f)
    }
}
