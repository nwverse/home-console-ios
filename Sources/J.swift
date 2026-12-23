import Foundation

/// 宽松的 JSON 取值：字段缺了、类型变了都只会拿到 nil，不会崩。
@dynamicMemberLookup
struct J {
    let raw: Any?
    init(_ raw: Any?) { self.raw = raw is NSNull ? nil : raw }

    subscript(dynamicMember k: String) -> J { self[k] }
    subscript(_ k: String) -> J { J((raw as? [String: Any])?[k]) }
    subscript(_ i: Int) -> J {
        guard let a = raw as? [Any], a.indices.contains(i) else { return J(nil) }
        return J(a[i])
    }

    var exists: Bool { raw != nil }
    var str: String? {
        if let s = raw as? String { return s.isEmpty ? nil : s }
        if bool == nil, let n = raw as? NSNumber { return n.stringValue }
        return nil
    }
    /// 数字；写成字符串的数字也认，真假值不当数字
    var num: Double? {
        let v: Double?
        if let n = raw as? NSNumber { v = isBool(n) ? nil : n.doubleValue }
        else if let s = raw as? String { v = Double(s) }
        else { v = nil }
        return v.flatMap { $0.isFinite ? $0 : nil }
    }
    /// 整数；太大或不是数字都返回 nil
    var int: Int? { num.flatMap { abs($0) < 9e15 ? Int($0) : nil } }
    var bool: Bool? { (raw as? NSNumber).flatMap { isBool($0) ? $0.boolValue : nil } }
    var arr: [J] { (raw as? [Any])?.map(J.init) ?? [] }
    var dict: [String: J] { (raw as? [String: Any])?.mapValues(J.init) ?? [:] }

    private func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }

    /// 控制台接口外层都是 {user, data}；不是这个样子就当失败
    static func envelope(_ data: Data) -> J? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = o["data"], !(d is NSNull) else { return nil }
        return J(d)
    }
}
