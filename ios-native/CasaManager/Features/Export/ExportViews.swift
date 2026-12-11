import SwiftUI
import UIKit
import CasaCore

/// File tạm để chia sẻ qua bảng Chia sẻ iOS (Lưu vào Tệp, Zalo, Mail…).
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }

    static func write(_ data: Data, name: String) throws -> SharedFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cleanup(dir, olderThan: 3600)
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return SharedFile(url: url)
    }

    /// Xoá file xuất của các lần trước (có số liệu khách hàng) để không nằm lại trong máy.
    static func cleanup(_ dir: URL? = nil, olderThan seconds: TimeInterval = 0) {
        let fm = FileManager.default
        let dir = dir ?? fm.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let limit = Date().addingTimeInterval(-seconds)
        for f in files {
            let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if m <= limit { try? fm.removeItem(at: f) }
        }
    }

    /// Đọc file người dùng chọn từ app Tệp (có quyền truy cập tạm thời).
    static func read(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: url)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// F. XUẤT BÁO CÁO
struct ExportView: View {
    @Environment(CasaStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var initialScope: ReportScope = .branch

    @State private var periodID = ""
    @State private var scope: ReportScope = .branch
    @State private var busy: String?
    @State private var share: SharedFile?
    @State private var error: String?
    @State private var success = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Báo cáo") {
                    Picker("Kỳ báo cáo", selection: $periodID) {
                        ForEach(store.months.reversed(), id: \.self) { m in
                            let snap = store.latest(inMonth: m)
                            Text(PeriodID.label(m) + " · bản " + PeriodID.dayLabel(snap?.id ?? m) + (snap?.isDemo == true ? " (DEMO)" : "")).tag(m)
                        }
                    }
                    Picker("Phạm vi", selection: $scope) {
                        Text("Toàn chi nhánh").tag(ReportScope.branch)
                        ForEach(store.employees) { Text($0.name).tag(ReportScope.staff($0.mis)) }
                    }
                    if store.latest(inMonth: periodID)?.isDemo == true {
                        MessageBox(text: "Kỳ này là dữ liệu DEMO — mọi file xuất ra đều đóng dấu DEMO.", kind: .warn)
                    }
                }
                Section {
                    exportButton("Xuất Excel (.xlsx)", icon: "tablecells", key: "Excel") { try makeExcel() }
                    exportButton("Xuất PDF", icon: "doc.richtext", key: "PDF") { try makePDF() }
                    exportButton("Tạo poster (PNG)", icon: "photo", key: "Poster") { try makePoster() }
                } footer: {
                    Text("Excel gồm 4 sheet: Tổng hợp, Cán bộ bán hàng (top 10 KH số dư lớn nhất, tỷ đồng), Top 10 biến động, Khách hàng.")
                }
                if let r = report {
                    Section("Xem trước poster") {
                        PosterView(report: r, title: scopeTitle, name: store.name)
                            .frame(width: PosterView.size.width, height: PosterView.size.height)
                            .scaleEffect(0.28, anchor: .topLeading)
                            .frame(width: PosterView.size.width * 0.28, height: PosterView.size.height * 0.28, alignment: .topLeading)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
            }
            .navigationTitle("Xuất báo cáo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .sheet(item: $share) { ShareSheet(items: [$0.url]) }
            .errorAlert($error)
            .sensoryFeedback(.success, trigger: success)
            .onAppear {
                if periodID.isEmpty { periodID = store.currentPeriodID }
                scope = store.role.seesWholeBranch ? initialScope : .staff(store.myMis ?? "")
            }
        }
    }

    private var report: CasaReport? { store.report(periodID: periodID, mis: scope.mis) }
    private var scopeTitle: String { ExcelReport.scopeTitle(scope, name: store.name) }

    private func exportButton(_ title: String, icon: String, key: String, make: @escaping @MainActor () throws -> SharedFile) -> some View {
        Button {
            busy = key
            // Nhường một nhịp để hiện vòng chờ trước khi dựng file.
            Task { @MainActor in
                defer { busy = nil }
                do {
                    let file = try make()
                    share = file
                    success += 1
                    await store.log("Xuất \(key) \(scopeTitle) \(PeriodID.label(periodID))")
                } catch {
                    self.error = error.localizedDescription
                }
            }
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                if busy == key { ProgressView() }
            }
        }
        .disabled(busy != nil || report == nil || !store.role.canExport)
    }

    private func fileName(_ ext: String, prefix: String) -> String {
        ExcelReport.fileName(periodID: periodID, scope: scope, isDemo: report?.isDemo ?? false, ext: ext, prefix: prefix)
    }

    private func makeExcel() throws -> SharedFile {
        guard let r = report else { throw CasaError.server("Chưa có dữ liệu.") }
        let data = try ExcelReport.data(report: r, scope: scope, sourceFile: store.latest(inMonth: periodID)?.fileName ?? "", name: store.name)
        return try SharedFile.write(data, name: fileName("xlsx", prefix: "CASA"))
    }

    private func makePDF() throws -> SharedFile {
        guard let r = report else { throw CasaError.server("Chưa có dữ liệu.") }
        let data = PDFReportBuilder(report: r, title: scopeTitle, isBranch: scope == .branch,
                                    sourceFile: store.latest(inMonth: periodID)?.fileName ?? "", name: store.name).build()
        return try SharedFile.write(data, name: fileName("pdf", prefix: "BaoCao_CASA"))
    }

    private func makePoster() throws -> SharedFile {
        guard let r = report else { throw CasaError.server("Chưa có dữ liệu.") }
        let renderer = ImageRenderer(content: PosterView(report: r, title: scopeTitle, name: store.name)
            .frame(width: PosterView.size.width, height: PosterView.size.height)
            .environment(\.colorScheme, .light))
        renderer.scale = 1
        guard let png = renderer.uiImage?.pngData() else { throw CasaError.server("Không tạo được ảnh poster.") }
        return try SharedFile.write(png, name: fileName("png", prefix: "Poster_CASA"))
    }
}

/// Poster CASA 1080 × 1440, màu cố định (không đổi theo chế độ tối).
struct PosterView: View {
    static let size = CGSize(width: 1080, height: 1440)
    let report: CasaReport
    let title: String
    let name: (String) -> String

    private let brand = Color(hex: 0x5B2D90)
    private let ink = Color(hex: 0x1E1529)
    private let mute = Color(hex: 0x6B6178)
    private let up = Color(hex: 0x15803D)
    private let down = Color(hex: 0xDC2626)

    private var isBranch: Bool { title == "Toàn chi nhánh" }

    var body: some View {
        let t = report.totals
        VStack(alignment: .leading, spacing: 0) {
            if report.isDemo {
                Text("DỮ LIỆU DEMO — KHÔNG DÙNG LÀM SỐ LIỆU THẬT")
                    .font(.system(size: 26, weight: .bold))
                    .frame(maxWidth: .infinity).padding(14)
                    .background(Color(hex: 0xF2A900)).foregroundStyle(Color(hex: 0x2A1A00))
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("CASA · \(PeriodID.label(report.periodID)) · \(PeriodID.dataLabel(report.periodID))").font(.system(size: 30, weight: .medium)).opacity(0.85)
                Text(isBranch ? "Bức tranh CASA chi nhánh" : title).font(.system(size: 62, weight: .heavy)).lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(60)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(brand)

            Text(Fmt.money(t.end))
                .font(.system(size: 120, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(brand)
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.horizontal, 60).padding(.top, 40)
            Text("triệu đồng CASA cuối kỳ · \(Fmt.int(t.customerCount)) khách hàng")
                .font(.system(size: 30)).foregroundStyle(mute)
                .padding(.horizontal, 60)

            HStack(spacing: 24) {
                posterBox(report.baseLabel, Fmt.money(t.base), ink)
                posterBox("Chênh lệch · tăng trưởng", "\(Fmt.signed(t.diff)) · \(Fmt.percent(t.growth))", t.diff >= 0 ? up : down)
            }
            .padding(60)

            Text(isBranch ? "Top 5 chuyên viên theo CASA cuối kỳ" : "Top 5 khách hàng biến động")
                .font(.system(size: 34, weight: .bold)).foregroundStyle(brand)
                .padding(.horizontal, 60)
            VStack(spacing: 18) {
                ForEach(Array(rankRows.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 20) {
                        Text("\(i + 1)")
                            .font(.system(size: 28, weight: .bold))
                            .frame(width: 56, height: 56)
                            .background(brand, in: Circle())
                            .foregroundStyle(.white)
                        Text(row.0).font(.system(size: 32)).foregroundStyle(ink).lineLimit(1)
                        Spacer()
                        Text(row.1).font(.system(size: 32, weight: .bold).monospacedDigit()).foregroundStyle(row.2)
                    }
                }
            }
            .padding(.horizontal, 60).padding(.top, 24)
            Spacer(minLength: 0)
            Text("CASA Manager · Đơn vị: triệu đồng · Chỉ tính GL 421100000")
                .font(.system(size: 24)).foregroundStyle(mute)
                .padding(40)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(Color.white)
    }

    /// Giống poster bản web: toàn chi nhánh = top 5 chuyên viên theo CASA cuối kỳ;
    /// một chuyên viên = top 5 khách hàng biến động (xanh tăng, đỏ giảm).
    private var rankRows: [(String, String, Color)] {
        if isBranch {
            return Calculator.ranking(report.staff).prefix(5).map { (name($0.mis), Fmt.money($0.end), ink) }
        }
        return Calculator.topMovers(report.customers, limit: 5).map {
            ($0.name.isEmpty ? $0.cif : $0.name, Fmt.signed($0.diff), $0.diff >= 0 ? up : down)
        }
    }

    private func posterBox(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 24)).foregroundStyle(mute)
            Text(value).font(.system(size: 36, weight: .bold).monospacedDigit()).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(hex: 0xE6DFEE), lineWidth: 2))
    }
}

/// Báo cáo PDF khổ A4, tự sang trang.
struct PDFReportBuilder {
    let report: CasaReport
    let title: String
    let isBranch: Bool
    let sourceFile: String
    let name: (String) -> String

    func build() -> Data {
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "Báo cáo CASA \(PeriodID.label(report.periodID))",
                               kCGPDFContextCreator as String: "CASA Manager"]
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: format)
        return renderer.pdfData { ctx in
            let w = PDFWriter(ctx: ctx, page: page, isDemo: report.isDemo, footerText: "CASA Manager · Nguồn: \(sourceFile) · Lập lúc \(Clock.nowString())")
            w.newPage()
            w.header(title: "Báo cáo CASA \(PeriodID.label(report.periodID))",
                     subtitle: "\(title) · \(PeriodID.dataLabel(report.periodID).capitalizedFirst) · Chỉ tính GL 421100000 · Đơn vị: triệu đồng")
            let t = report.totals
            w.kpis([
                ("Số khách hàng", Fmt.int(t.customerCount), 0),
                (report.baseLabel, Fmt.money(t.base), 0),
                ("CASA cuối kỳ", Fmt.money(t.end), 0),
                ("Chênh lệch CK − \(report.baseShort)", Fmt.signed(t.diff), t.diff),
                ("Tăng trưởng", Fmt.percent(t.growth), t.growth),
            ])
            let baseCol = report.hasAvg ? "BQ" : "Kỳ trước"
            if isBranch {
                w.table("Xếp hạng chuyên viên", headers: ["#", "Chuyên viên", "KH", baseCol, "CK", "Chênh lệch"],
                        widths: [0.06, 0.36, 0.08, 0.17, 0.17, 0.16],
                        rows: Calculator.ranking(report.staff).enumerated().map { i, s in
                            ([String(i + 1), name(s.mis), String(s.customerCount), Fmt.money(s.base), Fmt.money(s.end), Fmt.signed(s.diff)], s.diff)
                        })
            }
            w.table("Top 10 khách hàng biến động", headers: ["#", "Khách hàng", "CIF", baseCol, "CK", "Biến động"],
                    widths: [0.06, 0.32, 0.14, 0.16, 0.16, 0.16],
                    rows: Calculator.topMovers(report.customers).enumerated().map { i, c in
                        ([String(i + 1), c.name, c.cif, Fmt.money(c.base), Fmt.money(c.end), Fmt.signed(c.diff)], c.diff)
                    })
            w.table("Top 10 khách hàng có số dư lớn nhất", headers: ["#", "Khách hàng", "CIF", "Chuyên viên", "CK"],
                    widths: [0.06, 0.34, 0.16, 0.26, 0.18],
                    rows: Calculator.topBalances(report.customers).enumerated().map { i, c in
                        ([String(i + 1), c.name, c.cif, Fmt.shortName(name(c.mis)), Fmt.money(c.end)], 0)
                    })
            w.footer()
        }
    }
}

extension String {
    /// Viết hoa chữ cái đầu: "số liệu ngày…" → "Số liệu ngày…".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Con trỏ vẽ PDF: giữ vị trí dòng hiện tại và tự sang trang.
private final class PDFWriter {
    let ctx: UIGraphicsPDFRendererContext
    let page: CGRect
    let isDemo: Bool
    let footerText: String
    let margin: CGFloat = 36
    var y: CGFloat = 0

    let brand = UIColor(hex: 0x5B2D90)
    let ink = UIColor(hex: 0x1E1529)
    let mute = UIColor(hex: 0x6B6178)
    let line = UIColor(hex: 0xEEE8F4)

    init(ctx: UIGraphicsPDFRendererContext, page: CGRect, isDemo: Bool, footerText: String) {
        self.ctx = ctx; self.page = page; self.isDemo = isDemo; self.footerText = footerText
    }

    var contentWidth: CGFloat { page.width - 2 * margin }
    var bottomLimit: CGFloat { page.height - margin - 20 }

    func newPage() {
        ctx.beginPage()
        y = margin
        if isDemo {
            UIColor(hex: 0xF2A900).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: page.width, height: 22))
            draw("DỮ LIỆU DEMO — KHÔNG DÙNG LÀM SỐ LIỆU BÁO CÁO THẬT", x: margin, y: 5, size: 9, bold: true, color: UIColor(hex: 0x2A1A00))
            y = 34
        }
    }

    func footer() {
        draw(footerText, x: margin, y: page.height - margin + 4, size: 8, color: mute)
    }

    /// Còn đủ chỗ cho `h` điểm không; không đủ thì sang trang mới.
    func ensure(_ h: CGFloat) {
        if y + h > bottomLimit {
            footer()
            newPage()
        }
    }

    func header(title: String, subtitle: String) {
        let r = CGRect(x: margin, y: y, width: contentWidth, height: 70)
        brand.setFill()
        UIBezierPath(roundedRect: r, cornerRadius: 10).fill()
        draw(title, x: margin + 16, y: y + 14, size: 20, bold: true, color: .white)
        draw(subtitle, x: margin + 16, y: y + 44, size: 10, color: .white)
        y += 86
    }

    func kpis(_ items: [(String, String, Double)]) {
        let w = (contentWidth - 16) / 3
        for (i, k) in items.enumerated() {
            let col = CGFloat(i % 3), row = CGFloat(i / 3)
            let r = CGRect(x: margin + col * (w + 8), y: y + row * 52, width: w, height: 44)
            line.setStroke()
            let p = UIBezierPath(roundedRect: r, cornerRadius: 8)
            p.lineWidth = 1
            p.stroke()
            draw(k.0, x: r.minX + 8, y: r.minY + 6, size: 8, color: mute, width: w - 16)
            draw(k.1, x: r.minX + 8, y: r.minY + 20, size: 13, bold: true, color: trendColor(k.2), width: w - 16)
        }
        let rows = CGFloat((items.count + 2) / 3)
        y += rows * 52 + 8
    }

    /// Cột số (căn phải): mọi ô có chữ đều là số / phần trăm / "—". Cột chữ (tên, CIF, chuyên viên) căn trái.
    static func numericColumns(_ rows: [[String]], count: Int) -> Set<Int> {
        Set((1..<max(count, 1)).filter { i in
            let cells = rows.compactMap { i < $0.count ? $0[i] : nil }.filter { !$0.isEmpty }
            return !cells.isEmpty && cells.allSatisfy(isNumberText)
        })
    }

    static func isNumberText(_ s: String) -> Bool {
        if s == "—" { return true }
        var t = Substring(s)
        if t.first == "+" || t.first == "-" { t = t.dropFirst() }
        if t.last == "%" { t = t.dropLast() }
        return !t.isEmpty && t.allSatisfy { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }
    }

    func table(_ heading: String, headers: [String], widths: [CGFloat], rows: [([String], Double)]) {
        let numeric = Self.numericColumns(rows.map(\.0), count: headers.count)
        let rowH: CGFloat = 18
        ensure(40 + rowH * 2)
        draw(heading, x: margin, y: y, size: 12, bold: true, color: brand)
        y += 20
        tableHeader(headers, widths: widths, rowH: rowH, numeric: numeric)
        if rows.isEmpty {
            draw("Không có dữ liệu.", x: margin + 3, y: y + 3, size: 9, color: mute)
            y += rowH
        }
        for (cells, trend) in rows {
            if y + rowH > bottomLimit {
                footer()
                newPage()
                tableHeader(headers, widths: widths, rowH: rowH, numeric: numeric)
            }
            var x = margin
            for (i, c) in cells.enumerated() {
                let cw = contentWidth * widths[i]
                let isLast = i == cells.count - 1
                draw(c, x: x + 3, y: y + 3, size: 9, bold: isLast, color: isLast ? trendColor(trend) : ink,
                     width: cw - 6, right: numeric.contains(i))
                x += cw
            }
            line.setFill()
            UIRectFill(CGRect(x: margin, y: y + rowH - 0.5, width: contentWidth, height: 0.5))
            y += rowH
        }
        y += 14
    }

    private func tableHeader(_ headers: [String], widths: [CGFloat], rowH: CGFloat, numeric: Set<Int>) {
        var x = margin
        for (i, h) in headers.enumerated() {
            let cw = contentWidth * widths[i]
            draw(h, x: x + 3, y: y + 3, size: 8, bold: true, color: mute, width: cw - 6, right: numeric.contains(i))
            x += cw
        }
        y += rowH
    }

    func trendColor(_ v: Double) -> UIColor {
        guard v.isFinite, v != 0 else { return ink }
        return v > 0 ? UIColor(hex: 0x15803D) : UIColor(hex: 0xDC2626)
    }

    func draw(_ text: String, x: CGFloat, y: CGFloat, size: CGFloat, bold: Bool = false, color: UIColor,
              width: CGFloat? = nil, right: Bool = false) {
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = right ? .right : .left
        let attrs: [NSAttributedString.Key: Any] = [
            .font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size),
            .foregroundColor: color,
            .paragraphStyle: para,
        ]
        let w = width ?? (page.width - x - margin)
        (text as NSString).draw(in: CGRect(x: x, y: y, width: w, height: size * 1.5), withAttributes: attrs)
    }
}
