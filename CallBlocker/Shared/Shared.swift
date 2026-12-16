// File này được biên dịch vào CẢ app lẫn 5 extension.
// Toàn bộ cấu hình (bundle id, app group, số extension, số số mỗi extension)
// đọc từ Info.plist → chỉ cần sửa ở project.yml, không phải sửa Swift.

import Foundation

enum Shared {
    static let key = "rules.v1"

    private static func str(_ k: String, _ def: String) -> String {
        if let v = Bundle.main.object(forInfoDictionaryKey: k) as? String, !v.isEmpty { return v }
        return def
    }

    private static func num(_ k: String, _ def: Int64) -> Int64 {
        if let v = Bundle.main.object(forInfoDictionaryKey: k) as? NSNumber { return v.int64Value }
        return def
    }

    /// Bundle id của app chính (extension dùng để gọi reloadExtension)
    static var appBundle: String { str("CBAppBundleID", "com.example.callblocker") }
    /// App Group dùng chung giữa app và extension
    static var group: String { str("CBAppGroup", "group.com.example.callblocker") }
    /// Số extension (phải khớp số target CallExtN trong project.yml)
    static var extCount: Int { max(1, Int(num("CBExtCount", 5))) }
    /// Số số tối đa mỗi extension nạp (giới hạn thật của iOS ~1–2 triệu)
    static var perExt: Int64 { max(1_000, num("CBPerExt", 1_500_000)) }
    static var totalMax: Int64 { Int64(extCount) * perExt }

    /// Extension hiện tại là số mấy (1...extCount). App chính = 0.
    static var extIndex: Int { Int(num("CBExtIndex", 0)) }

    static func extID(_ i: Int) -> String { "\(appBundle).CallExt\(i)" }

    static var defaults: UserDefaults? { UserDefaults(suiteName: group) }
}

struct PrefixRule: Codable, Hashable, Identifiable {
    var digits: String      // vd "8424" — đã gồm mã quốc gia, bỏ số 0 đầu
    var total: Int          // tổng số chữ số E.164 (VN di động = 11, VN máy bàn = 12)
    var id: String { "\(digits)/\(total)" }
}

struct Rules: Codable {
    var version = 1
    var numbers: [String] = []
    var prefixes: [PrefixRule] = []
    var country = "84"

    init() {}

    // Đọc "dễ tính": thiếu key nào thì dùng mặc định key đó.
    // Nhờ vậy bản cũ (chưa có version) nâng cấp lên không bị mất danh sách.
    enum CodingKeys: String, CodingKey { case version, numbers, prefixes, country }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        numbers = (try? c.decode([String].self, forKey: .numbers)) ?? []
        prefixes = (try? c.decode([PrefixRule].self, forKey: .prefixes)) ?? []
        country = (try? c.decode(String.self, forKey: .country)) ?? "84"
    }

    // MARK: - Lưu / đọc

    static func load() -> Rules {
        guard let d = Shared.defaults?.data(forKey: Shared.key),
              let r = try? JSONDecoder().decode(Rules.self, from: d) else { return Rules() }
        return r
    }

    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        Shared.defaults?.set(d, forKey: Shared.key)
    }

    // MARK: - Chuẩn hoá số

    /// "02439999999" / "0961234567" / "+84961234567" / "0084..." → E.164 không dấu +
    func normalize(_ raw: String) -> String {
        var d = raw.filter { $0.isNumber }
        let hasPlus = raw.trimmingCharacters(in: .whitespaces).hasPrefix("+")
        if d.hasPrefix("00") { d = String(d.dropFirst(2)) }        // 0084... → 84...
        if hasPlus {
            if d.hasPrefix("0") { d = String(d.dropFirst()) }      // +0... → ...
        } else if d.hasPrefix("0") {
            d = country + String(d.dropFirst())                     // 0... → 84...
        }
        return d
    }

    // MARK: - Dải số

    /// Một đầu số → khoảng số liên tiếp [lo, hi]. Trả nil nếu không hợp lệ.
    static func range(digits: String, total: Int) -> (Int64, Int64)? {
        guard !digits.isEmpty,
              digits.count < total,
              total >= 9, total <= 15,
              digits.count <= 15,
              let base = Int64(digits) else { return nil }
        var pow: Int64 = 1
        for _ in 0..<(total - digits.count) { pow *= 10 }
        let lo = base * pow
        let hi = lo + pow - 1
        guard hi > lo, hi <= 9_999_999_999_999_999 else { return nil }
        return (lo, hi)
    }

    /// Các khoảng cần chặn, đã sắp xếp và gộp trùng/chồng
    func intervals() -> [(Int64, Int64)] {
        var list: [(Int64, Int64)] = []
        for n in numbers {
            if let v = Int64(n) { list.append((v, v)) }
        }
        for p in prefixes {
            if let r = Rules.range(digits: p.digits, total: p.total) { list.append(r) }
        }
        list.sort { $0.0 < $1.0 }
        var merged: [(Int64, Int64)] = []
        for it in list {
            if let last = merged.last, it.0 <= last.1 + 1 {
                merged[merged.count - 1].1 = max(last.1, it.1)
            } else {
                merged.append(it)
            }
        }
        return merged
    }

    func totalCount() -> Int64 {
        return intervals().reduce(Int64(0)) { $0 + ($1.1 - $1.0 + 1) }
    }

    /// Cắt `count` số liên tiếp bắt đầu từ vị trí `start` của toàn bộ danh sách
    func slice(from start: Int64, count: Int64) -> [(Int64, Int64)] {
        var out: [(Int64, Int64)] = []
        var skipped: Int64 = 0
        var left = count
        if start < 0 || left <= 0 { return out }
        for (lo, hi) in intervals() {
            if left <= 0 { break }
            let len = hi - lo + 1
            if skipped + len <= start { skipped += len; continue }
            let off = max(0, start - skipped)
            let take = min(len - off, left)
            if take > 0 { out.append((lo + off, lo + off + take - 1)) }
            left -= take
            skipped += len
        }
        return out
    }

    /// Tổng số số mà extension thứ i sẽ nạp
    func count(from start: Int64, count: Int64) -> Int64 {
        return slice(from: start, count: count).reduce(Int64(0)) { $0 + ($1.1 - $1.0 + 1) }
    }
}
