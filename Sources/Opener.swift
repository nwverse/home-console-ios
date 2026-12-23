import SafariServices
import SwiftUI

/// 打开应用：默认在 App 内开浏览器页，也可以改成跳到 Safari
@MainActor @Observable
final class Opener {
    struct Item: Identifiable { let url: URL; var id: String { url.absoluteString } }
    var inApp: Item?
    var blocked: HomeApp?

    func open(_ app: HomeApp, route: RouteKind?) {
        guard let u = app.address(route) else { blocked = app; return }
        open(u)
    }
    func open(_ s: String) {
        guard let u = URL(string: s) else { return }
        if UserDefaults.standard.bool(forKey: "useSafari") { UIApplication.shared.open(u) } else { inApp = Item(url: u) }
    }
    func safari(_ s: String) { if let u = URL(string: s) { UIApplication.shared.open(u) } }
}

struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let v = SFSafariViewController(url: url)
        v.dismissButtonStyle = .close
        return v
    }
    func updateUIViewController(_ v: SFSafariViewController, context: Context) {}
}
