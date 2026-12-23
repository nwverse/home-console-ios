import SwiftUI

struct HomeView: View {
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var size
    @State private var width: CGFloat = 0

    private var pad: CGFloat { width >= 600 ? 24 : 16 }
    private func columns(min m: CGFloat, max: Int) -> Int {
        if size.isAccessibilitySize { return width >= 900 ? 2 : 1 }
        return Swift.min(max, Swift.max(2, Int((width - pad * 2 + 12) / (m + 12))))
    }
    private var machineColumns: Int {
        let n = columns(min: 235, max: 5)
        return n == 4 ? 3 : n      // 五张卡：两列、三列、五列都能排满，四列会空
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 12) {
                        SummaryBar { withAnimation { proxy.scrollTo("alerts", anchor: .top) } }
                        ConnectionBanner()
                    }
                    if store.hasData || store.phase == .ok {
                        VStack(alignment: .leading, spacing: 26) {
                        section("机器") { MachinesSection(columns: machineColumns) }
                        ForEach(Catalog.groups) { g in
                            section(g.name) {
                                SpanGrid(columns: columns(min: 200, max: 5)) {
                                    ForEach(g.apps) { AppCard(app: $0).span($0.wide ? 2 : 1) }
                                }
                            }
                        }
                        AlertsSection().id("alerts")
                        }
                        // 旧数据看起来要和新数据不一样
                        .saturation(store.live ? 1 : 0.25).opacity(store.live ? 1 : 0.7)
                    } else if store.phase == .probing {
                        ProgressView("正在找回家的路…").frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, pad)
                .padding(.top, 4)
                .padding(.bottom, 32)
                .opacity(width == 0 ? 0 : 1)
            }
            .refreshable { await store.reconnect() }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            #if DEBUG
            .task {
                guard let s = ProcessInfo.processInfo.environment["KC_SCROLL"] else { return }
                try? await Task.sleep(for: .seconds(4))
                proxy.scrollTo(s, anchor: .top)
            }
            #endif
        }
        .background(Ink.page.ignoresSafeArea())
        .navigationTitle("家里控制台")
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
            content()
        }
        .id(title)
    }
}

/// 顶上一行：总体好不好，走的哪条路，几点的数据
struct SummaryBar: View {
    @Environment(HomeStore.self) private var store
    let toAlerts: () -> Void

    private var summary: (Health, String) {
        guard store.hasData else { return (.unknown, store.phase == .probing ? "正在连接" : "还没有数据") }
        guard store.live else { return (.unknown, store.phase == .probing ? "正在连接" : "这是旧数据") }
        if !store.errors.isEmpty { return (.warn, "有一部分没取到") }
        guard store.overview.wan.up.bool != nil, store.resources.services.arr.contains(where: { $0.ok.bool != nil }) else { return (.unknown, "数据不全") }
        let down = Catalog.allApps.filter { AppStatus($0, store).health == .crit }.map(\.name)
        let open = AlertItem.list(store.overview).filter { $0.state == .open }.count
        if store.overview.wan.up.bool == false { return (.crit, "家里外网断了") }
        if !down.isEmpty { return (.crit, down.count == 1 ? "\(down[0]) 打不开" : "\(down.count) 个应用打不开") }
        if open > 0 { return (.warn, "有 \(open) 件事要留意") }
        return (.good, "家里一切正常")
    }

    var body: some View {
        let (h, text) = summary
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { status(h, text); Spacer(minLength: 12); route }
            VStack(alignment: .leading, spacing: 4) { status(h, text); route }
        }
        .accessibilityIdentifier("summary")
    }

    @ViewBuilder private func status(_ h: Health, _ text: String) -> some View {
        let l = HStack(spacing: 6) {
            StatusDot(health: h).accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text).lineLimit(1)
        }
        if h == .warn { Button(action: toAlerts) { l }.buttonStyle(.plain) } else { l }
    }
    private var route: some View {
        HStack(spacing: 5) {
            if let r = store.route { Image(systemName: r.symbol).accessibilityHidden(true); Text("走" + r.name) }
            if let t = store.lastTime {
                if store.route != nil { Text("·") }
                Text(Fmt.clock(t) + (store.live ? "" : " 的"))
            }
        }
        .font(.caption).foregroundStyle(Ink.sub).digits()
        .accessibilityElement(children: .combine)
    }
}

/// 没连上、没登录、有接口失败时的提示条
struct ConnectionBanner: View {
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        switch store.phase {
        case .needLogin:
            banner("person.badge.key", Ink.mint, "要先登录一次",
                   "家里局域网和 Tailscale 都没连上，只剩外面的地址，它要登录才能看。" + (store.hasData ? "下面是上次的数据。" : "")) {
                Button("登录") { router.showLogin = true }.buttonStyle(.borderedProminent).foregroundStyle(Ink.page).accessibilityIdentifier("login")
            }
        case .offline:
            banner("wifi.slash", Ink.warn, "现在连不上家里",
                   "几条路都试过了，没有一条通。看看手机有没有联网；在外面可以打开 Tailscale。" + (store.hasData ? "下面是上次的数据。" : "")) {
                Button("再试一次") { Task { await store.reconnect() } }.buttonStyle(.bordered).accessibilityIdentifier("retry")
            }
        case .ok where !store.errors.isEmpty:
            let names = Feed.allCases.filter { store.errors[$0] != nil }.map(\.name).joined(separator: "、")
            banner("exclamationmark.triangle", Ink.warn, "这几项没取到：\(names)",
                   (store.errors.values.first ?? "") + "。会接着自动重试" + (store.hasData ? "，先显示上次的数据。" : "。")) { EmptyView() }
        default: EmptyView()
        }
    }

    private func banner(_ icon: String, _ c: Color, _ title: String, _ text: String, @ViewBuilder _ action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).font(.title3).foregroundStyle(c).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.text)
                    Text(text).font(.footnote).foregroundStyle(Ink.sub)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            action()
        }
        .card()
    }
}
