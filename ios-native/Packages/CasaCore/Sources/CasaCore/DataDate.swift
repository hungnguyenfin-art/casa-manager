import Foundation

/// Ngày dữ liệu của file nằm ở **cột thứ 5 (cột E)** – đối chiếu 1:1 với `parseDateCell`/`findDataDate` của bản web.
/// Ngày lặp lại trên mọi dòng của cột 5. Nhận: số ngày Excel, dd/mm/yyyy, dd/mm/yy (cả -, .), yyyy-mm-dd,
/// yyyymmdd, dd-MON-yy(yy) như 30-NOV-26; bỏ phần giờ phía sau.
public enum DataDate {
    public static let column = 4

    public struct Found: Equatable, Sendable {
        /// "YYYY-MM-DD"
        public let id: String
        /// Số ô mang ngày này.
        public let count: Int
        /// Ô đầu tiên chứa ngày này, ví dụ "E2".
        public let cell: String
        /// Các ngày khác cũng có trong cột (tăng dần).
        public let others: [String]
    }

    /// Ngày xuất hiện nhiều nhất ở cột 5 (bằng nhau thì lấy ngày sau). `nil` nếu cột không có ngày nào.
    public static func find(in rows: SheetRows) -> Found? {
        var count: [String: Int] = [:]
        var first: [String: Int] = [:]
        for (i, r) in rows.enumerated() where r.count > column {
            guard let d = parse(r[column]) else { continue }
            count[d, default: 0] += 1
            if first[d] == nil { first[d] = i }
        }
        guard !count.isEmpty else { return nil }
        let list = count.sorted { a, b in a.value != b.value ? a.value > b.value : a.key > b.key }
        let best = list[0]
        return Found(id: best.key, count: best.value, cell: "E\(first[best.key]! + 1)",
                     others: list.dropFirst().map(\.key).sorted())
    }

    public static func parse(_ cell: CellValue) -> String? {
        switch cell {
        case .empty: return nil
        case .number(let v): return parse(number: v)
        case .text(let s): return parse(text: s)
        }
    }

    static func parse(number v: Double) -> String? {
        guard v.isFinite else { return nil }
        if v == v.rounded(), v >= 20000101, v <= 21001231 {
            let n = Int(v)
            return ymd(n / 10000, (n / 100) % 100, n % 100)
        }
        if v >= 20000 && v < 80000 { return serial(v) }
        return nil
    }

    static let months3 = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    static func parse(text raw: String) -> String? {
        // Bỏ phần giờ: cắt ở khoảng trắng đầu tiên, hoặc ở chữ T nằm giữa hai chữ số (ISO 2026-11-30T08:00).
        var t = String(TextNorm.trim(raw).prefix { !$0.isWhitespace })
        let chars = Array(t)
        if let k = chars.indices.first(where: { i in
            chars[i] == "T" && i > 0 && i + 1 < chars.count && chars[i - 1].isASCII && chars[i - 1].isNumber && chars[i + 1].isASCII && chars[i + 1].isNumber
        }) { t = String(chars[..<k]) }
        if t.isEmpty { return nil }
        let isSep: (Character) -> Bool = { $0 == "-" || $0 == "/" || $0 == "." }
        let parts = t.split(omittingEmptySubsequences: false, whereSeparator: isSep).map(String.init)
        let digits: (String) -> Bool = { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
        let letters: (String) -> Bool = { $0.count == 3 && $0.allSatisfy { $0.isASCII && $0.isLetter } }
        let year: (String) -> Int? = { s in s.count == 2 ? 2000 + Int(s)! : (s.count == 4 ? Int(s)! : nil) }
        if parts.count == 3, parts.allSatisfy(digits) {
            if parts[0].count == 4, (1...2).contains(parts[1].count), (1...2).contains(parts[2].count) {
                return ymd(Int(parts[0])!, Int(parts[1])!, Int(parts[2])!)          // yyyy-mm-dd
            }
            if (1...2).contains(parts[0].count), (1...2).contains(parts[1].count), parts[2].count == 4 || parts[2].count == 2 {
                return ymd(year(parts[2])!, Int(parts[1])!, Int(parts[0])!)         // dd/mm/yyyy, dd/mm/yy
            }
            return nil
        }
        // dd-MON-yy(yy), có hoặc không có dấu ngăn: 30-NOV-26, 30NOV2026
        if parts.count == 3, digits(parts[0]), (1...2).contains(parts[0].count), letters(parts[1]), digits(parts[2]),
           let y = year(parts[2]), let mi = months3.firstIndex(of: parts[1].uppercased()) {
            return ymd(y, mi + 1, Int(parts[0])!)
        }
        if parts.count == 1 {
            let a = Array(t)
            if let li = a.firstIndex(where: { $0.isLetter }), li >= 1, li <= 2, li + 3 <= a.count {
                let d = String(a[..<li]), mon = String(a[li..<(li + 3)]), y = String(a[(li + 3)...])
                if digits(d), letters(mon), digits(y), let yy = year(y), let mi = months3.firstIndex(of: mon.uppercased()) {
                    return ymd(yy, mi + 1, Int(d)!)
                }
            }
        }
        if t.count == 8, digits(t) {
            let a = Array(t)
            return ymd(Int(String(a[0..<4]))!, Int(String(a[4..<6]))!, Int(String(a[6..<8]))!)   // yyyymmdd
        }
        // Số ngày Excel ghi dạng chữ: "46356" hoặc "46356.5"
        let sp = t.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if sp[0].count == 5, digits(sp[0]), sp.count == 1 || (sp.count == 2 && digits(sp[1])), let v = Double(t) {
            return serial(v)
        }
        return nil
    }

    /// Số ngày Excel (hệ 1900) → "YYYY-MM-DD".
    static func serial(_ v: Double) -> String? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let base = cal.date(from: DateComponents(year: 1899, month: 12, day: 30))!
        guard let d = cal.date(byAdding: .day, value: Int(v.rounded(.down)), to: base) else { return nil }
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return ymd(c.year!, c.month!, c.day!)
    }

    static func ymd(_ y: Int, _ m: Int, _ d: Int) -> String? {
        guard (2000...2100).contains(y), (1...12).contains(m), d >= 1 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let dim = cal.range(of: .day, in: .month, for: cal.date(from: DateComponents(year: y, month: m, day: 1))!)!.count
        guard d <= dim else { return nil }
        return PeriodID.make(year: y, month: m, day: d)
    }
}
