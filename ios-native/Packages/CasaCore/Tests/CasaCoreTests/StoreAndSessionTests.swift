import XCTest
@testable import CasaCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("casa-test-\(UUID().uuidString)")
}

/// Ngày giả lập theo giờ máy (12:00) để thử nhập ở nhiều ngày khác nhau.
func day(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone.current
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: s + " 12:00")!
}

private func validResult(_ rows: [CasaRow]) -> ValidationResult {
    var s = ImportStats(); s.total = rows.count + 2; s.ok = rows.count; s.err = 1; s.dup = 1
    return ValidationResult(rows: rows, status: [], stats: s)
}

@MainActor
final class StoreTests: XCTestCase {
    func testLocalRepositoryPersistsAcrossReload() async throws {
        let dir = tempDir()
        let store = CasaStore(repository: try LocalRepository(directory: dir), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        XCTAssertEqual(store.employees, DefaultEmployees.all)
        XCTAssertTrue(store.periods.isEmpty)

        let p = try await store.importPeriod(dataDate: "2026-12-10", unit: .dong, fileName: "t12.xlsx",
                                             result: validResult([CasaRow(mis: "D19961009", cif: "C1", gl: "421100000", end: 2e9)]))
        XCTAssertEqual(p.id, "2026-12-10", "mã bản = ngày dữ liệu")
        XCTAssertEqual(p.excluded, 2)
        XCTAssertFalse(p.hasAvg)
        XCTAssertEqual(store.currentPeriodID, "2026-12")

        // Mở lại từ đĩa: dữ liệu vẫn còn, không mất khi chuyển kỳ.
        let again = CasaStore(repository: try LocalRepository(directory: dir), role: .admin, myMis: nil, isDemoMode: true)
        try await again.reload()
        XCTAssertEqual(again.periods.map(\.id), ["2026-12-10"])
        XCTAssertEqual(again.currentPeriodID, "2026-12")
        XCTAssertEqual(again.periods[0].rows.count, 1)
        XCTAssertTrue(again.audit.contains { $0.action.contains("Nhập 1 dòng — bản ngày 10/12/2026 (Tháng 12/2026)") })
    }

    func testDemoNeverOverwritesRealPeriod() async throws {
        let store = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        try await store.importPeriod(dataDate: "2026-11-15", unit: .dong, fileName: "that.xlsx", result: validResult([CasaRow(mis: "D19961009", cif: "C1", end: 1)]))
        XCTAssertEqual(store.demoPeriodsToLoad, ["2026-10"])
        let loaded = try await store.loadDemo()
        XCTAssertEqual(loaded.map(\.id), ["2026-10"])
        XCTAssertFalse(store.latest(inMonth: "2026-11")!.isDemo, "tháng có dữ liệu thật giữ nguyên")
        XCTAssertTrue(store.period("2026-10")!.isDemo)
    }

    func testPermissionsAreEnforcedInStoreNotJustUI() async throws {
        let repo = try LocalRepository(directory: tempDir())
        let manager = CasaStore(repository: repo, role: .manager, myMis: nil, isDemoMode: false)
        try await manager.reload()
        do {
            try await manager.importPeriod(dataDate: "2026-12-10", unit: .dong, fileName: "x", result: validResult([CasaRow(mis: "D19961009", cif: "C", end: 1)]))
            XCTFail("MANAGER không được nhập dữ liệu")
        } catch { XCTAssertEqual(error as? CasaError, .notAllowed("nhập dữ liệu")) }
        do { try await manager.upsertEmployee(mis: "D12345678", name: "A"); XCTFail() } catch {}
        XCTAssertTrue(Role.manager.canExport)
        XCTAssertFalse(Role.staff.canExport)
    }

    func testStaffOnlySeesOwnData() async throws {
        let repo = try LocalRepository(directory: tempDir())
        let admin = CasaStore(repository: repo, role: .admin, myMis: nil, isDemoMode: true)
        try await admin.reload()
        try await admin.loadDemo()

        let staff = CasaStore(repository: repo, role: .staff, myMis: "D01800420", isDemoMode: false)
        try await staff.reload()
        let r = try XCTUnwrap(staff.report())
        XCTAssertFalse(r.customers.isEmpty)
        XCTAssertTrue(r.customers.allSatisfy { $0.mis == "D01800420" })
        XCTAssertEqual(staff.visibleEmployees.map(\.mis), ["D01800420"])
        // STAFF xin báo cáo của người khác vẫn chỉ nhận dữ liệu của mình.
        let other = try XCTUnwrap(staff.report(mis: "D19961009"))
        XCTAssertTrue(other.customers.allSatisfy { $0.mis == "D01800420" })
    }

    func testEmployeeValidationAndBackupRoundTrip() async throws {
        let store = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        do { try await store.upsertEmployee(mis: "X1", name: "A"); XCTFail() } catch { XCTAssertEqual(error as? CasaError, .invalidMiscode) }
        do { try await store.upsertEmployee(mis: "D12345678", name: " "); XCTFail() } catch { XCTAssertEqual(error as? CasaError, .missingName) }
        try await store.upsertEmployee(mis: "d12345678", name: "Trần Mới")
        XCTAssertEqual(store.name("D12345678"), "Trần Mới")
        try await store.removeEmployee("D12345678")
        XCTAssertFalse(store.employees.contains { $0.mis == "D12345678" })
        XCTAssertEqual(store.name("D12345678"), "Trần Mới", "kỳ cũ vẫn hiện họ tên ngay sau khi xoá")
        XCTAssertEqual(store.formerEmployees.map(\.mis), ["D12345678"])

        try await store.loadDemo()
        // Cán bộ có số liệu nhưng đã ngừng hoạt động vẫn có trong danh sách chọn (ghi "đã nghỉ").
        let gone = try XCTUnwrap(store.report()?.staff.first?.mis)
        try await store.removeEmployee(gone)
        XCTAssertTrue(store.isFormer(gone))
        XCTAssertTrue(store.staffChoices().contains { $0.mis == gone })
        XCTAssertFalse(store.visibleEmployees.contains { $0.mis == gone })
        try await store.upsertEmployee(mis: gone, name: "Quay lại")
        XCTAssertFalse(store.isFormer(gone))
        let backup = try await store.backupData()
        let fresh = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await fresh.reload()
        let n = try await fresh.restore(try BackupFile.decode(backup))
        XCTAssertEqual(n, 2)
        XCTAssertEqual(fresh.periods.map(\.id), ["2026-10", "2026-11"])
        XCTAssertEqual(fresh.report()?.totals.end, store.report()?.totals.end)
    }

    func testImportRequiresDataDate() async throws {
        let store = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        for bad in ["", "2026-12", "2026-13-01"] {
            do {
                try await store.importPeriod(dataDate: bad, unit: .dong, fileName: "x", result: validResult([CasaRow(mis: "D19961009", cif: "C", end: 1)]))
                XCTFail("phải từ chối ngày '\(bad)'")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("cột 5"))
            }
        }
    }

    /// Cùng kịch bản đã thử trên bản web: nhập 28/11, 02/12, 11/12, nhập lại 11/12, xoá bản mới nhất.
    func testDailySnapshotsMonthlyReportUsesLatest() async throws {
        let store = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        func file(_ c1: Double) -> ValidationResult {
            validResult([CasaRow(mis: "D19961009", cif: "C1", acct: "T1", gl: "421100000", end: c1),
                         CasaRow(mis: "D01800420", cif: "C2", acct: "T2", gl: "421100000", end: 5e8)])
        }
        try await store.importPeriod(dataDate: "2026-11-28", unit: .dong, fileName: "nov28", result: file(1e9))
        XCTAssertEqual(store.report()?.totals.end, 1500)
        XCTAssertTrue(store.report()!.noBase)

        try await store.importPeriod(dataDate: "2026-12-02", unit: .dong, fileName: "dec02", result: file(1.5e9))
        XCTAssertEqual(store.currentPeriodID, "2026-12")
        XCTAssertEqual(store.report()?.totals.end, 2000)
        XCTAssertEqual(store.report()?.totals.diff, 500)
        XCTAssertEqual(store.report()?.baseLabel, "CASA ngày 28/11/2026")
        XCTAssertNil(store.earlierSnapshot(), "chưa có file trước nữa thì không có cột thứ 3")

        try await store.importPeriod(dataDate: "2026-12-11", unit: .dong, fileName: "dec11", result: file(2e9))
        XCTAssertEqual(store.report()?.totals.end, 2500, "báo cáo tháng dùng bản mới nhất")
        XCTAssertEqual(store.report()?.totals.diff, 500, "kỳ trước = file tải lên ngay trước (02/12)")
        XCTAssertEqual(store.report()?.baseLabel, "CASA ngày 02/12/2026")
        XCTAssertEqual(store.earlierSnapshot()?.periodID, "2026-11-28", "kỳ thứ 3 = file trước nữa")
        XCTAssertEqual(store.snapshots(inMonth: "2026-12").map(\.id), ["2026-12-11", "2026-12-02"], "giữ cả hai bản")

        try await store.importPeriod(dataDate: "2026-12-11", unit: .dong, fileName: "dec11b", result: file(3e9))
        XCTAssertEqual(store.snapshots(inMonth: "2026-12").map(\.id), ["2026-12-11", "2026-12-02"], "cùng ngày thì thay bản cũ")
        XCTAssertEqual(store.report()?.totals.end, 3500)
        XCTAssertEqual(store.months, ["2026-11", "2026-12"])

        try await store.deletePeriod("2026-12-11")
        XCTAssertEqual(store.currentPeriodID, "2026-12")
        XCTAssertEqual(store.currentPeriod?.id, "2026-12-02", "xoá bản mới nhất thì quay về bản trước")
        XCTAssertEqual(store.report()?.totals.end, 2000)

        // Bản cũ trong tháng 11 vẫn xem được qua báo cáo tháng 11.
        XCTAssertEqual(store.report(periodID: "2026-11")?.periodID, "2026-11-28")
    }

    func testDeletePeriodMovesCurrentSelection() async throws {
        let store = CasaStore(repository: try LocalRepository(directory: tempDir()), role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        try await store.loadDemo()
        XCTAssertEqual(store.currentPeriodID, "2026-11")
        try await store.deletePeriod("2026-11")
        XCTAssertEqual(store.currentPeriodID, "2026-10")
        XCTAssertEqual(store.periods.count, 1)
    }
}

/// Máy chủ giả: ghi lại yêu cầu, trả lời theo đường dẫn.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    var requests: [URLRequest] = []
    var handler: (URLRequest) -> (Int, Any)
    init(handler: @escaping (URLRequest) -> (Int, Any)) { self.handler = handler }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = handler(request)
        let data = try JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed])
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
final class SessionTests: XCTestCase {
    let config = SupabaseConfig(url: URL(string: "https://demo-project.supabase.co")!, anonKey: "sb_publishable_test")

    func tokenBody() -> [String: Any] {
        ["access_token": "AT", "refresh_token": "RT", "expires_in": 3600,
         "user": ["id": "u-1", "email": "chinh@example.com"]]
    }

    func testSignInLoadsRoleAndDataFromServer() async throws {
        let t = MockTransport { req in
            let path = req.url!.path
            if path.hasSuffix("/auth/v1/token") { return (200, self.tokenBody()) }
            if path.hasSuffix("/rest/v1/user_roles") { return (200, [["role": "STAFF", "miscode": "D01800420", "branch_id": "b-cn01"]]) }
            if path.hasSuffix("/rest/v1/rpc/is_super") { return (200, false) }
            if path.hasSuffix("/rest/v1/branches") { return (200, [["id": "b-cn01", "code": "CN01", "name": "Chi nhánh Một", "active": true]]) }
            if path.hasSuffix("/rest/v1/employees") {
                return (200, [["miscode": "D01800420", "full_name": "Hàn Đức Vũ", "active": true],
                              ["miscode": "D09999999", "full_name": "Cán Bộ Đã Nghỉ", "active": false]])
            }
            if path.hasSuffix("/rest/v1/reporting_periods") {
                return (200, [["id": "2026-12", "source_file": "t12.xlsx", "source_unit": "dong", "is_demo": false,
                               "has_avg": false, "excluded_rows": 2, "imported_at": "2026-12-10T08:05:09.123+00:00"]])
            }
            if path.hasSuffix("/rest/v1/casa_records") {
                return (200, [["period_id": "2026-12", "miscode": "D01800420", "cif": "C1", "customer_name": "KH 1",
                               "account_no": "A1", "product_type": NSNull(), "gl_code": "421100000",
                               "casa_avg": NSNull(), "casa_end": 4e8]])
            }
            if path.hasSuffix("/rest/v1/audit_logs") {
                return (200, [["action": "Nhập kỳ", "detail": ["role": "ADMIN", "rows": 250, "demo": false], "created_at": "2026-12-10T08:05:09+00:00"],
                              ["action": "Đăng nhập", "detail": NSNull(), "created_at": "2026-12-10T08:00:00+00:00"]])
            }
            return (404, ["message": "không có"])
        }
        let storage = MemorySessionStorage()
        let session = SessionController(config: config, storage: storage, transport: t, demoDirectory: tempDir())
        try await session.signIn(email: " Chinh@Example.com ", password: "mat-khau")

        let store = try XCTUnwrap(session.store)
        XCTAssertEqual(store.role, .staff)
        XCTAssertEqual(store.myMis, "D01800420")
        XCTAssertFalse(store.isDemoMode)
        XCTAssertEqual(store.periods.first?.rows.first?.end, 4e8)
        XCTAssertEqual(store.report()?.totals.end, 400)
        XCTAssertEqual(store.employees.map(\.mis), ["D01800420"], "chỉ cán bộ đang hoạt động trong danh mục")
        XCTAssertEqual(store.name("D09999999"), "Cán Bộ Đã Nghỉ", "kỳ cũ vẫn hiện tên cán bộ đã nghỉ")
        XCTAssertEqual(store.audit.count, 2, "detail có số/boolean không làm mất nhật ký")
        XCTAssertEqual(store.audit.last?.role, "ADMIN")
        XCTAssertEqual(storage.session?.accessToken, "AT", "phiên được lưu để mở lại app")
        XCTAssertEqual(session.email, "chinh@example.com")

        let login = t.requests[0]
        XCTAssertEqual(login.url?.query, "grant_type=password")
        XCTAssertEqual(login.value(forHTTPHeaderField: "apikey"), "sb_publishable_test")
        let body = try JSONSerialization.jsonObject(with: login.httpBody!) as! [String: String]
        XCTAssertEqual(body["email"], "chinh@example.com")
        let rest = t.requests.first { $0.url!.path.hasSuffix("/rest/v1/user_roles") }!
        XCTAssertEqual(rest.value(forHTTPHeaderField: "Authorization"), "Bearer AT")
        XCTAssertTrue(rest.url!.query!.contains("user_id=eq.u-1"))
    }

    func testWrongPasswordGivesVietnameseMessage() async {
        let t = MockTransport { _ in (400, ["code": 400, "error_code": "invalid_credentials", "msg": "Invalid login credentials"]) }
        let session = SessionController(config: config, storage: MemorySessionStorage(), transport: t, demoDirectory: tempDir())
        do {
            try await session.signIn(email: "a@b.vn", password: "sai")
            XCTFail()
        } catch {
            XCTAssertEqual(error.localizedDescription, "Email hoặc mật khẩu không đúng.")
        }
        if case .active = session.state { XCTFail("không được vào app") }
    }

    func testAccountWithoutRoleIsRejectedAndSignedOut() async {
        let t = MockTransport { req in
            if req.url!.path.hasSuffix("/auth/v1/token") { return (200, self.tokenBody()) }
            if req.url!.path.hasSuffix("/user_roles") { return (200, [[String: Any]]()) }
            return (200, [String: Any]())
        }
        let storage = MemorySessionStorage()
        let session = SessionController(config: config, storage: storage, transport: t, demoDirectory: tempDir())
        do { try await session.signIn(email: "a@b.vn", password: "x"); XCTFail() } catch {
            XCTAssertTrue(error.localizedDescription.contains("chưa được cấp vai trò"))
        }
        XCTAssertNil(storage.session)
    }

    func testImportUsesSingleTransactionRPC() async throws {
        let t = MockTransport { req in
            if req.url!.path.hasSuffix("/rpc/import_period") { return (200, [String: Any]()) }
            return (200, [String: Any]())
        }
        let storage = MemorySessionStorage(AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "u", email: "e"))
        let repo = SupabaseRepository(client: SupabaseClient(config: config, transport: t, storage: storage))
        let p = Period(id: "2026-12", unit: .dong, fileName: "f.xlsx", importedAt: "", isDemo: false, hasAvg: false, excluded: 1,
                       rows: [CasaRow(mis: "D1", cif: "C", cname: "KH", acct: "A", gl: "421100000", end: 5)])
        try await repo.savePeriod(p)
        XCTAssertEqual(t.requests.count, 1)
        let body = try JSONSerialization.jsonObject(with: t.requests[0].httpBody!) as! [String: Any]
        let payload = body["p"] as! [String: Any]
        XCTAssertEqual(payload["id"] as? String, "2026-12")
        XCTAssertEqual(payload["has_avg"] as? Bool, false)
        let rows = payload["rows"] as! [[String: Any]]
        XCTAssertTrue(rows[0]["avg"] is NSNull)
        XCTAssertEqual(rows[0]["end"] as? Double, 5)
    }

    func testDemoModeWorksWithoutServer() async throws {
        let session = SessionController(config: nil, storage: MemorySessionStorage(), demoDirectory: tempDir())
        XCTAssertFalse(session.isServerConfigured)
        do { try await session.signIn(email: "a@b.vn", password: "x"); XCTFail() } catch { XCTAssertEqual(error as? CasaError, .notConfigured) }
        try await session.startDemo()
        let store = try XCTUnwrap(session.store)
        XCTAssertTrue(store.isDemoMode)
        XCTAssertEqual(store.periods.map(\.id), ["2026-10", "2026-11"])
        store.switchDemoRole(.staff, mis: "D19961009")
        XCTAssertEqual(store.role, .staff)
        XCTAssertTrue(store.report()!.customers.allSatisfy { $0.mis == "D19961009" })
        await session.signOut()
        if case .signedOut = session.state {} else { XCTFail() }
    }

    func testConfigFromInfoPlist() {
        XCTAssertNil(SupabaseConfig(info: [:]))
        XCTAssertNil(SupabaseConfig(info: ["SUPABASE_URL": "http://x.supabase.co", "SUPABASE_ANON_KEY": "k"]))
        XCTAssertNil(SupabaseConfig(info: ["SUPABASE_URL": "https://x.supabase.co", "SUPABASE_ANON_KEY": ""]))
        XCTAssertEqual(SupabaseConfig(info: ["SUPABASE_URL": "https://x.supabase.co", "SUPABASE_ANON_KEY": "k"])?.anonKey, "k")
    }
}

final class ThreePeriodTests: XCTestCase {
    private func period(_ id: String, _ amts: [Double?]) -> Period {
        let rows = amts.enumerated().compactMap { i, a in
            a.map { CasaRow(mis: "D19961009", cif: "DEMO\(i)", cname: "KH DEMO \(i)", acct: "T\(i)", type: "", gl: "421100000", avg: nil, end: $0) }
        }
        return Period(id: id, unit: .trieu, fileName: "t.xlsx", importedAt: "x", isDemo: true, hasAvg: false, excluded: 0, rows: rows)
    }

    func testLabelsAndThirdSnapshot() {
        let oct = period("2026-10-31", [1000, 2000, nil])
        let nov = period("2026-11-30", [1500, 1000, 300])
        let dec = period("2026-12-11", [2000, 500, 400])
        let r = Calculator.compute(dec, mis: nil, previous: nov)
        XCTAssertEqual(r.baseLabel, "CASA ngày 30/11/2026")
        XCTAssertEqual(r.baseShort, "ngày 30/11/2026")
        XCTAssertEqual(r.basePeriodID, "2026-11-30")
        XCTAssertEqual(Calculator.compute(dec, mis: nil, previous: period("2026-11", [1])).baseLabel, "CASA CK 11/2026")
        XCTAssertEqual(PeriodID.casaLabel("2026-10-31"), "CASA ngày 31/10/2026")
        // Kỳ thứ 3 = bản mới nhất của tháng liền trước kỳ trước
        let periods = [oct, nov, dec]
        let prev = PeriodID.base(forMonth: "2026-12", of: periods)
        XCTAssertEqual(prev?.id, "2026-11-30")
        XCTAssertEqual(PeriodID.before(prev!.id, of: periods)?.id, "2026-10-31")
        // Có thêm file ngày 05/12 → kỳ trước của tháng 12 là 05/12, kỳ thứ 3 là 30/11
        let dec5 = period("2026-12-05", [1800, 600, 350])
        let ps2 = [oct, nov, dec5, dec]
        XCTAssertEqual(PeriodID.base(forMonth: "2026-12", of: ps2)?.id, "2026-12-05")
        XCTAssertEqual(PeriodID.before("2026-12-05", of: ps2)?.id, "2026-11-30")
    }
}

final class DemoIsolationTests: XCTestCase {
    private func p(_ id: String, demo: Bool) -> Period {
        Period(id: id, unit: .dong, fileName: "", importedAt: "", isDemo: demo, hasAvg: false, excluded: 0,
               rows: [CasaRow(mis: "D1", cif: "C1", gl: "421100000", end: 1)])
    }

    func testRealDataNeverComparedWithDemo() {
        let ps = [p("2026-10", demo: true), p("2026-11", demo: true), p("2026-11-30", demo: false), p("2026-12-05", demo: false)]
        XCTAssertNil(PeriodID.base(forMonth: "2026-11", of: ps), "bản thật đầu tiên không lấy bản DEMO làm kỳ trước")
        XCTAssertEqual(PeriodID.base(forMonth: "2026-12", of: ps)?.id, "2026-11-30")
        XCTAssertEqual(PeriodID.before(ps[1], of: ps)?.id, "2026-10", "DEMO vẫn so với DEMO")
    }

    @MainActor
    func testCannotLoadDemoIntoSupabase() async throws {
        let repo = try LocalRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let store = CasaStore(repository: repo, role: .admin, myMis: nil, isDemoMode: false)
        do { _ = try await store.loadDemo(); XCTFail("phải chặn") } catch {}
    }
}

final class RefreshTests: XCTestCase {
    let config = SupabaseConfig(url: URL(string: "https://demo-project.supabase.co")!, anonKey: "sb_publishable_test")
    let expired = AuthSession(accessToken: "OLD", refreshToken: "RT1", expiresAt: Date().addingTimeInterval(-10), userID: "u", email: "e")

    func testConcurrentRefreshUsesOneRequest() async throws {
        let lock = NSLock(); var calls = 0
        let t = MockTransport { req in
            if req.url!.path.hasSuffix("/auth/v1/token") {
                let n: Int = lock.withLock { calls += 1; return calls }
                // Token xoay vòng: lần gửi thứ 2 với RT1 sẽ bị từ chối
                if n > 1 { return (400, ["error": "invalid_grant", "error_description": "Refresh Token Already Used"]) }
                Thread.sleep(forTimeInterval: 0.05)
                return (200, ["access_token": "NEW", "refresh_token": "RT2", "expires_in": 3600, "user": ["id": "u", "email": "e"]])
            }
            return (200, [Any]())
        }
        let c = SupabaseClient(config: config, transport: t, storage: MemorySessionStorage(expired))
        try await withThrowingTaskGroup(of: Void.self) { g in
            for _ in 0..<5 { g.addTask { try await c.refreshIfNeeded() } }
            try await g.waitForAll()
        }
        XCTAssertEqual(calls, 1, "5 yêu cầu cùng lúc chỉ làm mới 1 lần")
        XCTAssertEqual(c.session?.accessToken, "NEW")
    }

    func testNetworkErrorKeepsSession() async {
        struct Offline: Error {}
        final class Down: HTTPTransport, @unchecked Sendable {
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw Offline() }
        }
        let c = SupabaseClient(config: config, transport: Down(), storage: MemorySessionStorage(expired))
        do { try await c.refreshIfNeeded(); XCTFail() } catch {}
        XCTAssertNotNil(c.session, "mất mạng không làm văng đăng nhập")
    }

    func testRejectedRefreshSignsOut() async {
        let t = MockTransport { _ in (400, ["error": "invalid_grant"]) }
        let c = SupabaseClient(config: config, transport: t, storage: MemorySessionStorage(expired))
        do { try await c.refreshIfNeeded(); XCTFail() } catch {}
        XCTAssertNil(c.session)
    }

    @MainActor
    func testRestorePreservesSessionOnNetworkErrorAndRecovers() async {
        struct Offline: Error {}
        var online = false
        let valid = AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "u-1", email: "a@b.vn")
        let storage = MemorySessionStorage(valid)
        final class SwitchTransport: HTTPTransport, @unchecked Sendable {
            var isOnline: () -> Bool
            init(_ isOnline: @escaping () -> Bool) { self.isOnline = isOnline }
            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                guard isOnline() else { throw Offline() }
                let path = request.url!.path
                let body: Any
                if path.hasSuffix("/rest/v1/user_roles") { body = [["role": "ADMIN", "miscode": NSNull(), "branch_id": "b-cn01"]] }
                else if path.hasSuffix("/rest/v1/employees") { body = [["miscode": "D19961009", "full_name": "Nguyễn Thị Chinh"]] }
                else { body = [Any]() }
                let data = try JSONSerialization.data(withJSONObject: body)
                return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
        }
        let session = SessionController(config: config, storage: storage, transport: SwitchTransport { online }, demoDirectory: tempDir())
        await session.restore()
        if case .signedOut = session.state {} else { XCTFail("mất mạng phải về signedOut") }
        XCTAssertNotNil(storage.load(), "mất mạng không được xoá phiên trong Keychain")
        XCTAssertTrue(session.hasSavedSession)
        XCTAssertNotNil(session.restoreError)

        online = true
        await session.restore()
        XCTAssertNotNil(session.store, "khi có mạng lại phải khôi phục thẳng mà không cần nhập mật khẩu")
        XCTAssertNil(session.restoreError)
    }

    @MainActor
    func testRestoreClearsSessionWhenUnauthorizedOrRoleRevoked() async {
        let valid = AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "u-1", email: "a@b.vn")
        // 1. Máy chủ trả 401 khi lấy hồ sơ
        let s1 = MemorySessionStorage(valid)
        let t401 = MockTransport { _ in (401, ["message": "JWT expired"]) }
        let c1 = SessionController(config: config, storage: s1, transport: t401, demoDirectory: tempDir())
        await c1.restore()
        XCTAssertNil(s1.load())
        XCTAssertFalse(c1.hasSavedSession)
        XCTAssertNotNil(c1.restoreError)

        // 2. Tài khoản bị thu hồi vai trò (user_roles rỗng)
        let s2 = MemorySessionStorage(valid)
        let tNoRole = MockTransport { req in
            if req.url!.path.hasSuffix("/rest/v1/user_roles") { return (200, [[String: Any]]()) }
            return (200, [String: Any]())
        }
        let c2 = SessionController(config: config, storage: s2, transport: tNoRole, demoDirectory: tempDir())
        await c2.restore()
        XCTAssertNil(s2.load())
        XCTAssertFalse(c2.hasSavedSession)
        XCTAssertTrue(c2.restoreError?.contains("chưa được cấp vai trò") == true)
    }
}

@MainActor
final class SignUpTests: XCTestCase {
    let config = SupabaseConfig(url: URL(string: "https://demo-project.supabase.co")!, anonKey: "sb_publishable_test")
    func dir() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    func testInputValidation() throws {
        let ok = try SignUpInput.validate(email: " Moi@Demo.VN ", password: "abc12345", confirm: "abc12345",
                                          fullName: " Cán Bộ Mới ", miscode: " d01800420 ", note: "")
        XCTAssertEqual(ok, SignUpInput(email: "moi@demo.vn", password: "abc12345", fullName: "Cán Bộ Mới", miscode: "D01800420", note: nil))
        XCTAssertThrowsError(try SignUpInput.validate(email: "x@y.vn", password: "abcdefgh", confirm: "abcdefgh", fullName: "Ab", miscode: "", note: ""), "mật khẩu không có số")
        XCTAssertThrowsError(try SignUpInput.validate(email: "x@y.vn", password: "abc12345", confirm: "abc12346", fullName: "Ab", miscode: "", note: ""), "không khớp")
        XCTAssertThrowsError(try SignUpInput.validate(email: "xy.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: ""), "email")
        XCTAssertThrowsError(try SignUpInput.validate(email: "x@y.vn", password: "abc12345", confirm: "abc12345", fullName: "", miscode: "", note: ""), "họ tên")
        XCTAssertThrowsError(try SignUpInput.validate(email: "x@y.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "D0;1", note: ""), "MISCODE")
    }

    func testSignUpPendingApproval() async throws {
        var signupBody: [String: Any] = [:]
        let t = MockTransport { req in
            let path = req.url!.path
            if path.hasSuffix("/auth/v1/signup") {
                signupBody = (try? JSONSerialization.jsonObject(with: req.httpBody!)) as? [String: Any] ?? [:]
                return (200, ["access_token": "AT", "refresh_token": "RT", "expires_in": 3600, "user": ["id": "u-new", "email": "moi@demo.vn"]])
            }
            if path.hasSuffix("/rest/v1/user_roles") { return (200, [Any]()) }
            if path.hasSuffix("/rest/v1/account_requests") { return (200, [["status": "PENDING"]]) }
            if path.hasSuffix("/auth/v1/logout") { return (204, [String: Any]()) }
            return (404, ["message": "?"])
        }
        let storage = MemorySessionStorage()
        let s = SessionController(config: config, storage: storage, transport: t, demoDirectory: dir())
        let r = try await s.signUp(email: "Moi@demo.vn", password: "abc12345", confirm: "abc12345",
                                   fullName: "Cán Bộ Mới", miscode: "d01800420", note: "PGD 1", branchID: "b-cn01")
        XCTAssertEqual(r, .pendingApproval)
        XCTAssertNil(s.store, "chưa được duyệt thì không vào app")
        XCTAssertNil(storage.session, "không giữ phiên của tài khoản chưa duyệt")
        XCTAssertEqual(signupBody["email"] as? String, "moi@demo.vn")
        let meta = signupBody["data"] as? [String: Any]
        XCTAssertEqual(meta?["full_name"] as? String, "Cán Bộ Mới")
        XCTAssertEqual(meta?["miscode"] as? String, "D01800420")
        XCTAssertEqual(meta?["note"] as? String, "PGD 1")
        XCTAssertNil(signupBody["role"], "app không tự gửi vai trò")
    }

    func testSignUpNeedsEmailConfirmationAndExisting() async throws {
        let t1 = MockTransport { _ in (200, ["id": "u-x", "email": "moi@demo.vn", "identities": [["id": "1"]]]) }
        let s1 = SessionController(config: config, storage: MemorySessionStorage(), transport: t1, demoDirectory: dir())
        let r = try await s1.signUp(email: "moi@demo.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: "", branchID: "b-cn01")
        XCTAssertEqual(r, .confirmEmail)

        let t2 = MockTransport { _ in (200, ["id": "u-x", "email": "moi@demo.vn", "identities": [Any]()]) }
        let s2 = SessionController(config: config, storage: MemorySessionStorage(), transport: t2, demoDirectory: dir())
        do { _ = try await s2.signUp(email: "moi@demo.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: "", branchID: "b-cn01"); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("đã có tài khoản")) }

        let t3 = MockTransport { _ in (422, ["code": 422, "error_code": "signup_disabled", "msg": "Signups not allowed for this instance"]) }
        let s3 = SessionController(config: config, storage: MemorySessionStorage(), transport: t3, demoDirectory: dir())
        do { _ = try await s3.signUp(email: "moi@demo.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: "", branchID: "b-cn01"); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("tắt chức năng mở tài khoản")) }
    }

    func testPendingLoginMessage() async {
        let t = MockTransport { req in
            let path = req.url!.path
            if path.hasSuffix("/auth/v1/token") { return (200, ["access_token": "AT", "refresh_token": "RT", "expires_in": 3600, "user": ["id": "u-new", "email": "moi@demo.vn"]]) }
            if path.hasSuffix("/rest/v1/user_roles") { return (200, [Any]()) }
            if path.hasSuffix("/rest/v1/account_requests") { return (200, [["status": "PENDING"]]) }
            return (204, [String: Any]())
        }
        let s = SessionController(config: config, storage: MemorySessionStorage(), transport: t, demoDirectory: dir())
        do { try await s.signIn(email: "moi@demo.vn", password: "abc12345"); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("chờ quản trị viên duyệt")) }
    }

    func testApproveSendsRPC() async throws {
        let t = MockTransport { _ in (204, [String: Any]()) }
        let c = SupabaseClient(config: config, transport: t, storage: MemorySessionStorage(
            AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "admin", email: "a@b.vn")))
        try await c.approveAccount(userID: "u-new", role: .staff, miscode: "D01800420")
        let req = t.requests.last!
        XCTAssertTrue(req.url!.path.hasSuffix("/rest/v1/rpc/approve_account"))
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        XCTAssertEqual(body["p_user"] as? String, "u-new")
        XCTAssertEqual(body["p_role"] as? String, "STAFF")
        XCTAssertEqual(body["p_miscode"] as? String, "D01800420")
    }

    func testImportPayloadJSONEscapingAndTimeoutError() async throws {
        let t = MockTransport { _ in (200, [String: Any]()) }
        let storage = MemorySessionStorage(AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "u", email: "e"))
        let repo = SupabaseRepository(client: SupabaseClient(config: config, transport: t, storage: storage))
        let p = Period(id: "2026-12-11", unit: .dong, fileName: "f\"\\a\nb.xlsx", importedAt: "", isDemo: false, hasAvg: false, excluded: 0,
                       rows: [CasaRow(mis: "D01800420", cif: "C1", cname: "Công ty \"A\" &\nB", acct: "", type: "", gl: "421100000", avg: nil, end: 123456.75)])
        try await repo.savePeriod(p)
        XCTAssertEqual(t.requests[0].timeoutInterval, 120)
        let body = try JSONSerialization.jsonObject(with: t.requests[0].httpBody!) as! [String: Any]
        let payload = body["p"] as! [String: Any]
        XCTAssertEqual(payload["file"] as? String, "f\"\\a\nb.xlsx")
        let rows = payload["rows"] as! [[String: Any]]
        XCTAssertEqual(rows[0]["cname"] as? String, "Công ty \"A\" &\nB")
        XCTAssertEqual(rows[0]["end"] as? Double, 123456.75)
        XCTAssertTrue(rows[0]["avg"] is NSNull)
        XCTAssertNil(rows[0]["acct"], "trường chữ rỗng được lược bỏ để giảm dung lượng gửi")

        let errData = try JSONSerialization.data(withJSONObject: ["code": "57014", "message": "canceling statement due to statement timeout"])
        let msg = SupabaseClient.error(from: errData, status: 500).localizedDescription
        XCTAssertTrue(msg.contains("quá thời gian"), msg)
    }
}

@MainActor
final class BranchTests: XCTestCase {
    let config = SupabaseConfig(url: URL(string: "https://demo-project.supabase.co")!, anonKey: "sb_publishable_test")
    let valid = AuthSession(accessToken: "AT", refreshToken: "RT", expiresAt: Date().addingTimeInterval(3600), userID: "u-1", email: "qt@demo.vn")
    func dir() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    private func query(_ r: URLRequest, _ name: String) -> String? {
        URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Máy chủ giả: 2 chi nhánh, mỗi chi nhánh một bản số liệu riêng (lọc theo branch_id trong truy vấn).
    private func server(isSuper: Bool, ownBranch: String = "b1") -> MockTransport {
        MockTransport { [self] req in
            let path = req.url!.path
            let br = query(req, "branch_id")?.replacingOccurrences(of: "eq.", with: "")
            switch true {
            case path.hasSuffix("/rest/v1/user_roles"): return (200, [["role": "ADMIN", "miscode": NSNull(), "branch_id": ownBranch]])
            case path.hasSuffix("/rpc/is_super"): return (200, isSuper)
            case path.hasSuffix("/rest/v1/branches"):
                return (200, [["id": "b1", "code": "CN01", "name": "Chi nhánh Một", "active": true],
                              ["id": "b2", "code": "CN02", "name": "Chi nhánh Hai", "active": true]])
            case path.hasSuffix("/rest/v1/employees"): return (200, [["miscode": "D0000000" + (br == "b2" ? "2" : "1"), "full_name": "CB \(br ?? "?")"]])
            case path.hasSuffix("/rest/v1/reporting_periods"):
                return (200, [["id": br == "b2" ? "2026-12-12" : "2026-12-09", "source_file": "f", "source_unit": "dong", "is_demo": false, "has_avg": false]])
            case path.hasSuffix("/rest/v1/casa_records"):
                return (200, [["period_id": br == "b2" ? "2026-12-12" : "2026-12-09", "miscode": "D00000001", "cif": "C-\(br ?? "?")", "casa_end": br == "b2" ? 2_000_000 : 1_000_000]])
            default: return (200, [Any]())
            }
        }
    }

    func testStaffBranchLoadsOnlyOwnBranchWithFilter() async throws {
        let t = server(isSuper: false, ownBranch: "b2")
        let s = SessionController(config: config, storage: MemorySessionStorage(valid), transport: t, demoDirectory: dir())
        await s.restore()
        XCTAssertEqual(s.branch?.code, "CN02")
        XCTAssertFalse(s.isSuper)
        XCTAssertEqual(s.store?.periods.map(\.id), ["2026-12-12"])
        for table in ["employees", "reporting_periods", "casa_records", "audit_logs"] {
            let r = t.requests.first { $0.url!.path.hasSuffix("/rest/v1/\(table)") }
            XCTAssertEqual(r.flatMap { query($0, "branch_id") }, "eq.b2", "\(table) phải lọc theo chi nhánh")
        }
        do { _ = try await s.accountRequests(); XCTFail("chỉ quản trị tổng xem yêu cầu") } catch {}
        do { try await s.switchBranch(to: "b1"); XCTFail("không phải quản trị tổng thì không đổi chi nhánh") } catch {}
    }

    func testSuperSwitchesBranch() async throws {
        UserDefaults.standard.removeObject(forKey: "casa.super.branch")
        let t = server(isSuper: true, ownBranch: "b1")
        let s = SessionController(config: config, storage: MemorySessionStorage(valid), transport: t, demoDirectory: dir())
        await s.restore()
        XCTAssertTrue(s.isSuper)
        XCTAssertEqual(s.branches.count, 2)
        XCTAssertEqual(s.branch?.id, "b1")
        XCTAssertEqual(s.store?.report()?.totals.end, 1, "triệu đồng")
        try await s.switchBranch(to: "b2")
        XCTAssertEqual(s.branch?.name, "Chi nhánh Hai")
        XCTAssertEqual(s.store?.periods.map(\.id), ["2026-12-12"])
        XCTAssertEqual(s.store?.report()?.totals.end, 2, "triệu đồng")
        // Mở lại app: nhớ chi nhánh đã chọn
        let s2 = SessionController(config: config, storage: MemorySessionStorage(valid), transport: server(isSuper: true), demoDirectory: dir())
        await s2.restore()
        XCTAssertEqual(s2.branch?.id, "b2")
        UserDefaults.standard.removeObject(forKey: "casa.super.branch")
    }

    func testWritesCarryBranch() async throws {
        let t = MockTransport { _ in (201, [Any]()) }
        let c = SupabaseClient(config: config, transport: t, storage: MemorySessionStorage(valid))
        let repo = SupabaseRepository(client: c, branchID: "b2")
        try await repo.savePeriod(Period(id: "2026-12-12", unit: .dong, fileName: "f", importedAt: "", isDemo: false, hasAvg: false,
                                         excluded: 0, rows: [CasaRow(mis: "D00000001", cif: "C1", gl: "421100000", end: 5)]))
        let p = try JSONSerialization.jsonObject(with: t.requests.last!.httpBody!) as! [String: Any]
        XCTAssertEqual((p["p"] as? [String: Any])?["branch_id"] as? String, "b2")
        try await repo.saveEmployees([Employee(mis: "D00000001", name: "A")], previous: [])
        let emps = try JSONSerialization.jsonObject(with: t.requests.last!.httpBody!) as! [[String: Any]]
        XCTAssertEqual(emps.first?["branch_id"] as? String, "b2")
        XCTAssertEqual(query(t.requests.last!, "on_conflict"), "branch_id,miscode", "khoá theo chi nhánh")
        let n = t.requests.count
        try await repo.saveEmployees([Employee(mis: "D00000001", name: "A"), Employee(mis: "D00000002", name: "B")],
                                     previous: [Employee(mis: "D00000001", name: "A")])
        let sent = try JSONSerialization.jsonObject(with: t.requests.last!.httpBody!) as! [[String: Any]]
        XCTAssertEqual(sent.map { $0["miscode"] as? String }, ["D00000002"], "chỉ gửi cán bộ mới/đổi tên")
        XCTAssertEqual(t.requests.count, n + 1)
        try await repo.appendAudit(AuditEntry(t: "", role: "ADMIN", action: "x"))
        let a = try JSONSerialization.jsonObject(with: t.requests.last!.httpBody!) as! [String: Any]
        XCTAssertEqual(a["branch_id"] as? String, "b2")
        try await repo.deletePeriod("2026-12-12")
        XCTAssertEqual(query(t.requests.last!, "branch_id"), "eq.b2", "xoá chỉ trong chi nhánh")
    }

    func testSignUpSendsBranchAndRequiresIt() async throws {
        var meta: [String: Any] = [:]
        let t = MockTransport { req in
            if req.url!.path.hasSuffix("/auth/v1/signup") {
                meta = ((try? JSONSerialization.jsonObject(with: req.httpBody!)) as? [String: Any])?["data"] as? [String: Any] ?? [:]
                return (200, ["id": "u", "email": "x@y.vn", "identities": [["id": "1"]]])
            }
            if req.url!.path.hasSuffix("/rest/v1/branches") {
                XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer sb_publishable_test", "chưa đăng nhập: dùng khoá publishable")
                return (200, [["id": "b1", "code": "CN01", "name": "Một", "active": true]])
            }
            return (404, [String: Any]())
        }
        let s = SessionController(config: config, storage: MemorySessionStorage(), transport: t, demoDirectory: dir())
        let list = try await s.signUpBranches()
        XCTAssertEqual(list.map(\.code), ["CN01"])
        do { _ = try await s.signUp(email: "x@y.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: "", branchID: nil); XCTFail() }
        catch { XCTAssertTrue(error.localizedDescription.contains("chi nhánh")) }
        _ = try await s.signUp(email: "x@y.vn", password: "abc12345", confirm: "abc12345", fullName: "Ab", miscode: "", note: "", branchID: "b1")
        XCTAssertEqual(meta["branch_id"] as? String, "b1")
    }

    func testValidateBranch() throws {
        XCTAssertTrue(try SessionController.validateBranch(code: " cn-05 ", name: " Chi nhánh Năm ") == ("CN-05", "Chi nhánh Năm"))
        XCTAssertThrowsError(try SessionController.validateBranch(code: "CN 05", name: "Năm"))
        XCTAssertThrowsError(try SessionController.validateBranch(code: "CN05", name: "N"))
    }
}
