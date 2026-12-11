import Foundation
import LocalAuthentication
import Observation
import Security
import SwiftUI
import CasaCore

/// Lưu phiên đăng nhập Supabase trong Keychain (chỉ máy này, mở khoá sau lần đầu mở máy).
final class KeychainSessionStorage: SessionStorage {
    private let service = "vn.casamanager.app.session"
    private let account = "supabase"

    func load() -> AuthSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func save(_ session: AuthSession?) {
        SecItemDelete(baseQuery as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var item = baseQuery
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

/// Khoá app bằng Face ID / Touch ID / mật mã máy khi quay lại từ nền.
/// Khi app vào nền, màn hình được che để không lộ số liệu trong trình chuyển app.
@MainActor
@Observable
final class AppLock {
    private static let key = "appLockEnabled"
    private var enabledStorage: Bool
    var isEnabled: Bool {
        get { enabledStorage }
        set {
            enabledStorage = newValue
            UserDefaults.standard.set(newValue, forKey: Self.key)
        }
    }
    private(set) var isLocked = false
    private(set) var isCovered = false
    private(set) var lastError: String?
    private var authenticating = false

    init() {
        enabledStorage = UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true
        // Mở app từ trạng thái tắt hẳn: khoá sẵn (chưa hiện số liệu) cho tới khi biết có phiên đăng nhập hay không.
        isLocked = enabledStorage && LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// Gọi sau khi khôi phục phiên lúc mở app: có phiên thì đòi Face ID ngay, không có thì bỏ khoá.
    func afterLaunch(hasSession: Bool) async {
        guard hasSession else { reset(); return }
        if isLocked { await unlock() }
    }

    /// Máy có đặt mật mã / sinh trắc học không. Không có thì không thể khoá.
    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "mật mã máy"
        }
    }

    func handle(phase: ScenePhase, hasSession: Bool) {
        switch phase {
        case .background:
            isCovered = true
            if isEnabled && isAvailable && hasSession { isLocked = true }
        case .inactive:
            isCovered = hasSession
        case .active:
            isCovered = false
            if isLocked && hasSession { Task { await unlock() } }
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard isLocked, !authenticating else { return }
        guard isAvailable else { isLocked = false; return }
        authenticating = true
        defer { authenticating = false }
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Huỷ"
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: "Mở khoá CASA Manager để xem số liệu")
            if ok { isLocked = false; lastError = nil }
        } catch {
            lastError = "Chưa mở khoá được. Thử lại."
        }
    }

    /// Đăng xuất thì không cần khoá nữa.
    func reset() {
        isLocked = false
        isCovered = false
    }
}
