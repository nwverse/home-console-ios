import Foundation
import Network
import SwiftUI
import WebKit

enum Feed: String, CaseIterable {
    case overview = "api/overview", resources = "api/resources", mac = "api/x/macmini", gpu = "api/x/gpu"
    var path: String { Home.path(rawValue) }
    var file: String { rawValue.replacingOccurrences(of: "/", with: "_") + ".json" }
    var name: String {
        switch self {
        case .overview: "概览和告警"
        case .resources: "应用和存储"
        case .mac: "Mac mini"
        case .gpu: Home.c.gpuName.str ?? "显卡电脑"
        }
    }
}

enum ProbeState: Equatable {
    case checking, ok(Int), needLogin, fail(String)
}

@MainActor @Observable
final class HomeStore {
    enum Phase { case probing, ok, needLogin, offline }

    private(set) var phase: Phase = .probing
    private(set) var route: RouteKind?
    private(set) var probes: [RouteKind: ProbeState] = [:]
    private(set) var data: [Feed: J] = [:]
    private(set) var times: [Feed: Date] = [:]
    private(set) var errors: [Feed: String] = [:]
    private(set) var refreshing = false

    /// 固定走哪条路；nil = 自动
    var fixed: RouteKind? = RouteKind(rawValue: UserDefaults.standard.string(forKey: "fixedRoute") ?? "") {
        didSet {
            UserDefaults.standard.set(fixed?.rawValue, forKey: "fixedRoute")
            Task { await reconnect() }
        }
    }

    var overview: J { data[.overview] ?? J(nil) }
    var resources: J { data[.resources] ?? J(nil) }
    var mac: J { data[.mac] ?? J(nil) }
    var gpu: J { data[.gpu] ?? J(nil) }
    var hasData: Bool { !data.isEmpty }
    var lastTime: Date? { times.values.max() }
    /// 界面上的数字是不是这次连上之后取的
    var live: Bool { phase == .ok && errors.count < Feed.allCases.count && lastTime != nil }

    private var loop: Task<Void, Never>?
    private var gen = 0
    private var lastRefresh: (gen: Int, task: Task<Void, Never>)?
    private let monitor = NWPathMonitor()
    private var pathKey: String?

    private static let dir: URL = {
        var u = URL.applicationSupportDirectory.appending(path: "cache", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
        return u
    }()

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KC_NOCACHE"] != nil { try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil).forEach { try? FileManager.default.removeItem(at: $0) } }
        #endif
        for f in Feed.allCases {
            let u = Self.dir.appending(path: f.file)
            guard let d = try? Data(contentsOf: u), let j = J.envelope(d) else { continue }
            data[f] = j
            times[f] = (try? FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate]) as? Date
        }
        monitor.pathUpdateHandler = { [weak self] p in
            let key = "\(p.status)|" + p.availableInterfaces.map(\.name).joined(separator: ",") + "|" + p.gateways.map { "\($0)" }.joined(separator: ",")
            Task { @MainActor in self?.pathChanged(key) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    // MARK: 前台刷新、后台停

    func activate() {
        if loop != nil {
            // 刚给完本地网络权限，或从通知中心回来：没走家里这条路就再试一次
            if route != .lan { Task { await reconnect() } }
            return
        }
        loop = Task {
            await syncCookies()
            await probe()
            while !Task.isCancelled {
                await refresh()
                let s = UserDefaults.standard.integer(forKey: "interval")
                try? await Task.sleep(for: .seconds(s >= 10 ? s : 15))
            }
        }
    }

    func deactivate() {
        loop?.cancel()
        loop = nil
        gen += 1
    }

    private func pathChanged(_ key: String) {
        defer { pathKey = key }
        guard let old = pathKey, old != key, loop != nil else { return }
        Task { await reconnect() }
    }

    /// 重新挑路，然后马上取一次数
    func reconnect() async {
        await probe()
        await refresh()
    }

    // MARK: 挑路

    func probe() async {
        gen += 1
        let g = gen
        if route == nil { phase = .probing }
        let kinds = fixed.map { [$0] } ?? RouteKind.active
        probes = Dictionary(uniqueKeysWithValues: kinds.map { ($0, .checking) })
        let tasks = kinds.map { k in (k, Task { await Self.check(k) }) }
        for (i, (k, t)) in tasks.enumerated() {
            let r = await t.value
            guard g == gen else { return }
            probes[k] = r
            if case .ok = r {
                route = k
                phase = .ok
                // 剩下的几条只是为了在设置里显示，不用等
                let rest = tasks[(i + 1)...]
                Task {
                    for (k2, t2) in rest {
                        let r2 = await t2.value
                        if g == gen { probes[k2] = r2 }
                    }
                }
                return
            }
        }
        route = nil
        phase = probes.values.contains(.needLogin) ? .needLogin : .offline
    }

    private nonisolated static func check(_ k: RouteKind) async -> ProbeState {
        let t0 = Date()
        do {
            _ = try await Net.shared.get(k, "api/whoami", timeout: k.timeout)
            return .ok(Int(Date().timeIntervalSince(t0) * 1000))
        } catch NetError.needLogin { return .needLogin }
        catch let e as NetError { return .fail(e.text) }
        catch { return .fail("连不上") }
    }

    // MARK: 取数

    func refresh() async {
        // 同一轮已经在取了就等它，不重复取
        if let r = lastRefresh, r.gen == gen { return await r.task.value }
        let g = gen
        let t = Task { await load() }
        lastRefresh = (g, t)
        await t.value
        if lastRefresh?.gen == g { lastRefresh = nil }
    }

    private func load() async {
        if route == nil {
            await probe()
            guard route != nil else { return }
        }
        guard let kind = route else { return }
        let g = gen
        refreshing = true
        defer { refreshing = false }
        var results: [Feed: Result<(J, Data), Error>] = [:]
        await withTaskGroup(of: (Feed, Result<(J, Data), Error>).self) { group in
            for f in Feed.allCases {
                group.addTask {
                    do { return (f, .success(try await Net.shared.get(kind, f.path, timeout: 12))) }
                    catch { return (f, .failure(error)) }
                }
            }
            for await (f, r) in group { results[f] = r }
        }
        guard g == gen else { return }
        var lost = 0
        for (f, r) in results {
            switch r {
            case .success(let (j, d)):
                data[f] = j
                times[f] = Date()
                errors[f] = nil
                try? d.write(to: Self.dir.appending(path: f.file), options: .atomic)
            case .failure(let e):
                if e is CancellationError { continue }
                errors[f] = (e as? NetError)?.text ?? "没取到"
                switch e as? NetError {
                case .needLogin, .unreachable: lost += 1
                default: break
                }
            }
        }
        // 全都断了：这条路不通了，马上换一条（下一轮接着取）
        if lost == Feed.allCases.count {
            route = nil
            await probe()
        }
    }

    // MARK: 外面地址的登录

    /// 把网页里登录拿到的 cookie 交给取数用的会话
    func syncCookies() async {
        guard let host = RouteKind.outside.base.host() else { return }
        for c in await WKWebsiteDataStore.default().httpCookieStore.allCookies() {
            let d = c.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard host == d || host.hasSuffix("." + d) else { continue }
            // 没写有效期的 cookie 关掉 App 就没了，补一个；真过期了服务器会拒绝，再登录就行
            if c.isSessionOnly, var p = c.properties {
                p[.expires] = Date(timeIntervalSinceNow: 30 * 86400)
                p[.discard] = nil
                if let k = HTTPCookie(properties: p) {
                    HTTPCookieStorage.shared.setCookie(k)
                    await WKWebsiteDataStore.default().httpCookieStore.setCookie(k)
                    continue
                }
            }
            HTTPCookieStorage.shared.setCookie(c)
        }
    }

    /// 网页登录完了：同步 cookie，再看能不能读到数据
    func loginFinished() async -> Bool {
        await syncCookies()
        guard case .ok = await Self.check(.outside) else { return false }
        await reconnect()
        return true
    }

    func logout() async {
        let jar = WKWebsiteDataStore.default().httpCookieStore
        for c in await jar.allCookies() { await jar.deleteCookie(c) }
        for c in HTTPCookieStorage.shared.cookies ?? [] { HTTPCookieStorage.shared.deleteCookie(c) }
        await reconnect()
    }
}
