import SwiftUI

/// 应用：所有应用的入口和状态，加上正在看、正在下的
struct AppsPage: View {
    @State private var page = PageData()
    @Environment(HomeStore.self) private var store
    private let res = "api/resources"

    var body: some View {
        PageShell(key: "apps", main: res, paths: [res], every: 20, page: page) { n in
            let d = page[res], bad = Catalog.allApps.filter { AppStatus($0, store).health == .crit }
            if !bad.isEmpty { NoteBar(text: "打不开：" + bad.map(\.name).joined(separator: "、"), level: .crit) }
            watching(d)
            ForEach(Catalog.groups) { g in
                Text(g.name).font(.headline).foregroundStyle(Ink.text).padding(.top, 8).accessibilityAddTraits(.isHeader)
                SpanGrid(columns: n) { ForEach(g.apps) { AppCard(app: $0).span($0.wide ? 2 : 1) } }
            }
            Text("装了对应的 App 就直接跳过去（名字旁边有箭头），没装开网页。长按可以换").font(.caption).foregroundStyle(Ink.sub)
        }
    }

    @ViewBuilder private func watching(_ d: J) -> some View {
        let play = d.services.arr.first { $0.key.str == "jellyfin" }?.sessions.arr.filter { $0.playing.exists && $0.playing.bool != false } ?? []
        if !play.isEmpty {
            Panel(title: "正在看") {
                ForEach(Array(play.enumerated()), id: \.offset) { _, s in
                    Line(name: s.playing.str ?? s.playing.name.str ?? "正在播放", value: s.user.str ?? "", note: s.device.str, health: .good)
                }
            }
        }
    }
}
