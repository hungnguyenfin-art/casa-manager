import SwiftUI
import CasaCore

@main
struct CasaManagerApp: App {
    @State private var session: SessionController
    @State private var appLock = AppLock()

    init() {
        CrashTrail.installExceptionHandler()
        _session = State(initialValue: AppEnvironment.makeSession())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(appLock)
                .tint(Theme.brand)
        }
    }
}

/// Nơi dựng các phụ thuộc của app (DI): cấu hình Supabase, nơi lưu phiên, thư mục DEMO.
enum AppEnvironment {
    /// Đọc `SUPABASE_URL`, `SUPABASE_ANON_KEY` từ Info.plist (giá trị lấy từ Config/Supabase.xcconfig).
    static var supabaseConfig: SupabaseConfig? {
        SupabaseConfig(info: Bundle.main.infoDictionary)
    }

    static var demoDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("CasaDemo", isDirectory: true)
    }

    @MainActor
    static func makeSession() -> SessionController {
        SessionController(config: supabaseConfig, storage: KeychainSessionStorage(), demoDirectory: demoDirectory)
    }

    static var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    /// Trang web công khai (thư mục site/ của repo).
    enum Links {
        static let base = "https://hungnguyenfin-art.github.io/casa-manager/"
        static let privacy = URL(string: base + "chinh-sach-rieng-tu.html")!
        static let support = URL(string: base + "ho-tro.html")!
        static let terms = URL(string: base + "dieu-khoan.html")!
        static let deleteAccount = URL(string: base + "xoa-tai-khoan.html")!
    }
}
