import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct RepositorySnapshot: Sendable {
    public var employees: [Employee]
    public var periods: [Period]
    public var audit: [AuditEntry]
    /// Cán bộ đã ngừng hoạt động: chỉ để hiện họ tên trong báo cáo các kỳ cũ.
    public var formerEmployees: [Employee]

    public init(employees: [Employee], periods: [Period], audit: [AuditEntry], formerEmployees: [Employee] = []) {
        self.employees = employees; self.periods = periods; self.audit = audit; self.formerEmployees = formerEmployees
    }
}

/// Nơi lưu dữ liệu. Hai bản: trên máy (DEMO) và Supabase (thật).
public protocol CasaRepository: AnyObject, Sendable {
    func loadAll() async throws -> RepositorySnapshot
    /// Ghi (hoặc ghi đè) cả một kỳ trong một lần, không ghi nửa chừng.
    func savePeriod(_ period: Period) async throws
    func deletePeriod(_ id: String) async throws
    func saveEmployees(_ list: [Employee], previous: [Employee]) async throws
    func appendAudit(_ entry: AuditEntry) async throws
}

// MARK: - Lưu trên máy

/// Lưu JSON trong một thư mục (Application Support). Dùng cho chế độ DEMO và test.
public final class LocalRepository: CasaRepository, @unchecked Sendable {
    let dir: URL
    private let lock = NSLock()

    public init(directory: URL) throws {
        dir = directory
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("periods"), withIntermediateDirectories: true)
    }

    private func url(_ name: String) -> URL { dir.appendingPathComponent(name) }
    private func periodURL(_ id: String) -> URL { dir.appendingPathComponent("periods/\(id).json") }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: .atomic)
    }

    public func loadAll() async throws -> RepositorySnapshot {
        return lock.withLock {
            let dec = JSONDecoder()
            let employees = (try? dec.decode([Employee].self, from: Data(contentsOf: url("employees.json")))) ?? DefaultEmployees.all
            let audit = (try? dec.decode([AuditEntry].self, from: Data(contentsOf: url("audit.json")))) ?? []
            let files = (try? FileManager.default.contentsOfDirectory(at: dir.appendingPathComponent("periods"),
                                                                        includingPropertiesForKeys: nil)) ?? []
            var periods: [Period] = []
            for f in files where f.pathExtension == "json" {
                if let p = try? dec.decode(Period.self, from: Data(contentsOf: f)) { periods.append(p) }
            }
            periods.sort { $0.id < $1.id }
            return RepositorySnapshot(employees: employees, periods: periods, audit: audit)
        }
    }

    public func savePeriod(_ period: Period) async throws {
        try lock.withLock {
            try write(period, to: periodURL(period.id))
        }
    }

    public func deletePeriod(_ id: String) async throws {
        lock.withLock {
            try? FileManager.default.removeItem(at: periodURL(id))
        }
    }

    public func saveEmployees(_ list: [Employee], previous: [Employee]) async throws {
        try lock.withLock {
            try write(list, to: url("employees.json"))
        }
    }

    public func appendAudit(_ entry: AuditEntry) async throws {
        try lock.withLock {
            var list = (try? JSONDecoder().decode([AuditEntry].self, from: Data(contentsOf: url("audit.json")))) ?? []
            list.append(entry)
            if list.count > 500 { list.removeFirst(list.count - 500) }
            try write(list, to: url("audit.json"))
        }
    }

    /// Xoá toàn bộ dữ liệu DEMO trên máy.
    public func wipe() throws {
        try lock.withLock {
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("periods"), withIntermediateDirectories: true)
        }
    }
}

// MARK: - Supabase

/// Lưu trên Supabase. Quyền xem/ghi do Row Level Security trên máy chủ quyết định.
public final class SupabaseRepository: CasaRepository, @unchecked Sendable {
    let client: SupabaseClient
    /// Chi nhánh đang xem: mọi truy vấn và mọi lần ghi đều kèm chi nhánh (máy chủ vẫn kiểm tra quyền bằng RLS).
    public let branchID: String?
    public static let pageSize = 1000

    public init(client: SupabaseClient, branchID: String? = nil) { self.client = client; self.branchID = branchID }

    /// Điều kiện lọc theo chi nhánh cho truy vấn.
    private var branchFilter: [URLQueryItem] {
        branchID.map { [URLQueryItem(name: "branch_id", value: "eq.\($0)")] } ?? []
    }

    struct EmployeeRow: Decodable { let miscode: String; let full_name: String; let active: Bool? }
    struct PeriodRow: Decodable {
        let id: String
        let source_file: String?
        let source_unit: String
        let is_demo: Bool
        let has_avg: Bool?
        let excluded_rows: Int?
        let imported_at: String?
    }
    struct RecordRow: Decodable {
        let period_id: String
        let miscode: String
        let cif: String
        let customer_name: String?
        let account_no: String?
        let product_type: String?
        let gl_code: String?
        let casa_avg: Double?
        let casa_end: Double
    }
    /// Giá trị JSON bất kỳ trong `detail` (jsonb): chỉ giữ chuỗi; số/boolean/mảng không làm hỏng cả danh sách.
    struct LooseValue: Decodable {
        let string: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            string = try? c.decode(String.self)
        }
    }
    struct AuditRow: Decodable {
        let action: String
        let detail: [String: LooseValue]?
        let created_at: String
    }

    public func loadAll() async throws -> RepositorySnapshot {
        // Lấy cả cán bộ đã ngừng hoạt động để báo cáo kỳ cũ vẫn hiện họ tên.
        let allEmps = try await client.select("employees", EmployeeRow.self, query: [
            URLQueryItem(name: "select", value: "miscode,full_name,active"),
            URLQueryItem(name: "order", value: "miscode"),
        ] + branchFilter)
        let emps = allEmps.filter { $0.active != false }.map { Employee(mis: $0.miscode, name: $0.full_name) }
        let former = allEmps.filter { $0.active == false }.map { Employee(mis: $0.miscode, name: $0.full_name) }

        let pRows = try await client.select("reporting_periods", PeriodRow.self, query: [
            URLQueryItem(name: "select", value: "id,source_file,source_unit,is_demo,has_avg,excluded_rows,imported_at"),
            URLQueryItem(name: "order", value: "id"),
        ] + branchFilter)
        var byPeriod: [String: [CasaRow]] = [:]
        func fetchPage(at offset: Int) async throws -> [RecordRow] {
            try await client.select("casa_records", RecordRow.self, query: [
                URLQueryItem(name: "select", value: "period_id,miscode,cif,customer_name,account_no,product_type,gl_code,casa_avg,casa_end"),
                URLQueryItem(name: "order", value: "id"),
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "offset", value: String(offset)),
            ] + branchFilter)
        }
        func appendRecords(_ rows: [RecordRow]) {
            for r in rows {
                byPeriod[r.period_id, default: []].append(CasaRow(
                    mis: r.miscode, cif: r.cif, cname: r.customer_name ?? "", acct: r.account_no ?? "",
                    type: r.product_type ?? "", gl: r.gl_code ?? "", avg: r.casa_avg, end: r.casa_end))
            }
        }
        let first = try await fetchPage(at: 0)
        appendRecords(first)
        if first.count >= Self.pageSize {
            var offset = first.count
            let batch = 4
            outer: while true {
                let offsets = (0..<batch).map { offset + $0 * Self.pageSize }
                let pages = try await withThrowingTaskGroup(of: (Int, [RecordRow]).self) { group in
                    for (idx, off) in offsets.enumerated() {
                        group.addTask { (idx, try await fetchPage(at: off)) }
                    }
                    var ordered: [[RecordRow]] = Array(repeating: [], count: batch)
                    for try await (idx, rows) in group { ordered[idx] = rows }
                    return ordered
                }
                for page in pages {
                    appendRecords(page)
                    if page.count < Self.pageSize { break outer }
                }
                offset += batch * Self.pageSize
            }
        }
        let periods = pRows.map { p in
            Period(id: p.id, unit: SourceUnit(rawValue: p.source_unit) ?? .dong, fileName: p.source_file ?? "",
                   importedAt: Self.localTime(p.imported_at), isDemo: p.is_demo, hasAvg: p.has_avg ?? true,
                   excluded: p.excluded_rows ?? 0, rows: byPeriod[p.id] ?? [])
        }
        // Nhật ký chỉ ADMIN/MANAGER đọc được; STAFF nhận danh sách rỗng.
        let audit = ((try? await client.select("audit_logs", AuditRow.self, query: [
            URLQueryItem(name: "select", value: "action,detail,created_at"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "500"),
        ] + branchFilter)) ?? []).reversed().map { AuditEntry(t: Self.localTime($0.created_at), role: $0.detail?["role"]?.string ?? "", action: $0.action) }
        return RepositorySnapshot(employees: emps, periods: periods, audit: audit, formerEmployees: former)
    }

    public func savePeriod(_ period: Period) async throws {
        if let bad = period.rows.first(where: { !$0.end.isFinite || ($0.avg.map { !$0.isFinite } ?? false) }) {
            throw CasaError.server("Số dư của KH \(bad.cif) không hợp lệ — không nhập.")
        }
        let payload = Self.encodeImportPayload(period, branchID: branchID)
        try await client.restRaw("POST", "rpc/import_period", jsonBody: payload, timeout: 120)
    }

    /// Tự ghi JSON UTF-8 gọn nhẹ: không tạo hàng trăm nghìn NSDictionary cho JSONSerialization,
    /// bỏ các trường chữ rỗng (SQL đã xử lý `nullif(..., '')`) để giảm dung lượng tải lên ~25%.
    static func encodeImportPayload(_ period: Period, branchID: String? = nil) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(min(256 + period.rows.count * 96, 32 << 20))

        func appendString(_ s: String) {
            bytes.append(0x22) // '"'
            for b in s.utf8 {
                switch b {
                case 0x22: bytes.append(contentsOf: [0x5C, 0x22]) // \"
                case 0x5C: bytes.append(contentsOf: [0x5C, 0x5C]) // \\
                case 0x08: bytes.append(contentsOf: [0x5C, 0x62]) // \b
                case 0x0C: bytes.append(contentsOf: [0x5C, 0x66]) // \f
                case 0x0A: bytes.append(contentsOf: [0x5C, 0x6E]) // \n
                case 0x0D: bytes.append(contentsOf: [0x5C, 0x72]) // \r
                case 0x09: bytes.append(contentsOf: [0x5C, 0x74]) // \t
                case 0x00..<0x20:
                    let hex: [UInt8] = [0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66]
                    bytes.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, hex[Int(b >> 4)], hex[Int(b & 0x0F)]])
                default:
                    bytes.append(b)
                }
            }
            bytes.append(0x22)
        }
        func appendNumber(_ d: Double) {
            if d == 0 {
                bytes.append(0x30)
            } else if d == d.rounded(), abs(d) < 1e15 {
                bytes.append(contentsOf: String(Int64(d)).utf8)
            } else {
                bytes.append(contentsOf: "\(d)".utf8)
            }
        }
        func appendASCII(_ s: StaticString) {
            s.withUTF8Buffer { bytes.append(contentsOf: $0) }
        }

        appendASCII("{\"p\":{\"id\":")
        appendString(period.id)
        if let branchID, !branchID.isEmpty {
            appendASCII(",\"branch_id\":")
            appendString(branchID)
        }
        appendASCII(",\"unit\":")
        appendString(period.unit.rawValue)
        appendASCII(",\"file\":")
        appendString(period.fileName)
        appendASCII(",\"is_demo\":")
        appendASCII(period.isDemo ? "true" : "false")
        appendASCII(",\"has_avg\":")
        appendASCII(period.hasAvg ? "true" : "false")
        appendASCII(",\"excluded\":")
        bytes.append(contentsOf: String(period.excluded).utf8)
        appendASCII(",\"rows\":[")

        for (idx, r) in period.rows.enumerated() {
            if idx > 0 { bytes.append(0x2C) }
            appendASCII("{\"mis\":")
            appendString(r.mis)
            appendASCII(",\"cif\":")
            appendString(r.cif)
            if !r.cname.isEmpty { appendASCII(",\"cname\":"); appendString(r.cname) }
            if !r.acct.isEmpty { appendASCII(",\"acct\":"); appendString(r.acct) }
            if !r.type.isEmpty { appendASCII(",\"type\":"); appendString(r.type) }
            if !r.gl.isEmpty { appendASCII(",\"gl\":"); appendString(r.gl) }
            appendASCII(",\"avg\":")
            if let a = r.avg { appendNumber(a) } else { appendASCII("null") }
            appendASCII(",\"end\":")
            appendNumber(r.end)
            bytes.append(0x7D)
        }
        appendASCII("]}}")
        return Data(bytes)
    }

    public func deletePeriod(_ id: String) async throws {
        try await client.rest("DELETE", "reporting_periods", query: [URLQueryItem(name: "id", value: "eq.\(id)")] + branchFilter,
                              prefer: "return=minimal")
    }

    public func saveEmployees(_ list: [Employee], previous: [Employee]) async throws {
        // Chỉ gửi cán bộ mới thêm hoặc đổi tên (không ghi đè lại cả danh mục); khoá là (chi nhánh, MISCODE) – migration 009.
        let before = Dictionary(previous.map { ($0.mis, $0.name) }, uniquingKeysWith: { a, _ in a })
        let changed = list.filter { before[$0.mis] != $0.name }
        if !changed.isEmpty {
            try await client.rest("POST", "employees",
                                  query: [URLQueryItem(name: "on_conflict", value: branchID == nil ? "miscode" : "branch_id,miscode")],
                                  json: changed.map { e -> [String: Any] in
                                      var row: [String: Any] = ["miscode": e.mis, "full_name": e.name, "active": true]
                                      if let branchID { row["branch_id"] = branchID }
                                      return row
                                  },
                                  prefer: "resolution=merge-duplicates,return=minimal")
        }
        // Cán bộ bị xoá khỏi danh mục: đánh dấu ngừng hoạt động để không mất dữ liệu đã nhập.
        let removed = Set(previous.map(\.mis)).subtracting(list.map(\.mis))
        if !removed.isEmpty {
            try await client.rest("PATCH", "employees",
                                  query: [URLQueryItem(name: "miscode", value: "in.(\(removed.sorted().joined(separator: ",")))")] + branchFilter,
                                  json: ["active": false], prefer: "return=minimal")
        }
    }

    public func appendAudit(_ entry: AuditEntry) async throws {
        var row: [String: Any] = ["action": entry.action, "detail": ["role": entry.role]]
        if let branchID { row["branch_id"] = branchID }
        try await client.rest("POST", "audit_logs", json: row, prefer: "return=minimal")
    }

    /// "2026-12-10T08:05:09.123+00:00" → giờ máy dạng Việt Nam.
    static func localTime(_ iso: String?) -> String {
        guard let iso else { return "" }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return Clock.nowString(d) }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: iso) { return Clock.nowString(d) }
        return iso
    }
}
