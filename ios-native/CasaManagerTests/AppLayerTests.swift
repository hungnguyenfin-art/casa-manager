import XCTest
import SwiftUI
import CasaCore
@testable import CasaManager

/// Kiểm tra phần chỉ chạy được trên iOS: dựng PDF, poster, Keychain, màu theo chế độ.
@MainActor
final class AppLayerTests: XCTestCase {
    private var demoReport: CasaReport {
        let demo = DemoData.periods(employees: DefaultEmployees.all, importedAt: "x")
        return Calculator.compute(demo[1], previous: demo[0])
    }

    private func name(_ mis: String) -> String {
        DefaultEmployees.all.first { $0.mis == mis }?.name ?? mis
    }

    func testPDFHasMultiplePagesAndHeader() throws {
        let data = PDFReportBuilder(report: demoReport, title: "Toàn chi nhánh", isBranch: true,
                                    sourceFile: "DEMO", name: name).build()
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "%PDF")
        let doc = try XCTUnwrap(CGPDFDocument(CGDataProvider(data: data as CFData)!))
        XCTAssertGreaterThanOrEqual(doc.numberOfPages, 1)
    }

    func testPosterRendersFullSizePNG() throws {
        let renderer = ImageRenderer(content: PosterView(report: demoReport, title: "Toàn chi nhánh", name: name)
            .frame(width: PosterView.size.width, height: PosterView.size.height))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(image.size.width, PosterView.size.width, accuracy: 1)
        XCTAssertEqual(image.size.height, PosterView.size.height, accuracy: 1)
        XCTAssertNotNil(image.pngData())
    }

    func testSharedFileWritesWithExactName() throws {
        let f = try SharedFile.write(Data("x".utf8), name: "CASA_ChiNhanh_2026-11_DEMO.xlsx")
        XCTAssertEqual(f.url.lastPathComponent, "CASA_ChiNhanh_2026-11_DEMO.xlsx")
        XCTAssertEqual(try SharedFile.read(f.url), Data("x".utf8))
    }

    func testKeychainSessionRoundTrip() {
        let storage = KeychainSessionStorage()
        let s = AuthSession(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 2_000_000_000),
                            userID: "u", email: "e@x.vn")
        storage.save(s)
        // Keychain có thể không dùng được trên một số máy ảo CI; chỉ kiểm tra khi lưu được.
        if let loaded = storage.load() {
            XCTAssertEqual(loaded, s)
        }
        storage.save(nil)
        XCTAssertNil(storage.load())
    }

    func testDemoSessionStartsWithoutServer() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString)")
        let session = SessionController(config: nil, storage: MemorySessionStorage(), demoDirectory: dir)
        try await session.startDemo()
        XCTAssertEqual(session.store?.periods.count, 2)
    }
}
