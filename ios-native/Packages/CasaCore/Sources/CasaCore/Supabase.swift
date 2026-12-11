import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Cấu hình & phiên đăng nhập

public struct SupabaseConfig: Equatable, Sendable {
    public let url: URL
    /// Khoá publishable / anon – được phép nằm trong app. Không bao giờ dùng khoá service_role.
    public let anonKey: String

    public init(url: URL, anonKey: String) {
        self.url = url
        self.anonKey = anonKey
    }

    /// Đọc từ Info.plist (SUPABASE_URL, SUPABASE_ANON_KEY). Trả `nil` khi chưa cấu hình.
    public init?(info: [String: Any]?) {
        guard let raw = info?["SUPABASE_URL"] as? String,
              let key = info?["SUPABASE_ANON_KEY"] as? String,
              !key.isEmpty, raw.hasPrefix("https://"),
              let url = URL(string: raw) else { return nil }
        self.init(url: url, anonKey: key)
    }
}

public struct AuthSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var userID: String
    public var email: String

    public init(accessToken: String, refreshToken: String, expiresAt: Date, userID: String, email: String) {
        self.accessToken = accessToken; self.refreshToken = refreshToken
        self.expiresAt = expiresAt; self.userID = userID; self.email = email
    }

    public var isExpired: Bool { expiresAt.timeIntervalSinceNow < 60 }
}

/// Nơi giữ phiên đăng nhập (app dùng Keychain; test dùng bộ nhớ).
public protocol SessionStorage: AnyObject {
    func load() -> AuthSession?
    func save(_ session: AuthSession?)
}

public final class MemorySessionStorage: SessionStorage {
    public var session: AuthSession?
    public init(_ session: AuthSession? = nil) { self.session = session }
    public func load() -> AuthSession? { session }
    public func save(_ session: AuthSession?) { self.session = session }
}

// MARK: - Gửi HTTP

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await withCheckedThrowingContinuation { cont in
            URLSession.shared.dataTask(with: request) { data, response, error in
                if let error {
                    cont.resume(throwing: CasaError.server("Không kết nối được máy chủ: \(error.localizedDescription)"))
                } else if let http = response as? HTTPURLResponse {
                    cont.resume(returning: (data ?? Data(), http))
                } else {
                    cont.resume(throwing: CasaError.server("Máy chủ trả lời không hợp lệ."))
                }
            }.resume()
        }
    }
}

// MARK: - Client

/// Client REST tối giản cho Supabase Auth + PostgREST (không cần SDK, chạy được cả trên Linux để test).
public final class SupabaseClient: @unchecked Sendable {
    public let config: SupabaseConfig
    let transport: HTTPTransport
    let storage: SessionStorage
    public private(set) var session: AuthSession?

    public init(config: SupabaseConfig, transport: HTTPTransport = URLSessionTransport(), storage: SessionStorage) {
        self.config = config
        self.transport = transport
        self.storage = storage
        self.session = storage.load()
    }

    // MARK: Auth

    public func signIn(email: String, password: String) async throws -> AuthSession {
        let body = try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        let s = try await tokenRequest(grant: "password", body: body)
        setSession(s)
        return s
    }

    private let refreshLock = NSLock()
    private var refreshTask: Task<Void, Error>?

    /// Làm mới token khi sắp hết hạn. Nhiều yêu cầu cùng lúc dùng chung MỘT lần làm mới
    /// (Supabase xoay vòng refresh token: gửi token cũ lần 2 sẽ bị từ chối và văng đăng nhập).
    public func refreshIfNeeded() async throws {
        guard let current = session else { throw CasaError.server("Phiên đăng nhập đã hết. Hãy đăng nhập lại.") }
        guard current.isExpired else { return }
        let task: Task<Void, Error> = refreshLock.withLock {
            if let t = refreshTask { return t }
            let t = Task { [self] in
                defer { refreshLock.withLock { refreshTask = nil } }
                try await performRefresh(current)
            }
            refreshTask = t
            return t
        }
        try await task.value
    }

    private struct RefreshRejected: Error {}

    private func performRefresh(_ current: AuthSession) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": current.refreshToken])
        do {
            setSession(try await tokenRequest(grant: "refresh_token", body: body))
        } catch is RefreshRejected {
            // Máy chủ từ chối refresh token → phải đăng nhập lại.
            setSession(nil)
            throw CasaError.server("Phiên đăng nhập đã hết. Hãy đăng nhập lại.")
        }
        // Lỗi mạng / máy chủ tạm lỗi: giữ phiên, báo lỗi để thử lại sau (không đăng xuất người dùng).
    }

    public func signOut() async {
        if let s = session {
            var req = URLRequest(url: config.url.appendingPathComponent("auth/v1/logout"))
            req.httpMethod = "POST"
            req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await transport.send(req)
        }
        setSession(nil)
    }

    func setSession(_ s: AuthSession?) {
        session = s
        storage.save(s)
    }

    private func tokenRequest(grant: String, body: Data) async throws -> AuthSession {
        var comps = URLComponents(url: config.url.appendingPathComponent("auth/v1/token"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "grant_type", value: grant)]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        let (data, resp) = try await transport.send(req)
        guard (200..<300).contains(resp.statusCode) else {
            if grant == "refresh_token", (400..<500).contains(resp.statusCode) { throw RefreshRejected() }
            throw Self.error(from: data, status: resp.statusCode)
        }
        struct TokenResponse: Decodable {
            let access_token: String
            let refresh_token: String
            let expires_in: Double?
            let expires_at: Double?
            struct User: Decodable { let id: String; let email: String? }
            let user: User
        }
        let t = try JSONDecoder().decode(TokenResponse.self, from: data)
        let exp = t.expires_at.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(t.expires_in ?? 3600)
        return AuthSession(accessToken: t.access_token, refreshToken: t.refresh_token, expiresAt: exp,
                           userID: t.user.id, email: t.user.email ?? "")
    }

    // MARK: PostgREST

    /// Gửi yêu cầu tới `/rest/v1/<path>` kèm token đăng nhập.
    @discardableResult
    public func rest(_ method: String, _ path: String, query: [URLQueryItem] = [], json: Any? = nil,
                     prefer: String? = nil) async throws -> Data {
        try await refreshIfNeeded()
        var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(session?.accessToken ?? config.anonKey)", forHTTPHeaderField: "Authorization")
        if let json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let (data, resp) = try await transport.send(req)
        if resp.statusCode == 401 {
            setSession(nil)
            throw CasaError.server("Phiên đăng nhập đã hết. Hãy đăng nhập lại.")
        }
        guard (200..<300).contains(resp.statusCode) else { throw Self.error(from: data, status: resp.statusCode) }
        return data
    }

    public func select<T: Decodable>(_ table: String, _ type: T.Type, query: [URLQueryItem]) async throws -> [T] {
        let data = try await rest("GET", table, query: query)
        return try JSONDecoder().decode([T].self, from: data)
    }

    public func rpc(_ function: String, params: [String: Any]) async throws {
        try await rest("POST", "rpc/" + function, json: params)
    }

    /// Đổi lỗi máy chủ sang câu tiếng Việt dễ hiểu.
    static func error(from data: Data, status: Int) -> CasaError {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (obj["error_code"] as? String) ?? (obj["error"] as? String) ?? (obj["code"] as? String) ?? ""
        let msg = (obj["msg"] as? String) ?? (obj["error_description"] as? String) ?? (obj["message"] as? String) ?? ""
        if code == "invalid_credentials" || code == "invalid_grant" || msg.lowercased().contains("invalid login") {
            return .server("Email hoặc mật khẩu không đúng.")
        }
        if code == "42501" || status == 403 {
            return .server("Bạn không có quyền thực hiện thao tác này.")
        }
        if code == "over_request_rate_limit" || status == 429 {
            return .server("Thao tác quá nhiều lần. Hãy thử lại sau ít phút.")
        }
        if !msg.isEmpty { return .server(msg) }
        return .server("Máy chủ báo lỗi (\(status)).")
    }
}

// MARK: - Hồ sơ người dùng

public struct UserProfile: Equatable, Sendable {
    public let role: Role
    public let mis: String?
}

extension SupabaseClient {
    /// Vai trò & MISCODE của người đang đăng nhập (bảng user_roles).
    public func fetchProfile() async throws -> UserProfile {
        struct Row: Decodable { let role: String; let miscode: String? }
        guard let uid = session?.userID else { throw CasaError.server("Chưa đăng nhập.") }
        let rows = try await select("user_roles", Row.self, query: [
            URLQueryItem(name: "select", value: "role,miscode"),
            URLQueryItem(name: "user_id", value: "eq.\(uid)"),
        ])
        guard let r = rows.first, let role = Role(rawValue: r.role) else {
            throw CasaError.server("Tài khoản chưa được cấp vai trò. Liên hệ quản trị viên chi nhánh.")
        }
        if role == .staff, (r.miscode ?? "").isEmpty {
            throw CasaError.server("Tài khoản STAFF chưa được gắn MISCODE. Liên hệ quản trị viên.")
        }
        return UserProfile(role: role, mis: r.miscode)
    }

    /// Gửi yêu cầu xoá tài khoản (Apple mục 5.1.1(v)).
    public func requestAccountDeletion(reason: String) async throws {
        try await rest("POST", "account_deletion_requests",
                       json: ["email": session?.email ?? "", "reason": reason],
                       prefer: "return=minimal")
    }
}
