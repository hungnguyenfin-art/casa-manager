import Foundation
import Observation

/// Trạng thái dữ liệu dùng chung cho mọi màn hình (một nguồn sự thật).
/// Mọi quy tắc quyền được kiểm tra ở đây, không chỉ ẩn nút trên giao diện.
@MainActor
@Observable
public final class CasaStore {
    public private(set) var employees: [Employee] = []
    /// Mọi bản số liệu (mỗi lần tải file lên một bản theo ngày), sắp tăng dần theo mã.
    public private(set) var periods: [Period] = []
    public private(set) var audit: [AuditEntry] = []
    /// Tháng đang xem ("YYYY-MM"). Báo cáo dùng bản mới nhất trong tháng.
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

    /// Bản số liệu đang dùng cho tháng đang xem.
    public var currentPeriod: Period? { PeriodID.latest(inMonth: currentPeriodID, of: periods) }

    /// Các tháng có dữ liệu, tăng dần.
    public var months: [String] { PeriodID.months(periods) }

    /// Bản đang dùng cho một tháng.
    public func latest(inMonth m: String) -> Period? { PeriodID.latest(inMonth: m, of: periods) }

    /// Các bản của một tháng, mới nhất trước.
    public func snapshots(inMonth m: String) -> [Period] { PeriodID.snapshots(inMonth: m, of: periods) }

    /// Phạm vi xem theo vai trò: STAFF chỉ thấy MISCODE của mình.
    public var viewScopeMis: String? { role == .staff ? (myMis ?? "__none__") : nil }

    /// Cán bộ đã ngừng hoạt động (chỉ dùng để hiện họ tên ở kỳ cũ).
    public private(set) var formerEmployees: [Employee] = []

    public func name(_ mis: String) -> String {
        employees.first { $0.mis == mis }?.name ?? formerEmployees.first { $0.mis == mis }?.name ?? mis
    }

    public func period(_ id: String) -> Period? { periods.first { $0.id == id } }

    /// MISCODE thuộc cán bộ đã ngừng hoạt động.
    public func isFormer(_ mis: String) -> Bool {
        !employees.contains { $0.mis == mis } && formerEmployees.contains { $0.mis == mis }
    }

    /// Cán bộ để chọn ở danh sách/xuất báo cáo: đang hoạt động + đã nghỉ nhưng có số liệu trong kỳ đang xem.
    public func staffChoices(periodID: String? = nil) -> [Employee] {
        var list = visibleEmployees
        guard viewScopeMis == nil, let r = report(periodID: periodID) else { return list }
        var known = Set(list.map(\.mis))
        for s in r.staff where !known.contains(s.mis) {
            list.append(formerEmployees.first { $0.mis == s.mis } ?? Employee(mis: s.mis, name: s.mis))
            known.insert(s.mis)
        }
        return list
    }

    /// Mốc so sánh của một tháng: bản mới nhất của tháng trước gần nhất.
    public func previous(ofMonth m: String) -> Period? { PeriodID.base(forMonth: m, of: periods) }

    /// Báo cáo của một tháng (bản mới nhất trong tháng) trong phạm vi được phép xem (có bộ nhớ đệm).
    /// `periodID` là tháng "YYYY-MM" (mặc định: tháng đang xem).
    public func report(periodID: String? = nil, mis: String? = nil) -> CasaReport? {
        let month = PeriodID.month(of: periodID ?? currentPeriodID)
        guard let p = latest(inMonth: month) else { return nil }
        let scope: String?
        if role == .staff { scope = viewScopeMis } else { scope = mis }
        let key = p.id + "#" + (scope ?? "*")
        if let c = cache[key] { return c }
        let r = Calculator.compute(p, mis: scope, previous: previous(ofMonth: month))
        cache[key] = r
        return r
    }

    /// Kỳ thứ 3 để so sánh trong báo cáo chuyên viên: file tải lên ngay trước kỳ trước
    /// (giống bản web). `nil` nếu chưa có dữ liệu đó – không tự tạo số.
    public struct EarlierSnapshot: Sendable {
        public let periodID: String
        public let label: String
        public let total: Double
        /// CASA cuối kỳ theo khách hàng, khoá `mis|cif`.
        public let values: [String: Double]
        public func value(for c: CustomerSummary) -> Double? { values[c.id] }
    }

    public func earlierSnapshot(periodID: String? = nil, mis: String? = nil) -> EarlierSnapshot? {
        let month = PeriodID.month(of: periodID ?? currentPeriodID)
        guard let p = latest(inMonth: month), p.hasAvg == false,
              let prev = previous(ofMonth: month),
              let p2 = PeriodID.before(prev, of: periods) else { return nil }
        let scope: String? = role == .staff ? viewScopeMis : mis
        let r = Calculator.compute(p2, mis: scope, previous: nil)
        return EarlierSnapshot(periodID: p2.id, label: PeriodID.casaLabel(p2.id), total: r.totals.end,
                               values: Dictionary(r.customers.map { ($0.id, $0.end) }, uniquingKeysWith: +))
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
        formerEmployees = snap.formerEmployees
        periods = snap.periods.sorted { $0.id < $1.id }
        audit = snap.audit
        cache = [:]
        if !months.contains(currentPeriodID) { currentPeriodID = months.last ?? "" }
    }

    // MARK: Ghi dữ liệu (kiểm quyền)

    private func require(_ ok: Bool, _ what: String) throws {
        if !ok { throw CasaError.notAllowed(what) }
    }

    /// Nhập file thành bản số liệu của **ngày dữ liệu** (đọc ở cột 5 của file, `DataDate.find`).
    /// Các bản ngày khác trong tháng được giữ; cùng ngày thì thay bản cũ (giao diện phải hỏi xác nhận trước).
    @discardableResult
    public func importPeriod(dataDate id: String, unit: SourceUnit, fileName: String, result: ValidationResult) async throws -> Period {
        try require(role.canManageData, "nhập dữ liệu")
        guard id.count == 10, PeriodID.isValid(id) else {
            throw CasaError.server("Không xác định được ngày báo cáo (câu “Đến ngày …” hoặc cột 5 của file) — không thể nhập.")
        }
        guard !result.rows.isEmpty else { throw CasaError.noValidRows }
        let p = Period(id: id, unit: unit, fileName: fileName, importedAt: Clock.nowString(), isDemo: false,
                       hasAvg: false, excluded: result.stats.err + result.stats.dup, rows: result.rows)
        try await repo.savePeriod(p)
        upsertLocal([p])
        currentPeriodID = PeriodID.month(of: id)
        await log("Nhập \(p.rows.count) dòng — bản ngày \(PeriodID.dayLabel(id)) (\(p.label)) từ \(fileName)")
        return p
    }

    public func deletePeriod(_ id: String) async throws {
        try require(role.canManageData, "xoá kỳ báo cáo")
        try await repo.deletePeriod(id)
        periods.removeAll { $0.id == id }
        cache = [:]
        if !months.contains(currentPeriodID) { currentPeriodID = months.last ?? "" }
        await log("Xoá bản \(PeriodID.dayLabel(id)) (\(PeriodID.label(id)))")
    }

    /// Nạp 2 kỳ DEMO; không đụng tới kỳ đã có dữ liệu thật. Trả về các kỳ đã nạp.
    @discardableResult
    public func loadDemo() async throws -> [Period] {
        try require(role.canManageData, "nạp dữ liệu DEMO")
        // Không bao giờ đẩy dữ liệu giả lập lên Supabase thật.
        guard isDemoMode else { throw CasaError.server("Đang kết nối Supabase thật — không nạp dữ liệu DEMO.") }
        let real = Set(periods.filter { !$0.isDemo }.map { PeriodID.month(of: $0.id) })
        let demo = DemoData.periods(employees: employees.isEmpty ? DefaultEmployees.all : employees)
            .filter { !real.contains(PeriodID.month(of: $0.id)) }
        guard !demo.isEmpty else { throw CasaError.server("Các kỳ DEMO trùng kỳ dữ liệu thật — không nạp để tránh ghi đè.") }
        for p in demo { try await repo.savePeriod(p) }
        upsertLocal(demo)
        currentPeriodID = PeriodID.month(of: demo.last!.id)
        await log("Nạp dữ liệu DEMO")
        return demo
    }

    /// Kỳ DEMO định nạp (để giao diện hỏi xác nhận).
    public var demoPeriodsToLoad: [String] {
        let real = Set(periods.filter { !$0.isDemo }.map { PeriodID.month(of: $0.id) })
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
        formerEmployees.removeAll { $0.mis == mis }
        cache = [:]
        await log("Cập nhật danh mục chuyên viên: \(mis)")
    }

    public func removeEmployee(_ mis: String) async throws {
        try require(role.canManageEmployees, "sửa danh mục cán bộ")
        let previous = employees
        let list = employees.filter { $0.mis != mis }
        try await repo.saveEmployees(list, previous: previous)
        employees = list
        // Giữ họ tên cho báo cáo các kỳ cũ ngay, không phải đợi tải lại.
        if let gone = previous.first(where: { $0.mis == mis }), !formerEmployees.contains(where: { $0.mis == mis }) {
            formerEmployees.append(gone)
        }
        cache = [:]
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
        if let last = file.periods.map(\.id).max() { currentPeriodID = PeriodID.month(of: last) }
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
