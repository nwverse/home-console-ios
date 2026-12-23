import SwiftUI

/// 设备：家里连着的每一台，现在的网速和 24 小时流量；点一台看详情
struct DevicesPage: View {
    enum Order: String, CaseIterable { case now = "现在网速", day = "24 小时流量", name = "名字" }
    @MainActor @Observable final class Model {
        var search = ""
        var order: Order = .now
        var picked: Device?
    }
    struct Device: Identifiable {
        let id: String, name: String, host: String?, ip: String, node: String?, band: String, online: Bool?
        let down24: Double, up24: Double, down: Double, up: Double, expires: Double?
        var now: Double { down + up }
        var day: Double { down24 + up24 }
    }
    @State private var page = PageData()
    @State private var ui = Model()
    private let dev = "api/devices", live = "api/live"

    var body: some View {
        PageShell(key: "dev", main: dev, paths: [dev, live], every: 5, page: page) { n in
            let all = devices, l = shown(all)
            SpanGrid(columns: n) {
                StatTile(label: "连着的设备", value: "\(all.filter { $0.online == true }.count) 台", note: "一共记着 \(all.count) 台")
                StatTile(label: "正在用网的", value: "\(all.filter { $0.now >= 0.1 }.count) 台", note: "超过 100 Kbps")
                StatTile(label: "现在 下行", value: Fmt.mbps(all.map(\.down).reduce(0, +)), note: "上行 " + Fmt.mbps(all.map(\.up).reduce(0, +)))
                StatTile(label: "24 小时 下行", value: Fmt.size(all.map(\.down24).reduce(0, +)), note: "上行 " + Fmt.size(all.map(\.up24).reduce(0, +)))
            }
            Picker("排序", selection: Binding(get: { ui.order }, set: { ui.order = $0 })) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
            Panel(title: ui.search.isEmpty ? "全部设备" : "找到 \(l.count) 台") {
                if l.isEmpty { Text("没有对得上的").font(.footnote).foregroundStyle(Ink.sub) }
                ForEach(Array(l.enumerated()), id: \.element.id) { i, d in
                    if i > 0 { Divider() }
                    Button { ui.picked = d } label: { row(d, narrow: n <= 2) }.buttonStyle(.plain)
                }
            }
        }
        .searchable(text: Binding(get: { ui.search }, set: { ui.search = $0 }), prompt: "名字、IP 或 MAC")
        .sheet(item: Binding(get: { ui.picked }, set: { ui.picked = $0 })) { DeviceSheet(device: $0) }
    }

    private var devices: [Device] {
        let bands = ["wired": "有线", "band2_4": "2.4G", "band5": "5G", "band6": "6G", "band5+band6": "5G + 6G", "mlo": "Wi-Fi 7"], rates = page[live].devices.dict
        let nodes = Home.names("wifiNodes")
        return page[dev].arr.compactMap { d in
            guard let mac = d.mac.str else { return nil }
            let routes = rates[mac.lowercased()]?.routes.dict.values.map { ($0.down.num ?? 0, $0.up.num ?? 0) } ?? []
            return Device(id: mac, name: d.name.str ?? d.host.str ?? mac, host: d.host.str, ip: d.ip.str ?? "", node: d.deco.deco_name.str.map { nodes[$0] ?? $0 },
                          band: bands[d.deco.band.str ?? ""] ?? "", online: d.deco.online.bool, down24: d.down24.num ?? 0, up24: d.up24.num ?? 0,
                          down: routes.map(\.0).reduce(0, +), up: routes.map(\.1).reduce(0, +), expires: d.expires.num)
        }
    }
    private func shown(_ l: [Device]) -> [Device] {
        let q = ui.search.trimmingCharacters(in: .whitespaces)
        let f = q.isEmpty ? l : l.filter { d in [d.name, d.host ?? "", d.ip, d.id].contains { $0.localizedCaseInsensitiveContains(q) } }
        switch ui.order {
        case .now: return f.sorted { ($0.now, $0.day) > ($1.now, $1.day) }
        case .day: return f.sorted { $0.day > $1.day }
        case .name: return f.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
    private func row(_ d: Device, narrow: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(d.online == true ? Ink.good : Ink.unknown).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }.accessibilityLabel(d.online == true ? "在线" : "没连着或没认出")
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).foregroundStyle(Ink.text)
                Text([d.node, d.band.isEmpty ? nil : d.band, d.ip].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Ink.sub).digits().lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if d.now > 0 {
                    let l = narrow ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
                    l { Text("↓ " + Fmt.mbps(d.down)); Text("↑ " + Fmt.mbps(d.up)) }
                    .foregroundStyle(d.now >= 0.1 ? Ink.text : Ink.sub)
                } else { Text("没有流量").foregroundStyle(Ink.sub) }
                Text("24 小时 " + Fmt.size(d.day)).font(.caption).foregroundStyle(Ink.sub)
            }
            .digits().lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
        .font(.footnote).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct DeviceSheet: View {
    let device: DevicesPage.Device
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("连接") {
                    LabeledContent("接在", value: [device.node, device.band.isEmpty ? nil : device.band].compactMap { $0 }.joined(separator: " · "))
                    copy("IP", device.ip); copy("MAC", device.id)
                    if let h = device.host { LabeledContent("自己报的名字", value: h) }
                    LabeledContent("地址租到", value: device.expires == 0 ? "永久" : Fmt.hm(device.expires))
                }
                Section("现在") {
                    LabeledContent("下行", value: Fmt.mbps(device.down)); LabeledContent("上行", value: Fmt.mbps(device.up))
                }
                Section("24 小时") {
                    LabeledContent("下行", value: Fmt.size(device.down24)); LabeledContent("上行", value: Fmt.size(device.up24))
                }
            }
            .navigationTitle(device.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
    private func copy(_ n: String, _ v: String) -> some View {
        LabeledContent(n) { Text(v).textSelection(.enabled) }.contextMenu { Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = v } }
    }
}
