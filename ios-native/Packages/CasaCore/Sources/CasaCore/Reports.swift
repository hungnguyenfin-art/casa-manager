import Foundation

/// Phạm vi báo cáo khi xuất.
public enum ReportScope: Hashable, Sendable {
    case branch
    case staff(String)

    public var mis: String? {
        if case .staff(let m) = self { return m }
        return nil
    }
}

/// Dựng nội dung file Excel xuất ra – bám đúng 4 sheet của bản web.
public enum ExcelReport {
    public static let appTitle = "CASA Manager"

    public static func fileName(periodID: String, scope: ReportScope, isDemo: Bool, ext: String, prefix: String = "CASA") -> String {
        let tag = (scope.mis ?? "ChiNhanh") + "_" + periodID + (isDemo ? "_DEMO" : "")
        return "\(prefix)_\(tag).\(ext)"
    }

    public static func scopeTitle(_ scope: ReportScope, name: (String) -> String) -> String {
        scope.mis.map(name) ?? "Toàn chi nhánh"
    }

    public static func build(report c: CasaReport, scope: ReportScope, sourceFile: String,
                             name: (String) -> String) -> [XLSXSheet] {
        let title = scopeTitle(scope, name: name)
        let head: [[XLSXCell]] = [
            [.text(appTitle + (c.isDemo ? " — DỮ LIỆU DEMO, KHÔNG DÙNG LÀM SỐ LIỆU THẬT" : ""))],
            [.text("Phạm vi"), .text(title)],
            [.text("Kỳ"), .text(PeriodID.label(c.periodID) + " — " + PeriodID.dataLabel(c.periodID))],
            [.text("Đơn vị"), .text("triệu đồng")],
            [],
        ]
        let r2 = { (v: Double) -> XLSXCell in .number(Fmt.round2(v), money: true) }
        let bold: Set<Int> = [0, head.count]

        let summary = XLSXSheet(name: "Tổng hợp", rows: head + [
            [.text("Chỉ tiêu"), .text("Giá trị")],
            [.text("Số khách hàng"), .number(Double(c.totals.customerCount), money: false)],
            [.text(c.baseLabel), r2(c.totals.base)],
            [.text("CASA cuối kỳ"), r2(c.totals.end)],
            [.text("Chênh lệch CK - " + c.baseShort), r2(c.totals.diff)],
            [.text("Tỷ lệ tăng trưởng (%)"), r2(c.totals.growth * 100)],
        ], columnWidths: [28, 24], boldRows: bold)

        // Sheet "Cán bộ bán hàng": mỗi cán bộ một dòng, top 10 KH số dư lớn nhất gộp 1 cột (tỷ đồng).
        let staffRows: [[XLSXCell]] = Calculator.ranking(c.staff).map { s in
            let top = Calculator.topBalances(c.customers.filter { $0.mis == s.mis })
            let text = top.map { "\($0.name.isEmpty ? $0.cif : $0.name) (\(Fmt.money($0.end / 1000)))" }.joined(separator: "; ")
            return [.text(s.mis), .text(name(s.mis)), r2(s.end), .text(text.isEmpty ? "(không có khách hàng)" : text)]
        }
        let staffSheet = XLSXSheet(name: "Cán bộ bán hàng", rows: head + [[
            .text("MISCODE"), .text("Cán bộ bán hàng"), .text("CASA CK (triệu đồng)"), .text("Top 10 KH có số dư lớn nhất (tỷ đồng)"),
        ]] + staffRows, columnWidths: [12, 24, 20, 120], boldRows: bold)

        let customerHeader: [XLSXCell] = ["CIF", "Khách hàng", "MISCODE", "Chuyên viên", c.baseLabel, "CASA CK", "Biến động", "Xu hướng"].map { .text($0) }
        func customerRow(_ x: CustomerSummary) -> [XLSXCell] {
            [.text(x.cif), .text(x.name), .text(x.mis), .text(name(x.mis)), r2(x.base), r2(x.end), r2(x.diff),
             .text(x.diff > 0 ? "Tăng" : x.diff < 0 ? "Giảm" : "Không đổi")]
        }
        let widths: [Double] = [14, 28, 12, 24, 18, 18, 18, 12]
        let top = XLSXSheet(name: "Top 10 biến động",
                            rows: head + [customerHeader] + Calculator.topMovers(c.customers).map(customerRow),
                            columnWidths: widths, boldRows: bold)
        let all = XLSXSheet(name: "Khách hàng",
                            rows: head + [customerHeader] + Calculator.topMovers(c.customers, limit: .max).map(customerRow),
                            columnWidths: widths, boldRows: bold)
        _ = sourceFile
        return [summary, staffSheet, top, all]
    }

    public static func data(report: CasaReport, scope: ReportScope, sourceFile: String,
                            name: (String) -> String) throws -> Data {
        try XLSXWriter.write(build(report: report, scope: scope, sourceFile: sourceFile, name: name))
    }
}

// MARK: - Dữ liệu DEMO (giả lập, không phải khách hàng thật)

/// Bộ sinh số ngẫu nhiên giống hệt bản web, để DEMO trên iOS và web ra cùng số liệu.
public struct DemoRandom {
    private var seed: UInt64
    public init(seed: UInt64) { self.seed = seed }
    public mutating func next() -> Double {
        seed = (seed &* 1664525 &+ 1013904223) % 4294967296
        return Double(seed) / 4294967296
    }
}

public enum DemoData {
    /// Hai kỳ DEMO 10/2026 và 11/2026 – trùng khớp với nút "Nạp dữ liệu DEMO" của bản web.
    public static func periods(employees: [Employee], importedAt: String = Clock.nowString()) -> [Period] {
        var r = DemoRandom(seed: 20261209)
        struct Base { let mis, cif, cname, acct: String; let lvl: Double }
        var base: [Base] = []
        var id = 1
        for (ei, e) in employees.enumerated() {
            let n = 18 + Int((r.next() * 16).rounded(.down))
            for _ in 0..<n {
                let r1 = r.next(), r2 = r.next()
                let lvl = (0.3 + r1 * r2 * 60) * (1 + Double(ei % 3) * 0.3)
                base.append(Base(mis: e.mis, cif: "DEMO" + pad(id, 5), cname: "KH DEMO " + pad(id, 4),
                                 acct: "DEMO-TK-\(id)", lvl: lvl))
                id += 1
            }
        }
        func make(_ pid: String, _ drift: Double) -> Period {
            let kept = base.filter { _ in r.next() > 0.06 }
            let rows = kept.map { b -> CasaRow in
                let a = b.lvl * (1 + drift * (r.next() - 0.45))
                let e = a * (1 + (r.next() - 0.47) * 0.9)
                return CasaRow(mis: b.mis, cif: b.cif, cname: b.cname, acct: b.acct, type: "KKH", gl: Validator.casaGL,
                               avg: jsRound(a * 100) / 100, end: jsRound(max(0, e) * 100) / 100)
            }
            return Period(id: pid, unit: .trieu, fileName: "Dữ liệu DEMO tự sinh", importedAt: importedAt,
                          isDemo: true, hasAvg: true, excluded: 0, rows: rows)
        }
        let oct = make("2026-10", 0.2)
        let nov = make("2026-11", 0.35)
        return [oct, nov]
    }

    /// File Excel mẫu DEMO để thử luồng nhập (có câu "Đến ngày", dòng CKH, dòng trùng, dòng lỗi) – giống bản web.
    public static func sampleWorkbook(employees: [Employee]) throws -> Data {
        var r = DemoRandom(seed: 7)
        var rows: [[XLSXCell]] = [[.text("BÁO CÁO SỐ DƯ CASA — DỮ LIỆU DEMO")], [.text("Đến ngày 30/11/2026")],
                                   ["AC1_SEGMT", "AC1_SEGMT_DESC", "CIF", "Tên khách hàng", "Ngày dữ liệu", "TK KH có liên quan", "GL", "Số tiền nguyên tệ"].map { .text($0) }]
        var n = 1
        for e in employees {
            for j in 0..<6 {
                let r1 = r.next(), r2 = r.next()
                let a = jsRound(5e6 + r1 * r2 * 3e9)
                rows.append([.text(e.mis), .text(e.name), .text("DEMO\(9000 + n)"), .text("KH DEMO MẪU \(n)"), .text("30/11/2026"),
                             .text("DEMO-\(n)"), .text(j == 5 ? "421200000" : Validator.casaGL), .number(a, money: false)])
                n += 1
            }
        }
        if rows.count > 4 { rows.append(rows[4]) }   // dòng trùng để thử (giống bản web)
        rows.append([.text("D00000000"), .text("Cán bộ không có trong danh mục"), .text("DEMO9999"), .text("KH DEMO LỖI"), .text("30/11/2026"),
                     .text("DEMO-X"), .text(Validator.casaGL), .text("abc")])
        return try XLSXWriter.write([XLSXSheet(name: "DEMO CASA", rows: rows, columnWidths: [12, 26, 12, 22, 14, 18, 12, 18], boldRows: [0, 2])])
    }

    /// `Math.round` của JavaScript: nửa lên về phía +∞.
    static func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }

    static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }
}
