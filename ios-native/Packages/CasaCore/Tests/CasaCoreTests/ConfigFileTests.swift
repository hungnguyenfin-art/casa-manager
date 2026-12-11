import XCTest
@testable import CasaCore

/// Đọc Config/Supabase.xcconfig như Xcode (bỏ chú thích //, thay $() bằng rỗng) và kiểm tra app nhận cấu hình.
final class ConfigFileTests: XCTestCase {
    func testCommittedXcconfigProducesValidSupabaseConfig() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/Supabase.xcconfig")
        let text = try String(contentsOf: url, encoding: .utf8)
        var info: [String: Any] = [:]
        for raw in text.split(separator: "\n") {
            var line = String(raw)
            if let r = line.range(of: "//") { line = String(line[..<r.lowerBound]) }
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            info[parts[0]] = parts[1].replacingOccurrences(of: "$()", with: "")
        }
        let cfg = try XCTUnwrap(SupabaseConfig(info: info), "xcconfig phải cho ra cấu hình hợp lệ")
        XCTAssertEqual(cfg.url.host, "pskrttnrqokonlnvdzxr.supabase.co")
        XCTAssertTrue(cfg.anonKey.hasPrefix("sb_publishable_"), "chỉ được dùng khoá publishable")
        XCTAssertFalse(text.contains("sb_secret_"), "không được có khoá secret")
    }
}
