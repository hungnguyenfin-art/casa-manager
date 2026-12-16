import Foundation
import Observation

/// Điều phối đăng nhập: Supabase (dữ liệu thật) hoặc chế độ DEMO trên máy.
@MainActor
@Observable
public final class SessionController {
    public enum State {
        case loading
        case signedOut
        case active(CasaStore)
    }

    public private(set) var state: State = .loading
    public private(set) var email: String?
    public private(set) var restoreError: String?
    /// Chi nhánh đang xem (dữ liệu thật).
    public private(set) var branch: Branch?
    /// Quản trị tổng: xem mọi chi nhánh, quản lý danh sách chi nhánh, duyệt tài khoản.
    public private(set) var isSuper = false
    /// Danh sách chi nhánh (quản trị tổng: tất cả, kể cả đã ẩn).
    public private(set) var branches: [Branch] = []
    @ObservationIgnored public let config: SupabaseConfig?
    /// Chi nhánh quản trị tổng chọn xem lần trước.
    @ObservationIgnored private let lastBranchKey = "casa.super.branch"
    @ObservationIgnored let client: SupabaseClient?
    @ObservationIgnored let demoDirectory: URL

    public var isServerConfigured: Bool { config != nil }
    public var hasSavedSession: Bool { client?.session != nil }

    public init(config: SupabaseConfig?, storage: SessionStorage, transport: HTTPTransport = URLSessionTransport(),
                demoDirectory: URL) {
        self.config = config
        self.client = config.map { SupabaseClient(config: $0, transport: transport, storage: storage) }
        self.demoDirectory = demoDirectory
    }

    public var store: CasaStore? {
        if case .active(let s) = state { return s }
        return nil
    }

    /// Mở app: khôi phục phiên đã đăng nhập (nếu còn).
    public func restore() async {
        restoreError = nil
        guard let client, client.session != nil else { state = .signedOut; return }
        do { try await activateOnline(client) }
        catch {
            // Chỉ đăng xuất khi máy chủ từ chối phiên (401 / refresh bị từ chối) hoặc tài khoản bị thu hồi vai trò.
            // Lỗi mất mạng / máy chủ tạm thời: giữ phiên trong Keychain để thử kết nối lại khi có mạng.
            if client.session == nil || Self.isAuthRejected(error) {
                await client.signOut()
            }
            restoreError = error.localizedDescription
            state = .signedOut
        }
    }

    private static func isAuthRejected(_ error: Error) -> Bool {
        if case .authRejected = error as? CasaError { return true }
        return false
    }

    public func signIn(email rawEmail: String, password: String) async throws {
        restoreError = nil
        guard let client else { throw CasaError.notConfigured }
        let email = TextNorm.trim(rawEmail).lowercased()
        guard email.contains("@"), !password.isEmpty else { throw CasaError.server("Nhập email và mật khẩu.") }
        _ = try await client.signIn(email: email, password: password)
        do { try await activateOnline(client) }
        catch { await client.signOut(); throw error }
    }

    public enum SignUpResult: Equatable, Sendable {
        /// Cần mở email xác nhận trước.
        case confirmEmail
        /// Đã tạo, đang chờ ADMIN duyệt.
        case pendingApproval
        /// Đã có quyền ngay (vd ADMIN đã duyệt sẵn) – đã vào app.
        case active
    }

    /// Mở tài khoản mới. Tài khoản mới không có quyền xem số liệu tới khi ADMIN duyệt.
    public func signUp(email rawEmail: String, password: String, confirm: String, fullName rawName: String,
                       miscode rawMis: String, note rawNote: String, branchID: String?) async throws -> SignUpResult {
        guard let client else { throw CasaError.notConfigured }
        let input = try SignUpInput.validate(email: rawEmail, password: password, confirm: confirm,
                                             fullName: rawName, miscode: rawMis, note: rawNote)
        guard let branchID, !branchID.isEmpty else { throw CasaError.server("Chọn chi nhánh của bạn.") }
        let outcome = try await client.signUp(email: input.email, password: input.password, fullName: input.fullName,
                                              miscode: input.miscode, note: input.note, branchID: branchID)
        guard outcome == .signedIn else { return .confirmEmail }
        do {
            try await activateOnline(client)
            return .active
        } catch {
            await client.signOut()
            return .pendingApproval
        }
    }

    /// Chi nhánh đang hoạt động cho màn đăng ký (chưa đăng nhập).
    public func signUpBranches() async throws -> [Branch] {
        guard let client else { throw CasaError.notConfigured }
        return try await client.publicBranches()
    }

    // MARK: Duyệt tài khoản (chỉ quản trị tổng, dữ liệu thật)

    private func requireSuper(_ what: String) throws -> SupabaseClient {
        guard let client, isSuper, store?.isDemoMode == false else {
            throw CasaError.server("Chỉ quản trị tổng được \(what).")
        }
        return client
    }

    public func accountRequests() async throws -> [AccountRequest] {
        try await requireSuper("xem yêu cầu mở tài khoản").accountRequests()
    }

    /// Danh mục cán bộ của một chi nhánh (chọn MISCODE khi duyệt STAFF).
    public func employees(ofBranch id: String) async throws -> [Employee] {
        try await requireSuper("xem danh mục chi nhánh khác").employees(branchID: id)
    }

    public func approveAccount(_ r: AccountRequest, role: Role, miscode: String?, branchID: String?) async throws {
        let client = try requireSuper("duyệt tài khoản")
        guard let branchID, !branchID.isEmpty else { throw CasaError.server("Chọn chi nhánh cho tài khoản.") }
        if role == .staff, (miscode ?? "").isEmpty { throw CasaError.server("STAFF phải gắn MISCODE.") }
        try await client.approveAccount(userID: r.user_id, role: role, miscode: miscode, branchID: branchID)
        let bn = branches.first { $0.id == branchID }?.name ?? ""
        await superLog("Duyệt tài khoản \(r.email) – \(role.rawValue)\(bn.isEmpty ? "" : " – \(bn)")", branchID: branchID)
    }

    /// Quyền đang có của tài khoản đã duyệt (điền sẵn khi cập nhật quyền).
    public func grantedRole(of r: AccountRequest) async throws -> SupabaseClient.GrantedRole? {
        try await requireSuper("xem quyền tài khoản").grantedRole(userID: r.user_id)
    }

    public func rejectAccount(_ r: AccountRequest) async throws {
        let client = try requireSuper("từ chối tài khoản")
        try await client.rejectAccount(userID: r.user_id)
        await superLog("Từ chối tài khoản \(r.email)", branchID: r.branch_id)
    }

    /// Nhật ký thao tác của quản trị tổng ghi vào chi nhánh được tác động (không phải chi nhánh đang mở).
    private func superLog(_ action: String, branchID target: String?) async {
        guard let store else { return }
        guard let target, target != branch?.id, let client else { await store.log(action); return }
        try? await SupabaseRepository(client: client, branchID: target)
            .appendAudit(AuditEntry(t: Clock.nowString(), role: store.role.rawValue, action: action))
    }

    // MARK: Chi nhánh (quản trị tổng)

    /// Đổi chi nhánh đang xem: tải lại toàn bộ số liệu của chi nhánh đó.
    public func switchBranch(to id: String) async throws {
        guard let client, isSuper else { throw CasaError.server("Chỉ quản trị tổng được đổi chi nhánh.") }
        try await activateOnline(client, branchOverride: id)
        UserDefaults.standard.set(id, forKey: lastBranchKey)
    }

    public func createBranch(code rawCode: String, name rawName: String) async throws {
        let client = try requireSuper("tạo chi nhánh")
        let (code, name) = try Self.validateBranch(code: rawCode, name: rawName)
        let b = try await client.createBranch(code: code, name: name)
        branches = try await client.branches()
        await superLog("Tạo chi nhánh \(b.title)", branchID: b.id)
    }

    public func updateBranch(_ b: Branch) async throws {
        let client = try requireSuper("sửa chi nhánh")
        let (code, name) = try Self.validateBranch(code: b.code, name: b.name)
        var nb = b; nb.code = code; nb.name = name
        try await client.updateBranch(nb)
        branches = try await client.branches()
        if branch?.id == nb.id { branch = nb }
        await superLog("Sửa chi nhánh \(nb.title)\(nb.active ? "" : " (ẩn)")", branchID: nb.id)
    }

    /// Mã: chữ in hoa, số, "-" hoặc "_" (tối đa 20); tên 2–120 ký tự.
    public static func validateBranch(code rawCode: String, name rawName: String) throws -> (String, String) {
        let code = TextNorm.trim(rawCode).uppercased()
        let name = TextNorm.trim(rawName)
        guard (1...20).contains(code.count), code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            throw CasaError.server("Mã chi nhánh chỉ gồm chữ, số, \"-\" hoặc \"_\" (tối đa 20 ký tự), ví dụ CN01.")
        }
        guard (2...120).contains(name.count) else { throw CasaError.server("Nhập tên chi nhánh (2–120 ký tự).") }
        return (code, name)
    }

    private func activateOnline(_ client: SupabaseClient, branchOverride: String? = nil) async throws {
        try await client.refreshIfNeeded()
        let profile = try await client.fetchProfile()
        var list: [Branch] = []
        if profile.isSuper {
            list = try await client.branches()
        } else if let own = try? await client.branches() {
            list = own.filter { $0.id == profile.branchID }
        }
        // Quản trị tổng: chi nhánh vừa chọn → chi nhánh xem lần trước → chi nhánh của tài khoản → chi nhánh đầu tiên.
        var branchID = profile.branchID
        if profile.isSuper {
            let remembered = UserDefaults.standard.string(forKey: lastBranchKey)
            let wanted = [branchOverride, remembered, profile.branchID].compactMap { $0 }
            branchID = wanted.first { id in list.contains { $0.id == id } } ?? list.first?.id
        }
        guard let branchID else { throw CasaError.authRejected("Tài khoản chưa được gắn chi nhánh. Liên hệ quản trị viên.") }
        let store = CasaStore(repository: SupabaseRepository(client: client, branchID: branchID), role: profile.role,
                              myMis: profile.mis, isDemoMode: false)
        try await store.reload()
        isSuper = profile.isSuper
        branches = list
        branch = list.first { $0.id == branchID }
        email = client.session?.email
        state = .active(store)
    }

    /// Dùng thử với dữ liệu DEMO lưu trên máy, chọn vai trò trong Cài đặt.
    public func startDemo() async throws {
        restoreError = nil
        let repo = try LocalRepository(directory: demoDirectory)
        let store = CasaStore(repository: repo, role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        if store.periods.isEmpty { try await store.loadDemo() }
        email = nil
        branch = nil; branches = []; isSuper = false
        state = .active(store)
    }

    public func signOut() async {
        restoreError = nil
        if let s = store, s.isDemoMode {
            state = .signedOut
            return
        }
        await client?.signOut()
        email = nil
        branch = nil
        branches = []
        isSuper = false
        state = .signedOut
    }

    /// Xoá toàn bộ dữ liệu DEMO trên máy.
    public func resetDemoData() throws {
        try LocalRepository(directory: demoDirectory).wipe()
    }

    public func requestAccountDeletion(reason: String) async throws {
        guard let client, client.session != nil else { throw CasaError.notConfigured }
        try await client.requestAccountDeletion(reason: reason)
        await store?.log("Yêu cầu xoá tài khoản")
    }
}

/// Kiểm tra dữ liệu form mở tài khoản (trước khi gửi lên máy chủ).
public struct SignUpInput: Equatable, Sendable {
    public let email: String
    public let password: String
    public let fullName: String
    public let miscode: String?
    public let note: String?

    public static func validate(email rawEmail: String, password: String, confirm: String, fullName rawName: String,
                                miscode rawMis: String, note rawNote: String) throws -> SignUpInput {
        let email = TextNorm.trim(rawEmail).lowercased()
        let name = TextNorm.trim(rawName)
        let mis = TextNorm.trim(rawMis).uppercased()
        let note = TextNorm.trim(rawNote)
        guard name.count >= 2 else { throw CasaError.server("Nhập họ và tên.") }
        guard name.count <= 120 else { throw CasaError.server("Họ tên quá dài.") }
        let parts = email.split(separator: "@")
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !email.contains(" ") else {
            throw CasaError.server("Email không hợp lệ.")
        }
        guard password.count >= 8, password.contains(where: \.isLetter), password.contains(where: \.isNumber) else {
            throw CasaError.server("Mật khẩu cần ít nhất 8 ký tự, có cả chữ và số.")
        }
        guard password == confirm else { throw CasaError.server("Hai lần nhập mật khẩu không khớp.") }
        if !mis.isEmpty, !(3...20).contains(mis.count) || !mis.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            throw CasaError.server("MISCODE chỉ gồm chữ và số (3–20 ký tự), ví dụ D01800420.")
        }
        guard note.count <= 300 else { throw CasaError.server("Ghi chú tối đa 300 ký tự.") }
        return SignUpInput(email: email, password: password, fullName: name,
                           miscode: mis.isEmpty ? nil : mis, note: note.isEmpty ? nil : note)
    }
}
