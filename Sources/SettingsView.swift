import SwiftUI

struct SettingsView: View {
    @Environment(HomeStore.self) private var store
    @Environment(Router.self) private var router
    @AppStorage("interval") private var interval = 15
    @AppStorage("useSafari") private var useSafari = false
    @AppStorage("theme") private var theme = "auto"
    @State private var confirmLogout = false

    var body: some View {
        @Bindable var store = store
        Form {
            Group {
            Section {
                ForEach(RouteKind.active) { k in routeRow(k) }
                Button("重新找路", systemImage: "arrow.clockwise") { Task { await store.reconnect() } }
            } header: { Text("怎么连回家") } footer: { Text("自动时从上往下试，用第一条通的。换了网络会自动重新找。") }

            Section {
                Picker("走哪条路", selection: $store.fixed) {
                    Text("自动").tag(RouteKind?.none)
                    ForEach(RouteKind.active) { Text("只走" + $0.name).tag(RouteKind?.some($0)) }
                }
                Picker("多久刷新一次", selection: $interval) { ForEach([10, 15, 30], id: \.self) { Text("\($0) 秒").tag($0) } }
            } footer: { Text("App 切到后台就停止刷新。") }

            Section {
                NavigationLink { AppLinksView() } label: { Label("对应的 App", systemImage: "arrow.up.forward.app") }
                Picker("开网页时", selection: $useSafari) { Text("在 App 里打开").tag(false); Text("用 Safari 打开").tag(true) }
                Picker("外观", selection: $theme) { Text("跟随系统").tag("auto"); Text("浅色").tag("light"); Text("深色").tag("dark") }
            }

            Section {
                Button("登录外面的地址", systemImage: "person.badge.key") { router.showLogin = true }
                Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmLogout = true }
                    .confirmationDialog("退出外面地址的登录？", isPresented: $confirmLogout, titleVisibility: .visible) {
                        Button("确定退出", role: .destructive) { Task { await store.logout() } }
                    } message: { Text("在家和走 Tailscale 不受影响。") }
            } footer: { Text("只有在外面、又没开 Tailscale 时才用得到。登录状态只存在这台设备上。") }

            Section {
                LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            } footer: { Text("应用图标来自 homarr dashboard-icons。") }
            }
            .listRowBackground(Ink.card)
        }
        .scrollContentBackground(.hidden)
        .background(Ink.page)
        .navigationTitle("设置")
    }

    private func routeRow(_ k: RouteKind) -> some View {
        HStack(spacing: 12) {
            Image(systemName: k.symbol).foregroundStyle(Ink.mint).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(k.name).foregroundStyle(Ink.text)
                    if store.route == k { Text("正在用").font(.caption2.weight(.semibold)).foregroundStyle(Ink.mint).padding(.horizontal, 7).padding(.vertical, 2).background(Ink.mint.opacity(0.14), in: Capsule()) }
                }
                Text(k.base.absoluteString.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")).font(.caption).foregroundStyle(Ink.sub).digits()
            }
            Spacer(minLength: 8)
            stateText(k).font(.footnote).foregroundStyle(Ink.sub).digits().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
    private func stateText(_ k: RouteKind) -> Text {
        switch store.probes[k] {
        case .ok(let ms): Text("通，\(ms) 毫秒")
        case .needLogin: Text("要登录")
        case .fail(let s): Text(s)
        case .checking: Text("在试…")
        case nil: Text("没试")
        }
    }
}
