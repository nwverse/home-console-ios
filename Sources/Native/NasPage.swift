import SwiftUI

/// 本地资源：NAS 的负载、硬盘、容器、备份
struct NasPage: View {
    @MainActor @Observable final class Model { var all = false }
    @State private var page = PageData()
    @State private var ui = Model()
    private let res = "api/resources", nas = "api/x/nas", bak = "api/x/backup"

    var body: some View {
        PageShell(key: "res", main: res, paths: [res, nas], every: 10, slow: [bak], page: page) { n in
            let d = page[res], f = page[nas].fast, h = d.nas.host
            if let a = d.nas.age.num, a > 300 { NoteBar(text: "NAS 有 \(Fmt.span(a))没上报了，下面是那时的") }
            SpanGrid(columns: n) {
                let cpu = f.cpu.all.num ?? h.cpu_pct.num, t = h.mem_total.num.map { $0 * 1024 }, a = h.mem_avail.num.map { $0 * 1024 }
                let mem = t.flatMap { t in a.map { (t - $0) / t * 100 } }, down = d.nas.containers.arr.filter { $0.state.str != "running" }.count, temp = f.temps.cpu.pkg.num ?? h.temps.coretemp.num
                StatTile(label: "CPU", value: Fmt.pct(cpu), note: "等硬盘 \(Fmt.pct(f.cpu.iowait.num))", level: (cpu ?? 0) >= 95 ? .warn : .good, bar: cpu)
                StatTile(label: "内存", value: Fmt.pct(mem), note: "还能用 \(Fmt.gib(a))，共 \(Fmt.gib(t))", level: (mem ?? 0) >= 90 ? .warn : .good, bar: mem)
                StatTile(label: "CPU 温度", value: Fmt.temp(temp), level: (temp ?? 0) >= 88 ? .warn : .good)
                StatTile(label: "已开机", value: Fmt.uptime(h.uptime.num), note: h.unraid.str.map { "Unraid " + $0 })
                StatTile(label: "容器", value: "\(d.nas.containers.arr.count - down) 个在跑", note: down > 0 ? "\(down) 个停着" : "全都在跑")
                StatTile(label: "虚拟机", value: "\(d.nas.vms.arr.filter { $0.state.str == "running" }.count) 个在跑", note: "一共 \(d.nas.vms.arr.count) 台")
                StatTile(label: "硬盘读", value: Fmt.speed(disk(f, "r")), note: "NVMe 合计")
                StatTile(label: "硬盘写", value: Fmt.speed(disk(f, "w")), note: "NVMe 合计")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12, alignment: .top)], spacing: 12) { disks(d, page[nas].slow); backup(page[bak]) }
            containers(d.nas.containers.arr)
            peers(d.tailscale_peers.arr)
        }
    }
    private func disk(_ f: J, _ k: String) -> Double? { f.disks.exists ? f.disks.dict.filter { $0.key.hasPrefix("nvme") }.values.compactMap { $0[k].num }.reduce(0, +) : nil }

    private func disks(_ d: J, _ slow: J) -> some View {
        let names = Home.names("pools")
        return Panel(title: "硬盘") {
            ForEach(Array(d.nas.array.disks.arr.enumerated()), id: \.offset) { _, x in
                if let s = x.fs_size.num, s > 0, let free = x.fs_free.num {
                    let p = slow.pools.arr.first { $0.name.str == x.name.str } ?? J(nil), err = p.errors.dict.values.compactMap(\.num).reduce(0, +)
                    VStack(alignment: .leading, spacing: 5) {
                        Meter(label: names[x.name.str ?? ""] ?? x.name.str ?? "?", value: (s - free) / s * 100, text: "剩 \(Fmt.size(free))，共 \(Fmt.size(s))")
                        Text([x.temp.num.map { Fmt.temp($0) }, x.status.str == "DISK_OK" ? "正常" : "状态 \(x.status.str ?? "?")", p.exists ? (err > 0 ? "读写出错 \(Int(err)) 次" : "没有读写错误") : nil,
                              p.scrub.started.num.map { "上次全盘检查 \(Fmt.ago($0))" }].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(err > 0 || x.status.str != "DISK_OK" ? Ink.crit : Ink.sub).digits()
                    }
                }
            }
        }
    }
    private func backup(_ b: J) -> some View {
        let l = b.sources.arr, bad = l.filter { $0.state.str != "正常" }.count
        return Panel(title: "备份到网盘", sub: !b.exists ? "正在读…" : bad == 0 ? "都正常" : "\(bad) 项要看一下") {
            ForEach(Array(l.enumerated()), id: \.offset) { _, s in
                Line(name: s.name.str ?? "?", value: s.state.str ?? "?", note: s.last_ok.exists ? "上次成功 \(Fmt.ago(s.last_ok.t.num)) · \(Fmt.size(s.last_ok.size.num))" : "还没成功过", health: s.state.str == "正常" ? .good : s.alert.bool == true ? .crit : .warn)
            }
        }
    }
    private func containers(_ l: [J]) -> some View {
        let s = l.sorted { a, b in
            let x = a.state.str == "running", y = b.state.str == "running"
            return x != y ? !x : (a.cpu.num ?? 0, a.mem_pct.num ?? 0) > (b.cpu.num ?? 0, b.mem_pct.num ?? 0)
        }
        return Panel(title: "容器", sub: "停着的在前，再按占 CPU 排") {
            ForEach(Array((ui.all ? s : Array(s.prefix(10))).enumerated()), id: \.offset) { _, c in
                let on = c.state.str == "running", sick = c.status.str?.contains("unhealthy") == true
                Line(name: c.name.str ?? "?", value: on ? "CPU \(c.cpu.num.map { String(format: "%.1f%%", $0) } ?? Fmt.none) · \(mem(c.mem.str))" : "停着", note: sick ? "在跑，但自检没过" : nil, health: on ? (sick ? .warn : .good) : .unknown)
            }
            if s.count > 10 { Button(ui.all ? "收起" : "看全部 \(s.count) 个") { ui.all.toggle() }.font(.footnote) }
        }
    }
    /// 「766.6MiB / 1.5GiB」只留用了多少
    private func mem(_ s: String?) -> String { s?.components(separatedBy: " / ").first?.replacingOccurrences(of: "iB", with: "B") ?? Fmt.none }
    private func peers(_ l: [J]) -> some View {
        Panel(title: "Tailscale 上的机器") {
            ForEach(Array(l.sorted { ($0.online.bool == true ? 0 : 1) < ($1.online.bool == true ? 0 : 1) }.enumerated()), id: \.offset) { _, p in
                Line(name: p.name.str ?? "?", value: p.online.bool == true ? "在线" : "离线", note: p.ip.str, health: p.online.bool == true ? .good : .unknown)
            }
            Button("打开 Tailscale", systemImage: "arrow.up.forward.app") { UIApplication.shared.open(URL(string: "tailscale://navigate/main/devices")!) { ok in if !ok { UIApplication.shared.open(URL(string: "https://apps.apple.com/app/id1470499037")!) } } }.font(.footnote)
        }
    }
}
