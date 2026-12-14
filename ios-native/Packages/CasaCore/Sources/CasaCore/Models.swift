import Foundation

// MARK: - Danh mục & vai trò

/// Cán bộ quản lý. Khoá nhận diện là MISCODE.
public struct Employee: Codable, Hashable, Identifiable, Sendable {
    public var mis: String
    public var name: String
    public var id: String { mis }

    public init(mis: String, name: String) {
        self.mis = mis
        self.name = name
    }
}

/// Ba cấp quyền theo yêu cầu gốc.
public enum Role: String, Codable, CaseIterable, Sendable {
    case admin = "ADMIN"
    case manager = "MANAGER"
    case staff = "STAFF"

    public var title: String {
        switch self {
        case .admin: return "Quản trị (ADMIN)"
        case .manager: return "Quản lý (MANAGER)"
        case .staff: return "Cán bộ (STAFF)"
        }
    }
    /// Nhập, xoá kỳ báo cáo, khôi phục sao lưu.
    public var canManageData: Bool { self == .admin }
    /// Sửa danh mục cán bộ, xem nhật ký.
    public var canManageEmployees: Bool { self == .admin }
    /// Xuất Excel / PDF / poster.
    public var canExport: Bool { self != .staff }
    /// Xem toàn chi nhánh (STAFF chỉ xem chính mình).
    public var seesWholeBranch: Bool { self != .staff }
}

/// Đơn vị số tiền trong file nguồn.
public enum SourceUnit: String, Codable, CaseIterable, Sendable {
    case dong
    case trieu

    public var title: String { self == .dong ? "Đồng (VNĐ)" : "Triệu đồng" }
    /// Hệ số quy về triệu đồng để hiển thị (số nguồn không bị sửa).
    public var toMillion: Double { self == .dong ? 1e-6 : 1 }
}

// MARK: - Dữ liệu kỳ báo cáo

/// Một dòng tài khoản CASA hợp lệ, giữ nguyên số liệu nguồn.
public struct CasaRow: Codable, Hashable, Sendable {
    public var mis: String
    public var cif: String
    public var cname: String
    public var acct: String
    public var type: String
    public var gl: String
    /// CASA bình quân – chỉ có ở các kỳ cũ; kỳ nhập theo file mới là `nil`.
    public var avg: Double?
    public var end: Double

    public init(mis: String, cif: String, cname: String = "", acct: String = "", type: String = "",
                gl: String = "", avg: Double? = nil, end: Double) {
        self.mis = mis; self.cif = cif; self.cname = cname; self.acct = acct
        self.type = type; self.gl = gl; self.avg = avg; self.end = end
    }

    enum CodingKeys: String, CodingKey { case mis, cif, cname, acct, type, gl, avg, end }

    // Đọc được cả bản sao lưu của bản web (thiếu trường nào thì để rỗng).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mis = try c.decodeIfPresent(String.self, forKey: .mis) ?? ""
        cif = try c.decodeIfPresent(String.self, forKey: .cif) ?? ""
        cname = try c.decodeIfPresent(String.self, forKey: .cname) ?? ""
        acct = try c.decodeIfPresent(String.self, forKey: .acct) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        gl = try c.decodeIfPresent(String.self, forKey: .gl) ?? ""
        avg = try c.decodeIfPresent(Double.self, forKey: .avg)
        end = try c.decode(Double.self, forKey: .end)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(mis, forKey: .mis); try c.encode(cif, forKey: .cif)
        try c.encode(cname, forKey: .cname); try c.encode(acct, forKey: .acct)
        try c.encode(type, forKey: .type); try c.encode(gl, forKey: .gl)
        if let avg { try c.encode(avg, forKey: .avg) } else { try c.encodeNil(forKey: .avg) }
        try c.encode(end, forKey: .end)
    }
}

/// Một kỳ báo cáo (một tháng). `id` dạng "YYYY-MM".
public struct Period: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var unit: SourceUnit
    public var fileName: String
    public var importedAt: String
    public var isDemo: Bool
    /// Kỳ có cột CASA bình quân hay không. Bản web để trống nghĩa là có.
    public var hasAvg: Bool
    public var excluded: Int
    public var rows: [CasaRow]

    public init(id: String, unit: SourceUnit, fileName: String, importedAt: String, isDemo: Bool,
                hasAvg: Bool, excluded: Int, rows: [CasaRow]) {
        self.id = id; self.unit = unit; self.fileName = fileName; self.importedAt = importedAt
        self.isDemo = isDemo; self.hasAvg = hasAvg; self.excluded = excluded; self.rows = rows
    }

    enum CodingKeys: String, CodingKey { case id, unit, fileName, importedAt, isDemo, hasAvg, excluded, rows }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        unit = try c.decodeIfPresent(SourceUnit.self, forKey: .unit) ?? .trieu
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
        importedAt = try c.decodeIfPresent(String.self, forKey: .importedAt) ?? ""
        isDemo = try c.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
        hasAvg = try c.decodeIfPresent(Bool.self, forKey: .hasAvg) ?? true
        excluded = try c.decodeIfPresent(Int.self, forKey: .excluded) ?? 0
        rows = try c.decodeIfPresent([CasaRow].self, forKey: .rows) ?? []
    }

    /// Nhãn hiển thị "Tháng MM/YYYY".
    public var label: String { PeriodID.label(id) }
}

/// Một dòng nhật ký thao tác (AuditLogs).
public struct AuditEntry: Codable, Hashable, Sendable {
    public var t: String
    public var role: String
    public var action: String

    public init(t: String, role: String, action: String) {
        self.t = t; self.role = role; self.action = action
    }
}

/// Định dạng tệp sao lưu – dùng chung với bản web (đổi qua lại được).
public struct BackupFile: Codable, Sendable {
    public static let appTag = "tpbank-casa-manager"
    public var app: String
    public var v: Int
    public var employees: [Employee]
    public var periods: [Period]
    public var audit: [AuditEntry]

    public init(employees: [Employee], periods: [Period], audit: [AuditEntry]) {
        app = Self.appTag; v = 1
        self.employees = employees; self.periods = periods; self.audit = audit
    }

    enum CodingKeys: String, CodingKey { case app, v, employees, periods, audit }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = try c.decodeIfPresent(String.self, forKey: .app) ?? ""
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
        employees = try c.decodeIfPresent([Employee].self, forKey: .employees) ?? []
        periods = try c.decodeIfPresent([Period].self, forKey: .periods) ?? []
        audit = try c.decodeIfPresent([AuditEntry].self, forKey: .audit) ?? []
    }

    /// Đọc tệp sao lưu, báo lỗi rõ nếu không phải tệp của ứng dụng.
    public static func decode(_ data: Data) throws -> BackupFile {
        let file: BackupFile
        do { file = try JSONDecoder().decode(BackupFile.self, from: data) }
        catch { throw CasaError.invalidBackup }
        guard file.app == appTag else { throw CasaError.invalidBackup }
        return file
    }

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(self)
    }
}

/// Danh mục cán bộ mặc định của chi nhánh (theo yêu cầu gốc).
public enum DefaultEmployees {
    public static let all: [Employee] = [
        ("D19961009", "Nguyễn Thị Chinh"), ("D96951198", "Nguyễn Thị Thu Hiền"),
        ("D84668562", "Nguyễn Văn Chương"), ("D01800420", "Hàn Đức Vũ"),
        ("D02664463", "Đào Thị Minh"), ("D03837446", "Lê Xuân Trường"),
        ("D88880701", "Nguyễn Thị Kim Xuân"), ("D09985964", "Nguyễn Thị Dung"),
        ("D07200446", "Bùi Trung Kiên"), ("D14074796", "Vũ Đình Dương"),
    ].map { Employee(mis: $0.0, name: $0.1) }
}

// MARK: - Lỗi

public enum CasaError: LocalizedError, Equatable {
    case invalidBackup
    case unsupportedFile(String)
    case unreadableFile(String)
    case emptyWorkbook
    case noValidRows
    case notAllowed(String)
    case authRejected(String)
    case server(String)
    case notConfigured
    case invalidMiscode
    case missingName

    public var errorDescription: String? {
        switch self {
        case .invalidBackup: return "File không phải bản sao lưu của ứng dụng."
        case .unsupportedFile(let ext): return "Không hỗ trợ file .\(ext). Hãy lưu lại dưới dạng .xlsx hoặc .csv."
        case .unreadableFile(let why): return "Không đọc được file: \(why)"
        case .emptyWorkbook: return "File không có trang tính nào."
        case .noValidRows: return "Không có dòng hợp lệ nào (GL 421100000) để nhập."
        case .notAllowed(let what): return "Vai trò hiện tại không được phép \(what)."
        case .authRejected(let msg): return msg
        case .server(let msg): return msg
        case .notConfigured: return "Ứng dụng chưa được cấu hình máy chủ Supabase."
        case .invalidMiscode: return "MISCODE phải dạng D + 8 chữ số."
        case .missingName: return "Nhập tên chuyên viên."
        }
    }
}
