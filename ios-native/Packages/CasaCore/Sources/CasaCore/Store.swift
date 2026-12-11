import Foundation
import Observation

/// Trạng thái dữ liệu dùng chung cho mọi màn hình (một nguồn sự thật).
/// Mọi quy tắc quyền được kiểm tra ở đây, không chỉ ẩn nút trên giao diện.
@MainActor
@Observable
public final class CasaStore {
    public private(set) var employees: [Employee] = []
    /// Sắp tăng dần theo mã kỳ.
    public private(set) var periods: [Period] = []
    public private(set) var audit: [AuditEntry] = []
    public var currentPeriodID: String = ""
    public private(set) var role: Role
    /// MISCODE của người dùng (bắt buộc với STAFF).
    public private(set) var myMis: String?
    public let isDemoMode: Bool
    public private(set) var isLoading = false

    @ObservationIgnored let repo: CasaRepository
    @ObservationIgnored private var cache: [String: CasaReport] = [:]

    public init(repository: CasaRepository, role: Role, myMis: String?, isDemoMode: Bool) {
        self.repo = repository
        self.role = role
        self.myMis = myMis
        self.isDemoMode = isDemoMode
    }

    // MARK: Truy vấn

    public var currentPeriod: Period? { periods.first { $0.id == currentPeriodID } }

    /// Phạm vi xem theo vai trò: STAFF chỉ thấy MISCODE của mình.
    public var viewScopeMis: String? { role == .staff ? (myMis ?? "__none__") : nil }

    public func name(_ mis: String) -> String {
        employees.first { $0.mis == mis }?.name ?? mis
    }

    public func period(_ id: String) -> Period? { periods.first { $0.id == id } }

    public func previous(of id: String) -> Period? { PeriodID.previous(of: id, in: periods) }

    /// Báo cáo của một kỳ trong phạm vi được phép xem (có bộ nhớ đệm).
    public func report(periodID: String? = nil, mis: String? = nil) -> CasaReport? {
        let id = periodID ?? currentPeriodID
        guard let p = period(id) else { return nil }
        let scope: String?
        if role == .staff { scope = viewScopeMis } else { scope = mis }
        let key = id + "#" + (scope ?? "*")
        if let c = cache[key] { return c }
        let r = Calculator.compute(p, mis: scope, previous: previous(of: id))
        cache[key] = r
        return r
    }

    /// Danh sách cán bộ mà vai trò hiện tại được xem.
    public var visibleEmployees: [Employee] {
        guard role == .staff else { return employees }
        return employees.filter { $0.mis == myMis }
    }

    // MARK: Nạp dữ liệu

    public func reload() async throws {
        isLoading = true
        defer { isLoading = false }
        let snap = try await repo.loadAll()
        employees = snap.employees
        periods = snap.periods.sorted { $0.id < $1.id }
        audit = snap.audit
        cache = [:]
        if period(currentPeriodID) == nil { currentPeriodID = periods.last?.id ?? "" }
    }

    // MARK: Ghi dữ liệu (kiểm quyền)

    private func require(_ ok: Bool, _ what: String) throws {
        if !ok { throw CasaError.notAllowed(what) }
    }

    /// Nhập một kỳ từ kết quả kiểm tra. Ghi đè nếu kỳ đã có (giao diện phải hỏi xác nhận trước).
    @discardableResult
    public func importPeriod(id: String, unit: SourceUnit, fileName: String, result: ValidationResult) async throws -> Period {
        try require(role.canManageData, "nhập dữ liệu")
        guard PeriodID.isValid(id) else { throw CasaError.server("Chọn kỳ báo cáo hợp lệ.") }
        guard !result.rows.isEmpty else { throw CasaError.noValidRows }
        let p = Period(id: id, unit: unit, fileName: fileName, importedAt: Clock.nowString(), isDemo: false,
                       hasAvg: false, excluded: result.stats.err + result.stats.dup, rows: result.rows)
        try await repo.savePeriod(p)
        upsertLocal([p])
        currentPeriodID = id
        await log("Nhập \(p.rows.count) dòng vào \(p.label) từ \(fileName)")
        return p
    }

    public func deletePeriod(_ id: String) async throws {
        try require(role.canManageData, "xoá kỳ báo cáo")
        try await repo.deletePeriod(id)
        periods.removeAll { $0.id == id }
        cache = [:]
        if currentPeriodID == id { currentPeriodID = periods.last?.id ?? "" }
        await log("Xoá \(PeriodID.label(id))")
    }

    /// Nạp 2 kỳ DEMO; không đụng tới kỳ đã có dữ liệu thật. Trả về các kỳ đã nạp.
    @discardableResult
    public func loadDemo() async throws -> [Period] {
        try require(role.canManageData, "nạp dữ liệu DEMO")
        let real = Set(periods.filter { !$0.isDemo }.map(\.id))
        let demo = DemoData.periods(employees: employees.isEmpty ? DefaultEmployees.all : employees).filter { !real.contains($0.id) }
        guard !demo.isEmpty else { throw CasaError.server("Các kỳ DEMO trùng kỳ dữ liệu thật — không nạp để tránh ghi đè.") }
        for p in demo { try await repo.savePeriod(p) }
        upsertLocal(demo)
        currentPeriodID = demo.last!.id
        await log("Nạp dữ liệu DEMO")
        return demo
    }

    /// Kỳ DEMO định nạp (để giao diện hỏi xác nhận).
    public var demoPeriodsToLoad: [String] {
        let real = Set(periods.filter { !$0.isDemo }.map(\.id))
        return ["2026-10", "2026-11"].filter { !real.contains($0) }
    }

    public func upsertEmployee(mis rawMis: String, name rawName: String) async throws {
        try require(role.canManageEmployees, "sửa danh mục cán bộ")
        let mis = TextNorm.trim(rawMis).uppercased()
        let name = TextNorm.trim(rawName)
        guard mis.count == 9, mis.hasPrefix("D"), mis.dropFirst().allSatisfy(\.isNumber) else { throw CasaError.invalidMiscode }
        guard !name.isEmpty else { throw CasaError.missingName }
        let previous = employees
        var list = employees
        if let i = list.firstIndex(where: { $0.mis == mis }) { list[i].name = name } else { list.append(Employee(mis: mis, name: name)) }
        try await repo.saveEmployees(list, previous: previous)
        employees = list
        await log("Cập nhật danh mục chuyên viên: \(mis)")
    }

    public func removeEmployee(_ mis: String) async throws {
        try require(role.canManageEmployees, "sửa danh mục cán bộ")
        let previous = employees
        let list = employees.filter { $0.mis != mis }
        try await repo.saveEmployees(list, previous: previous)
        employees = list
        await log("Xoá khỏi danh mục: \(mis)")
    }

    // MARK: Sao lưu

    public func backupData() async throws -> Data {
        try require(role.canManageData, "sao lưu")
        let data = try BackupFile(employees: employees, periods: periods, audit: audit).encoded()
        await log("Sao lưu dữ liệu")
        return data
    }

    /// Khôi phục: kỳ trùng tháng bị thay bằng bản trong sao lưu, kỳ khác giữ nguyên.
    @discardableResult
    public func restore(_ file: BackupFile) async throws -> Int {
        try require(role.canManageData, "khôi phục sao lưu")
        if !file.employees.isEmpty {
            try await repo.saveEmployees(file.employees, previous: employees)
            employees = file.employees
        }
        for p in file.periods { try await repo.savePeriod(p) }
        upsertLocal(file.periods)
        if let last = file.periods.map(\.id).max() { currentPeriodID = last }
        await log("Khôi phục từ sao lưu (\(file.periods.count) kỳ)")
        return file.periods.count
    }

    // MARK: Nhật ký

    public func log(_ action: String) async {
        let e = AuditEntry(t: Clock.nowString(), role: role.rawValue, action: action)
        audit.append(e)
        if audit.count > 500 { audit.removeFirst(audit.count - 500) }
        try? await repo.appendAudit(e)
    }

    /// Chỉ dùng trong chế độ DEMO: đổi vai trò để thử phân quyền.
    public func switchDemoRole(_ role: Role, mis: String?) {
        guard isDemoMode else { return }
        self.role = role
        self.myMis = role == .staff ? (mis ?? employees.first?.mis) : nil
        cache = [:]
    }

    private func upsertLocal(_ list: [Period]) {
        var map = Dictionary(uniqueKeysWithValues: periods.map { ($0.id, $0) })
        for p in list { map[p.id] = p }
        periods = map.values.sorted { $0.id < $1.id }
        cache = [:]
    }
}
