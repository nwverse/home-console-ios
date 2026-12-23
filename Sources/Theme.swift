import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32, alphaL: Double = 1, alphaD: Double = 1) {
        self.init(uiColor: UIColor { t in
            let d = t.userInterfaceStyle == .dark, h = d ? dark : light
            return UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: d ? alphaD : alphaL)
        })
    }
}

enum Ink {
    static let page = Color(light: 0xF2F5F8, dark: 0x0A0F1A)
    static let card = Color(light: 0xFFFFFF, dark: 0x121A28)
    static let line = Color(light: 0x0B1B2E, dark: 0xFFFFFF, alphaL: 0.09, alphaD: 0.09)
    static let track = Color(light: 0x0B1B2E, dark: 0xFFFFFF, alphaL: 0.08, alphaD: 0.10)
    static let tile = Color(light: 0xEEF2F6, dark: 0x1C2637)
    static let lightTile = Color(light: 0xEEF2F6, dark: 0xDCE4EC)   // 图标本身很深，深色模式下垫浅底
    static let text = Color(light: 0x0E1726, dark: 0xF1F5FA)
    static let sub = Color(light: 0x566275, dark: 0x9BA8BB)
    static let mint = Color(light: 0x0F8A66, dark: 0x7FE8C4)
    // 状态色只表示状态
    static let good = Color(light: 0x16A34A, dark: 0x3DDC84)
    static let warn = Color(light: 0xC77700, dark: 0xFFB938)
    static let crit = Color(light: 0xD03B3B, dark: 0xFF6B6B)
    static let unknown = Color(light: 0x98A2B3, dark: 0x5F6C80)
    // 下行 / 上行，和网页版同一对颜色
    static let down = Color(light: 0x2A78D6, dark: 0x3987E5)
    static let up = Color(light: 0xEB6834, dark: 0xD95926)
}

enum Health {
    case good, warn, crit, unknown
    var color: Color {
        switch self {
        case .good: Ink.good
        case .warn: Ink.warn
        case .crit: Ink.crit
        case .unknown: Ink.unknown
        }
    }
    var word: String {
        switch self {
        case .good: "正常"
        case .warn: "要留意"
        case .crit: "不通"
        case .unknown: "没数据"
        }
    }
    /// 百分比进度条的颜色：平时用强调色，太高才变色
    static func load(_ v: Double) -> Color { v >= 95 ? Ink.crit : v >= 85 ? Ink.warn : Ink.mint }
}

struct StatusDot: View {
    let health: Health
    var body: some View {
        Circle().fill(health.color).frame(width: 9, height: 9)
            .overlay(Circle().stroke(health.color.opacity(0.25), lineWidth: 4))
            .padding(4)
            .accessibilityLabel(health.word)
    }
}

struct CardStyle: ViewModifier {
    var pad: CGFloat = 14
    func body(content: Content) -> some View {
        content
            .padding(pad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Ink.line, lineWidth: 1))
    }
}
extension View {
    func card(pad: CGFloat = 14) -> some View { modifier(CardStyle(pad: pad)) }
    /// 等宽数字
    func digits() -> some View { monospacedDigit().contentTransition(.numericText()) }
}

// MARK: 会跨列、每行等高的网格

struct SpanKey: LayoutValueKey { static let defaultValue = 1 }
extension View { func span(_ n: Int) -> some View { layoutValue(key: SpanKey.self, value: n) } }

struct SpanGrid: Layout {
    var columns: Int
    var spacing: CGFloat = 12

    private struct Cell { let index: Int; let x: CGFloat; let w: CGFloat }

    private func rows(_ subs: Subviews, width: CGFloat) -> [[Cell]] {
        let n = max(1, columns)
        var lines: [[(Int, Int)]] = [], cur: [(Int, Int)] = [], used = 0
        for (i, s) in subs.enumerated() {
            let sp = min(max(1, s[SpanKey.self]), n)
            if used + sp > n { lines.append(cur); cur = []; used = 0 }
            cur.append((i, sp)); used += sp
        }
        if !cur.isEmpty { lines.append(cur) }
        return lines.map { line in
            // 一行没排满就按比例拉宽，不留空洞
            let total = line.reduce(0) { $0 + $1.1 }
            let unit = (width - spacing * CGFloat(total - 1)) / CGFloat(total)
            var x: CGFloat = 0
            return line.map { i, sp in
                let w = max(0, unit * CGFloat(sp) + spacing * CGFloat(sp - 1))
                defer { x += w + spacing }
                return Cell(index: i, x: x, w: w)
            }
        }
    }
    private func height(_ row: [Cell], _ subs: Subviews) -> CGFloat {
        (row.map { subs[$0.index].sizeThatFits(.init(width: $0.w, height: nil)).height }.max() ?? 0).rounded(.up)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let hs = rows(subviews, width: w).map { height($0, subviews) }
        return CGSize(width: w, height: hs.reduce(0, +) + spacing * CGFloat(max(0, hs.count - 1)))
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for row in rows(subviews, width: b.width) {
            let h = height(row, subviews)
            for c in row { subviews[c.index].place(at: CGPoint(x: b.minX + c.x, y: y), proposal: .init(width: c.w, height: h)) }
            y += h + spacing
        }
    }
}
