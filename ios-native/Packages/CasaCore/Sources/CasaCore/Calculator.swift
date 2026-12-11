import Foundation

/// Một khách hàng trong kỳ (gộp mọi tài khoản của cùng CIF dưới cùng cán bộ), đơn vị triệu đồng.
public struct CustomerSummary: Identifiable, Hashable, Sendable {
    public var id: String { mis + "|" + cif }
    public let mis: String
    public let cif: String
    public let name: String
    /// Mốc so sánh: CASA bình quân (kỳ cũ) hoặc CASA cuối kỳ của kỳ trước. NaN nếu chưa có kỳ trước.
    public let base: Double
    public let end: Double
    public let accounts: [CasaRow]
    /// Có ở kỳ trước nhưng không còn ở kỳ này.
    public let lost: Bool
    public var diff: Double { Calculator.difference(end, base) }
}

/// Tổng hợp theo cán bộ.
public struct StaffSummary: Identifiable, Hashable, Sendable {
    public var id: String { mis }
    public let mis: String
    public let customerCount: Int
    public let base: Double
    public let end: Double
    public let increased: Int
    public let decreased: Int
    public var diff: Double { Calculator.difference(end, base) }
    public var growth: Double { (base != 0 && !base.isNaN) ? diff / base : .nan }
}

public struct Totals: Hashable, Sendable {
    public let customerCount: Int
    public let base: Double
    public let end: Double
    public var diff: Double { Calculator.difference(end, base) }
    public var growth: Double { (base != 0 && !base.isNaN) ? diff / base : .nan }
}

/// Kết quả tính cho một kỳ, một phạm vi (toàn chi nhánh hoặc một cán bộ).
public struct CasaReport: Sendable {
    public let periodID: String
    public let isDemo: Bool
    public let hasAvg: Bool
    /// "CASA bình quân", "CASA ngày 30/11/2026", "CASA CK 10/2026" (bản cả tháng) hoặc "CASA kỳ trước".
    public let baseLabel: String
    /// "BQ", "ngày 30/11/2026" hoặc "kỳ trước".
    public let baseShort: String
    /// Kỳ đầu tiên, chưa có mốc để tính biến động.
    public let noBase: Bool
    /// Thứ tự giống bản web (thứ tự xuất hiện trong file).
    public let customers: [CustomerSummary]
    public let staff: [StaffSummary]
    public let totals: Totals
    /// Mã bản dùng làm mốc so sánh (kỳ trước); `nil` nếu dùng CASA bình quân hoặc chưa có kỳ trước.
    public var basePeriodID: String? = nil

    public var activeCustomers: [CustomerSummary] { customers.filter { !$0.lost } }
    /// Tháng của báo cáo ("2026-12").
    public var monthID: String { PeriodID.month(of: periodID) }
}

public enum Calculator {
    /// Chênh lệch, bỏ sai số dấu phẩy động (0,1 + 0,2 − 0,3) để khách hàng không đổi không bị tính là tăng/giảm.
    /// Giống `dif` của web.
    public static func difference(_ a: Double, _ b: Double) -> Double {
        let d = a - b
        return abs(d) < 1e-9 ? 0 : d
    }

    /// Tính báo cáo – đối chiếu 1:1 với hàm `compute` của bản web.
    /// - Parameters:
    ///   - period: kỳ cần tính
    ///   - mis: chỉ tính khách hàng của cán bộ này (STAFF hoặc báo cáo từng cán bộ); `nil` = toàn chi nhánh
    ///   - previous: kỳ liền trước (dùng khi kỳ không có CASA bình quân)
    public static func compute(_ period: Period, mis: String? = nil, previous: Period? = nil) -> CasaReport {
        let f = period.unit.toMillion
        let hasAvg = period.hasAvg

        // Gộp theo cán bộ + CIF, giữ thứ tự xuất hiện.
        var order: [String] = []
        var acc: [String: (mis: String, cif: String, name: String, base: Double, end: Double, rows: [CasaRow], lost: Bool)] = [:]
        for r in period.rows {
            if let mis, r.mis != mis { continue }
            let k = r.mis + "|" + r.cif
            if acc[k] == nil {
                acc[k] = (r.mis, r.cif, r.cname, 0, 0, [], false)
                order.append(k)
            }
            if hasAvg { acc[k]!.base += (r.avg ?? 0) * f }
            acc[k]!.end += r.end * f
            acc[k]!.rows.append(r)
        }

        if !hasAvg {
            if let previous {
                let prev = compute(previous, mis: mis, previous: nil)
                var prevMap: [String: CustomerSummary] = [:]
                for c in prev.customers { prevMap[c.mis + "|" + c.cif] = c }
                for k in order { acc[k]!.base = prevMap[k]?.end ?? 0 }
                for c in prev.customers {
                    let k = c.mis + "|" + c.cif
                    if acc[k] == nil {
                        acc[k] = (c.mis, c.cif, c.name, c.end, 0, [], true)
                        order.append(k)
                    }
                }
            } else {
                for k in order { acc[k]!.base = .nan }
            }
        }

        let customers = order.map { k -> CustomerSummary in
            let a = acc[k]!
            return CustomerSummary(mis: a.mis, cif: a.cif, name: a.name, base: a.base, end: a.end, accounts: a.rows, lost: a.lost)
        }

        var staffOrder: [String] = []
        var sAcc: [String: (cifs: Set<String>, base: Double, end: Double, inc: Int, dec: Int)] = [:]
        for c in customers {
            if sAcc[c.mis] == nil { sAcc[c.mis] = ([], 0, 0, 0, 0); staffOrder.append(c.mis) }
            if !c.lost { sAcc[c.mis]!.cifs.insert(c.cif) }
            sAcc[c.mis]!.base += c.base
            sAcc[c.mis]!.end += c.end
            if c.diff > 0 { sAcc[c.mis]!.inc += 1 } else if c.diff < 0 { sAcc[c.mis]!.dec += 1 }
        }
        let staff = staffOrder.map { m -> StaffSummary in
            let s = sAcc[m]!
            return StaffSummary(mis: m, customerCount: s.cifs.count, base: s.base, end: s.end, increased: s.inc, decreased: s.dec)
        }
        let base = staff.reduce(0) { $0 + $1.base }
        let end = staff.reduce(0) { $0 + $1.end }
        let activeCIFs = Set(customers.filter { !$0.lost }.map(\.cif))

        let baseLabel: String
        if hasAvg { baseLabel = "CASA bình quân" }
        else if let previous { baseLabel = PeriodID.casaLabel(previous.id) }
        else { baseLabel = "CASA kỳ trước" }

        return CasaReport(periodID: period.id, isDemo: period.isDemo, hasAvg: hasAvg, baseLabel: baseLabel,
                          baseShort: hasAvg ? "BQ" : (previous.map { $0.id.count > 7 ? "ngày " + PeriodID.dayLabel($0.id) : "kỳ trước" } ?? "kỳ trước"), noBase: !hasAvg && previous == nil,
                          customers: customers, staff: staff,
                          totals: Totals(customerCount: activeCIFs.count, base: base, end: end),
                          basePeriodID: hasAvg ? nil : previous?.id)
    }

    /// Top theo trị tuyệt đối của biến động (giữ dấu), bỏ dòng chưa tính được.
    public static func topMovers(_ customers: [CustomerSummary], limit: Int = 10) -> [CustomerSummary] {
        Array(customers.filter { $0.diff.isFinite }.stableSorted { abs($0.diff) > abs($1.diff) }.prefix(limit))
    }

    public static func topIncreases(_ customers: [CustomerSummary], limit: Int = 10) -> [CustomerSummary] {
        Array(customers.filter { $0.diff > 0 }.stableSorted { $0.diff > $1.diff }.prefix(limit))
    }

    public static func topDecreases(_ customers: [CustomerSummary], limit: Int = 10) -> [CustomerSummary] {
        Array(customers.filter { $0.diff < 0 }.stableSorted { $0.diff < $1.diff }.prefix(limit))
    }

    /// Khách hàng có số dư cuối kỳ lớn nhất.
    public static func topBalances(_ customers: [CustomerSummary], limit: Int = 10) -> [CustomerSummary] {
        Array(customers.filter { !$0.lost && $0.end > 0 }.stableSorted { $0.end > $1.end }.prefix(limit))
    }

    /// Xếp hạng cán bộ theo CASA cuối kỳ giảm dần.
    public static func ranking(_ staff: [StaffSummary]) -> [StaffSummary] {
        staff.stableSorted { $0.end > $1.end }
    }
}

/// Cách lọc và sắp xếp danh sách khách hàng ở màn hình cán bộ.
public enum CustomerFilter: String, CaseIterable, Sendable {
    case all, up, down
    public var title: String { ["Tất cả", "Tăng CASA", "Giảm CASA"][CustomerFilter.allCases.firstIndex(of: self)!] }
}

public enum CustomerSort: String, CaseIterable, Sendable {
    case movement, endDesc, endAsc
    public var title: String {
        switch self {
        case .movement: return "Biến động lớn nhất"
        case .endDesc: return "CASA CK: cao → thấp"
        case .endAsc: return "CASA CK: thấp → cao"
        }
    }
}

public enum CustomerQuery {
    public static func apply(_ customers: [CustomerSummary], search: String, filter: CustomerFilter,
                             sort: CustomerSort) -> [CustomerSummary] {
        let q = TextNorm.norm(search)
        let list = customers.filter { c in
            let passFilter: Bool
            switch filter {
            case .all: passFilter = true
            case .up: passFilter = c.diff > 0
            case .down: passFilter = c.diff < 0
            }
            return passFilter && (q.isEmpty || TextNorm.norm(c.name + c.cif).contains(q))
        }
        switch sort {
        case .endDesc: return list.stableSorted { $0.end > $1.end }
        case .endAsc: return list.stableSorted { $0.end < $1.end }
        case .movement:
            return list.stableSorted { (abs($0.diff).isNaN ? 0 : abs($0.diff)) > (abs($1.diff).isNaN ? 0 : abs($1.diff)) }
        }
    }
}
