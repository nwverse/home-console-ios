import SwiftUI

/// 事件：最近 3 天，连着重复的并成一条
struct EventsPage: View {
    @MainActor @Observable final class Model { var filter = "要留意的"; var limit = 60 }
    struct Item: Identifiable { let id: Int; let t: Double; let first: Double; let count: Int; let src: String; let msg: String; let note: String?; let state: State_ }
    enum State_ { case open, unsure, quiet, fixed, work, info
        var word: String { switch self { case .open: "要留意"; case .unsure: "不确定"; case .quiet: "没再报"; case .fixed: "已恢复"; case .work: "维护"; case .info: "" } }
        var color: Color { switch self { case .open: Ink.crit; case .unsure: Ink.warn; case .fixed: Ink.good; default: Ink.sub } }
    }
    @State private var page = PageData()
    @State private var ui = Model()
    private let path = "api/events?hours=72"

    var body: some View {
        PageShell(key: "ev", main: path, paths: [path], every: 30, page: page) { n in
            let raw = page[path].arr, all = raw.map(state), src = Array(Set(raw.compactMap { $0.src.str })).sorted(), l = items(raw)
            SpanGrid(columns: n) {
                StatTile(label: "还没恢复", value: "\(all.filter { $0 == .open }.count) 条", level: all.contains(.open) ? .crit : .good)
                StatTile(label: "不确定", value: "\(all.filter { $0 == .unsure }.count) 条", note: "超过一天，没看到恢复")
                StatTile(label: "已恢复", value: "\(all.filter { $0 == .fixed || $0 == .quiet }.count) 条")
                StatTile(label: "最近 3 天一共", value: "\(raw.count) 条")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["要留意的", "全部"] + src, id: \.self) { f in
                        let on = ui.filter == f
                        Button(f) { ui.filter = f; ui.limit = 60 }.font(.footnote.weight(.medium)).foregroundStyle(on ? Ink.page : Ink.text)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(on ? Ink.mint : Ink.card, in: Capsule()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            if l.isEmpty { Panel(title: ui.filter) { Text("最近 3 天没有").font(.footnote).foregroundStyle(Ink.sub) } }
            ForEach(days(Array(l.prefix(ui.limit))), id: \.0) { day, list in
                Panel(title: day) { ForEach(Array(list.enumerated()), id: \.element.id) { i, e in if i > 0 { Divider() }; row(e) } }
            }
            if l.count > ui.limit { Button("再看 60 条（还有 \(l.count - ui.limit) 条）") { ui.limit += 60 }.font(.footnote).frame(maxWidth: .infinity) }
        }
    }

    private func state(_ e: J) -> State_ {
        if e.src.str == "维护" { return .work }
        guard e.level.str == "warn" || e.level.str == "crit" else { return .info }
        switch e.state.str { case "recovered": return .fixed; case "quiet": return .quiet; case "unknown": return .unsure; default: return e.resolved.bool == true ? .fixed : .open }
    }
    private func items(_ raw: [J]) -> [Item] {
        var out: [Item] = [], at: [String: Int] = [:]
        for e in raw.sorted(by: { ($0.t.num ?? 0) > ($1.t.num ?? 0) }) {
            let s = state(e), src = e.src.str ?? "其他"
            if ui.filter == "要留意的" ? s == .info || s == .work : ui.filter != "全部" && src != ui.filter { continue }
            guard let t = e.t.num, let m = e.msg.str else { continue }
            // 同一天里同一句话并成一条
            let k = "\(Int((t + Double(TimeZone.current.secondsFromGMT())) / 86400))|\(src)|\(m)|\(s)"
            if let i = at[k] { let o = out[i]; out[i] = Item(id: o.id, t: o.t, first: t, count: o.count + 1, src: src, msg: m, note: o.note, state: s) }
            else { at[k] = out.count; out.append(Item(id: out.count, t: t, first: t, count: 1, src: src, msg: m, note: s == .fixed || s == .quiet ? e.why.str : nil, state: s)) }
        }
        return out
    }
    private func days(_ l: [Item]) -> [(String, [Item])] {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEEE"
        var out: [(String, [Item])] = []
        for e in l {
            let d = Date(timeIntervalSince1970: e.t), k = Calendar.current.isDateInToday(d) ? "今天" : Calendar.current.isDateInYesterday(d) ? "昨天" : f.string(from: d)
            if out.last?.0 == k { out[out.count - 1].1.append(e) } else { out.append((k, [e])) }
        }
        return out
    }
    private func row(_ e: Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(e.src).font(.caption.weight(.medium)).foregroundStyle(Ink.sub)
                Text(e.count > 1 ? "\(hm(e.first))–\(hm(e.t))，\(e.count) 次" : hm(e.t)).font(.caption).foregroundStyle(Ink.sub).digits()
                Spacer(minLength: 4)
                if !e.state.word.isEmpty { Pill(text: e.state.word, color: e.state.color) }
            }
            Text(e.msg).font(.footnote).foregroundStyle(e.state == .open || e.state == .unsure ? Ink.text : Ink.sub).fixedSize(horizontal: false, vertical: true)
            if let n = e.note { Text(n).font(.caption).foregroundStyle(Ink.sub) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func hm(_ t: Double) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: Date(timeIntervalSince1970: t)) }
}
