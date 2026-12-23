import Charts
import SwiftUI

// 原生页面共用的东西：轮询取数、页面外壳、数字格、曲线

/// 一个页面自己的取数器：页面在屏幕上时按间隔取，离开就停
@MainActor @Observable
final class PageData {
    private(set) var data: [String: J] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var time: Date?
    private(set) var loading = false
    subscript(_ p: String) -> J { data[p] ?? J(nil) }
    /// 第一条是主要数据，它没有就显示整页的状态
    func load(_ paths: [String], via kind: RouteKind) async {
        loading = true
        defer { loading = false }
        await withTaskGroup(of: (String, Result<J, Error>).self) { g in
            for p in paths {
                g.addTask {
                    do { return (p, .success(try await Net.shared.get(kind, p, timeout: 20).0)) } catch { return (p, .failure(error)) }
                }
            }
            for await (p, r) in g {
                switch r {
                case .success(let j): data[p] = j; errors[p] = nil; time = Date()
                case .failure(let e): if !(e is CancellationError) { errors[p] = (e as? NetError)?.text ?? "没取到" }
                }
            }
        }
    }
    func put(_ p: String, _ j: J) { data[p] = j; errors[p] = nil; time = Date() }
    func fail(_ p: String, _ s: String) { errors[p] = s }
}

/// 原生页面的外壳：标题、下拉刷新、连不上时的提示、内容最宽 1100
struct PageShell<Content: View>: View {
    let key: String                  // 哪种原生页
    let main: String
    let paths: [String]
    var every: Double = 15
    var slow: [String] = []          // 变得慢或比较大的，隔久一点取一次
    var slowEvery: Double = 60
    let page: PageData
    @ViewBuilder let content: (_ columns: Int) -> Content
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var size
    @State private var width: CGFloat = 0

    private var columns: Int { size.isAccessibilitySize ? 1 : width >= 620 ? 4 : 2 }
    private struct Turn: Equatable { let route: RouteKind?; let paths: [String] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if page[main].exists {
                    if let e = page.errors[main] {
                        NoteBar(text: "这次没取到：\(e)" + (page.time.map { "。下面是 \(Fmt.clock($0)) 的" } ?? ""), level: .warn)
                    }
                    content(columns)
                } else { waiting.frame(maxWidth: .infinity).padding(.top, 60) }
            }
            .padding(.horizontal, width >= 600 ? 24 : 16).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: 1100).frame(maxWidth: .infinity)
            .opacity(width == 0 ? 0 : 1)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Ink.page.ignoresSafeArea())
        .refreshable { await once() }
        .navigationTitle(Pages.item(Pages.key(key))?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("刷新", systemImage: "arrow.clockwise") { Task { await once() } }
                    Button("看网页版", systemImage: "safari") { router.asWeb.insert(Pages.key(key)) }
                } label: { Label("更多", systemImage: "ellipsis.circle") }
            }
        }
        .task(id: Turn(route: store.route, paths: paths)) {
            var last = Date.distantPast
            while !Task.isCancelled, let r = store.route {
                let all = Date().timeIntervalSince(last) >= slowEvery
                if all { last = Date() }
                await page.load(all ? paths + slow : paths, via: r)
                try? await Task.sleep(for: .seconds(every))
            }
        }
    }
    private func once() async {
        if store.route == nil { await store.reconnect() }
        if let r = store.route { await page.load(paths + slow, via: r) }
    }
    @ViewBuilder private var waiting: some View {
        if store.phase == .needLogin {
            ContentUnavailableView { Label("要先登录一次", systemImage: "person.badge.key") } description: { Text("现在只能走外面的地址，登录后才能看这一页。") } actions: { Button("登录") { router.showLogin = true }.buttonStyle(.bordered) }
        } else if store.phase == .offline {
            ContentUnavailableView { Label("现在连不上家里", systemImage: "wifi.slash") } description: { Text("看看手机有没有联网；在外面可以打开 Tailscale。") } actions: { Button("再试一次") { Task { await store.reconnect() } }.buttonStyle(.bordered) }
        } else if let e = page.errors[main] {
            ContentUnavailableView { Label("没取到", systemImage: "exclamationmark.triangle") } description: { Text(e) } actions: { Button("再试一次") { Task { await once() } }.buttonStyle(.bordered) }
        } else { ProgressView("正在读…") }
    }
}

struct NoteBar: View {
    let text: String
    var level: Health = .warn
    var body: some View {
        Label { Text(text).foregroundStyle(Ink.text) } icon: { Image(systemName: level == .good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(level.color) }
            .font(.footnote).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(level.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// 一格数字
struct StatTile: View {
    let label: String
    let value: String
    var note: String?
    var level: Health = .good
    var bar: Double?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(Ink.sub).lineLimit(1)
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(level == .warn || level == .crit ? level.color : Ink.text).digits().lineLimit(1).minimumScaleFactor(0.6)
            if let bar { Bar(value: bar, color: level == .crit ? Ink.crit : level == .warn ? Ink.warn : Ink.mint) }
            if let note { Text(note).font(.caption).foregroundStyle(Ink.sub).digits().fixedSize(horizontal: false, vertical: true) }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

struct Bar: View {
    let value: Double
    var color = Ink.mint
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Ink.track)
            Capsule().fill(color).frame(width: max(5, g.size.width * min(max(value, 0), 100) / 100))
        }
        .frame(height: 5).accessibilityHidden(true)
    }
}

/// 带标题的卡片
struct Panel<Content: View>: View {
    let title: String
    var sub: String?
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
                if let sub { Text(sub).font(.caption).foregroundStyle(Ink.sub) }
                Spacer(minLength: 0)
            }
            content
        }
        .card()
    }
}

/// 左边名字、右边数值，中间可以有状态点
struct Line: View {
    let name: String
    let value: String
    var note: String?
    var health: Health?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let health { Circle().fill(health.color).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }.accessibilityLabel(health.word) }
            VStack(alignment: .leading, spacing: 1) {
                Text(name).foregroundStyle(Ink.text)
                if let note { Text(note).font(.caption).foregroundStyle(Ink.sub) }
            }
            Spacer(minLength: 8)
            Text(value).foregroundStyle(Ink.sub).digits().multilineTextAlignment(.trailing)
        }
        .font(.footnote).accessibilityElement(children: .combine)
    }
}

struct Pill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(color).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3).background(color.opacity(0.14), in: Capsule())
    }
}

/// 一条分段条，下面带图例
struct Segments: View {
    struct Part: Identifiable { let id: String; let value: Double; let color: Color; let text: String }
    let parts: [Part]
    let total: Double
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts) { p in Rectangle().fill(p.color).frame(width: max(0, (g.size.width - 8) * p.value / max(total, 1))) }
                    Spacer(minLength: 0)
                }
                .background(Ink.track).clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .frame(height: 16).accessibilityHidden(true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 14, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(parts) { p in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(p.color).frame(width: 9, height: 9)
                        Text(p.id).foregroundStyle(Ink.sub)
                        Spacer(minLength: 4)
                        Text(p.text).foregroundStyle(Ink.text).digits()
                    }
                    .font(.caption).accessibilityElement(children: .combine)
                }
            }
        }
    }
}

extension Ink {
    /// 曲线和分段条的颜色，按固定顺序用，不用状态色
    static let series: [Color] = [down, up, Color(light: 0x1BAF7A, dark: 0x199E70), Color(light: 0xEDA100, dark: 0xC98500), Color(light: 0x4A3AA7, dark: 0x9085E9)]
}

/// 曲线卡：按住拖动看某一刻的数
struct CurveCard: View {
    struct Curve: Identifiable { let id: String; let color: Color; let values: [Double?] }
    let title: String
    let unit: String
    let times: [Double]
    let curves: [Curve]
    var top: Double?
    var format: (Double) -> String
    @State private var picked: Date?

    private struct Dot: Identifiable { let id: String; let t: Date; let v: Double; let name: String; let run: String }
    private var dots: [Dot] {
        let n = max(1, times.count / 240), step = times.count > 1 ? (times.last! - times.first!) / Double(times.count - 1) : 60
        return curves.flatMap { c -> [Dot] in
            var out: [Dot] = [], run = 0, last: Double?
            for i in stride(from: 0, to: min(times.count, c.values.count), by: n) {
                guard let v = c.values[i] else { continue }
                if let l = last, times[i] - l > step * Double(n) * 3.5 { run += 1 }      // 中间断过就断开，不连成一条
                last = times[i]
                out.append(Dot(id: "\(c.id)\(i)", t: Date(timeIntervalSince1970: times[i]), v: v, name: c.id, run: "\(c.id)-\(run)"))
            }
            return out
        }
    }
    private func at(_ d: Date?) -> Int? {
        guard !times.isEmpty else { return nil }
        guard let t = d?.timeIntervalSince1970 else { return times.count - 1 }
        return times.indices.min { abs(times[$0] - t) < abs(times[$1] - t) }
    }
    var body: some View {
        let i = at(picked)
        Panel(title: title, sub: picked != nil ? i.map { Fmt.hm(times[$0]) } : unit) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(curves) { c in
                    HStack(spacing: 5) {
                        Capsule().fill(c.color).frame(width: 12, height: 3)
                        Text(c.id).foregroundStyle(Ink.sub).lineLimit(1)
                        Text((picked == nil ? c.values.last { $0 != nil } ?? nil : i.flatMap { c.values.indices.contains($0) ? c.values[$0] : nil }).map(format) ?? Fmt.none).foregroundStyle(Ink.text).digits().lineLimit(1)
                    }
                    .font(.caption).accessibilityElement(children: .combine)
                }
            }
            if times.count > 2 {
                Chart {
                    ForEach(dots) { d in
                        LineMark(x: .value("时间", d.t), y: .value(unit, d.v), series: .value("线", d.run)).foregroundStyle(by: .value("名字", d.name))
                    }
                    if let picked { RuleMark(x: .value("时间", picked)).foregroundStyle(Ink.sub.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1)) }
                }
                .chartForegroundStyleScale(domain: curves.map(\.id), range: curves.map(\.color))
                .chartLegend(.hidden)
                .chartXScale(domain: Date(timeIntervalSince1970: times.first!)...Date(timeIntervalSince1970: times.last!))
                .modifier(TopScale(top: top ?? (dots.contains { $0.v != 0 } ? nil : 1)))
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel { if let x = v.as(Double.self) { Text(x, format: .number.precision(.fractionLength(0...1))).foregroundStyle(Ink.sub) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisValueLabel { if let d = v.as(Date.self) { Text(Fmt.axis(d, days: times.last! - times.first! > 90_000)).foregroundStyle(Ink.sub).fixedSize() } } } }
                .chartXSelection(value: $picked)
                .frame(height: 150)
                .accessibilityLabel("\(title)走势")
            } else { Text("还没有走势").font(.caption).foregroundStyle(Ink.sub).frame(maxWidth: .infinity, minHeight: 80) }
        }
    }
    private struct TopScale: ViewModifier {
        let top: Double?
        func body(content: Content) -> some View { if let top { content.chartYScale(domain: 0...top) } else { content.chartYScale(domain: .automatic(includesZero: true)) } }
    }
}

extension Fmt {
    static func hm(_ t: Double?) -> String {
        guard let t, t > 0 else { return none }
        let d = Date(timeIntervalSince1970: t), f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "M/d HH:mm"
        return f.string(from: d)
    }
    /// 一段时长，最多两个单位
    static func span(_ s: Double?) -> String {
        guard let s, s >= 0 else { return none }
        let n = Int(s)
        if n < 60 { return "\(n) 秒" }
        if n < 3600 { return n < 600 && n % 60 > 0 ? "\(n / 60) 分 \(n % 60) 秒" : "\(n / 60) 分钟" }
        if n < 86400 { return "\(n / 3600) 小时" + (n % 3600 >= 60 ? " \(n % 3600 / 60) 分" : "") }
        return "\(n / 86400) 天" + (n % 86400 >= 3600 ? " \(n % 86400 / 3600) 小时" : "")
    }
    /// 内存按 1024 算，和活动监视器一致
    static func gib(_ b: Double?) -> String {
        guard let b else { return none }
        if b < 1_073_741_824 { return String(format: "%.0f MB", b / 1_048_576) }
        return String(format: b >= 10 * 1_073_741_824 ? "%.1f GB" : "%.2f GB", b / 1_073_741_824)
    }
    static func axis(_ d: Date, days: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = days ? "M/d" : "HH:mm"
        return f.string(from: d)
    }
    static func watt(_ w: Double?) -> String { w.map { String(format: $0 >= 10 ? "%.0f W" : "%.1f W", $0) } ?? none }
    static func ghz(_ m: Double?) -> String { m.map { $0 >= 1000 ? String(format: "%.2f GHz", $0 / 1000) : String(format: "%.0f MHz", $0) } ?? none }
}

/// 哪些页有原生的；没有的照旧显示网页
enum NativePages {
    static let kinds: Set<String> = ["ov", "mac", "ci", "gpu", "jobs", "vac", "apps", "dev", "rt", "res", "ev", "dns", "tr", "mon", "s2-ov", "s2-dev"]
    static func has(_ key: String) -> Bool { kinds.contains(Pages.item(key)?.native ?? key) }
}

/// 选中的页：有原生就用原生，否则网页
struct PageHost: View {
    let key: String
    @Environment(Router.self) private var router
    var body: some View {
        if NativePages.has(key), !router.asWeb.contains(key) {
            switch Pages.item(key)?.native ?? key {
            case "ov": OverviewPage()
            case "mac": MacPage()
            case "ci": CiPage()
            case "gpu": GpuPage()
            case "jobs": JobsPage()
            case "apps": AppsPage()
            case "dev": DevicesPage()
            case "rt": RouterPage()
            case "res": NasPage()
            case "ev": EventsPage()
            case "dns": DnsPage()
            case "tr": TrafficPage()
            case "mon": MonitorPage()
            case "s2-ov": SecondSitePage()
            case "s2-dev": SecondSiteDevicesPage()
            default: VacuumPage()
            }
        } else { WebPageView(key: key) }
    }
}
