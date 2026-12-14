import Foundation

// MARK: - Ô dữ liệu

/// Giá trị một ô đọc từ Excel/CSV.
public enum CellValue: Hashable, Sendable {
    case empty
    case text(String)
    case number(Double)

    /// Chuỗi giống `String(cell)` trong JavaScript.
    public var string: String {
        switch self {
        case .empty: return ""
        case .text(let s): return s
        case .number(let d): return TextNorm.jsString(d)
        }
    }

    public var isBlank: Bool {
        switch self {
        case .empty: return true
        case .number: return false
        case .text(let s):
            if s.isEmpty { return true }
            if let asciiBlank = s.utf8.withContiguousStorageIfAvailable({ buf -> Bool? in
                for b in buf {
                    if b >= 0x80 { return nil }
                    if b != 0x20 && (b < 0x09 || b > 0x0D) { return false }
                }
                return true
            }), let res = asciiBlank {
                return res
            }
            return TextNorm.trim(s).isEmpty
        }
    }
}

public typealias SheetRows = [[CellValue]]

// MARK: - Đọc số

public enum NumberParser {
    /// Đọc số tiền theo đúng quy tắc của bản web:
    /// "1.234.567" → 1234567, "1.234,5" → 1234.5, "(1.000)" → -1000, "abc" → NaN.
    public static func parse(_ cell: CellValue) -> Double {
        switch cell {
        case .number(let d): return d.isFinite ? d : .nan
        case .empty: return .nan
        case .text(let raw): return parse(raw)
        }
    }

    public static func parse(_ raw: String) -> Double {
        var s = TextNorm.trim(raw)
        s = String(s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
        // "VNĐ" phải bỏ trước "đ", nếu không sẽ còn sót "VN"
        for unit in ["vnđ", "vnd", "đ"] { s = s.replacingOccurrences(of: unit, with: "", options: .caseInsensitive) }
        if s.isEmpty || s == "-" { return .nan }
        var neg = false
        if s.count >= 2, s.hasPrefix("("), s.hasSuffix(")") {
            neg = true
            s = String(s.dropFirst().dropLast())
        }
        let lc = s.lastIndex(of: ",")
        let ld = s.lastIndex(of: ".")
        if let lc, let ld {
            let th: Character = lc > ld ? "." : ","
            let di = max(lc, ld)
            let ip = String(s[..<di])
            guard thousandGroups(ip, th) else { return .nan }
            s = ip.split(separator: th, omittingEmptySubsequences: false).joined() + "." + s[s.index(after: di)...]
        } else if lc != nil {
            let p = s.split(separator: ",", omittingEmptySubsequences: false)
            if p.count > 2 || p.last?.count == 3 {
                guard thousandGroups(s, ",") else { return .nan }
                s = p.joined()
            } else if let i = s.firstIndex(of: ",") {
                s.replaceSubrange(i...i, with: ".")
            }
        } else if ld != nil {
            let p = s.split(separator: ".", omittingEmptySubsequences: false)
            if p.count > 2 || p.last?.count == 3 {
                guard thousandGroups(s, ".") else { return .nan }
                s = p.joined()
            }
        }
        guard isPlainNumber(s), let n = Double(s) else { return .nan }
        return neg ? -n : n
    }

    /// Nhóm hàng nghìn hợp lệ: nhóm đầu 1–3 chữ số (có thể có dấu -), các nhóm sau đúng 3 chữ số.
    static func thousandGroups(_ x: String, _ sep: Character) -> Bool {
        let p = x.split(separator: sep, omittingEmptySubsequences: false)
        let head = p[0].hasPrefix("-") ? p[0].dropFirst() : p[0]
        return (1...3).contains(head.count) && p.dropFirst().allSatisfy { $0.count == 3 }
    }

    /// Tương đương regex `^-?\d*\.?\d+$`.
    static func isPlainNumber(_ s: String) -> Bool {
        var chars = Array(s.utf8)
        if chars.first == UInt8(ascii: "-") { chars.removeFirst() }
        guard !chars.isEmpty else { return false }
        let digit: (UInt8) -> Bool = { $0 >= 48 && $0 <= 57 }
        if let dot = chars.firstIndex(of: UInt8(ascii: ".")) {
            let before = chars[..<dot], after = chars[(dot + 1)...]
            return before.allSatisfy(digit) && !after.isEmpty && after.allSatisfy(digit)
        }
        return chars.allSatisfy(digit)
    }
}

// MARK: - Ghép cột

/// Các trường cần lấy từ file nguồn.
public enum FieldKey: String, CaseIterable, Sendable {
    case mis, staff, cif, cname, gl, acct, end
}

public struct FieldSpec: Sendable {
    public let key: FieldKey
    public let label: String
    public let required: Bool
    public let synonyms: [String]
}

public enum ColumnMapper {
    /// Thứ tự quan trọng: trường đứng trước được ưu tiên nhận cột.
    public static let fields: [FieldSpec] = [
        FieldSpec(key: .mis, label: "MISCODE cán bộ quản lý (AC1_SEGMT)", required: true,
                  synonyms: ["ac1segmt", "miscode", "mis", "macb", "macanbo", "manv", "mamis"]),
        FieldSpec(key: .staff, label: "Tên cán bộ quản lý (AC1_SEGMT_DESC)", required: false,
                  synonyms: ["ac1segmtdesc", "tencanboquanly", "canboquanly", "cbql", "tenchuyenvien", "chuyenvien",
                             "tencb", "tencanbo", "tennv", "tennhanvien", "nguoiquanly", "tenrm", "rm"]),
        FieldSpec(key: .cif, label: "Mã khách hàng (CIF)", required: true,
                  synonyms: ["cif", "makh", "makhachhang", "socif", "customerid", "cifno"]),
        FieldSpec(key: .cname, label: "Tên khách hàng", required: false,
                  synonyms: ["tenkh", "tenkhachhang", "khachhang", "customername"]),
        FieldSpec(key: .gl, label: "Trường GL (lọc 421100000)", required: true,
                  synonyms: ["gl", "magl", "tkgl", "taikhoangl", "matkgl", "truonggl", "glcode", "glaccount", "sogl", "glno"]),
        FieldSpec(key: .acct, label: "Số tài khoản (TK KH có liên quan)", required: false,
                  synonyms: ["tkkhcolienquan", "tkkhlienquan", "sotk", "sotaikhoan", "taikhoan", "accountno", "account", "stk"]),
        FieldSpec(key: .end, label: "CASA cuối kỳ (Số tiền nguyên tệ)", required: true,
                  synonyms: ["sotiennguyente", "nguyente", "casacuoiky", "casack", "soducuoiky", "sdck", "cuoiky", "endbalance", "ck"]),
    ]

    public static func spec(_ key: FieldKey) -> FieldSpec { fields.first { $0.key == key }! }

    /// Đoán cột cho từng trường: khớp tuyệt đối trước, rồi khớp một phần (từ khoá ≥ 4 ký tự).
    /// Trả về chỉ số cột, -1 nếu không tìm thấy.
    public static func guess(header: [CellValue]) -> [FieldKey: Int] {
        var map: [FieldKey: Int] = [:]
        var used = Set<Int>()
        let normed = header.map { TextNorm.norm($0.string) }
        for f in fields {
            var best = -1
            for (i, n) in normed.enumerated() where best < 0 && !used.contains(i) && !n.isEmpty {
                if f.synonyms.contains(n) { best = i }
            }
            if best < 0 {
                for (i, n) in normed.enumerated() where best < 0 && !used.contains(i) && !n.isEmpty {
                    if f.synonyms.contains(where: { $0.count >= 4 && n.contains($0) }) { best = i }
                }
            }
            map[f.key] = best
            if best >= 0 { used.insert(best) }
        }
        return map
    }

    /// Tìm dòng tiêu đề trong 15 dòng đầu: dòng khớp được nhiều trường nhất.
    public static func findHeader(_ rows: SheetRows) -> Int {
        var bestIndex = 0, bestScore = -1
        for i in 0..<min(15, rows.count) {
            let score = guess(header: rows[i]).values.filter { $0 >= 0 }.count
            if score > bestScore { bestScore = score; bestIndex = i }
        }
        return bestIndex
    }

    public static func missingRequired(_ map: [FieldKey: Int]) -> [FieldSpec] {
        fields.filter { $0.required && (map[$0.key] ?? -1) < 0 }
    }

    /// Có hai trường cùng ghép vào một cột.
    public static func hasDuplicateColumns(_ map: [FieldKey: Int]) -> Bool {
        let cols = map.values.filter { $0 >= 0 }
        return Set(cols).count != cols.count
    }
}

// MARK: - Kiểm tra dữ liệu

public enum RowStatus: String, CaseIterable, Sendable {
    case ok, warn, err, dup, skip

    public var title: String {
        switch self {
        case .ok: return "Hợp lệ"
        case .warn: return "Cảnh báo"
        case .err: return "Lỗi"
        case .dup: return "Trùng"
        case .skip: return "Bỏ qua"
        }
    }
}

/// Trạng thái từng dòng để xem trước.
public struct RowReport: Identifiable, Hashable, Sendable {
    public var id: Int { line }
    public let line: Int
    public var status: RowStatus
    public var mis: String
    public var rawMis: String
    public let staff: String
    public let cif: String
    public let cname: String
    public let gl: String
    public let end: Double
    public var notes: [String]
}

public struct ImportStats: Equatable, Sendable {
    public var total = 0, ok = 0, warn = 0, err = 0, dup = 0, skip = 0, blank = 0
    public var valid: Int { ok + warn }
}

public struct ValidationResult: Sendable {
    public let rows: [CasaRow]
    public let status: [RowReport]
    public let stats: ImportStats
}

public enum Validator {
    /// Tài khoản thanh toán CASA.
    public static let casaGL = "421100000"

    /// Kiểm tra từng dòng sau dòng tiêu đề – đối chiếu 1:1 với hàm `validate` của bản web.
    public static func validate(rows sheet: SheetRows, headerIndex hi: Int, map: [FieldKey: Int],
                                employees: [Employee]) -> ValidationResult {
        var empMap: [String: String] = [:]
        var empNorm: [String: String] = [:]
        var nameIdx: [String: String] = [:]
        for e in employees {
            empMap[e.mis] = e.name
            let nk = TextNorm.norm(e.name)
            empNorm[e.mis] = nk
            nameIdx[nk] = nameIdx[nk] == nil ? e.mis : "__dup"
        }
        var staffNormCache: [String: String] = [:]
        func staffNorm(_ s: String) -> String {
            if let c = staffNormCache[s] { return c }
            let n = TextNorm.norm(s)
            if staffNormCache.count < 5_000 { staffNormCache[s] = n }
            return n
        }

        let estimated = max(sheet.count - hi - 1, 0)
        var rows: [CasaRow] = []
        rows.reserveCapacity(estimated)
        var status: [RowReport] = []
        status.reserveCapacity(estimated)
        var seen = Set<String>()
        var owner: [String: String] = [:]
        var okCount = 0, warnCount = 0, errCount = 0, dupCount = 0, nonKKH = 0, blank = 0
        let misCol = map[.mis] ?? -1
        let staffCol = map[.staff] ?? -1
        let cifCol = map[.cif] ?? -1
        let cnameCol = map[.cname] ?? -1
        let glCol = map[.gl] ?? -1
        let acctCol = map[.acct] ?? -1
        let endCol = map[.end] ?? -1

        @inline(__always)
        func cellAt(_ r: [CellValue], _ col: Int) -> CellValue {
            (col >= 0 && col < r.count) ? r[col] : .empty
        }

        var i = hi + 1
        while i < sheet.count {
            defer { i += 1 }
            let r = sheet[i]
            let line = i + 1
            if !r.contains(where: { !$0.isBlank }) { blank += 1; continue }
            let staff = TextNorm.trim(cellAt(r, staffCol).string)
            let cif = TextNorm.trim(cellAt(r, cifCol).string)
            let cname = TextNorm.trim(cellAt(r, cnameCol).string)
            let acct = TextNorm.trim(cellAt(r, acctCol).string)
            let gl = TextNorm.glNorm(cellAt(r, glCol).string)
            let end = NumberParser.parse(cellAt(r, endCol))
            var st = RowReport(line: line, status: .ok, mis: "", rawMis: "", staff: staff, cif: cif,
                               cname: cname, gl: gl, end: end, notes: [])

            if gl != casaGL {
                st.status = .skip
                st.notes.append(gl.isEmpty ? "Thiếu GL — bỏ qua" : "GL \(gl) không phải tài khoản thanh toán — bỏ qua")
                nonKKH += 1
                status.append(st)
                continue
            }
            let rawMis = TextNorm.trim(cellAt(r, misCol).string).uppercased()
            st.rawMis = rawMis
            var mis = ""
            if !rawMis.isEmpty {
                if empMap[rawMis] != nil { mis = rawMis }
                else { st.status = .err; st.notes.append("MISCODE \(rawMis) không có trong danh mục") }
            } else {
                let nk = nameIdx[staffNorm(staff)]
                if staff.isEmpty { st.status = .err; st.notes.append("Thiếu MISCODE và tên cán bộ quản lý") }
                else if nk == "__dup" { st.status = .err; st.notes.append("Thiếu MISCODE; tên \"\(staff)\" trùng nhiều cán bộ") }
                else if let nk { mis = nk }
                else { st.status = .err; st.notes.append("Thiếu MISCODE; cán bộ \"\(staff)\" không có trong danh mục") }
            }
            st.mis = mis
            if cif.isEmpty { st.status = .err; st.notes.append("Thiếu mã khách hàng") }
            if !end.isFinite { st.status = .err; st.notes.append("CASA cuối kỳ không phải số") }
            if st.status == .err { errCount += 1; status.append(st); continue }

            let useAcct = acctCol >= 0 && !acct.isEmpty
            let key = useAcct ? (cif + "|" + acct) : "\(cif)|\(mis)||\(TextNorm.jsString(end))"
            if seen.contains(key) {
                st.status = .dup
                st.notes.append(useAcct ? "Trùng CIF + số tài khoản — không cộng" : "Dòng trùng lặp — không cộng")
                dupCount += 1
                status.append(st)
                continue
            }
            seen.insert(key)
            if !rawMis.isEmpty, !staff.isEmpty, staffNorm(staff) != (empNorm[mis] ?? "") {
                st.status = .warn
                st.notes.append("Tên \"\(staff)\" khác danh mục (\(empMap[mis] ?? "")) — ghép theo MISCODE")
            } else if rawMis.isEmpty {
                st.status = .warn
                st.notes.append("Thiếu MISCODE — ghép theo tên cán bộ")
            }
            if let ow = owner[cif], ow != mis {
                st.status = .warn
                st.notes.append("KH cũng thuộc \(ow)")
            } else if owner[cif] == nil {
                owner[cif] = mis
            }
            if st.status == .warn { warnCount += 1 } else { okCount += 1 }
            rows.append(CasaRow(mis: mis, cif: cif, cname: cname, acct: acct, type: "", gl: gl, avg: nil, end: end))
            status.append(st)
        }
        var stats = ImportStats()
        stats.total = status.count
        stats.ok = okCount
        stats.warn = warnCount
        stats.err = errCount
        stats.dup = dupCount
        stats.skip = nonKKH
        stats.blank = blank
        return ValidationResult(rows: rows, status: status, stats: stats)
    }
}
