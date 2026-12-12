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
    public static func find(in rows: SheetRows, date1904: Bool = false) -> Found? {
        var count: [String: Int] = [:]
        var first: [String: Int] = [:]
        for (i, r) in rows.enumerated() where r.count > column {
            guard let d = parse(r[column], date1904: date1904) else { continue }
            count[d, default: 0] += 1
            if first[d] == nil { first[d] = i }
        }
        guard !count.isEmpty else { return nil }
        let list = count.sorted { a, b in a.value != b.value ? a.value > b.value : a.key > b.key }
        let best = list[0]
        return Found(id: best.key, count: best.value, cell: "E\(first[best.key]! + 1)",
                     others: list.dropFirst().map(\.key).sorted())
    }

    public static func parse(_ cell: CellValue, date1904: Bool = false) -> String? {
        switch cell {
        case .empty: return nil
        case .number(let v): return parse(number: v, date1904: date1904)
        case .text(let s): return parse(text: s)
        }
    }

    static func parse(number v: Double, date1904: Bool = false) -> String? {
        guard v.isFinite else { return nil }
        if v == v.rounded(), v >= 20000101, v <= 21001231 {
            let n = Int(v)
            return ymd(n / 10000, (n / 100) % 100, n % 100)
        }
        if v >= 20000 && v < 80000 { return serial(v + (date1904 ? 1462 : 0)) }
        return nil
    }

    static let months3 = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]

    public static func parse(text raw: String) -> String? {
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

    public static func ymd(_ y: Int, _ m: Int, _ d: Int) -> String? {
        guard (2000...2100).contains(y), (1...12).contains(m), d >= 1 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let dim = cal.range(of: .day, in: .month, for: cal.date(from: DateComponents(year: y, month: m, day: 1))!)!.count
        guard d <= dim else { return nil }
        return PeriodID.make(year: y, month: m, day: d)
    }
}

/// Ngày báo cáo được xác nhận bằng câu **"Đến ngày …"** – quét mọi ô chữ của mọi trang tính.
/// Đối chiếu 1:1 với `findReportDate`/`dateInText`/`foldVi` của bản web.
public enum ReportDate {
    public struct Found: Equatable, Sendable {
        /// "YYYY-MM-DD"
        public let id: String
        /// Ô chứa câu, ví dụ "A2" hoặc "Thông tin!A1" (trang thứ 2 trở đi có tên trang).
        public let cell: String
        /// Nội dung câu (tối đa 80 ký tự).
        public let text: String
        /// Các ngày khác trong những câu "Đến ngày" khác (tăng dần).
        public let others: [String]
    }

    /// Bỏ dấu tiếng Việt, đ→d, chữ thường.
    public static func fold(_ s: String) -> String {
        let d = s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) }
        return String(String.UnicodeScalarView(d)).replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d").lowercased()
    }

    /// "A", "B", …, "Z", "AA"…
    public static func columnName(_ j: Int) -> String {
        var s = "", n = j + 1
        while n > 0 { let r = (n - 1) % 26; s = String(UnicodeScalar(65 + r)!) + s; n = (n - 1) / 26 }
        return s
    }

    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    /// Đọc ngày ở đầu đoạn chữ đã `fold`: "30/11/2026", "30-nov-26", "30 thang 11 nam 2026".
    static func dateInText(_ raw: String) -> String? {
        var a = Array(raw)
        while let f = a.first, f.isWhitespace || ":.,;=-".contains(f) { a.removeFirst() }
        // Bỏ chữ "ngay " ở đầu: "Ngày 30 tháng 11 năm 2026"
        if a.count > 4, String(a[0..<4]) == "ngay", a[4].isWhitespace {
            a.removeFirst(4); while let f = a.first, f.isWhitespace { a.removeFirst() }
        }
        // dd thang mm (nam) yyyy
        func digits(_ i: inout Int, _ lo: Int, _ hi: Int) -> Int? {
            var k = i; while k < a.count, k - i < hi, isDigit(a[k]) { k += 1 }
            guard k - i >= lo else { return nil }
            let v = Int(String(a[i..<k])); i = k; return v
        }
        func spaces(_ i: inout Int) { while i < a.count, a[i].isWhitespace { i += 1 } }
        func word(_ i: inout Int, _ w: String) -> Bool {
            let wa = Array(w); guard i + wa.count <= a.count, Array(a[i..<(i + wa.count)]) == wa else { return false }
            i += wa.count; return true
        }
        var i = 0
        if let d = digits(&i, 1, 2) {
            var p = i; spaces(&p)
            if word(&p, "thang") {
                spaces(&p)
                if let m = digits(&p, 1, 2) {
                    spaces(&p)
                    var q = p; if word(&q, "nam") { spaces(&q); p = q }
                    var y = p
                    if let yy = digits(&y, 4, 4) { return DataDate.ymd(yy, m, d) }
                }
            }
        }
        // Token đầu tiên gồm [0-9a-z./-]
        var k = 0
        while k < a.count, isDigit(a[k]) || (a[k].isASCII && a[k].isLowercase) || "./-".contains(a[k]) { k += 1 }
        guard k > 0 else { return nil }
        var tok = Array(a[..<k])
        // Bỏ phần giờ kiểu ISO đã viết thường: 2026-12-01t00
        if let ti = tok.indices.first(where: { $0 > 0 && $0 + 1 < tok.count && tok[$0] == "t" && isDigit(tok[$0 - 1]) && isDigit(tok[$0 + 1]) }) {
            tok = Array(tok[..<ti])
        }
        while let l = tok.last, "./-".contains(l) { tok.removeLast() }
        return DataDate.parse(text: String(tok))
    }

    /// `headerRow`: dòng tiêu đề bảng của trang đầu. Câu "đến ngày" nằm trong dòng dữ liệu khách hàng
    /// (vd ghi chú "thu phí đến ngày …") chỉ được dùng khi không còn câu nào khác. Giống web.
    public static func find(in sheets: [Sheet], headerRow: Int = -1, date1904: Bool = false) -> Found? {
        var hits: [(id: String, cell: String, text: String, inData: Bool)] = []
        func cellDate(_ v: CellValue?) -> String? {
            guard let v else { return nil }
            switch v {
            case .empty: return nil
            case .text(let t) where t.isEmpty: return nil
            case .text(let t): return DataDate.parse(v) ?? dateInText(fold(t))
            default: return DataDate.parse(v, date1904: date1904)
            }
        }
        for (si, sh) in sheets.enumerated() {
            for (i, r) in sh.rows.enumerated() {
                for (j, c) in r.enumerated() {
                    guard case .text(let s) = c else { continue }
                    // Lọc nhanh trước khi bỏ dấu (bỏ dấu tốn thời gian với file hàng chục nghìn dòng):
                    // "đến ngày" luôn có chữ y/Y và dài ít nhất 8 ký tự.
                    guard s.utf8.count >= 8, s.utf8.contains(where: { $0 == 0x79 || $0 == 0x59 }) else { continue }
                    let n = fold(s)
                    guard let rg = n.range(of: "den ngay") else { continue }
                    var d = dateInText(String(n[rg.upperBound...]))
                    if d == nil {
                        for v in r.dropFirst(j + 1) {
                            if case .empty = v { continue }
                            if case .text(let t) = v, t.isEmpty { continue }
                            d = cellDate(v)
                            break
                        }
                    }
                    // Tiêu đề 2 dòng: ngày ở ô ngay dưới
                    if d == nil, i + 1 < sh.rows.count, j < sh.rows[i + 1].count { d = cellDate(sh.rows[i + 1][j]) }
                    if let d {
                        hits.append((d, (si > 0 ? sh.name + "!" : "") + columnName(j) + "\(i + 1)",
                                     String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
                                     si == 0 && headerRow >= 0 && i > headerRow))
                    }
                }
            }
        }
        let preferred = hits.filter { !$0.inData }
        let group = preferred.isEmpty ? hits : preferred
        guard let h = group.first else { return nil }
        return Found(id: h.id, cell: h.cell, text: h.text,
                     others: Array(Set(group.map(\.id)).subtracting([h.id])).sorted())
    }
}
