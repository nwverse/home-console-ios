import SwiftUI

struct AlertItem: Identifiable {
    enum State { case open, quiet, recovered }
    let id: Int
    let time: Double?
    let src: String
    let msg: String
    let fix: String?
    let fixTime: Double?
    let state: State

    static func list(_ overview: J) -> [AlertItem] {
        overview.alerts.arr.enumerated().compactMap { i, a in
            guard let m = a.msg.str else { return nil }
            let s: State = switch a.state.str {
            case "open": .open
            case "recovered": .recovered
            case nil: a.resolved.bool == true ? .recovered : .open
            default: .quiet     // 没再报、状态不明
            }
            return AlertItem(id: i, time: a.t.num, src: a.src.str ?? "其他", msg: m, fix: a.fix_msg.str, fixTime: a.fix_t.num, state: s)
        }
    }
}

struct AlertsSection: View {
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    @State private var expanded = false

    var body: some View {
        let all = AlertItem.list(store.overview)
        let open = all.filter { $0.state == .open }, quiet = all.filter { $0.state == .quiet }, done = all.filter { $0.state == .recovered }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("需要留意的事").font(.headline).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("全部事件") { router.go(page: Pages.key("ev")) }.font(.subheadline).tint(Ink.mint)
            }
            VStack(alignment: .leading, spacing: 0) {
                if !store.overview.exists {
                    row { Text("还没取到告警").font(.subheadline).foregroundStyle(Ink.sub) }
                } else if open.isEmpty {
                    row {
                        Label { Text("现在没有要处理的").font(.subheadline).foregroundStyle(Ink.text) } icon: { Image(systemName: "checkmark.circle").foregroundStyle(Ink.good) }
                    }
                }
                ForEach(open.prefix(20)) { a in line(a); }
                ForEach(quiet.prefix(5)) { a in Divider().overlay(Ink.line); line(a) }
                if !done.isEmpty {
                    Divider().overlay(Ink.line)
                    Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                        HStack {
                            Text("已经恢复的 \(done.count) 条").font(.subheadline).foregroundStyle(Ink.sub)
                            Spacer()
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Ink.sub).rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .padding(.vertical, 13).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(expanded ? "收起" : "展开")
                    if expanded { ForEach(done.prefix(20)) { a in Divider().overlay(Ink.line); line(a) } }
                }
            }
            .padding(.vertical, -4)
            .card()
        }
    }

    private func row(@ViewBuilder _ c: () -> some View) -> some View { c().padding(.vertical, 13) }

    private func line(_ a: AlertItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: a.state == .open ? "exclamationmark.triangle.fill" : a.state == .quiet ? "clock" : "checkmark")
                .font(.footnote).foregroundStyle(a.state == .open ? Ink.warn : Ink.unknown).frame(width: 18).padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.msg).font(.subheadline).foregroundStyle(a.state == .open ? Ink.text : Ink.sub)
                if a.state == .recovered, let f = a.fix { Text(f).font(.caption).foregroundStyle(Ink.sub).lineLimit(3) }
                Text("\(a.src) · \(Fmt.ago(a.time))" + (a.state == .quiet ? " · 后来没再报" : "")).font(.caption).foregroundStyle(Ink.sub).digits()
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
