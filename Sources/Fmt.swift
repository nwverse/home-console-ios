import Foundation

enum Fmt {
    static let none = "—"

    static func count(_ v: Int?) -> String { v.map { $0.formatted(.number.grouping(.automatic).locale(Locale(identifier: "zh_CN"))) } ?? none }

    /// 大数字缩成「26.5 万」，小的照常
    static func big(_ v: Int?) -> String {
        guard let v else { return none }
        return v >= 100_000 ? String(format: "%.1f 万", Double(v) / 10_000) : count(v)
    }
    static func pct(_ v: Double?) -> String { v.map { (0...100.5).contains($0) ? String(format: "%.0f%%", $0) : none } ?? none }
    static func temp(_ v: Double?) -> String { v.map { (-50...200).contains($0) ? String(format: "%.0f°C", $0) : none } ?? none }

    static func size(_ bytes: Double?) -> String {
        guard let n = bytes else { return none }
        if n >= 1e12 { return String(format: "%.2f TB", n / 1e12) }
        if n >= 1e9 { return String(format: "%.0f GB", n / 1e9) }
        return String(format: "%.0f MB", n / 1e6)
    }
    static func speed(_ bytes: Double?) -> String {
        guard let n = bytes else { return none }
        if n >= 1e6 { return String(format: "%.1f MB/s", n / 1e6) }
        if n >= 1e3 { return String(format: "%.0f KB/s", n / 1e3) }
        return String(format: "%.0f B/s", n)
    }
    static func mbps(_ v: Double?) -> String {
        guard let v else { return none }
        if v == 0 { return "0" }
        if v >= 100 { return String(format: "%.0f Mbps", v) }
        if v >= 1 { return String(format: "%.1f Mbps", v) }
        return String(format: "%.0f Kbps", v * 1000)
    }
    /// 开机多久：只留最大的单位
    static func uptime(_ s: Double?) -> String {
        guard let s, s >= 0 else { return none }
        if s >= 86400 { return "\(Int(s / 86400)) 天" }
        if s >= 3600 { return "\(Int(s / 3600)) 小时" }
        return "\(max(1, Int(s / 60))) 分钟"
    }
    static func ago(_ t: Double?) -> String {
        guard let t, t > 0 else { return none }
        let s = Date().timeIntervalSince1970 - t
        if s < 90 { return "刚刚" }
        if s < 3600 { return "\(Int(s / 60)) 分钟前" }
        if s < 86400 { return "\(Int(s / 3600)) 小时前" }
        return "\(Int(s / 86400)) 天前"
    }
    static func clock(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm:ss" : "M月d日 HH:mm"
        return f.string(from: d)
    }
}
