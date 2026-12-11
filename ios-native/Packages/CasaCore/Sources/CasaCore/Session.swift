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
    @ObservationIgnored public let config: SupabaseConfig?
    @ObservationIgnored let client: SupabaseClient?
    @ObservationIgnored let demoDirectory: URL

    public var isServerConfigured: Bool { config != nil }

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
        guard let client, client.session != nil else { state = .signedOut; return }
        do { try await activateOnline(client) }
        catch { await client.signOut(); state = .signedOut }
    }

    public func signIn(email rawEmail: String, password: String) async throws {
        guard let client else { throw CasaError.notConfigured }
        let email = TextNorm.trim(rawEmail).lowercased()
        guard email.contains("@"), !password.isEmpty else { throw CasaError.server("Nhập email và mật khẩu.") }
        _ = try await client.signIn(email: email, password: password)
        do { try await activateOnline(client) }
        catch { await client.signOut(); throw error }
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
        let repo = try LocalRepository(directory: demoDirectory)
        let store = CasaStore(repository: repo, role: .admin, myMis: nil, isDemoMode: true)
        try await store.reload()
        if store.periods.isEmpty { try await store.loadDemo() }
        email = nil
        state = .active(store)
    }

    public func signOut() async {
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
