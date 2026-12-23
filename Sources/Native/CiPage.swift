import SwiftUI

/// 帮忙编译和测试 App 的那台 Mac：在不在线、两台 Mac 上的测试、每晚检查；两个暂停按钮都要再点一次确认
struct CiPage: View {
    /// 放在一个对象里，原因同扫地机页
    @MainActor @Observable final class Model {
        var ask: Ask?
        var busy = false
        var result: (text: String, ok: Bool)?
        var canAct: Bool?
    }
    struct Ask: Identifiable { let id = UUID(); let title: String; let detail: String; let button: String; let body: [String: Any] }

    @State private var page = PageData()
    @State private var ui = Model()
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    private let path = Home.path("api/x/ci")
    private let name = Home.c.ci.name.str ?? "这台 Mac"

    var body: some View {
        PageShell(key: "ci", main: path, paths: [path], every: 20, page: page) { n in
            let d = page[path], m = d.mbp, gone = d.mbp_err.str != nil || !m.exists
            if let e = d.err.str { NoteBar(text: e, level: .crit) }
            if let a = d.age.num, a > 300 { NoteBar(text: "数据是 \(Fmt.span(a))前的，采集可能停了") }
            if let e = d.runs_err.str { NoteBar(text: "测试列表没更新：\(e)") }
            if gone, let t = d.mbp_t.num { NoteBar(text: "\(name) 最后一次连上是 \(Fmt.hm(t))") }
            SpanGrid(columns: n) { stats(d, m, gone) }
            worker(d)
            runs(d)
            nightly(d.sweep)
        }
        .task(id: store.route) {
            guard store.route != nil else { return }
            ui.canAct = (try? await Net.shared.get(.outside, "api/whoami", timeout: 10).0)?.can_act.bool ?? false
        }
        .alert(ui.ask?.title ?? "", isPresented: Binding(get: { ui.ask != nil }, set: { if !$0 { ui.ask = nil } }), presenting: ui.ask) { a in
            Button(a.button) { Task { await send(a.body) } }
            Button("取消", role: .cancel) {}
        } message: { Text($0.detail) }
    }

    @ViewBuilder private func stats(_ d: J, _ m: J, _ gone: Bool) -> some View {
        let s = state(d, m, gone), mem = m.mem_free.num.map { 100 - $0 }
        let disk = m.disk_size.num.flatMap { t in m.disk_free.num.map { t > 0 ? 100 * (1 - $0 / t) : 0 } }
        StatTile(label: "现在", value: s.0, note: s.1, level: s.2)
        StatTile(label: "CPU", value: gone ? Fmt.none : Fmt.pct(m.cpu.num), note: gone ? nil : "开着 \(m.sims.int ?? 0) 台模拟 iPhone · \((m.idle_s.num ?? 0) > 900 ? "没人在用" : "有人在用")", bar: gone ? nil : m.cpu.num)
        StatTile(label: "内存", value: gone ? Fmt.none : Fmt.pct(mem), note: gone ? nil : "一共 \(Fmt.gib(m.mem_size.num))", bar: gone ? nil : mem)
        StatTile(label: "硬盘还剩", value: gone ? Fmt.none : Fmt.size(m.disk_free.num), note: gone ? nil : "一共 \(Fmt.size(m.disk_size.num))", level: !gone && (m.disk_free.num ?? .infinity) < 60e9 ? .warn : .good, bar: gone ? nil : disk)
    }
    private func state(_ d: J, _ m: J, _ gone: Bool) -> (String, String?, Health) {
        let busy = m.busy.bool == true
        if gone { return ("连不上", "可能合盖、带出门了，或者没在家里的网络", .unknown) }
        if d.mbp_paused.bool == true { return (busy ? "跑完就停" : "已暂停", busy ? "手上这个跑完就不再接新的" : "不接新任务，都由另一台跑", .warn) }
        if m.ac.bool == false { return (busy ? "跑完就停" : "没插电", "电量 \(Fmt.pct(m.batt.num))，插上电才接活", .warn) }
        if m.online.bool != true { return ("没在线", "两分钟内会自己重试", .warn) }
        if busy { return ("正在干活", d.runs.arr.first { $0.state.str == "running" && $0.where.str == name }?.what.str, .good) }
        return ("空闲", "有任务就接", .good)
    }

    private func worker(_ d: J) -> some View {
        let off = d.mbp_paused.bool == true
        return Panel(title: off ? "已暂停接活" : "会自动接活", sub: nil) {
            Text("插着电才接。有人在用时开 1 台模拟 iPhone，15 分钟没人动才开 2 台。").font(.caption).foregroundStyle(Ink.sub)
            if ui.canAct == false {
                NoteBar(text: "要登录后才能暂停和继续，现在只能看")
                Button("登录") { router.showLogin = true }.buttonStyle(.bordered)
            }
            if let id = Home.c.ci.worker.str {
                toggle(off, id, "暂停接活", "继续接活", .init(title: "先别接测试？", detail: "手上这个跑完就停，之后都由另一台 Mac 跑。", button: "暂停", body: ["action": "x.macjobs.pause", "id": id]),
                       .init(title: "继续接测试？", detail: "大约两三分钟后上线。", button: "继续", body: ["action": "x.macjobs.resume", "id": id]))
            }
            if ui.busy { HStack { ProgressView(); Text("已发出，等回应…").font(.footnote).foregroundStyle(Ink.sub) } }
            if let r = ui.result { NoteBar(text: r.text, level: r.ok ? .good : .crit) }
        }
    }
    private func toggle(_ off: Bool, _ id: String, _ pause: String, _ resume: String, _ a: Ask, _ b: Ask) -> some View {
        Button { ui.ask = off ? b : a } label: { Label(off ? resume : pause, systemImage: off ? "play.fill" : "pause.fill") }
            .buttonStyle(.bordered).disabled(ui.canAct != true || ui.busy)
    }
    private func send(_ body: [String: Any]) async {
        ui.busy = true; ui.result = nil
        do { ui.result = (try await Net.shared.act(body), true) }
        catch { ui.result = ("没成功：" + ((error as? ActError)?.text ?? (error as? NetError)?.text ?? "连不上"), false) }
        ui.busy = false
        // 控制台那边开关状态缓存 10 秒，等它过期再读，免得按钮又变回去
        try? await Task.sleep(for: .seconds(11))
        if let r = store.route { await page.load([path], via: r) }
    }

    @ViewBuilder private func runs(_ d: J) -> some View {
        let all = d.runs.arr, now = Date().timeIntervalSince1970
        let live = all.filter { $0.state.str == "running" } + all.filter { $0.state.str == "queued" }.sorted { ($0.created.num ?? 0) < ($1.created.num ?? 0) }
        let done = all.filter { $0.state.str == "done" }.sorted { ($0.end.num ?? 0) > ($1.end.num ?? 0) }
        Panel(title: "正在跑和排队", sub: live.isEmpty ? "现在没有测试" : "两台 Mac 一起算") {
            ForEach(Array(live.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider() }
                let on = r.state.str == "running"
                row(r, on ? "\(step(r.step.str)) · 已跑 \(Fmt.span(r.start.num.map { max(0, now - $0) }))" : (r.only.str.map { "只等 \($0)" } ?? "哪台空了哪台接") + " · 等了 \(Fmt.span(r.created.num.map { max(0, now - $0) }))",
                    on ? r.where.str ?? "在跑" : "排队", on ? Ink.mint : Ink.warn)
            }
        }
        Panel(title: "最近的结果", sub: done.isEmpty ? "还没有" : nil) {
            ForEach(Array(done.prefix(8).enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider() }
                let took = r.end.num.flatMap { e in r.start.num.map { e - $0 } }
                row(r, [r.where.str ?? "没开始跑", took.map { $0 < 60 ? "用了不到 1 分钟" : "用了 \(Fmt.span($0))" }, Fmt.ago(r.end.num ?? r.created.num ?? now)].compactMap { $0 }.joined(separator: " · "), word(r.result.str).0, word(r.result.str).1)
            }
        }
    }
    private func row(_ r: J, _ note: String, _ tag: String, _ color: Color) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(r.what.str ?? "测试").font(.footnote.weight(.medium)).foregroundStyle(Ink.text)
                if let b = r.branch.str { Text(b).font(.caption2).foregroundStyle(Ink.sub).lineLimit(1).truncationMode(.middle) }
                Text(note).font(.caption).foregroundStyle(Ink.sub).digits()
            }
            Spacer(minLength: 8)
            Pill(text: tag, color: color)
        }
        .accessibilityElement(children: .combine)
    }
    private func word(_ s: String?) -> (String, Color) {
        switch s {
        case "success": ("通过", Ink.good)
        case "failure": ("没通过", Ink.crit)
        case "timed_out": ("超时", Ink.crit)
        case "cancelled": ("取消了", Ink.sub)
        default: ("没跑成", Ink.warn)
        }
    }
    private func step(_ s: String?) -> String {
        switch s {
        case "Build", "Build for testing": "正在编译"
        case "Unit and UI tests", "Test": "正在测试"
        case "Sweep": "正在逐页检查"
        case "Screenshots": "正在截图"
        case "Generate project", "Start fixture server", "Set up job": "准备中"
        default: "正在跑"
        }
    }

    @ViewBuilder private func nightly(_ s: J) -> some View {
        if s.exists {
            let off = s.paused.bool == true, left = s.plan.arr.count
            Panel(title: "每晚全页面检查", sub: "把 App 每一页都点开看一遍") {
                Text((off ? "已暂停，不会再开新的" : s.running.bool == true ? "正在跑" : "下次 \(Fmt.hm(s.next.num)) 开始") + (left > 0 ? "，还有 \(left) 段没跑" : "，没有要跑的")).font(.footnote).foregroundStyle(Ink.text).digits()
                if left > 0 { FlowRow(spacing: 6) { ForEach(Array(s.plan.arr.enumerated()), id: \.offset) { _, p in Pill(text: p.seg.str ?? "?", color: Ink.sub) } } }
                if let id = Home.c.ci.nightly.str {
                    toggle(off, id, "暂停每晚检查", "恢复每晚检查", .init(title: "暂停每晚检查？", detail: "正在跑的这一段会跑完，之后不再开新的。", button: "暂停", body: ["action": "x.macjobs.pause", "id": id]),
                           .init(title: "恢复每晚检查？", detail: "到点会照常开始。", button: "恢复", body: ["action": "x.macjobs.resume", "id": id]))
                }
                ForEach(Array(s.done.arr.prefix(8).enumerated()), id: \.offset) { _, x in
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.seg.str ?? "?").font(.footnote.weight(.medium)).foregroundStyle(Ink.text)
                            Text([x.where.str, Fmt.hm(x.t.num)].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.sub).digits()
                        }
                        Spacer(minLength: 8)
                        Pill(text: word(x.result.str).0, color: word(x.result.str).1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
