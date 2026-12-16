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
                    let ns = error as NSError
                    if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut {
                        cont.resume(throwing: CasaError.server("Máy chủ phản hồi quá lâu (hết thời gian chờ). Kiểm tra mạng rồi thử lại."))
                    } else {
                        cont.resume(throwing: CasaError.server("Không kết nối được máy chủ: \(error.localizedDescription)"))
                    }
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

    public enum SignUpOutcome: Equatable, Sendable {
        /// Supabase bật xác nhận email: người dùng mở email để kích hoạt rồi mới đăng nhập được.
        case confirmEmail
        /// Tài khoản đã tạo và đăng nhập được (chưa có quyền tới khi ADMIN duyệt).
        case signedIn
    }

    /// Mở tài khoản mới (`/auth/v1/signup`). Họ tên / MISCODE / ghi chú đi kèm trong user metadata;
    /// máy chủ (trigger `handle_new_user`) chép sang `account_requests` để ADMIN duyệt.
    public func signUp(email: String, password: String, fullName: String, miscode: String?, note: String?,
                       branchID: String? = nil) async throws -> SignUpOutcome {
        var meta: [String: Any] = ["full_name": fullName]
        if let branchID, !branchID.isEmpty { meta["branch_id"] = branchID }
        if let miscode, !miscode.isEmpty { meta["miscode"] = miscode }
        if let note, !note.isEmpty { meta["note"] = note }
        var req = URLRequest(url: config.url.appendingPathComponent("auth/v1/signup"))
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: ["email": email, "password": password, "data": meta])
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        let (data, resp) = try await transport.send(req)
        guard (200..<300).contains(resp.statusCode) else { throw Self.signUpError(from: data, status: resp.statusCode) }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if obj["access_token"] != nil {
            struct R: Decodable {
                let access_token: String; let refresh_token: String; let expires_in: Double?; let expires_at: Double?
                struct U: Decodable { let id: String; let email: String? }
                let user: U
            }
            let t = try JSONDecoder().decode(R.self, from: data)
            let exp = t.expires_at.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(t.expires_in ?? 3600)
            setSession(AuthSession(accessToken: t.access_token, refreshToken: t.refresh_token, expiresAt: exp,
                                   userID: t.user.id, email: t.user.email ?? email))
            return .signedIn
        }
        // Supabase trả user không có danh tính khi email đã đăng ký (để không lộ email nào đã có tài khoản).
        if let ids = obj["identities"] as? [Any], ids.isEmpty {
            throw CasaError.server("Email này đã có tài khoản. Hãy đăng nhập, hoặc liên hệ quản trị viên nếu quên mật khẩu.")
        }
        return .confirmEmail
    }

    static func signUpError(from data: Data, status: Int) -> CasaError {
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (obj["error_code"] as? String) ?? (obj["code"] as? String) ?? ""
        let msg = ((obj["msg"] as? String) ?? (obj["message"] as? String) ?? "").lowercased()
        if code == "user_already_exists" || code == "email_exists" || msg.contains("already registered") {
            return .server("Email này đã có tài khoản. Hãy đăng nhập.")
        }
        if code == "signup_disabled" || msg.contains("signups not allowed") {
            return .server("Máy chủ đang tắt chức năng mở tài khoản. Liên hệ quản trị viên chi nhánh.")
        }
        if code == "weak_password" || msg.contains("password") {
            return .server("Mật khẩu chưa đủ mạnh: dùng ít nhất 8 ký tự, có chữ và số.")
        }
        if code == "email_address_invalid" || (msg.contains("invalid") && msg.contains("email")) {
            return .server("Email không hợp lệ.")
        }
        return error(from: data, status: status)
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
                     prefer: String? = nil, timeout: TimeInterval = 60) async throws -> Data {
        var body: Data?
        if let json {
            // JSONSerialization gặp NaN/vô cực sẽ ném NSException → app bị đóng, không bắt được bằng try.
            guard JSONSerialization.isValidJSONObject(json) else {
                throw CasaError.server("Dữ liệu gửi lên máy chủ có giá trị không hợp lệ (số NaN). Không gửi để tránh lỗi.")
            }
            body = try JSONSerialization.data(withJSONObject: json)
        }
        return try await restRaw(method, path, query: query, jsonBody: body, prefer: prefer, timeout: timeout)
    }

    @discardableResult
    public func restRaw(_ method: String, _ path: String, query: [URLQueryItem] = [], jsonBody: Data? = nil,
                        prefer: String? = nil, timeout: TimeInterval = 60) async throws -> Data {
        try await refreshIfNeeded()
        var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(session?.accessToken ?? config.anonKey)", forHTTPHeaderField: "Authorization")
        if let jsonBody {
            req.httpBody = jsonBody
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
        if code == "57014" || msg.lowercased().contains("statement timeout") {
            return .server("Máy chủ xử lý quá thời gian cho phép (file có quá nhiều dòng trong 1 lần gửi). Kiểm tra lại dữ liệu hoặc thử gửi lại.")
        }
        if code == "over_request_rate_limit" || status == 429 {
            return .server("Thao tác quá nhiều lần. Hãy thử lại sau ít phút.")
        }
        if !msg.isEmpty { return .server(msg) }
        return .server("Máy chủ báo lỗi (\(status)).")
    }
}

// MARK: - Hồ sơ người dùng

/// Yêu cầu mở tài khoản (bảng account_requests).
public struct AccountRequest: Decodable, Identifiable, Hashable, Sendable {
    public let user_id: String
    public let email: String
    public let full_name: String
    public let miscode: String?
    public let note: String?
    public let status: String
    public let created_at: String
    /// Chi nhánh người đăng ký chọn (nil: yêu cầu cũ / chi nhánh không hợp lệ).
    public var branch_id: String? = nil
    public var id: String { user_id }
    public var isPending: Bool { status == "PENDING" }
    public var statusTitle: String {
        switch status {
        case "PENDING": return "Chờ duyệt"
        case "APPROVED": return "Đã duyệt"
        case "REJECTED": return "Đã từ chối"
        default: return status
        }
    }
}

public struct UserProfile: Equatable, Sendable {
    public let role: Role
    public let mis: String?
    /// Chi nhánh của tài khoản.
    public var branchID: String? = nil
    /// Quản trị tổng: xem mọi chi nhánh, tạo chi nhánh, duyệt tài khoản.
    public var isSuper: Bool = false
}

/// Chi nhánh (bảng branches).
public struct Branch: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var code: String
    public var name: String
    public var active: Bool
    public init(id: String, code: String, name: String, active: Bool = true) {
        self.id = id; self.code = code; self.name = name; self.active = active
    }
    public var title: String { "\(name) (\(code))" }
}

extension SupabaseClient {
    /// Vai trò & MISCODE của người đang đăng nhập (bảng user_roles).
    public func fetchProfile() async throws -> UserProfile {
        struct Row: Decodable { let role: String; let miscode: String?; let branch_id: String? }
        guard let uid = session?.userID else { throw CasaError.server("Chưa đăng nhập.") }
        let rows = try await select("user_roles", Row.self, query: [
            URLQueryItem(name: "select", value: "role,miscode,branch_id"),
            URLQueryItem(name: "user_id", value: "eq.\(uid)"),
        ])
        guard let r = rows.first, let role = Role(rawValue: r.role) else {
            // Chưa có quyền: báo theo trạng thái yêu cầu mở tài khoản (nếu có).
            struct Req: Decodable { let status: String }
            let req = (try? await select("account_requests", Req.self, query: [
                URLQueryItem(name: "select", value: "status"),
                URLQueryItem(name: "user_id", value: "eq.\(uid)"),
            ]))?.first
            switch req?.status {
            case "PENDING": throw CasaError.authRejected("Tài khoản đang chờ quản trị viên duyệt. Bạn sẽ đăng nhập được sau khi được cấp quyền.")
            case "REJECTED": throw CasaError.authRejected("Yêu cầu mở tài khoản đã bị từ chối. Liên hệ quản trị viên chi nhánh.")
            default: throw CasaError.authRejected("Tài khoản chưa được cấp vai trò. Liên hệ quản trị viên chi nhánh.")
            }
        }
        if role == .staff, (r.miscode ?? "").isEmpty {
            throw CasaError.authRejected("Tài khoản STAFF chưa được gắn MISCODE. Liên hệ quản trị viên.")
        }
        let isSuper = (try? await rpcBool("is_super")) ?? false
        if !isSuper, (r.branch_id ?? "").isEmpty {
            throw CasaError.authRejected("Tài khoản chưa được gắn chi nhánh. Liên hệ quản trị viên.")
        }
        return UserProfile(role: role, mis: r.miscode, branchID: r.branch_id, isSuper: isSuper)
    }

    /// Gọi hàm SQL trả về true/false.
    func rpcBool(_ function: String) async throws -> Bool {
        let data = try await rest("POST", "rpc/" + function, json: [String: Any]())
        return (try? JSONDecoder().decode(Bool.self, from: data)) ?? false
    }

    // MARK: Chi nhánh

    /// Chi nhánh đang hoạt động – dùng ở màn đăng ký (chưa đăng nhập, khoá publishable).
    public func publicBranches() async throws -> [Branch] {
        var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/branches"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "select", value: "id,code,name,active"),
                            URLQueryItem(name: "active", value: "eq.true"),
                            URLQueryItem(name: "order", value: "name")]
        var req = URLRequest(url: comps.url!, timeoutInterval: 30)
        req.setValue(config.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(config.anonKey)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await transport.send(req)
        guard (200..<300).contains(resp.statusCode) else { throw Self.error(from: data, status: resp.statusCode) }
        return try JSONDecoder().decode([Branch].self, from: data)
    }

    /// Mọi chi nhánh người đăng nhập được xem (quản trị tổng: cả chi nhánh đã ẩn).
    public func branches() async throws -> [Branch] {
        try await select("branches", Branch.self, query: [
            URLQueryItem(name: "select", value: "id,code,name,active"),
            URLQueryItem(name: "order", value: "name"),
        ])
    }

    public func createBranch(code: String, name: String) async throws -> Branch {
        let data = try await rest("POST", "branches", json: ["code": code, "name": name],
                                  prefer: "return=representation")
        guard let b = try JSONDecoder().decode([Branch].self, from: data).first else {
            throw CasaError.server("Không tạo được chi nhánh.")
        }
        return b
    }

    public func updateBranch(_ b: Branch) async throws {
        try await rest("PATCH", "branches", query: [URLQueryItem(name: "id", value: "eq.\(b.id)")],
                       json: ["code": b.code, "name": b.name, "active": b.active], prefer: "return=minimal")
    }

    // MARK: Duyệt tài khoản mới (quản trị tổng)

    /// Danh mục cán bộ đang hoạt động của một chi nhánh (quản trị tổng chọn MISCODE khi duyệt STAFF).
    public func employees(branchID: String) async throws -> [Employee] {
        struct Row: Decodable { let miscode: String; let full_name: String }
        return try await select("employees", Row.self, query: [
            URLQueryItem(name: "select", value: "miscode,full_name"),
            URLQueryItem(name: "branch_id", value: "eq.\(branchID)"),
            URLQueryItem(name: "active", value: "eq.true"),
            URLQueryItem(name: "order", value: "miscode"),
        ]).map { Employee(mis: $0.miscode, name: $0.full_name) }
    }

    public func accountRequests() async throws -> [AccountRequest] {
        try await select("account_requests", AccountRequest.self, query: [
            URLQueryItem(name: "select", value: "user_id,email,full_name,miscode,note,status,created_at,branch_id"),
            URLQueryItem(name: "order", value: "created_at.desc"),
        ])
    }

    /// Quyền hiện tại của một tài khoản (quản trị tổng đọc được mọi dòng `user_roles`); nil nếu chưa được cấp.
    public struct GrantedRole: Decodable, Sendable {
        public let role: Role
        public let miscode: String?
        public let branch_id: String?
    }

    public func grantedRole(userID: String) async throws -> GrantedRole? {
        try await select("user_roles", GrantedRole.self, query: [
            URLQueryItem(name: "select", value: "role,miscode,branch_id"),
            URLQueryItem(name: "user_id", value: "eq.\(userID)"),
        ]).first
    }

    public func approveAccount(userID: String, role: Role, miscode: String?, branchID: String? = nil) async throws {
        var p: [String: Any] = ["p_user": userID, "p_role": role.rawValue]
        p["p_miscode"] = (miscode?.isEmpty == false) ? miscode! : NSNull()
        p["p_branch"] = (branchID?.isEmpty == false) ? branchID! : NSNull()
        try await rpc("approve_account", params: p)
    }

    public func rejectAccount(userID: String) async throws {
        try await rpc("reject_account", params: ["p_user": userID])
    }

    /// Gửi yêu cầu xoá tài khoản (Apple mục 5.1.1(v)).
    public func requestAccountDeletion(reason: String) async throws {
        try await rest("POST", "account_deletion_requests",
                       json: ["email": session?.email ?? "", "reason": reason],
                       prefer: "return=minimal")
    }
}
