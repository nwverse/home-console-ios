import SwiftUI

/// DNS：查了多少、拦了多少、谁在查、上游快不快
struct DnsPage: View {
    @State private var page = PageData()
    private let dns = "api/dns", ov = "api/overview", dev = "api/dns?part=client_domains"

    var body: some View {
        PageShell(key: "dns", main: dns, paths: [dns, ov], every: 30, slow: [dev], slowEvery: 300, page: page) { n in
            let d = page[dns], o = page[ov].dns
            let q = d.dns_queries.arr.map { $0.num ?? 0 }, b = d.blocked_filtering.arr.map { $0.num ?? 0 }
            let q24 = q.suffix(24).reduce(0, +), b24 = b.suffix(24).reduce(0, +)
            if o.running.bool == false { NoteBar(text: "AdGuard 没在跑，家里会上不了网", level: .crit) }
            else if o.protection.bool == false { NoteBar(text: "去广告被关掉了") }
            SpanGrid(columns: n) {
                StatTile(label: "24 小时查询", value: Fmt.big(Int(q24)) + " 次", note: "平均每小时 \(Fmt.count(Int(q24 / 24)))")
                StatTile(label: "24 小时拦截", value: Fmt.count(Int(b24)) + " 次", note: q24 > 0 ? String(format: "占 %.1f%%", b24 / q24 * 100) : nil)
                StatTile(label: "平均用时", value: d.avg_processing_time.num.map { ms($0) } ?? Fmt.none, note: "最近 7 天", level: (d.avg_processing_time.num ?? 0) > 0.2 ? .warn : .good)
                StatTile(label: "7 天查询", value: Fmt.big(d.num_dns_queries.int) + " 次", note: "拦了 \(Fmt.big(d.num_blocked_filtering.int))")
            }
            let now = (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600, t = q.indices.map { now - Double(q.count - 1 - $0) * 3600 }
            // 最后一格是没满的这个小时，画上去像突然掉下来，不画
            CurveCard(title: "每小时查询", unit: "最近 7 天，次", times: Array(t.dropLast()), curves: [.init(id: "查询", color: Ink.series[0], values: q.dropLast().map { $0 }), .init(id: "拦截", color: Ink.series[1], values: b.dropLast().map { $0 })]) { Fmt.count(Int($0)) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) {
                ranking("查得最多的", "7 天", d.top_queried_domains, Ink.down)
                ranking("拦得最多的", "7 天", d.top_blocked_domains, Ink.up)
                clients(d)
                upstreams(d)
            }
        }
    }
    private func ms(_ s: Double) -> String { s >= 1 ? String(format: "%.1f 秒", s) : String(format: s < 0.01 ? "%.1f 毫秒" : "%.0f 毫秒", s * 1000) }
    /// [{名字: 数}] 这种排行
    private func pairs(_ l: J) -> [(String, Double)] { l.arr.compactMap { e in e.dict.first.flatMap { k, v in v.num.map { (k, $0) } } } }

    private func ranking(_ title: String, _ sub: String, _ l: J, _ c: Color) -> some View {
        let p = pairs(l).prefix(12), top = p.first?.1 ?? 1
        return Panel(title: title, sub: sub) {
            ForEach(Array(p.enumerated()), id: \.offset) { _, x in
                VStack(alignment: .leading, spacing: 4) { Line(name: x.0, value: Fmt.count(Int(x.1))); Bar(value: x.1 / max(top, 1) * 100, color: c) }
            }
        }
    }
    private func clients(_ d: J) -> some View {
        let names = Home.names("dnsClients")
        return Panel(title: "谁在查", sub: "7 天") {
            ForEach(Array(pairs(d.top_clients).enumerated()), id: \.offset) { _, x in
                Line(name: names[x.0] ?? d.client_names[x.0].str?.replacingOccurrences(of: ".lan", with: "") ?? x.0, value: Fmt.big(Int(x.1)), note: x.0)
            }
        }
    }
    private func upstreams(_ d: J) -> some View {
        let names = ["1.0.0.1": "Cloudflare", "1.1.1.1": "Cloudflare", "8.8.8.8": "Google", "8.8.4.4": "Google", "9.9.9.9": "Quad9", "149.112.112.112": "Quad9", "dns.quad9.net": "Quad9"].merging(Home.names("dnsUpstreams")) { $1 }
        let time = Dictionary(pairs(d.top_upstreams_avg_time), uniquingKeysWith: { a, _ in a })
        return Panel(title: "上游", sub: "用得多的在前") {
            ForEach(Array(pairs(d.top_upstreams_responses).enumerated()), id: \.offset) { _, x in
                let host = x.0.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "tcp://", with: "").split(separator: ":").first.map(String.init) ?? x.0, t = time[x.0]
                Line(name: names[host] ?? host, value: "\(Fmt.big(Int(x.1))) 次" + (t.map { " · " + ms($0) } ?? ""), note: host, health: t.map { $0 > 2 ? .warn : .good })
            }
        }
    }
}
