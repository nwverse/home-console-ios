import AuthenticationServices
import SwiftUI
import WebKit

/// 外面的地址由 Cloudflare 看门。默认用系统登录窗口（和 Safari 共用登录状态：Cloudflare → Google，登过的账号直接选），
/// 登录完网页把凭据经 kchome:// 交回来，存成 cookie 给取数和网页共用。不行再退回 App 里的网页登录。
struct LoginView: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var auth
    @State private var note = Self.hint
    @State private var busy = false
    @State private var embedded = false
    @State private var web = LoginWeb()
    private static let hint = "登录窗口和 Safari 共用登录状态。点 Cloudflare，再选 Google，登过的账号不用再输密码。"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(note).font(.footnote).foregroundStyle(Ink.sub).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
                if embedded { page } else { choices }
            }
            .background(Ink.page)
            .navigationTitle("登录控制台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                if embedded { ToolbarItem(placement: .primaryAction) { Button("重新打开登录页", systemImage: "arrow.clockwise") { web.start() } } }
            }
        }
        .onAppear { web.landed = { Task { await finish() } } }
    }

    private var choices: some View {
        VStack(spacing: 18) {
            Spacer()
            if busy { ProgressView().controlSize(.large) } else {
                Button { Task { await signIn() } } label: { Text("打开登录窗口").frame(maxWidth: 260) }.buttonStyle(.borderedProminent).controlSize(.large)
                Button("改用邮箱验证码") {
                    note = "输入你的邮箱，把收到的验证码填进来。"
                    embedded = true
                    web.start()
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var page: some View {
        if web.loading { ProgressView().progressViewStyle(.linear) } else { Divider() }
        if let f = web.failed {
            ContentUnavailableView { Label("登录页打不开", systemImage: "wifi.slash") } description: { Text(f) } actions: { Button("再试一次") { web.start() }.buttonStyle(.bordered) }
        } else { LoginHost(web: web.view) }
    }

    private func signIn() async {
        guard !busy else { return }
        busy = true; note = Self.hint
        defer { busy = false }
        do {
            let back = try await auth.authenticate(using: Handoff.page, callbackURLScheme: Handoff.scheme)
            guard let c = Handoff.cookie(from: back) else {
                // 在家里时这个地址直接连到家里的机器，不经过 Cloudflare，也就没有凭据
                note = "你现在连的是家里的网络，不用登录。"
                await store.reconnect()
                if store.route != nil { dismiss() }
                return
            }
            await WKWebsiteDataStore.default().httpCookieStore.setCookie(c)
            await finish()
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            note = "还没登录。"
        } catch {
            note = "登录窗口没打开，看看手机有没有联网，再试一次。"
        }
    }

    private func finish() async {
        note = "登录好了，正在读取数据…"
        if await store.loginFinished() { dismiss() } else { note = "登录了，但还是读不到数据，再试一次。" }
    }
}

/// 系统登录窗口登录完，网页（控制台的 /app-login）跳回 kchome://login?token=…
enum Handoff {
    static let scheme = "kchome"
    static var page: URL { RouteKind.outside.base.appendingPathComponent("app-login") }

    static func cookie(from back: URL, now: Date = .now) -> HTTPCookie? {
        guard back.scheme == scheme, let host = RouteKind.outside.base.host(),
              let t = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "token" })?.value else { return nil }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts.contains(where: \.isEmpty) else { return nil }
        var p: [HTTPCookiePropertyKey: Any] = [.name: "CF_Authorization", .value: t, .domain: host, .path: "/",
                                               .expires: expiry(String(parts[1])) ?? now.addingTimeInterval(30 * 86400)]
        if RouteKind.outside.base.scheme == "https" { p[.secure] = "TRUE" }
        return HTTPCookie(properties: p)
    }

    /// 凭据中间那段是 JSON，exp 是到期时间
    private static func expiry(_ part: String) -> Date? {
        var s = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        guard let d = Data(base64Encoded: s), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let e = o["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: e)
    }
}

@MainActor @Observable
final class LoginWeb: NSObject, WKNavigationDelegate {
    var loading = false
    var failed: String?
    @ObservationIgnored var landed: () -> Void = {}
    @ObservationIgnored lazy var view: WKWebView = {
        let v = WKWebView()
        v.navigationDelegate = self
        return v
    }()
    func start() {
        failed = nil; loading = true
        view.load(URLRequest(url: RouteKind.outside.base, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
    }
    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { loading = true }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        loading = false
        if let u = w.url, u.host() == RouteKind.outside.base.host(), !u.path().hasPrefix("/cdn-cgi") { landed() }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { fail(e) }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { fail(e) }
    private func fail(_ e: Error) {
        guard (e as NSError).code != NSURLErrorCancelled else { return }
        loading = false; failed = "看看手机有没有联网，再试一次。"
    }
}

private struct LoginHost: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
