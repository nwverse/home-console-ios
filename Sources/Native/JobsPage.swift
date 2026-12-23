import SwiftUI

/// 后台任务：读任务总线，状态一变马上更新
struct JobsPage: View {
    @State private var page = PageData()
    @Environment(HomeStore.self) private var store
    @AppStorage("jobsDone") private var showDone = true
    private let bus = "api/x/bus", nas = "api/x/tasks"

    var body: some View {
        let _ = showDone      // 展开状态在 PageShell 里用，这里读一次才会跟着变
        PageShell(key: "jobs", main: bus, paths: [bus, nas], every: 30, page: page) { n in
            let d = page[bus], all = d.tasks.arr
            let on = all.filter { !["done", "idle"].contains($0.state.str ?? "") }, off = all.filter { ["done", "idle"].contains($0.state.str ?? "") }
            let bad = d.bridges.dict.filter { $0.value.err.str != nil }.keys.sorted()
            if let e = d.err.str { NoteBar(text: e) }
            if !bad.isEmpty { NoteBar(text: "这几处暂时读不到：" + bad.joined(separator: "、")) }
            SpanGrid(columns: n == 1 ? 1 : 3) {
                StatTile(label: "在跑", value: "\(on.filter { $0.state.str == "running" }.count) 个")
                StatTile(label: "出错或失联", value: "\(on.filter { ["failed", "lost"].contains($0.state.str ?? "") }.count) 个", level: on.contains { ["failed", "lost"].contains($0.state.str ?? "") } ? .warn : .good)
                StatTile(label: "已完成和空闲", value: "\(off.count) 个")
            }
            Panel(title: "正在进行", sub: on.isEmpty ? "现在没有在跑的任务" : nil) { rows(on) }
            nasTasks(page[nas])
            Panel(title: "已完成和空闲") {
                DisclosureGroup("\(off.count) 个", isExpanded: $showDone) { VStack(alignment: .leading, spacing: 12) { rows(off) }.padding(.top, 10) }.font(.footnote).tint(Ink.sub)
            }
        }
        .task(id: store.route) { await follow() }
    }

    /// 请求挂着等，有变化立刻返回；断了就隔一会儿再接
    private func follow() async {
        var bad = 0.0
        while !Task.isCancelled, let r = store.route {
            let seq = page[bus]["seq"].int ?? 0
            do {
                page.put(bus, try await Net.shared.get(r, "\(bus)?since=\(seq)&wait=20", timeout: 35).0)
                bad = 0
            } catch is CancellationError { return } catch {
                bad += 1
                if bad > 1 { page.fail(bus, (error as? NetError)?.text ?? "没取到") }
            }
            try? await Task.sleep(for: .seconds(bad > 0 ? min(30, bad * 3) : 0.8))
        }
    }

    private func rows(_ l: [J]) -> some View { ForEach(Array(l.enumerated()), id: \.offset) { i, t in if i > 0 { Divider() }; row(t) } }

    private func row(_ t: J) -> some View {
        let names: [String: (String, Color)] = ["running": ("在跑", Ink.mint), "waiting": ("在等", Ink.warn), "failed": ("出错", Ink.crit), "lost": ("失联", Ink.crit), "done": ("完成", Ink.good), "idle": ("空闲", Ink.sub)]
        let s = t.state.str ?? "", st = names[s] ?? (s, Ink.sub), live = ["running", "waiting", "lost"].contains(s), now = Date().timeIntervalSince1970
        let when = live ? t.started.num.map { "已跑 " + Fmt.span(now - $0) } : t.ended.num.map { Fmt.hm($0) + (s == "failed" ? " 出错" : " 完成") }
        let eta = s == "running" ? t.eta.num.map { "预计 \(Fmt.hm($0)) 完成" } : nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(t.name.str ?? "?").font(.footnote.weight(.medium)).foregroundStyle(Ink.text)
                Spacer(minLength: 8)
                Pill(text: st.0, color: st.1)
            }
            if live, let p = t.pct.num {
                HStack(spacing: 10) { Bar(value: p); Text(amount(t)).font(.caption.weight(.medium)).foregroundStyle(Ink.text).digits() }
            }
            if s == "lost" { Text("\(Fmt.span(t.seen.num.map { now - $0 }))没有消息了，可能断了").font(.caption).foregroundStyle(Ink.crit) }
            if let x = t.stage.str { Text(x).font(.caption).foregroundStyle(Ink.text) }
            if let x = t.msg.str { Text(x).font(.caption).foregroundStyle(Ink.sub).lineLimit(3) }
            Text([t.host.str, live ? nil : amount(t), when, eta].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.sub).digits()
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func amount(_ t: J) -> String {
        if let total = t.total.num, total > 0, let unit = t.unit.str, unit != "%" {
            return unit == "字节" ? "\(Fmt.size(t.done.num)) / \(Fmt.size(total))" : "\(Fmt.count(t.done.int)) / \(Fmt.count(Int(total))) \(unit)"
        }
        return t.pct.num.map { Fmt.pct($0) } ?? ""
    }

    @ViewBuilder private func nasTasks(_ d: J) -> some View {
        let l = d.tasks.arr
        if !l.isEmpty {
            Panel(title: "NAS 上占处理器的", sub: d.age.num.map { "\(Fmt.span($0))前采的" }) {
                ForEach(Array(l.enumerated()), id: \.offset) { _, t in
                    Line(name: t.name.str ?? "?", value: t.cpu.num.map { String(format: "%.1f 核", $0) } ?? Fmt.none, note: t.pct.num.map { "做了 \(Fmt.pct($0))" } ?? t.note.str)
                }
            }
        }
    }
}
