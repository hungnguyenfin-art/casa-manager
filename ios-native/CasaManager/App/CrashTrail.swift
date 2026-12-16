import Foundation
#if canImport(os)
import os
#endif

/// Ghi lại bước đang làm khi nhập dữ liệu, để nếu app bị đóng đột ngột (hết bộ nhớ, lỗi) thì lần mở sau
/// biết được app dừng ở đâu. Ghi ra file ngay lập tức (đồng bộ) – UserDefaults có thể chưa kịp lưu khi app bị đóng.
/// Không ghi số liệu khách hàng: chỉ tên bước, tên file, dung lượng, số dòng, bộ nhớ còn trống.
enum CrashTrail {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("crash-trail.json")
    }
    #if canImport(os)
    private static let log = Logger(subsystem: "vn.casa.manager", category: "import")
    #endif

    struct Entry: Codable {
        var step: String
        var at: Date
        var freeMemoryMB: Int
        var exception: String?
    }

    /// Bộ nhớ app còn được dùng trước khi iOS đóng app (MB).
    static var freeMemoryMB: Int {
        #if os(iOS)
        return Int(os_proc_available_memory() / 1_048_576)
        #else
        return -1
        #endif
    }

    /// Tăng mỗi lần `mark`: lệnh xoá hẹn giờ chỉ xoá khi chưa có bước mới (mở lại màn nhập ngay không bị mất dấu).
    nonisolated(unsafe) private(set) static var generation = 0

    /// Đánh dấu bước hiện tại (ghi đè bước trước).
    static func mark(_ step: String) {
        generation &+= 1
        let e = Entry(step: step, at: Date(), freeMemoryMB: freeMemoryMB, exception: nil)
        #if canImport(os)
        log.info("\(step, privacy: .public) – còn \(e.freeMemoryMB) MB")
        #endif
        if let d = try? JSONEncoder().encode(e) { try? d.write(to: url, options: .atomic) }
    }

    /// Hoàn tất / huỷ: không còn bước dở dang.
    static func clear() { try? FileManager.default.removeItem(at: url) }

    /// Xoá sau `delay` giây nếu từ giờ tới lúc đó không có bước mới nào được ghi.
    @MainActor static func clearLater(seconds delay: Double) {
        let g = generation
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            if generation == g { clear() }
        }
    }

    /// Bước dở dang của lần chạy trước (nếu có) – đọc rồi xoá.
    static func takeUnfinished() -> Entry? {
        guard let d = try? Data(contentsOf: url), let e = try? JSONDecoder().decode(Entry.self, from: d) else { return nil }
        clear()
        return e
    }

    /// Lỗi Objective-C chưa bắt (vd NSException) – lưu lý do trước khi app bị đóng.
    static func installExceptionHandler() {
        #if canImport(ObjectiveC)
        NSSetUncaughtExceptionHandler { ex in
            var e = (try? Data(contentsOf: CrashTrail.url)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
                ?? Entry(step: "Không rõ", at: Date(), freeMemoryMB: CrashTrail.freeMemoryMB, exception: nil)
            e.exception = "\(ex.name.rawValue): \(ex.reason ?? "")"
            if let d = try? JSONEncoder().encode(e) { try? d.write(to: CrashTrail.url, options: .atomic) }
        }
        #endif
    }

    static func message(_ e: Entry) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm dd/MM/yyyy"
        var s = "Lần trước (\(f.string(from: e.at))) app bị đóng đột ngột khi: \(e.step)."
        if e.freeMemoryMB >= 0 { s += " Bộ nhớ còn trống lúc đó: \(e.freeMemoryMB) MB." }
        if let ex = e.exception { s += "\nLỗi: \(ex)" }
        s += "\n\nHãy chụp màn hình này gửi bộ phận hỗ trợ để sửa lỗi."
        return s
    }
}
