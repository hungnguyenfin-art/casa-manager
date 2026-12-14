import Foundation

/// Chuẩn hoá chữ và định dạng số – bám đúng hàm `norm`, `fm`, `fs`, `fp`, `plabel`, `short` của bản web.
public enum TextNorm {
    /// Bỏ dấu tiếng Việt, đ→d, chữ thường, chỉ giữ a-z và 0-9.
    /// "TK KH có liên quan" → "tkkhcolienquan".
    public static func norm(_ s: String) -> String {
        if let ascii = s.utf8.withContiguousStorageIfAvailable({ buf -> String? in
            for b in buf where b >= 0x80 { return nil }
            var out: [UInt8] = []
            out.reserveCapacity(buf.count)
            for b in buf {
                if (0x61...0x7A).contains(b) || (0x30...0x39).contains(b) { out.append(b) }
                else if (0x41...0x5A).contains(b) { out.append(b &+ 32) }
            }
            return String(decoding: out, as: UTF8.self)
        }), let res = ascii {
            return res
        }
        var out = String.UnicodeScalarView()
        for scalar in s.decomposedStringWithCanonicalMapping.unicodeScalars {
            if (0x300...0x36F).contains(scalar.value) { continue }         // dấu thanh, dấu mũ
            if scalar.value == 0x111 || scalar.value == 0x110 {           // đ, Đ
                out.append("d")
                continue
            }
            for low in String(scalar).lowercased().unicodeScalars {
                let v = low.value
                if (0x61...0x7A).contains(v) || (0x30...0x39).contains(v) { out.append(low) }
            }
        }
        return String(out)
    }

    /// Mã GL: bỏ mọi khoảng trắng, viết hoa.
    public static func glNorm(_ s: String) -> String {
        if let ascii = s.utf8.withContiguousStorageIfAvailable({ buf -> String? in
            var clean = true
            for b in buf {
                if b >= 0x80 { return nil }
                if b == 0x20 || (b >= 0x09 && b <= 0x0D) || (b >= 0x61 && b <= 0x7A) { clean = false }
            }
            if clean { return s }
            var out: [UInt8] = []
            out.reserveCapacity(buf.count)
            for b in buf {
                if b == 0x20 || (b >= 0x09 && b <= 0x0D) { continue }
                out.append((b >= 0x61 && b <= 0x7A) ? (b &- 32) : b)
            }
            return String(decoding: out, as: UTF8.self)
        }), let res = ascii {
            return res
        }
        return String(s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }).uppercased()
    }

    /// `String.trim()` như JavaScript.
    public static func trim(_ s: String) -> String {
        if s.isEmpty { return "" }
        if let ascii = s.utf8.withContiguousStorageIfAvailable({ buf -> String? in
            for b in buf where b >= 0x80 { return nil }
            let n = buf.count
            var lo = 0
            while lo < n && (buf[lo] == 0x20 || (buf[lo] >= 0x09 && buf[lo] <= 0x0D)) { lo += 1 }
            var hi = n
            while hi > lo && (buf[hi - 1] == 0x20 || (buf[hi - 1] >= 0x09 && buf[hi - 1] <= 0x0D)) { hi -= 1 }
            if lo == 0 && hi == n { return s }
            if lo >= hi { return "" }
            return String(decoding: buf[lo..<hi], as: UTF8.self)
        }), let res = ascii {
            return res
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Chuyển số sang chuỗi giống `String(number)` của JavaScript (421100000 → "421100000", 1.5 → "1.5").
    public static func jsString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d > 0 ? "Infinity" : "-Infinity" }
        if d == d.rounded(), abs(d) < 1e21 {
            if d == 0 { return "0" }
            return String(format: "%.0f", d)
        }
        return "\(d)"
    }
}

/// Định dạng số kiểu Việt Nam: 1.234.567,89 (dấu chấm hàng nghìn, dấu phẩy thập phân, 2 chữ số).
public enum Fmt {
    public static let dash = "—"

    /// Giá trị tiền (triệu đồng), 2 chữ số thập phân.
    public static func money(_ v: Double) -> String {
        guard v.isFinite else { return dash }
        return grouped(String(format: "%.2f", zero2(v)))
    }

    /// Giá trị làm tròn về 0,00 thì coi là 0 (không hiện "-0,00").
    static func zero2(_ v: Double) -> Double { abs(v) < 0.005 ? 0 : v }

    /// Có dấu + khi dương: "+1.234,00".
    public static func signed(_ v: Double) -> String {
        guard v.isFinite else { return dash }
        return (zero2(v) > 0 ? "+" : "") + money(v)
    }

    /// Phần trăm có dấu: 0.0151 → "+1,52%".
    public static func percent(_ v: Double) -> String {
        guard v.isFinite else { return dash }
        return (zero2(v * 100) > 0 ? "+" : "") + money(v * 100) + "%"
    }

    /// Số nguyên có dấu chấm hàng nghìn: 1234 → "1.234".
    public static func int(_ v: Int) -> String {
        grouped(String(v))
    }

    private static func grouped(_ raw: String) -> String {
        var s = raw
        var neg = false
        if s.hasPrefix("-") { neg = true; s.removeFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        var groups: [String] = []
        var i = intPart.endIndex
        while i > intPart.startIndex {
            let start = intPart.index(i, offsetBy: -3, limitedBy: intPart.startIndex) ?? intPart.startIndex
            groups.insert(String(intPart[start..<i]), at: 0)
            i = start
        }
        var out = groups.joined(separator: ".")
        if parts.count > 1 { out += "," + parts[1] }
        return (neg ? "-" : "") + out
    }

    /// Xu hướng: 1 tăng, -1 giảm, 0 không đổi/không xác định.
    public static func trend(_ v: Double) -> Int {
        guard v.isFinite else { return 0 }
        return v > 0 ? 1 : (v < 0 ? -1 : 0)
    }

    /// Tên ngắn: giữ 2 chữ cuối khi tên dài hơn 2 chữ ("Nguyễn Thị Chinh" → "Thị Chinh").
    public static func shortName(_ n: String) -> String {
        let p = n.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        return p.count > 2 ? p.suffix(2).joined(separator: " ") : n
    }

    /// Làm tròn 2 chữ số giống `Math.round(v*100)/100` (nửa lên về phía +∞).
    public static func round2(_ v: Double) -> Double {
        guard v.isFinite else { return v }
        return (v * 100 + 0.5).rounded(.down) / 100
    }
}

/// Mã bản số liệu: "YYYY-MM-DD" (ngày tải lên) hoặc "YYYY-MM" (dữ liệu cũ, bản cả tháng).
/// Báo cáo theo tháng dùng bản mới nhất trong tháng – giống `snapOf`/`prevSnap` của bản web.
public enum PeriodID {
    /// "2026-11" hoặc "2026-11-28" → "Tháng 11/2026".
    public static func label(_ id: String) -> String {
        let p = id.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 2 || p.count == 3 else { return id }
        return "Tháng \(p[1])/\(p[0])"
    }

    /// Tháng của một bản: "2026-11-28" → "2026-11".
    public static func month(of id: String) -> String { String(id.prefix(7)) }

    /// "2026-11-28" → "28/11/2026"; bản cả tháng → "cả tháng".
    public static func dayLabel(_ id: String) -> String {
        let p = id.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3 else { return "cả tháng" }
        return "\(p[2])/\(p[1])/\(p[0])"
    }

    /// "số liệu ngày 28/11/2026" hoặc "số liệu cả tháng".
    public static func dataLabel(_ id: String) -> String {
        id.count > 7 ? "số liệu ngày " + dayLabel(id) : "số liệu cả tháng"
    }

    /// Các tháng có dữ liệu, tăng dần.
    public static func months(_ periods: [Period]) -> [String] {
        Array(Set(periods.map { month(of: $0.id) })).sorted()
    }

    /// Bản mới nhất trong tháng (danh sách sắp tăng dần theo mã).
    public static func latest(inMonth m: String, of periods: [Period]) -> Period? {
        periods.last { month(of: $0.id) == m }
    }

    /// Bản mới nhất của các tháng trước tháng `m` – mốc tính biến động.
    public static func latest(before m: String, of periods: [Period]) -> Period? {
        periods.last { month(of: $0.id) < m }
    }

    /// Bản đứng ngay trước bản `id` (danh sách sắp tăng dần) – giống `prevOf` của web.
    public static func before(_ id: String, of periods: [Period]) -> Period? {
        periods.last { $0.id < id }
    }

    /// Bản đứng ngay trước bản `p`, chỉ cùng loại DEMO/thật – không bao giờ so số liệu thật với bản DEMO.
    public static func before(_ p: Period, of periods: [Period]) -> Period? {
        periods.last { $0.id < p.id && $0.isDemo == p.isDemo }
    }

    /// Mốc "kỳ trước" của báo cáo tháng `m`: file tải lên ngay trước bản đang dùng (có thể cùng tháng).
    /// Giống `prevSnap` của web.
    public static func base(forMonth m: String, of periods: [Period]) -> Period? {
        if let c = latest(inMonth: m, of: periods) { return before(c, of: periods) }
        return latest(before: m, of: periods)
    }

    /// Các bản trong một tháng, mới nhất trước.
    public static func snapshots(inMonth m: String, of periods: [Period]) -> [Period] {
        periods.filter { month(of: $0.id) == m }.reversed()
    }

    public static func make(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Nhãn cột CASA của một bản: "CASA ngày 30/11/2026" (bản theo ngày) hoặc "CASA CK 11/2026" (bản cả tháng).
    public static func casaLabel(_ id: String) -> String {
        id.count > 7 ? "CASA ngày " + dayLabel(id) : "CASA CK " + short(id)
    }

    /// "2026-11" → "11/2026".
    public static func short(_ id: String) -> String {
        label(id).replacingOccurrences(of: "Tháng ", with: "")
    }

    public static func make(year: Int, month: Int) -> String {
        String(format: "%04d-%02d", year, month)
    }

    /// Hợp lệ: "YYYY-MM" hoặc "YYYY-MM-DD".
    public static func isValid(_ id: String) -> Bool {
        let p = id.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 2 || p.count == 3, p[0].count == 4, p[1].count == 2,
              let y = Int(p[0]), let m = Int(p[1]), y >= 2000, y <= 2100, (1...12).contains(m) else { return false }
        if p.count == 3 {
            // Ngày phải có thật (31/02 bị từ chối) – cùng quy tắc với Supabase `is_valid_period_id`.
            guard p[2].count == 2, let d = Int(p[2]), DataDate.ymd(y, m, d) == id else { return false }
        }
        return true
    }

    /// Kỳ liền trước gần nhất có trong danh sách (danh sách đã sắp tăng dần).
    public static func previous(of id: String, in periods: [Period]) -> Period? {
        var r: Period?
        for p in periods where p.id < id { r = p }
        return r
    }
}

/// Thời điểm theo kiểu Việt Nam, giờ máy: "14:05:09 10/12/2026".
public enum Clock {
    public static func nowString(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.timeZone = TimeZone.current
        f.dateFormat = "HH:mm:ss dd/MM/yyyy"
        return f.string(from: date)
    }

    /// Ngày hiện tại theo giờ máy, dạng "YYYY-MM-DD" – mã của bản số liệu nhập hôm nay.
    public static func todayID(_ date: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return PeriodID.make(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// Tháng hiện tại theo giờ máy, dạng "YYYY-MM".
    public static func currentPeriodID(_ date: Date = Date()) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let c = cal.dateComponents([.year, .month], from: date)
        return PeriodID.make(year: c.year ?? 2026, month: c.month ?? 1)
    }

    /// Ngày "YYYY-MM-DD" theo giờ máy (đặt tên file sao lưu).
    public static func dayString(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

extension Array {
    /// Sắp xếp ổn định (giữ thứ tự gốc khi bằng nhau) – giống `Array.prototype.sort` của JavaScript.
    public func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in
            if areInIncreasingOrder(a.element, b.element) { return true }
            if areInIncreasingOrder(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
    }
}
