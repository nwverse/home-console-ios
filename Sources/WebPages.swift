import SwiftUI
import WebKit

/// 网页版只用一个浏览器视图，换页时改 #，不用每次重新下载
@MainActor @Observable
final class WebHub: NSObject, WKNavigationDelegate, WKUIDelegate {
    private(set) var key = ""
    private(set) var loading = false
    private(set) var failed: String?
    @ObservationIgnored var openOutside: (URL) -> Void = { _ in }
    @ObservationIgnored var onSignedIn: () -> Void = {}
    @ObservationIgnored var onNeedLogin: () -> Void = {}
    @ObservationIgnored private var base: URL?
    @ObservationIgnored private var ready = false
    @ObservationIgnored private var wasLogin = false
    @ObservationIgnored private var obs: NSKeyValueObservation?
    @ObservationIgnored private var check: Task<Void, Never>?
    @ObservationIgnored private var slots: [Weak] = []
    private struct Weak { weak var v: UIView? }

    /// 浏览器视图只有一个，永远放在最后出现、还在屏幕上的那个位置里。
    /// iPhone Duo 展开、合上时新旧两套排版会短暂同时存在，旧的被拆掉时要把它交出来，不然新页面是空的或停在旧内容。
    func slotChanged(_ v: UIView) {
        slots.removeAll { $0.v == nil || $0.v === v }
        if v.window != nil { slots.append(Weak(v: v)) }
        guard let host = slots.last(where: { $0.v?.window != nil })?.v, view.superview !== host else { return }
        view.removeFromSuperview()
        view.frame = host.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(view)
        if ready, let b = base { show(key, on: b) }
    }

    @ObservationIgnored lazy var view: WKWebView = {
        let c = WKWebViewConfiguration()
        // App 自己有导航，网页的侧栏和标题就不重复显示了（只在 App 里藏，不改网页）
        let css = "#kc-side{display:none!important}.page-wrapper{margin-left:0!important}#kc-pre,#kc-title,.page-header .row>.col-12:first-child,.page-header:not(:has(#kc-tools>*)){display:none!important}"
        c.userContentController.addUserScript(WKUserScript(source: "var s=document.createElement('style');s.textContent='\(css)';document.documentElement.appendChild(s);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let v = WKWebView(frame: .zero, configuration: c)
        v.navigationDelegate = self
        v.uiDelegate = self
        v.isOpaque = false
        v.backgroundColor = .clear
        v.scrollView.contentInsetAdjustmentBehavior = .automatic
        obs = v.observe(\.url) { [weak self] v, _ in
            Task { @MainActor in
                guard let self, let f = v.url?.fragment(), v.url?.host() == self.base?.host(), !f.isEmpty else { return }
                self.key = f
            }
        }
        return v
    }()

    func show(_ k: String, on b: URL) {
        key = k
        if base == b, ready, failed == nil {
            view.evaluateJavaScript("location.hash='#\(k)'")
            // 过一会儿问网页现在是哪一页；没换过去或没有回应，就整页重新加载
            check?.cancel()
            check = Task { [weak self] in
                for wait in [0.8, 2.0] {
                    try? await Task.sleep(for: .seconds(wait))
                    guard let self, !Task.isCancelled, self.key == k, self.ready else { return }
                    if await self.current() == k { return }
                }
                guard let self, !Task.isCancelled, self.key == k, self.ready else { return }
                self.load(k, b)
            }
        } else { load(k, b) }
    }
    /// 网页自己记的当前页；2 秒没有回应算没有
    private func current() async -> String? {
        await withCheckedContinuation { c in
            var done = false
            func finish(_ s: String?) { if !done { done = true; c.resume(returning: s) } }
            view.evaluateJavaScript("typeof CUR==='undefined'?'':CUR") { v, _ in finish(v as? String) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { finish(nil) }
        }
    }
    func reload() { if let b = base { load(key, b) } }

    private func load(_ k: String, _ b: URL) {
        base = b; ready = false; failed = nil; loading = true
        guard let u = URL(string: b.absoluteString + "/#" + k) else { return }
        // 只有 # 不同会被当成页内跳转，所以先停掉再带新请求加载
        view.stopLoading()
        view.load(URLRequest(url: u, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20))
        if view.url?.host() == b.host() { view.reload() }
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        loading = false
        guard let u = w.url, u.host() == base?.host(), !u.path().hasPrefix("/cdn-cgi") else { wasLogin = true; return }
        ready = true
        if wasLogin { wasLogin = false; onSignedIn() }
        if u.fragment() != key { w.evaluateJavaScript("location.hash='#\(key)'") }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { fail(e) }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { fail(e) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { reload() }
    private func fail(_ e: Error) {
        guard (e as NSError).code != NSURLErrorCancelled else { return }
        loading = false; ready = false
        failed = (e as? URLError)?.code == .timedOut ? "网页一直没有回应" : "网页打不开，可能断网了，或控制台在重启"
    }

    func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if r.isForMainFrame, let h = r.response as? HTTPURLResponse, h.statusCode >= 500 {
            decisionHandler(.cancel)
            loading = false; ready = false
            failed = "控制台报错（\(h.statusCode)），可能在重启"
        } else { decisionHandler(.allow) }
    }
    // 登录过期会被带去 Cloudflare 的登录页：网页视图里用不了 Safari 的 Google 登录，改走 App 的登录
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard a.targetFrame?.isMainFrame == true, let u = a.request.url, u.host()?.hasSuffix(".cloudflareaccess.com") == true else { decisionHandler(.allow); return }
        decisionHandler(.cancel)
        loading = false; ready = false; failed = "登录过期了，重新登录后点「再试一次」"
        onNeedLogin()
    }
    // 网页里要开新窗口的链接，交给外面打开
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = a.request.url { openOutside(u) }
        return nil
    }
}

private struct WebHost: UIViewRepresentable {
    let hub: WebHub
    final class Slot: UIView {
        weak var hub: WebHub?
        override func didMoveToWindow() { super.didMoveToWindow(); hub?.slotChanged(self) }
    }
    func makeUIView(context: Context) -> Slot { let v = Slot(); v.hub = hub; return v }
    func updateUIView(_ v: Slot, context: Context) {}
}

/// 一个网页版页面
struct WebPageView: View {
    let key: String
    @Environment(HomeStore.self) private var store
    @Environment(WebHub.self) private var hub
    @Environment(Opener.self) private var opener
    @Environment(Router.self) private var router

    var body: some View {
        ZStack {
            Ink.page.ignoresSafeArea()
            if let r = store.route {
                WebHost(hub: hub).ignoresSafeArea(edges: .bottom).opacity(hub.failed == nil ? 1 : 0)
                    .onChange(of: r.base, initial: true) { hub.show(key, on: r.base) }
                    .onChange(of: key) { hub.show(key, on: r.base) }
                if hub.loading { ProgressView().controlSize(.large) }
                if let f = hub.failed {
                    ContentUnavailableView {
                        Label("没打开", systemImage: "exclamationmark.triangle")
                    } description: { Text(f) } actions: { Button("再试一次") { hub.reload() }.buttonStyle(.bordered) }
                }
            } else if store.phase == .needLogin {
                ContentUnavailableView {
                    Label("要先登录一次", systemImage: "person.badge.key")
                } description: { Text("现在只能走外面的地址，登录后才能看这一页。") } actions: { Button("登录") { router.showLogin = true }.buttonStyle(.bordered) }
            } else if store.phase == .offline {
                ContentUnavailableView {
                    Label("现在连不上家里", systemImage: "wifi.slash")
                } description: { Text("看看手机有没有联网；在外面可以打开 Tailscale。") } actions: { Button("再试一次") { Task { await store.reconnect() } }.buttonStyle(.bordered) }
            } else { ProgressView("正在连接…") }
        }
        .navigationTitle(Pages.item(hub.key)?.name ?? Pages.item(key)?.name ?? "网页版")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if NativePages.has(key) { ToolbarItem(placement: .secondaryAction) { Button("回到原生版", systemImage: "arrow.uturn.backward") { router.asWeb.remove(key) } } }
            ToolbarItem(placement: .primaryAction) { Button("刷新", systemImage: "arrow.clockwise") { hub.reload() } }
        }
        .onAppear {
            hub.openOutside = { opener.open($0.absoluteString) }
            hub.onSignedIn = { Task { _ = await store.loginFinished() } }
            hub.onNeedLogin = { router.showLogin = true }
        }
    }
}

/// iPhone 上的「页面」列表
struct PagesList: View {
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        List {
            if Pages.sites.count > 1 { Section { SitePicker() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            ForEach(Pages.groups(router.site)) { g in
                Section(g.name) {
                    ForEach(g.pages) { p in
                        NavigationLink(value: p.id) { Label(p.name, systemImage: p.symbol).foregroundStyle(Ink.text) }
                            .listRowBackground(Ink.card)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Ink.page)
        .navigationTitle("页面")
        .navigationDestination(for: String.self) { PageHost(key: $0) }
    }
}

struct SitePicker: View {
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        Picker("看哪边的页面", selection: $router.site) { ForEach(Pages.sites) { Text($0.name).tag($0.id) } }.pickerStyle(.segmented)
    }
}
