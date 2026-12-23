import Charts
import SwiftUI

/// 流量：每小时用了多少、走哪条路、哪台设备、去了哪些网站
struct TrafficPage: View {
    @MainActor @Observable final class Model { var by = "route"; var picked: Dev?; var search = "" }
    struct Dev: Identifiable { let id: String; let name: String; let up: Double; let down: Double; let sites: [Site] }
    struct Site: Identifiable { let id: Int; let name: String; let up: Double; let down: Double; let route: String? }
    @State private var page = PageData()
    @State private var ui = Model()
    @AppStorage("trRange") private var hours = 24
    private let day = "api/traffic?hours=24"
    private var hourly: String { "api/traffic_hourly?hours=\(hours)" }

    var body: some View {
        // 明细一份有 20 多万字节，5 分钟取一次；往前 7 天、30 天的明细太大，只看每小时的合计
        PageShell(key: "tr", main: hourly, paths: [hourly], every: 120, slow: [day], slowEvery: 300, page: page) { n in
            let d = page[day], h = page[hourly]
            SpanGrid(columns: n) {
                StatTile(label: "24 小时 下行", value: Fmt.size(d.down.num)); StatTile(label: "24 小时 上行", value: Fmt.size(d.up.num))
                StatTile(label: "设备", value: d.exists ? "\(d.devices.arr.count) 台" : Fmt.none); StatTile(label: "网站", value: d.exists ? "\(Fmt.count(d.sites.arr.count)) 个" : Fmt.none)
            }
            Picker("时间范围", selection: $hours) { Text("24 小时").tag(24); Text("7 天").tag(168); Text("30 天").tag(720) }.pickerStyle(.segmented)
            StackCard(hours: h.hours.arr.compactMap(\.num), groups: h[ui.by].dict, daily: hours == 720, by: Binding(get: { ui.by }, set: { ui.by = $0 }))
            if d.exists {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) { devices(d); VStack(spacing: 12) { routes(d); sites(d) } }
            } else if let e = page.errors[day] { NoteBar(text: "明细没取到：\(e)") } else { ProgressView("正在读明细…").frame(maxWidth: .infinity, minHeight: 100) }
        }
        .sheet(item: Binding(get: { ui.picked }, set: { ui.picked = $0 })) { TrafficDeviceSheet(dev: $0) }
    }

    private func both(_ j: J) -> Double { (j.up.num ?? 0) + (j.down.num ?? 0) }
    private func site(_ j: J, _ i: Int) -> Site { Site(id: i, name: j.site.str ?? "?", up: j.up.num ?? 0, down: j.down.num ?? 0, route: j.route.str) }
    private func bars(_ l: [J], name: @escaping (J) -> String) -> some View {
        let top = l.first.map(both) ?? 1
        return ForEach(Array(l.enumerated()), id: \.offset) { _, x in
            VStack(alignment: .leading, spacing: 4) { Line(name: name(x), value: "↓ \(Fmt.size(x.down.num)) · ↑ \(Fmt.size(x.up.num))"); Bar(value: both(x) / max(top, 1) * 100, color: Ink.down) }
        }
    }
    private func routes(_ d: J) -> some View {
        Panel(title: "走哪条路", sub: "24 小时") { bars(Array(d.routes.arr.sorted { both($0) > both($1) }.prefix(10))) { $0.route.str ?? "?" } }
    }
    private func sites(_ d: J) -> some View {
        Panel(title: "去得最多的网站", sub: "24 小时") { bars(Array(d.sites.arr.sorted { both($0) > both($1) }.prefix(15))) { $0.site.str ?? "?" } }
    }
    private func devices(_ d: J) -> some View {
        let l = d.devices.arr.sorted { both($0) > both($1) }.prefix(25), top = l.first.map(both) ?? 1
        return Panel(title: "哪台设备", sub: "点一台看它去了哪") {
            ForEach(Array(l.enumerated()), id: \.offset) { _, x in
                Button {
                    ui.picked = Dev(id: x.dev.str ?? "", name: x.name.str ?? x.dev.str ?? "?", up: x.up.num ?? 0, down: x.down.num ?? 0,
                                    sites: x.sites.arr.sorted { both($0) > both($1) }.prefix(300).enumerated().map { site($0.element, $0.offset) })
                } label: {
                    VStack(alignment: .leading, spacing: 4) { Line(name: x.name.str ?? x.dev.str ?? "?", value: "↓ \(Fmt.size(x.down.num)) · ↑ \(Fmt.size(x.up.num))"); Bar(value: both(x) / max(top, 1) * 100, color: Ink.down) }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct TrafficDeviceSheet: View {
    let dev: TrafficPage.Dev
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let l = search.isEmpty ? dev.sites : dev.sites.filter { $0.name.localizedCaseInsensitiveContains(search) }
        NavigationStack {
            List {
                Section { LabeledContent("下行", value: Fmt.size(dev.down)); LabeledContent("上行", value: Fmt.size(dev.up)) } header: { Text("24 小时") }
                Section("去过的网站，按流量排") {
                    ForEach(l) { Line(name: $0.name, value: "↓ \(Fmt.size($0.down)) · ↑ \(Fmt.size($0.up))", note: $0.route.map { "走" + $0 }) }
                    if l.isEmpty { Text("没有对得上的").foregroundStyle(Ink.sub) }
                }
            }
            .searchable(text: $search, prompt: "找网站")
            .navigationTitle(dev.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 每小时（或每天）的流量，按出口或设备叠起来：前 5 个各一色，其余合成「其他」
struct StackCard: View {
    let hours: [Double]
    let groups: [String: J]
    let daily: Bool
    @Binding var by: String
    @State private var picked: Date?

    private struct Cell: Identifiable { let id: String; let t: Date; let name: String; let v: Double }
    private var built: (names: [String], cells: [Cell]) {
        let sums = groups.mapValues { $0.arr.map { $0.num ?? 0 } }
        let order = sums.sorted { ($0.value.reduce(0, +), $1.key) > ($1.value.reduce(0, +), $0.key) }.map(\.key), top = Array(order.prefix(5)), rest = order.dropFirst(5)
        var out: [Cell] = [], keys = hours
        if daily { keys = Array(Set(hours.map { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0)).timeIntervalSince1970 })).sorted() }
        let slot = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, $0) })
        func add(_ name: String, _ vs: [[Double]]) {
            var acc = [Double](repeating: 0, count: keys.count)
            for v in vs { for (i, h) in hours.enumerated() where i < v.count { let k = daily ? Calendar.current.startOfDay(for: Date(timeIntervalSince1970: h)).timeIntervalSince1970 : h; if let s = slot[k] { acc[s] += v[i] } } }
            for (i, k) in keys.enumerated() { out.append(Cell(id: "\(name)\(i)", t: Date(timeIntervalSince1970: k), name: name, v: acc[i] / 1e9)) }
        }
        for n in top { add(n, [sums[n]!]) }
        if !rest.isEmpty { add("其他", rest.map { sums[$0]! }) }
        return (top + (rest.isEmpty ? [] : ["其他"]), out)
    }
    var body: some View {
        let b = built, colors = Array(Ink.series.prefix(max(0, b.names.count - (b.names.last == "其他" ? 1 : 0)))) + (b.names.last == "其他" ? [Ink.unknown] : [])
        let times = Array(Set(b.cells.map(\.t))).sorted(), at = picked.flatMap { p in times.min { abs($0.timeIntervalSince(p)) < abs($1.timeIntervalSince(p)) } }
        Panel(title: daily ? "每天流量" : "每小时流量", sub: at.map { Fmt.hm($0.timeIntervalSince1970) } ?? "GB，上下行合计") {
            Picker("按什么分", selection: $by) { Text("按出口").tag("route"); Text("按设备").tag("dev") }.pickerStyle(.segmented)
            if b.cells.isEmpty { Text("这段时间没有数据").font(.caption).foregroundStyle(Ink.sub) } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 4) {
                    ForEach(Array(b.names.enumerated()), id: \.offset) { i, n in
                        let v = b.cells.filter { $0.name == n && (at == nil || $0.t == at) }.map(\.v).reduce(0, +)
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2).fill(colors[i]).frame(width: 9, height: 9)
                            Text(n).foregroundStyle(Ink.sub).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(v >= 100 ? String(format: "%.0f GB", v) : String(format: "%.1f GB", v)).foregroundStyle(Ink.text).digits()
                        }
                        .font(.caption).accessibilityElement(children: .combine)
                    }
                }
                Chart {
                    ForEach(b.cells) { c in BarMark(x: .value("时间", c.t, unit: daily ? .day : .hour), y: .value("GB", c.v)).foregroundStyle(by: .value("名字", c.name)) }
                    if let at { RuleMark(x: .value("时间", at, unit: daily ? .day : .hour)).foregroundStyle(Ink.sub.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1)) }
                }
                .chartForegroundStyleScale(domain: b.names, range: colors).chartLegend(.hidden)
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel { if let x = v.as(Double.self) { Text(x, format: .number.precision(.fractionLength(0...1))).foregroundStyle(Ink.sub) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisValueLabel { if let d = v.as(Date.self) { Text(Fmt.axis(d, days: hours.count > 30)).foregroundStyle(Ink.sub).fixedSize() } } } }
                .chartXSelection(value: $picked)
                .frame(height: 190).accessibilityLabel("流量走势")
            }
        }
    }
}
