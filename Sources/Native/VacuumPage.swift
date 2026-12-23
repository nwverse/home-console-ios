import SwiftUI

/// 扫地机：地图、状态、控制。会让机器动的操作都要再点一次确认
struct VacuumPage: View {
    /// 放在一个对象里：内容是在 PageShell 里画的，用 @State 的话那边收不到变化
    @MainActor @Observable final class Model {
        var plan: UIImage?
        var picked: Set<Int> = []
        var ask: Ask?
        var busy = false
        var result: (text: String, ok: Bool)?
        var canAct: Bool?
    }
    @State private var page = PageData()
    @State private var ui = Model()
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    private let path = "api/x/vacuum"

    struct Ask: Identifiable { let id = UUID(); let title: String; let detail: String; let button: String; let body: [String: Any] }

    var body: some View {
        PageShell(key: "vac", main: path, paths: [path], every: 4, page: page) { n in
            let d = page[path], s = d.status, m = d.map
            if d.ok.bool == false { NoteBar(text: d.err.str ?? "连不上扫地机", level: .crit) }
            else if let a = d.age.num, a > 300 { NoteBar(text: "状态是 \(Fmt.span(a))前的") }
            if (s.error_code.int ?? 0) != 0 || s.dock_error_text.str != nil { NoteBar(text: s.dock_error_text.str ?? "机器报错（代码 \(s.error_code.int ?? 0)）", level: .crit) }
            SpanGrid(columns: n) {
                StatTile(label: "状态", value: s.state_name.str ?? Fmt.none, note: s.clean_percent.num.map { "这趟扫了 \(Fmt.pct($0))" })
                StatTile(label: "电量", value: Fmt.pct(s.battery.num), note: s.charging.bool == true ? "在充电" : nil, level: (s.battery.num ?? 100) < 20 ? .warn : .good, bar: s.battery.num)
                StatTile(label: "这趟面积", value: s.clean_area_m2.num.map { String(format: "%.1f 平方米", $0) } ?? Fmt.none, note: "用时 \(Fmt.span(s.clean_time_s.num))")
                StatTile(label: "吸力", value: s.modes.fan.str ?? Fmt.none, note: "路线 \(s.modes.route.str ?? Fmt.none)")
            }
            FloorMap(map: m, plan: ui.plan, picked: Binding(get: { ui.picked }, set: { ui.picked = $0 }), locked: working(s)).card(pad: 8)
            controls(s, m)
            supplies(s)
        }
        .task(id: store.route) {
            guard let r = store.route else { return }
            ui.canAct = (try? await Net.shared.get(.outside, "api/whoami", timeout: 10).0)?.can_act.bool ?? false
        }
        .task(id: store.route) {
            guard ui.plan == nil, let r = store.route, let (d, _) = try? await URLSession.shared.data(from: r.base.appending(path: Home.c.vacuum.plan.str ?? "static/plan.png")) else { return }
            ui.plan = UIImage(data: d)
        }
        .alert(ui.ask?.title ?? "", isPresented: Binding(get: { ui.ask != nil }, set: { if !$0 { ui.ask = nil } }), presenting: ui.ask) { a in
            Button(a.button) { Task { await send(a.body) } }
            Button("取消", role: .cancel) {}
        } message: { Text($0.detail) }
    }

    /// 正在扫、暂停中、回基站的路上：不能再选房间
    private func working(_ s: J) -> Bool {
        s.cleaning.bool == true || s.midway.bool == true || s.resume.bool == true || s.in_returning.int == 1 || [6, 10].contains(s.state.int ?? 0)
    }
    private func names(_ m: J) -> [Int: String] {
        Dictionary(m.rooms.arr.compactMap { r in r.id.int.map { ($0, r.plan[0].str ?? r.name.str ?? "\($0)") } }, uniquingKeysWith: { a, _ in a })
    }

    private func controls(_ s: J, _ m: J) -> some View {
        let on = working(s), paused = s.state.int == 10, room = names(m), sel = ui.picked.sorted().compactMap { room[$0] }.joined(separator: "、")
        let fans = [(101, "安静"), (102, "标准"), (103, "强力"), (104, "最大"), (106, "按房间设置")]
        return Panel(title: "控制", sub: on ? "正在扫这一趟，扫完或停止后才能选房间" : ui.picked.isEmpty ? "点地图选房间，不选就扫全屋" : "选了 \(sel)") {
            if ui.canAct == false {
                NoteBar(text: "要登录后才能控制，现在只能看")
                Button("登录") { router.showLogin = true }.buttonStyle(.bordered)
            }
            FlowRow(spacing: 10) {
                if paused { act("继续", "play.fill", prominent: true, .init(title: "继续扫？", detail: "扫地机会接着这一趟扫。", button: "继续", body: ["action": "x.vacuum.resume"])) }
                else if on { act("暂停", "pause.fill", prominent: true, .init(title: "暂停？", detail: "扫地机会停在原地。", button: "暂停", body: ["action": "x.vacuum.pause"])) }
                else if ui.picked.isEmpty { act("扫全屋", "play.fill", prominent: true, .init(title: "开始扫全屋？", detail: Home.c.vacuum.allNote.str ?? "所有房间都会扫。", button: "开始", body: ["action": "x.vacuum.start"])) }
                else { act("扫 \(ui.picked.count) 间", "play.fill", prominent: true, .init(title: "开始扫这几间？", detail: sel, button: "开始", body: ["action": "x.vacuum.rooms", "segs": ui.picked.sorted(), "repeat": 1])) }
                if on { act("停止", "stop.fill", .init(title: "停止这一趟？", detail: "没扫完的部分不会接着扫。", button: "停止", body: ["action": "x.vacuum.stop"])) }
                act("回基站", "house.fill", .init(title: "让它回基站？", detail: on ? "这一趟会中断。" : "回去充电。", button: "回基站", body: ["action": "x.vacuum.charge"]))
                act("响一声", "speaker.wave.2.fill", .init(title: "让它响一声？", detail: "用来找机器在哪，不会移动。", button: "响一声", body: ["action": "x.vacuum.find"]))
                Menu {
                    ForEach(fans, id: \.0) { f in Button { Task { await send(["action": "x.vacuum.fan", "value": f.0]) } } label: { if s.fan_power.int == f.0 { Label(f.1, systemImage: "checkmark") } else { Text(f.1) } } }
                } label: { Label("吸力", systemImage: "fan") }.buttonStyle(.bordered)
            }
            .disabled(ui.canAct != true || ui.busy)
            if ui.busy { HStack { ProgressView(); Text("已发出，等机器回应…").font(.footnote).foregroundStyle(Ink.sub) } }
            if let r = ui.result { NoteBar(text: r.text, level: r.ok ? .good : .crit) }
        }
    }
    @ViewBuilder private func act(_ t: String, _ icon: String, prominent: Bool = false, _ a: Ask) -> some View {
        if prominent { Button { ui.ask = a } label: { Label(t, systemImage: icon) }.buttonStyle(.borderedProminent).foregroundStyle(Color(light: 0xFFFFFF, dark: 0x0A0F1A)) }
        else { Button { ui.ask = a } label: { Label(t, systemImage: icon) }.buttonStyle(.bordered) }
    }
    private func send(_ body: [String: Any]) async {
        ui.busy = true; ui.result = nil
        do {
            ui.result = (try await Net.shared.act(body), true)
            ui.picked = []
        } catch { ui.result = ("没成功：" + ((error as? ActError)?.text ?? (error as? NetError)?.text ?? "连不上"), false) }
        ui.busy = false
        if let r = store.route { await page.load([path], via: r) }
    }

    private func supplies(_ s: J) -> some View {
        Panel(title: "耗材") {
            ForEach(Array(s.consumables.arr.enumerated()), id: \.offset) { _, c in
                if let left = c.left_pct.num {
                    VStack(alignment: .leading, spacing: 4) {
                        Line(name: c.name.str ?? "?", value: "剩 \(Fmt.pct(left))" + (c.eta_days.int.map { " · 约 \($0) 天后要换或清理" } ?? ""))
                        Bar(value: left, color: left < 10 ? Ink.crit : left < 25 ? Ink.warn : Ink.mint)
                    }
                }
            }
            Line(name: "每天定时扫", value: s.fix.on.bool == true ? "每天 \(s.fix.hour.int ?? 0) 点" : "关")
            Button("打开石头 App", systemImage: "arrow.up.forward.app") {
                UIApplication.shared.open(URL(string: "https://www.roborock.com/")!, options: [.universalLinksOnly: true]) { ok in if !ok { UIApplication.shared.open(URL(string: "https://apps.apple.com/app/id1462875428")!) } }
            }.font(.footnote)
            Line(name: "出门自动扫", value: s.auto.on.bool == true ? "开" : "关")
        }
    }
}

/// 户型图 + 机器走过的路线，点房间选中
struct FloorMap: View {
    let map: J
    let plan: UIImage?
    @Binding var picked: Set<Int>
    let locked: Bool
    @Environment(\.colorScheme) private var scheme
    /// 户型图多大、显示哪一块（把四周的尺寸标注去掉）；房间的坐标按户型图的像素算
    private let full = CGSize(width: Home.c.vacuum.size[0].num ?? 1000, height: Home.c.vacuum.size[1].num ?? 1000)
    private let crop = { (c: J) in CGRect(x: c[0].num ?? 0, y: c[1].num ?? 0, width: c[2].num ?? 1000, height: c[3].num ?? 1000) }(Home.c.vacuum.crop)

    private struct Room: Identifiable { let id: Int; let name: String; let poly: [CGPoint]
        var center: CGPoint { CGPoint(x: poly.map(\.x).reduce(0, +) / CGFloat(poly.count), y: poly.map(\.y).reduce(0, +) / CGFloat(poly.count)) }
        var area: CGFloat { abs(zip(poly, poly.dropFirst() + poly.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2 }
        var path: Path { Path { p in p.addLines(poly); p.closeSubpath() } }
    }
    private func pt(_ j: J) -> CGPoint? { j[0].num.flatMap { x in j[1].num.map { CGPoint(x: x, y: $0) } } }
    private var rooms: [Room] {
        map.rooms.arr.compactMap { r in
            let p = r.poly.arr.compactMap(pt)
            guard let id = r.id.int, p.count > 2 else { return nil }
            return Room(id: id, name: r.plan[0].str ?? r.name.str ?? "\(id)", poly: p)
        }
    }

    var body: some View {
        let rs = rooms
        GeometryReader { g in
            let k = g.size.width / crop.width
            let move = CGAffineTransform(translationX: -crop.minX, y: -crop.minY).concatenating(CGAffineTransform(scaleX: k, y: k))
            Canvas { c, size in
                c.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12))
                if let plan {
                    var i = c
                    if scheme == .dark { i.addFilter(.colorInvert()) }
                    i.opacity = 0.32
                    i.draw(Image(uiImage: plan), in: CGRect(origin: .zero, size: full).applying(move))
                }
                for r in rs where picked.contains(r.id) {
                    let p = r.path.applying(move)
                    c.fill(p, with: .color(Ink.mint.opacity(0.28))); c.stroke(p, with: .color(Ink.mint), lineWidth: 2)
                }
                let line = map["path"].arr.compactMap(pt)
                if line.count > 1 { c.stroke(Path { $0.addLines(line) }.applying(move), with: .color(Ink.down.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)) }
                for r in rs {
                    let t = c.resolve(label(r.name, on: picked.contains(r.id))), z = t.measure(in: size), o = r.center.applying(move)
                    c.fill(Path(roundedRect: CGRect(x: o.x - z.width / 2 - 5, y: o.y - z.height / 2 - 2, width: z.width + 10, height: z.height + 4), cornerRadius: 7), with: .color(Ink.card.opacity(0.9)))
                    c.draw(t, at: o)
                }
                mark(c, "bolt.fill", map.charger, move, Ink.good)
                mark(c, "robotic.vacuum.fill", map.robot, move, Ink.up)
            }
            .contentShape(Rectangle())
            .onTapGesture { at in
                guard !locked else { return }
                let p = at.applying(move.inverted())
                // 房间的框会重叠，点到几个就选最小的那个
                if let r = rs.filter({ $0.path.contains(p) }).min(by: { $0.area < $1.area }) { if picked.remove(r.id) == nil { picked.insert(r.id) } }
            }
            .accessibilityChildren {
                ForEach(rs) { r in Button(r.name) { if !locked, picked.remove(r.id) == nil { picked.insert(r.id) } }.accessibilityAddTraits(picked.contains(r.id) ? .isSelected : []) }
            }
        }
        .aspectRatio(crop.width / crop.height, contentMode: .fit)
        .frame(maxWidth: 640).frame(maxWidth: .infinity)
    }
    private func label(_ s: String, on: Bool) -> Text { Text(s).font(.caption2.weight(.semibold)).foregroundStyle(on ? Ink.mint : Ink.text) }
    private func mark(_ c: GraphicsContext, _ icon: String, _ j: J, _ m: CGAffineTransform, _ color: Color) {
        guard let x = j.x.num, let y = j.y.num else { return }
        let p = CGPoint(x: x, y: y).applying(m), r = CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)
        c.fill(Path(ellipseIn: r), with: .color(color)); c.stroke(Path(ellipseIn: r), with: .color(Ink.card), lineWidth: 2)
        c.draw(Text(Image(systemName: icon)).font(.system(size: 9, weight: .bold)).foregroundStyle(.white), at: p)
    }
}

/// 一排放不下就换行
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    private func place(_ w: CGFloat, _ s: Subviews) -> ([CGPoint], CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, out: [CGPoint] = []
        for v in s {
            let z = v.sizeThatFits(.unspecified)
            if x > 0, x + z.width > w { x = 0; y += h + spacing; h = 0 }
            out.append(CGPoint(x: x, y: y)); x += z.width + spacing; h = max(h, z.height)
        }
        return (out, y + h)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        return CGSize(width: w, height: place(w, subviews).1)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(b.width, subviews).0) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}
