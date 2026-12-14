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
    @ObservationIgnored public let config: SupabaseConfig?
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
                       miscode rawMis: String, note rawNote: String) async throws -> SignUpResult {
        guard let client else { throw CasaError.notConfigured }
        let input = try SignUpInput.validate(email: rawEmail, password: password, confirm: confirm,
                                             fullName: rawName, miscode: rawMis, note: rawNote)
        let outcome = try await client.signUp(email: input.email, password: input.password, fullName: input.fullName,
                                              miscode: input.miscode, note: input.note)
        guard outcome == .signedIn else { return .confirmEmail }
        do {
            try await activateOnline(client)
            return .active
        } catch {
            await client.signOut()
            return .pendingApproval
        }
    }

    // MARK: Duyệt tài khoản (ADMIN, dữ liệu thật)

    public func accountRequests() async throws -> [AccountRequest] {
        guard let client, store?.role == .admin, store?.isDemoMode == false else { throw CasaError.notConfigured }
        return try await client.accountRequests()
    }

    public func approveAccount(_ r: AccountRequest, role: Role, miscode: String?) async throws {
        guard let client, store?.role == .admin else { throw CasaError.server("Chỉ ADMIN được duyệt tài khoản.") }
        if role == .staff, (miscode ?? "").isEmpty { throw CasaError.server("STAFF phải gắn MISCODE.") }
        try await client.approveAccount(userID: r.user_id, role: role, miscode: miscode)
        await store?.log("Duyệt tài khoản \(r.email) – \(role.rawValue)")
    }

    public func rejectAccount(_ r: AccountRequest) async throws {
        guard let client, store?.role == .admin else { throw CasaError.server("Chỉ ADMIN được từ chối tài khoản.") }
        try await client.rejectAccount(userID: r.user_id)
        await store?.log("Từ chối tài khoản \(r.email)")
    }

    private func activateOnline(_ client: SupabaseClient) async throws {
        try await client.refreshIfNeeded()
        let profile = try await client.fetchProfile()
        let store = CasaStore(repository: SupabaseRepository(client: client), role: profile.role,
                              myMis: profile.mis, isDemoMode: false)
        try await store.reload()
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
