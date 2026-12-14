import XCTest
import ZIPFoundation
@testable import CasaCore

/// Số liệu chuẩn sinh từ chính các hàm JavaScript của bản web (`Fixtures/golden.json`).
/// Mỗi test đối chiếu kết quả Swift với kết quả web để bảo đảm hai bản tính giống nhau.
enum Golden {
    static let url = Bundle.module.url(forResource: "golden", withExtension: "json", subdirectory: "Fixtures")!
    static let json: [String: Any] = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    static func fixture(_ name: String) -> Data {
        let parts = name.split(separator: ".")
        return try! Data(contentsOf: Bundle.module.url(forResource: String(parts[0]), withExtension: String(parts[1]), subdirectory: "Fixtures")!)
    }
    /// Số trong golden: "NaN" được ghi dạng chuỗi.
    static func num(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        return .nan
    }
    static func cell(_ v: Any) -> CellValue {
        if let s = v as? String { return s.isEmpty ? .text("") : .text(s) }
        return .number(num(v))
    }
}

func assertSame(_ a: Double, _ b: Double, accuracy: Double = 1e-9, _ msg: String = "", file: StaticString = #filePath, line: UInt = #line) {
    if a.isNaN || b.isNaN { XCTAssertTrue(a.isNaN && b.isNaN, "\(msg): \(a) vs \(b)", file: file, line: line); return }
    XCTAssertEqual(a, b, accuracy: accuracy * max(1, abs(b)), msg, file: file, line: line)
}

final class TextAndNumberTests: XCTestCase {
    func testParseNumMatchesWeb() {
        for case let pair as [Any] in Golden.json["parseNum"] as! [Any] {
            let input = pair[0] as! String
            assertSame(NumberParser.parse(input), Golden.num(pair[1]), "parseNum(\(input))")
        }
    }

    func testNormMatchesWeb() {
        for case let pair as [String] in Golden.json["norm"] as! [Any] {
            XCTAssertEqual(TextNorm.norm(pair[0]), pair[1])
        }
    }

    func testVietnameseNumberFormatMatchesWeb() {
        for case let row as [Any] in Golden.json["fm"] as! [Any] {
            let v = Golden.num(row[0])
            XCTAssertEqual(Fmt.money(v), row[1] as? String, "fm(\(v))")
            XCTAssertEqual(Fmt.signed(v), row[2] as? String, "fs(\(v))")
            XCTAssertEqual(Fmt.percent(v), row[3] as? String, "fp(\(v))")
        }
    }

    func testFormattingDetails() {
        XCTAssertEqual(Fmt.money(1234567.891), "1.234.567,89")
        XCTAssertEqual(Fmt.money(-1234.5), "-1.234,50")
        XCTAssertEqual(Fmt.money(.nan), "—")
        XCTAssertEqual(Fmt.int(1234567), "1.234.567")
        XCTAssertEqual(Fmt.shortName("Nguyễn Thị Chinh"), "Thị Chinh")
        XCTAssertEqual(Fmt.shortName("Hàn Vũ"), "Hàn Vũ")
        XCTAssertEqual(Fmt.round2(2.675), (2.675 * 100 + 0.5).rounded(.down) / 100)
        XCTAssertEqual(Fmt.round2(-2.345), -2.35, accuracy: 1e-12)  // JS: Math.round(-2.345*100)/100 = -2.35
        XCTAssertEqual(Fmt.round2(-0.125), -0.12, accuracy: 1e-12)  // JS: Math.round(-12.5) = -12 (nửa lên về phía +∞)
        XCTAssertEqual(TextNorm.jsString(421100000), "421100000")
        XCTAssertEqual(TextNorm.jsString(1.5), "1.5")
        XCTAssertEqual(TextNorm.glNorm(" 4211 00000 "), "421100000")
    }

    func testPeriodHelpers() {
        XCTAssertEqual(PeriodID.label("2026-11"), "Tháng 11/2026")
        XCTAssertEqual(PeriodID.short("2026-11"), "11/2026")
        XCTAssertTrue(PeriodID.isValid("2026-01"))
        XCTAssertFalse(PeriodID.isValid("2026-13"))
        XCTAssertFalse(PeriodID.isValid("26-1"))
        XCTAssertTrue(PeriodID.isValid("2028-02-29"))
        XCTAssertFalse(PeriodID.isValid("2026-02-31"), "ngày không có thật")
        XCTAssertFalse(PeriodID.isValid("2026-99-99"))
        let ps = ["2026-09", "2026-10", "2026-12"].map {
            Period(id: $0, unit: .dong, fileName: "", importedAt: "", isDemo: false, hasAvg: false, excluded: 0, rows: [])
        }
        XCTAssertEqual(PeriodID.previous(of: "2026-11", in: ps)?.id, Golden.json["prevOf"] as? String)
        XCTAssertNil(PeriodID.previous(of: "2026-09", in: ps))
    }

    func testDailySnapshotSelectionMatchesWeb() {
        let g = Golden.json["snapshots"] as! [String: Any]
        let ids = ["2026-10", "2026-11-28", "2026-11-05", "2026-12-02", "2026-12-11", "2026-12"].sorted()
        XCTAssertEqual(ids, g["order"] as? [String], "thứ tự mã giống localeCompare của web")
        let ps = ids.map { Period(id: $0, unit: .dong, fileName: "", importedAt: "", isDemo: false, hasAvg: false, excluded: 0, rows: []) }
        XCTAssertEqual(PeriodID.months(ps), g["months"] as? [String])
        for case let row as [Any] in g["latest"] as! [Any] {
            let m = row[0] as! String
            XCTAssertEqual(PeriodID.latest(inMonth: m, of: ps)?.id, row[1] as? String, "bản dùng cho \(m)")
            XCTAssertEqual(PeriodID.base(forMonth: m, of: ps)?.id, row[2] as? String, "mốc so sánh của \(m)")
        }
        for case let pair as [String] in g["dlabel"] as! [Any] { XCTAssertEqual(PeriodID.dayLabel(pair[0]), pair[1]) }
        for case let pair as [String] in g["plabel"] as! [Any] { XCTAssertEqual(PeriodID.label(pair[0]), pair[1]) }
        XCTAssertTrue(PeriodID.isValid("2026-12-11"))
        XCTAssertFalse(PeriodID.isValid("2026-12-32"))
        XCTAssertEqual(Clock.todayID(day("2026-12-05")), "2026-12-05")
        XCTAssertEqual(PeriodID.dataLabel("2026-12-05"), "số liệu ngày 05/12/2026")
    }

    func testDataDateColumn5MatchesWeb() {
        for case let pair as [Any] in Golden.json["parseDateCell"] as! [Any] {
            let v = pair[0]
            let cell: CellValue = v is NSNull ? .empty : (v is String ? ((v as! String).isEmpty ? .empty : .text(v as! String)) : .number(Golden.num(v)))
            XCTAssertEqual(DataDate.parse(cell), pair[1] as? String, "parseDateCell(\(v))")
        }
        for case let pair as [Any] in Golden.json["findDataDate"] as! [Any] {
            let rows: SheetRows = (pair[0] as! [[Any]]).map { $0.map(Golden.cell) }
            let got = DataDate.find(in: rows)
            if let e = pair[1] as? [String: Any] {
                XCTAssertEqual(got?.id, e["id"] as? String)
                XCTAssertEqual(got?.count, e["n"] as? Int)
                XCTAssertEqual(got?.cell, e["cell"] as? String)
                XCTAssertEqual(got?.others, e["others"] as? [String])
            } else {
                XCTAssertNil(got)
            }
        }
    }

    func testReportDateMatchesWeb() {
        for case let pair as [Any] in Golden.json["findReportDate"] as! [Any] {
            let sheets = (pair[0] as! [[String: Any]]).map { sh in
                Sheet(name: sh["name"] as! String, rows: (sh["aoa"] as! [[Any]]).map { $0.map(Golden.cell) })
            }
            let got = ReportDate.find(in: sheets, headerRow: pair[1] as! Int)
            if let e = pair[2] as? [String: Any] {
                XCTAssertEqual(got?.id, e["id"] as? String, "\(pair[0])")
                XCTAssertEqual(got?.cell, e["cell"] as? String)
                XCTAssertEqual(got?.text, e["text"] as? String)
                XCTAssertEqual(got?.others, e["others"] as? [String])
            } else {
                XCTAssertNil(got, "\(pair[0])")
            }
        }
        XCTAssertEqual(ReportDate.columnName(0), "A")
        XCTAssertEqual(ReportDate.columnName(27), "AB")
    }

    func testDataDateFromRealXLSXFile() throws {
        // File Excel thật có ô ngày (định dạng ngày của Excel) ở cột E.
        let rows = try SpreadsheetReader.read(data: Golden.fixture("date_col5.xlsx"), fileName: "date_col5.xlsx").sheets[0].rows
        let found = try XCTUnwrap(DataDate.find(in: rows))
        XCTAssertEqual(found.id, "2026-11-30")
        XCTAssertEqual(found.count, 3)
        XCTAssertEqual(found.cell, "E2")
    }

    func testDataDateFromRealExcelDateCell() throws {
        // Ô ngày thật của Excel (openpyxl ghi datetime) đọc ra số ngày → 30/11/2026.
        let rows: SheetRows = [[.text("A"), .text("B"), .text("C"), .text("D"), .text("Ngày dữ liệu")],
                               [.text("x"), .text("x"), .text("x"), .text("x"), .number(46356)]]
        XCTAssertEqual(DataDate.find(in: rows)?.id, "2026-11-30")
    }

    func testStableSortKeepsOriginalOrderOnTies() {
        let a = [(1, "a"), (2, "b"), (1, "c"), (2, "d")]
        XCTAssertEqual(a.stableSorted { $0.0 > $1.0 }.map(\.1), ["b", "d", "a", "c"])
    }
}

final class ImportTests: XCTestCase {
    func testGuessColumnsMatchesWeb() {
        for case let pair as [Any] in Golden.json["guessMap"] as! [Any] {
            let header = (pair[0] as! [String]).map { CellValue.text($0) }
            let expected = pair[1] as! [String: Int]
            let got = ColumnMapper.guess(header: header)
            for (k, v) in expected {
                XCTAssertEqual(got[FieldKey(rawValue: k)!], v, "cột \(k) cho \(header.map(\.string))")
            }
        }
    }

    func testRealBankHeadersAreRecognised() {
        let header = ["AC1_SEGMT", "ac1_segmt_desc", "CIF", "TK KH có liên quan", "GL", "Loại tiền", "Số tiền quy đổi", "Số tiền nguyên tệ"].map { CellValue.text($0) }
        let m = ColumnMapper.guess(header: header)
        XCTAssertEqual(m[.mis], 0)
        XCTAssertEqual(m[.staff], 1)
        XCTAssertEqual(m[.cif], 2)
        XCTAssertEqual(m[.acct], 3)
        XCTAssertEqual(m[.gl], 4)
        XCTAssertEqual(m[.end], 7, "CASA cuối kỳ phải lấy cột Số tiền nguyên tệ, không lấy Số tiền quy đổi")
        XCTAssertTrue(ColumnMapper.missingRequired(m).isEmpty)
    }

    private var goldenRows: SheetRows {
        let v = Golden.json["validate"] as! [String: Any]
        let aoa = v["aoa"] as! [[Any]]
        let width = aoa.map(\.count).max()!
        return aoa.map { r in r.map(Golden.cell) + Array(repeating: CellValue.text(""), count: width - r.count) }
    }

    private func checkAgainstGolden(_ rows: SheetRows, file: StaticString = #filePath, line: UInt = #line) {
        let v = Golden.json["validate"] as! [String: Any]
        let hi = ColumnMapper.findHeader(rows)
        XCTAssertEqual(hi, Golden.json["findHeader"] as? Int, file: file, line: line)
        let map = ColumnMapper.guess(header: rows[hi])
        let res = Validator.validate(rows: rows, headerIndex: hi, map: map, employees: DefaultEmployees.all)
        let s = v["stats"] as! [String: Int]
        XCTAssertEqual(res.stats.total, s["total"], file: file, line: line)
        XCTAssertEqual(res.stats.ok, s["ok"], file: file, line: line)
        XCTAssertEqual(res.stats.warn, s["warn"], file: file, line: line)
        XCTAssertEqual(res.stats.err, s["err"], file: file, line: line)
        XCTAssertEqual(res.stats.dup, s["dup"], file: file, line: line)
        XCTAssertEqual(res.stats.skip, s["skip"], file: file, line: line)
        XCTAssertEqual(res.stats.blank, s["blank"], file: file, line: line)
        let st = v["status"] as! [[String: Any]]
        XCTAssertEqual(res.status.count, st.count, file: file, line: line)
        for (a, b) in zip(res.status, st) {
            XCTAssertEqual(a.line, b["line"] as? Int, file: file, line: line)
            XCTAssertEqual(a.status.rawValue, b["st"] as? String, "dòng \(a.line)", file: file, line: line)
            XCTAssertEqual(a.notes, b["note"] as? [String], "dòng \(a.line)", file: file, line: line)
            if let mis = b["mis"] as? String { XCTAssertEqual(a.mis, mis, "dòng \(a.line)", file: file, line: line) }
        }
        let rows = v["rows"] as! [[String: Any]]
        XCTAssertEqual(res.rows.count, rows.count, file: file, line: line)
        for (a, b) in zip(res.rows, rows) {
            XCTAssertEqual(a.mis, b["mis"] as? String, file: file, line: line)
            XCTAssertEqual(a.cif, b["cif"] as? String, file: file, line: line)
            XCTAssertEqual(a.acct, b["acct"] as? String, file: file, line: line)
            XCTAssertEqual(a.gl, b["gl"] as? String, file: file, line: line)
            assertSame(a.end, Golden.num(b["end"]), "end", file: file, line: line)
        }
    }

    func testValidateMatchesWeb() {
        checkAgainstGolden(goldenRows)
    }

    func testValidateFromXLSXFileMatchesWeb() throws {
        let wb = try SpreadsheetReader.read(data: Golden.fixture("validate.xlsx"), fileName: "validate.xlsx")
        XCTAssertEqual(wb.sheets.map(\.name), ["CASA", "Ghi chú"])
        checkAgainstGolden(wb.sheets[0].rows)
    }

    func testValidateFromCSVFileMatchesWeb() throws {
        let wb = try SpreadsheetReader.read(data: Golden.fixture("validate.csv"), fileName: "bao-cao.csv")
        checkAgainstGolden(wb.sheets[0].rows)
    }

    func testDuplicateAccountIsNotCountedTwice() {
        let rows: SheetRows = [
            ["AC1_SEGMT", "CIF", "TK KH có liên quan", "GL", "Số tiền nguyên tệ"].map { .text($0) },
            [.text("D19961009"), .text("C1"), .text("A1"), .number(421100000), .number(100)],
            [.text("D19961009"), .text("C1"), .text("A1"), .number(421100000), .number(100)],
            [.text("D19961009"), .text("C1"), .text("A2"), .number(421100000), .number(50)],
        ]
        let res = Validator.validate(rows: rows, headerIndex: 0, map: ColumnMapper.guess(header: rows[0]), employees: DefaultEmployees.all)
        XCTAssertEqual(res.rows.count, 2)
        XCTAssertEqual(res.stats.dup, 1)
        XCTAssertEqual(res.rows.reduce(0) { $0 + $1.end }, 150)
    }

    func testUnsupportedFileTypes() {
        XCTAssertThrowsError(try SpreadsheetReader.read(data: Data([1, 2, 3]), fileName: "cu.xls")) { e in
            XCTAssertEqual(e as? CasaError, .unsupportedFile("xls"))
        }
        XCTAssertThrowsError(try SpreadsheetReader.read(data: Data("abc".utf8), fileName: "hong.xlsx"))
    }

    func testCSVQuotesAndDelimiters() throws {
        let csv = "a,b,c\r\n\"x, y\",\"he said \"\"hi\"\"\",3\n\n"
        let rows = try CSVReader.parse(Data(csv.utf8))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1][0], .text("x, y"))
        XCTAssertEqual(rows[1][1], .text("he said \"hi\""))
        XCTAssertEqual(rows[1][2], .text("3"))
        let tabs = try CSVReader.parse(Data("a\tb\n1\t2".utf8))
        XCTAssertEqual(tabs[1], [.text("1"), .text("2")])
    }
}

final class CalculatorTests: XCTestCase {
    func testDemoDataIdenticalToWeb() {
        let demo = DemoData.periods(employees: DefaultEmployees.all, importedAt: "x")
        let g = Golden.json["demo"] as! [[String: Any]]
        XCTAssertEqual(demo.count, g.count)
        for (p, e) in zip(demo, g) {
            XCTAssertEqual(p.id, e["id"] as? String)
            XCTAssertEqual(p.rows.count, e["n"] as? Int)
            let first = e["first"] as! [String: Any], last = e["last"] as! [String: Any]
            XCTAssertEqual(p.rows.first?.cif, first["cif"] as? String)
            assertSame(p.rows.first!.end, Golden.num(first["end"]))
            assertSame(p.rows.first!.avg!, Golden.num(first["avg"]))
            XCTAssertEqual(p.rows.last?.cif, last["cif"] as? String)
            assertSame(p.rows.last!.end, Golden.num(last["end"]))
            assertSame(p.rows.reduce(0) { $0 + $1.end }, Golden.num(e["sumEnd"]))
            assertSame(p.rows.reduce(0) { $0 + ($1.avg ?? 0) }, Golden.num(e["sumAvg"]))
        }
    }

    func testComputeDemoMatchesWeb() {
        let demo = DemoData.periods(employees: DefaultEmployees.all, importedAt: "x")
        let r = Calculator.compute(demo[1], previous: demo[0])
        let g = Golden.json["computeDemo"] as! [String: Any]
        let tot = g["tot"] as! [String: Any]
        XCTAssertEqual(r.totals.customerCount, tot["n"] as? Int)
        assertSame(r.totals.base, Golden.num(tot["avg"]))
        assertSame(r.totals.end, Golden.num(tot["end"]))
        assertSame(r.totals.diff, Golden.num(tot["diff"]))
        assertSame(r.totals.growth, Golden.num(tot["g"]))
        XCTAssertEqual(r.baseLabel, g["bl"] as? String)
        let staff = g["staff"] as! [[String: Any]]
        XCTAssertEqual(r.staff.map(\.mis), staff.map { $0["mis"] as! String })
        for (a, b) in zip(r.staff, staff) {
            XCTAssertEqual(a.customerCount, b["n"] as? Int)
            XCTAssertEqual(a.increased, b["inc"] as? Int)
            XCTAssertEqual(a.decreased, b["dec"] as? Int)
            assertSame(a.end, Golden.num(b["end"]))
            assertSame(a.diff, Golden.num(b["diff"]))
        }
        let top = g["top"] as! [[Any]]
        let mine = Calculator.topMovers(r.customers)
        XCTAssertEqual(mine.map(\.cif), top.map { $0[0] as! String })
        for (a, b) in zip(mine, top) { assertSame(a.diff, Golden.num(b[1])) }
    }

    private var noAvgPeriods: (Period, Period) {
        let p1 = Period(id: "2026-11", unit: .dong, fileName: "", importedAt: "", isDemo: false, hasAvg: false, excluded: 0, rows: [
            CasaRow(mis: "A", cif: "X", end: 2e9), CasaRow(mis: "A", cif: "Y", end: 5e8), CasaRow(mis: "B", cif: "Z", end: 9e8),
        ])
        let p2 = Period(id: "2026-12", unit: .dong, fileName: "", importedAt: "", isDemo: false, hasAvg: false, excluded: 0, rows: [
            CasaRow(mis: "A", cif: "X", end: 2.6e9), CasaRow(mis: "A", cif: "X", end: 1e8), CasaRow(mis: "B", cif: "W", end: 4e8),
        ])
        return (p1, p2)
    }

    func testMovementAgainstPreviousPeriodMatchesWeb() {
        let (p1, p2) = noAvgPeriods
        let r = Calculator.compute(p2, previous: p1)
        let g = Golden.json["computeNoAvg"] as! [String: Any]
        let tot = g["tot"] as! [String: Any]
        XCTAssertEqual(r.totals.customerCount, tot["n"] as? Int)
        assertSame(r.totals.base, Golden.num(tot["avg"]))
        assertSame(r.totals.end, Golden.num(tot["end"]))
        assertSame(r.totals.growth, Golden.num(tot["g"]))
        XCTAssertEqual(r.baseLabel, g["bl"] as? String)
        XCTAssertEqual(r.baseShort, g["bs"] as? String)
        let cs = g["customers"] as! [[String: Any]]
        XCTAssertEqual(r.customers.map(\.cif), cs.map { $0["cif"] as! String })
        for (a, b) in zip(r.customers, cs) {
            assertSame(a.base, Golden.num(b["avg"]))
            assertSame(a.end, Golden.num(b["end"]))
            XCTAssertEqual(a.lost, b["lost"] as? Bool)
        }
        // Khách hàng mới (W) tính là tăng, khách hàng không còn (Y, Z) tính là giảm.
        XCTAssertEqual(r.customers.first { $0.cif == "W" }?.diff, 400)
        XCTAssertEqual(r.customers.first { $0.cif == "Y" }?.diff, -500)
    }

    func testFirstPeriodHasNoBase() {
        let (p1, _) = noAvgPeriods
        let r = Calculator.compute(p1)
        let g = Golden.json["computeFirst"] as! [String: Any]
        XCTAssertEqual(r.noBase, g["noBase"] as? Bool)
        XCTAssertTrue(r.totals.diff.isNaN)
        XCTAssertTrue(Calculator.topMovers(r.customers).isEmpty, "chưa có kỳ trước thì không xếp hạng biến động")
        XCTAssertEqual(Fmt.signed(r.totals.diff), "—")
    }

    func testStaffScopeOnlySeesOwnCustomers() {
        let (p1, p2) = noAvgPeriods
        let r = Calculator.compute(p2, mis: "A", previous: p1)
        let g = (Golden.json["computeScoped"] as! [String: Any])["tot"] as! [String: Any]
        assertSame(r.totals.end, Golden.num(g["end"]))
        assertSame(r.totals.base, Golden.num(g["avg"]))
        XCTAssertTrue(r.customers.allSatisfy { $0.mis == "A" })
    }

    func testTopListsAndQuery() {
        let demo = DemoData.periods(employees: DefaultEmployees.all, importedAt: "x")
        let r = Calculator.compute(demo[1], previous: demo[0])
        let ups = Calculator.topIncreases(r.customers)
        XCTAssertEqual(ups.count, 10)
        XCTAssertTrue(ups.allSatisfy { $0.diff > 0 })
        XCTAssertEqual(ups.map(\.diff), ups.map(\.diff).sorted(by: >))
        let downs = Calculator.topDecreases(r.customers)
        XCTAssertTrue(downs.allSatisfy { $0.diff < 0 })
        let bal = Calculator.topBalances(r.customers)
        XCTAssertEqual(bal.map(\.end), bal.map(\.end).sorted(by: >))
        XCTAssertEqual(bal.first?.end, r.customers.map(\.end).max())
        let rank = Calculator.ranking(r.staff)
        XCTAssertEqual(rank.map(\.end), rank.map(\.end).sorted(by: >))

        let asc = CustomerQuery.apply(r.customers, search: "", filter: .all, sort: .endAsc)
        XCTAssertEqual(asc.map(\.end), asc.map(\.end).sorted())
        let onlyUp = CustomerQuery.apply(r.customers, search: "", filter: .up, sort: .movement)
        XCTAssertTrue(onlyUp.allSatisfy { $0.diff > 0 })
        let found = CustomerQuery.apply(r.customers, search: "kh demo 0001", filter: .all, sort: .movement)
        XCTAssertEqual(found.map(\.cif), ["DEMO00001"].filter { cif in r.customers.contains { $0.cif == cif } })
    }
}

final class ExcelTests: XCTestCase {
    func testWriterRoundTrip() throws {
        let sheet = XLSXSheet(name: "Báo cáo: tháng/11", rows: [
            [.text("Tên <khách> & \"nhóm\""), .number(1234.5, money: true), .number(7, money: false)],
            [],
            [.empty, .text("Dòng 3")],
        ], columnWidths: [20, 12], boldRows: [0])
        let data = try XLSXWriter.write([sheet, XLSXSheet(name: "Báo cáo: tháng/11", rows: [[.text("trùng tên")]])])
        let wb = try XLSXReader.read(data)
        XCTAssertEqual(wb.sheets.map(\.name), ["Báo cáo tháng11", "Báo cáo tháng11 2"])
        XCTAssertEqual(wb.sheets[0].rows[0], [.text("Tên <khách> & \"nhóm\""), .number(1234.5), .number(7)])
        XCTAssertEqual(wb.sheets[0].rows[2][1], .text("Dòng 3"))
        XCTAssertEqual(XLSXWriter.columnName(0), "A")
        XCTAssertEqual(XLSXWriter.columnName(27), "AB")
        XCTAssertEqual(XLSXReader.columnIndex("AB12"), 27)
    }

    func testExportedWorkbookHasFourSheetsAndSalesSheetFormat() throws {
        let demo = DemoData.periods(employees: DefaultEmployees.all, importedAt: "x")
        let r = Calculator.compute(demo[1], previous: demo[0])
        let name: (String) -> String = { mis in DefaultEmployees.all.first { $0.mis == mis }?.name ?? mis }
        let sheets = ExcelReport.build(report: r, scope: .branch, sourceFile: "x", name: name)
        XCTAssertEqual(sheets.map(\.name), ["Tổng hợp", "Cán bộ bán hàng", "Top 10 biến động", "Khách hàng"])
        let sales = sheets[1]
        XCTAssertEqual(sales.rows[5], ["MISCODE", "Cán bộ bán hàng", "CASA CK (triệu đồng)", "Top 10 KH có số dư lớn nhất (tỷ đồng)"].map { XLSXCell.text($0) })
        XCTAssertEqual(sales.rows.count - 6, r.staff.count, "mỗi cán bộ đúng một dòng")
        let firstStaff = Calculator.ranking(r.staff)[0]
        guard case .text(let topText) = sales.rows[6][3] else { return XCTFail("cột top 10 phải là chữ") }
        let top = Calculator.topBalances(r.customers.filter { $0.mis == firstStaff.mis })
        XCTAssertEqual(topText.components(separatedBy: "; ").count, top.count)
        XCTAssertTrue(topText.hasPrefix("\(top[0].name) (\(Fmt.money(top[0].end / 1000)))"))
        XCTAssertTrue(sheets[0].rows[0].first == .text("CASA Manager — DỮ LIỆU DEMO, KHÔNG DÙNG LÀM SỐ LIỆU THẬT"))
        // Ghi ra file và đọc lại được.
        let data = try XLSXWriter.write(sheets)
        XCTAssertEqual(try XLSXReader.read(data).sheets.count, 4)
        // Bản ghi ra để kiểm tra bằng công cụ ngoài (openpyxl/Excel).
        try? data.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("casa-export-check.xlsx"))
        XCTAssertEqual(ExcelReport.fileName(periodID: "2026-11", scope: .branch, isDemo: true, ext: "xlsx"), "CASA_ChiNhanh_2026-11_DEMO.xlsx")
    }

    func testSampleWorkbookImportsLikeWeb() throws {
        let data = try DemoData.sampleWorkbook(employees: DefaultEmployees.all)
        let rows = try SpreadsheetReader.read(data: data, fileName: "mau.xlsx").sheets[0].rows
        let hi = ColumnMapper.findHeader(rows)
        let res = Validator.validate(rows: rows, headerIndex: hi, map: ColumnMapper.guess(header: rows[hi]), employees: DefaultEmployees.all)
        XCTAssertEqual(res.stats.skip, 10, "mỗi cán bộ có 1 dòng GL 421200000")
        XCTAssertEqual(res.stats.dup, 1)
        XCTAssertEqual(res.stats.err, 1)
        XCTAssertEqual(res.rows.count, 50)
        XCTAssertEqual(hi, 2, "tiêu đề nằm sau dòng tên báo cáo và câu Đến ngày")
        XCTAssertEqual(DataDate.find(in: rows)?.id, "2026-11-30", "file mẫu có ngày dữ liệu ở cột 5")
        let rd = ReportDate.find(in: [Sheet(name: "DEMO CASA", rows: rows)])
        XCTAssertEqual(rd?.id, "2026-11-30")
        XCTAssertEqual(rd?.cell, "A2")
    }
}

final class BackupTests: XCTestCase {
    func testReadsWebBackupFormat() throws {
        let web = """
        {"app":"tpbank-casa-manager","v":1,"employees":[{"mis":"D19961009","name":"Nguyễn Thị Chinh"}],
         "periods":[{"id":"2026-10","isDemo":true,"unit":"trieu","fileName":"x","importedAt":"y","excluded":0,
           "rows":[{"mis":"D19961009","cif":"DEMO1","cname":"KH","acct":"T","type":"KKH","avg":1.5,"end":2}]},
          {"id":"2026-11","unit":"dong","fileName":"f.xlsx","importedAt":"z","isDemo":false,"hasAvg":false,"excluded":3,
           "rows":[{"mis":"D19961009","cif":"C","cname":"","acct":"","type":"","gl":"421100000","avg":null,"end":5}]}],
         "audit":[{"t":"1","role":"ADMIN","action":"Nhập"}]}
        """
        let f = try BackupFile.decode(Data(web.utf8))
        XCTAssertEqual(f.periods.count, 2)
        XCTAssertTrue(f.periods[0].hasAvg, "bản web cũ không có hasAvg nghĩa là có CASA bình quân")
        XCTAssertFalse(f.periods[1].hasAvg)
        XCTAssertNil(f.periods[1].rows[0].avg)
        XCTAssertEqual(f.periods[0].rows[0].gl, "")
        // Ghi lại rồi đọc lại không mất gì.
        let again = try BackupFile.decode(try f.encoded())
        XCTAssertEqual(again.periods, f.periods)
        XCTAssertThrowsError(try BackupFile.decode(Data("{\"app\":\"khac\"}".utf8)))
    }
}

final class FileReadingTests: XCTestCase {
    func testResolvePartPaths() {
        XCTAssertEqual(XLSXReader.resolvePart("worksheets/sheet1.xml"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(XLSXReader.resolvePart("./worksheets/sheet1.xml"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(XLSXReader.resolvePart("/xl/worksheets/sheet1.xml"), "xl/worksheets/sheet1.xml")
        XCTAssertEqual(XLSXReader.resolvePart("../xl/worksheets/sheet1.xml"), "xl/worksheets/sheet1.xml")
    }

    func testCSVUTF16AndLegacyEncoding() throws {
        let text = "CIF;Số tiền\nC1;1.000\n"
        var u16 = Data([0xFF, 0xFE]); u16.append(text.data(using: .utf16LittleEndian)!)
        let a = try CSVReader.parse(u16)
        XCTAssertEqual(a[0], [.text("CIF"), .text("Số tiền")])
        let latin = "CIF;Montant\nC1;café\n".data(using: .windowsCP1252)!
        XCTAssertEqual(try CSVReader.parse(latin)[1][1], .text("café"))
    }

    /// Một ô lạc ở cột XFD không được kéo mọi dòng ra 16.384 cột (trước đây: hết bộ nhớ → app bị đóng).
    func testStrayFarCellDoesNotExpandRows() throws {
        let wb = try SpreadsheetReader.read(data: Golden.fixture("stray_far_cell.xlsx"), fileName: "x.xlsx")
        let rows = wb.sheets[0].rows
        XCTAssertEqual(rows.count, 203)
        XCTAssertEqual(rows[1].count, 8, "dòng tiêu đề chỉ dài tới ô cuối có dữ liệu")
        XCTAssertEqual(rows.dropLast().map(\.count).max(), 8)
        XCTAssertEqual(rows.last?.count, 16_384)
        let hi = ColumnMapper.findHeader(rows)
        let r = Validator.validate(rows: rows, headerIndex: hi, map: ColumnMapper.guess(header: rows[hi]), employees: DefaultEmployees.all)
        XCTAssertEqual(r.rows.count, 200)
        XCTAssertEqual(ReportDate.find(in: wb.sheets, headerRow: hi)?.id, "2026-11-30")
    }

    func testDate1904RealFile() throws {
        let wb = try SpreadsheetReader.read(data: Golden.fixture("date1904.xlsx"), fileName: "date1904.xlsx")
        XCTAssertTrue(wb.date1904)
        XCTAssertEqual(ReportDate.find(in: wb.sheets, headerRow: 2, date1904: wb.date1904)?.id, "2026-11-27")
        XCTAssertEqual(DataDate.find(in: wb.sheets[0].rows, date1904: wb.date1904)?.id, "2026-11-27")
        XCTAssertNotEqual(DataDate.find(in: wb.sheets[0].rows)?.id, "2026-11-27", "bỏ qua hệ 1904 sẽ lệch 4 năm")
    }

    func testDate1904() {
        let golden = Golden.json["date1904"] as! [[Any]]
        for g in golden {
            let cell: CellValue = (g[0] as? String).map { .text($0) } ?? .number((g[0] as! NSNumber).doubleValue)
            XCTAssertEqual(DataDate.parse(cell, date1904: g[1] as! Bool), g[2] as? String)
        }
    }
}

/// Bộ đọc trang tính theo đoạn phải cho kết quả GIỐNG HỆT bộ đọc XMLParser cũ.
final class SheetStreamReaderTests: XCTestCase {
    private func legacy(_ xml: String, _ shared: [String] = []) -> SheetRows {
        XMLSheet.parse(Data(xml.utf8), shared: shared)
    }
    /// Đọc theo đoạn rất nhỏ (cắt ngang thẻ, thuộc tính, thực thể, ký tự UTF-8 nhiều byte).
    private func streamed(_ xml: String, _ shared: [String] = [], chunk: Int) -> SheetRows {
        let r = SheetStreamReader(shared: shared)
        let d = Data(xml.utf8)
        var i = 0
        while i < d.count { r.feed(d.subdata(in: i..<min(i + chunk, d.count))); i += chunk }
        return r.out
    }

    func testMatchesLegacyOnTrickyXML() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <!-- chú thích có <c r="Z9"><v>9</v></c> bên trong -->
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:x="urn:x">
        <sheetData>
        <row r="1" spans="1:3"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t xml:space="preserve"> Đến ngày 30/11/2026 </t></is></c></row>
        <row r="3"><c r="B3" s="2"><v>1.5E3</v></c><c t="str"><v>A &amp; B &lt;x&gt; &#272;&#xE0; &quot;q&quot; &apos;</v></c><c r="E3" t="b"><v>1</v></c><c r="F3"/><c r="G3" t="e"><v>#N/A</v></c></row>
        <x:row r="4"><x:c r="A4" t="inlineStr"><x:is><x:r><x:t>Nguyễn </x:t></x:r><x:r><x:rPr/><x:t>Thị Chinh</x:t></x:r></x:is></x:c><x:c r="AA4"><x:v>  42  </x:v></x:c></x:row>
        <row><c t="s"><v>1</v></c><c><f>SUM(A1:A2)</f><v>7</v></c><c t="s"><v>99</v></c></row>
        <row r="9"><c r='B9' t='inlineStr'><is><t>dấu > trong chữ</t></is></c><c r="C9"><v>abc</v></c></row>
        </sheetData></worksheet>
        """
        let shared = ["CASA", "Hàn Đức Vũ"]
        let a = legacy(xml, shared)
        XCTAssertFalse(a.isEmpty)
        for chunk in [1, 2, 3, 7, 64, 100_000] {
            XCTAssertEqual(streamed(xml, shared, chunk: chunk), a, "đoạn \(chunk) byte")
        }
        XCTAssertEqual(a[0][2], .text(" Đến ngày 30/11/2026 "))
        XCTAssertEqual(a[2][2], .text("A & B <x> Đà \"q\" '"))
        XCTAssertEqual(a[3][0], .text("Nguyễn Thị Chinh"))
        XCTAssertEqual(a[3][26], .number(42))
    }

    func testMatchesLegacyOnFixtureFiles() throws {
        for name in ["validate.xlsx", "date_col5.xlsx", "date1904.xlsx", "stray_far_cell.xlsx"] {
            let data = try Golden.fixture(name)
            let archive = try Archive(data: data, accessMode: .read)
            let sharedData = archive["xl/sharedStrings.xml"].map { e -> Data in var d = Data(); _ = try? archive.extract(e) { d.append($0) }; return d }
            let shared = sharedData.map(XMLSharedStrings.parse) ?? []
            XCTAssertEqual(sharedData.map(SharedStringsStreamReader.parse) ?? [], shared, "\(name) sharedStrings")
            for e in archive where e.path.hasPrefix("xl/worksheets/") && e.path.hasSuffix(".xml") {
                var whole = Data(); _ = try archive.extract(e) { whole.append($0) }
                let old = XMLSheet.parse(whole, shared: shared)
                XCTAssertEqual(try XLSXReader.streamSheet(archive, e, shared: shared), old, "\(name) \(e.path)")
            }
        }
    }

    func testSharedStringsStreamMatchesXMLParserAcrossChunks() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <!-- <si><t>bỏ qua</t></si> -->
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:x="urn:x">
          <si><t xml:space="preserve"> Đến ngày 11/12/2026 </t></si>
          <x:si><x:r><x:t>Công ty </x:t></x:r><x:r><x:rPr/><x:t>A &amp; B &lt;C&gt; &#272;&#xE0;</x:t></x:r><x:rPh><x:t>ruby</x:t></x:rPh></x:si>
          <si><t/></si>
          <si/>
          <si><t><![CDATA[giữ nguyên &amp; <tag>]]></t></si>
        </sst>
        """
        let data = Data(xml.utf8)
        // Kết quả đúng ghi sẵn: XMLParser của Apple trả nội dung CDATA qua foundCharacters, còn XMLParser
        // trên Linux bỏ qua CDATA – không dùng nó làm chuẩn cho mục CDATA.
        let expected = [" Đến ngày 11/12/2026 ", "Công ty A & B <C> Đà", "", "", "giữ nguyên &amp; <tag>"]
        XCTAssertEqual(Array(XMLSharedStrings.parse(data).prefix(4)), Array(expected.prefix(4)), "XMLParser khớp các mục không có CDATA")
        for chunk in [1, 2, 3, 7, 64, 100_000] {
            let r = SharedStringsStreamReader()
            var i = 0
            while i < data.count { r.feed(data.subdata(in: i..<min(i + chunk, data.count))); i += chunk }
            XCTAssertEqual(r.items, expected, "sharedStrings đoạn \(chunk) byte")
        }
    }

    func testSerialDateIntegerMathMatchesFoundationCalendar() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let base = cal.date(from: DateComponents(year: 1899, month: 12, day: 30))!
        for serial in stride(from: 20_000, through: 75_000, by: 1) {
            let d = cal.date(byAdding: .day, value: serial, to: base)!
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let expected: String? = (2000...2100).contains(c.year!) ? PeriodID.make(year: c.year!, month: c.month!, day: c.day!) : nil
            XCTAssertEqual(DataDate.parse(.number(Double(serial)), date1904: false), expected, "serial \(serial)")
        }
    }

    func testReportDateDetectsUppercaseAndNFDAndReadsFromURL() throws {
        let sheets = [
            Sheet(name: "S1", rows: [
                [.text("CÔNG TY TNHH HÙYNH & KHÔNG KỲ HẠN"), .text("ĐẾN NGÀY 11/12/2026")],
                [.text("Đe\u{0302}\u{0301}n nga\u{0300}y 12/12/2026")],
            ]),
        ]
        let found = ReportDate.find(in: sheets)
        XCTAssertEqual(found?.id, "2026-12-11")
        XCTAssertEqual(found?.others, ["2026-12-12"])

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("casa_url_test_\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Golden.fixture("validate.xlsx").write(to: tmp)
        let wb = try SpreadsheetReader.read(url: tmp)
        XCTAssertEqual(wb.sheets.count, 2)
        XCTAssertEqual(wb.sheets[0].rows.count, 13)
    }
}

final class CSVEdgeTests: XCTestCase {
    func testQuotesNewlinesAndLineEndings() throws {
        let csv = "CIF;Tên;Số tiền\r\nC1;\"Nguyễn \"\"A\"\"; chi nhánh\nHN\";1.000\rC2;B;2\nC3;;\n"
        let rows = try CSVReader.parse(Data(csv.utf8))
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[1][1], .text("Nguyễn \"A\"; chi nhánh\nHN"))
        XCTAssertEqual(rows[1][2], .text("1.000"))
        XCTAssertEqual(rows[2], [.text("C2"), .text("B"), .text("2")])
        XCTAssertEqual(rows[3], [.text("C3"), .empty, .empty])
    }
}
