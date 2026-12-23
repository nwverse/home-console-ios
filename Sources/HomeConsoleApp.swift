import SwiftUI

enum Place: Hashable { case home, page(String), settings }

@MainActor @Observable
final class Router {
    enum Tab: Hashable { case home, pages, settings }
    var place: Place? = .home              // iPad 侧栏选中的
    var tab: Tab = .home                   // iPhone 底部标签
    var path: [String] = []                // iPhone「页面」里打开的
    var site: String = UserDefaults.standard.string(forKey: "site") ?? Pages.sites.first?.id ?? "" {
        didSet { UserDefaults.standard.set(site, forKey: "site") }
    }
    var showLogin = false
    var asWeb: Set<String> = []            // 临时改看网页版的页

    func go(page: String) {
        place = .page(page)
        tab = .pages
        path = [page]
    }
    init() {
        #if DEBUG
        let e = ProcessInfo.processInfo.environment
        if let p = e["KC_PAGE"] { go(page: Pages.item(p)?.id ?? Pages.key(p)) }
        if e["KC_TAB"] == "settings" { place = .settings; tab = .settings }
        if e["KC_TAB"] == "pages" { tab = .pages }
        #endif
    }
}

@main
struct HomeConsoleApp: App {
    @State private var store = HomeStore()
    @State private var router = Router()
    @State private var opener = Opener()
    @State private var hub = WebHub()
    @State private var links = AppLinks()
    @Environment(\.scenePhase) private var phase
    @AppStorage("theme") private var theme = "auto"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store).environment(router).environment(opener).environment(hub).environment(links)
                .tint(Ink.mint)
                // kchome://page/mac：别的 App、快捷指令、飞书里的链接直接到某一页。只认已有的页，别的一律不理
                .onOpenURL { u in
                    guard u.scheme == "kchome", u.host() == "page", let k = u.pathComponents.last, Pages.item(k) != nil else { return }
                    router.go(page: k)
                }
                .preferredColorScheme(theme == "light" ? .light : theme == "dark" ? .dark : nil)
                .sheet(isPresented: $router.showLogin) { LoginView().environment(store) }
                .fullScreenCover(item: $opener.inApp) { SafariPage(url: $0.url).ignoresSafeArea() }
                .alert("\(opener.blocked?.name ?? "")只能在家里打开", isPresented: Binding(get: { opener.blocked != nil }, set: { if !$0 { opener.blocked = nil } })) {
                    Button("知道了") {}
                } message: { Text("它没有外面和 Tailscale 的地址。") }
        }
        .onChange(of: phase, initial: true) { _, p in
            switch p {
            case .active: store.activate(); links.scan()
            case .background: store.deactivate()
            default: break
            }
        }
        .commands {
            CommandGroup(after: .toolbar) { Button("刷新") { Task { await store.reconnect() } }.keyboardShortcut("r") }
        }
    }
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var h
    var body: some View {
        // iPad 全屏用侧栏；iPhone、iPad 窄分屏和 Slide Over 用底部标签
        if h == .regular { WideRoot() } else { NarrowRoot() }
    }
}

struct NarrowRoot: View {
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            NavigationStack { HomeView() }.tabItem { Label("首页", systemImage: "house") }.tag(Router.Tab.home)
            NavigationStack(path: $router.path) { PagesList() }.tabItem { Label("页面", systemImage: "square.stack") }.tag(Router.Tab.pages)
            NavigationStack { SettingsView() }.tabItem { Label("设置", systemImage: "gearshape") }.tag(Router.Tab.settings)
        }
    }
}

struct WideRoot: View {
    @Environment(Router.self) private var router
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var width: CGFloat = 0
    var body: some View {
        @Bindable var router = router
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $router.place) {
                Label("首页", systemImage: "house").tag(Place.home)
                Label("设置", systemImage: "gearshape").tag(Place.settings)
                if Pages.sites.count > 1 { Section { SitePicker().listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)) } }
                ForEach(Pages.groups(router.site)) { g in
                    Section(g.name) { ForEach(g.pages) { p in Label(p.name, systemImage: p.symbol).tag(Place.page(p.id)) } }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("家里")
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 300)
        } detail: {
            NavigationStack {
                switch router.place ?? .home {
                case .home: HomeView()
                case .page(let k): PageHost(key: k).id(NativePages.has(k) && !router.asWeb.contains(k) ? k : "web")
                case .settings: SettingsView()
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear {
            // 从窄屏排版换过来（iPhone Duo 展开）：停在同一个地方
            switch router.tab {
            case .pages: if let k = router.path.last { router.place = .page(k) }
            case .settings: router.place = .settings
            case .home: router.place = .home
            }
        }
        .onChange(of: router.place) { _, p in
            if width > 0, width < 800 { columns = .detailOnly }     // 侧栏是盖在内容上的，选完就收起
            // 换成窄屏时停在同一个地方
            switch p {
            case .page(let k): router.path = [k]; router.tab = .pages
            case .settings: router.tab = .settings
            default: router.tab = .home
            }
        }
    }
}
