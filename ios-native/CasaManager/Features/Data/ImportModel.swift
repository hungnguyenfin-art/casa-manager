import Foundation
import Observation
import CasaCore

/// Trạng thái luồng nhập file 3 bước: chọn kỳ & file → ghép cột → kiểm tra & xem trước.
@MainActor
@Observable
final class ImportModel {
    enum Step: Int { case choose, mapping, preview }

    var step: Step = .choose
    var unit: SourceUnit = .dong
    var fileName = ""
    var workbook: Workbook?
    var sheetIndex = 0
    var headerIndex = 0
    var map: [FieldKey: Int] = [:]
    var isReading = false
    var readingDetail = ""
    var result: ValidationResult?
    var statusFilter: RowStatus?
    var isValidating = false
    /// Đang tìm ngày báo cáo (chạy nền).
    var isAnalyzing = false

    /// Ngày báo cáo được xác nhận bằng câu "Đến ngày …" – quét mọi ô của mọi trang tính
    /// (trang đang chọn trước, giống bản web). Tính MỘT lần ở luồng nền khi đổi file / trang / dòng tiêu đề,
    /// không tính lại mỗi lần vẽ màn hình (file hàng chục nghìn dòng làm treo app).
    private(set) var reportDate: ReportDate.Found?

    /// Ngày ở cột 5 (cột E) – chỉ dùng khi không có câu "Đến ngày", hoặc để đối chiếu.
    private(set) var column5Date: DataDate.Found?

    private var analysisGeneration = 0

    nonisolated static func analyze(_ wb: Workbook, sheet: Int, header: Int) -> (ReportDate.Found?, DataDate.Found?) {
        guard wb.sheets.indices.contains(sheet) else { return (nil, nil) }
        let ordered = [wb.sheets[sheet]] + wb.sheets.enumerated().filter { $0.offset != sheet }.map(\.element)
        return (ReportDate.find(in: ordered, headerRow: header, date1904: wb.date1904),
                DataDate.find(in: wb.sheets[sheet].rows, date1904: wb.date1904))
    }

    private func refreshDates() {
        guard let wb = workbook else { reportDate = nil; column5Date = nil; return }
        analysisGeneration += 1
        let gen = analysisGeneration, si = sheetIndex, hi = headerIndex
        isAnalyzing = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { Self.analyze(wb, sheet: si, header: hi) }.value
            guard gen == analysisGeneration else { return }   // người dùng đã đổi trang/tiêu đề
            reportDate = found.0
            column5Date = found.1
            isAnalyzing = false
        }
    }

    enum DateSource { case denNgay, column5 }

    /// Ngày được dùng và nguồn của nó.
    var dataDate: (id: String, source: DateSource)? {
        if let r = reportDate { return (r.id, .denNgay) }
        if let c = column5Date { return (c.id, .column5) }
        return nil
    }

    /// Mã bản số liệu = ngày báo cáo (rỗng nếu file không có ngày).
    var periodID: String { dataDate?.id ?? "" }

    var dataDateInFuture: Bool { (dataDate?.id ?? "") > Clock.todayID() }

    var rows: SheetRows {
        guard let wb = workbook, wb.sheets.indices.contains(sheetIndex) else { return [] }
        return wb.sheets[sheetIndex].rows
    }

    var header: [CellValue] { rows.indices.contains(headerIndex) ? rows[headerIndex] : [] }

    var missing: [FieldSpec] { ColumnMapper.missingRequired(map) }

    var hasDuplicateColumns: Bool { ColumnMapper.hasDuplicateColumns(map) }

    /// Mô tả ngắn một dòng để chọn dòng tiêu đề.
    func rowPreview(_ i: Int) -> String {
        guard rows.indices.contains(i) else { return "" }
        let cells = rows[i].map(\.string).filter { !$0.isEmpty }.prefix(3).joined(separator: " | ")
        return "Dòng \(i + 1): " + String(cells.prefix(50))
    }

    /// Các cột cho ô chọn ghép cột: tới cột cuối có tiêu đề (tối đa 200) và mọi cột đang được ghép.
    /// Không liệt kê hàng nghìn cột trống do một ô lạc ở xa (làm treo màn hình).
    var columnChoices: [Int] {
        let lastTitled = header.lastIndex { !$0.string.trimmingCharacters(in: .whitespaces).isEmpty } ?? -1
        let base = Array(0...min(max(lastTitled, 0), 199))
        let extra = map.values.filter { $0 > base.last! }
        return base + Set(extra).sorted()
    }

    func columnTitle(_ i: Int) -> String {
        let h = header.indices.contains(i) ? header[i].string : ""
        return h.isEmpty ? "(cột \(i + 1))" : h
    }

    /// Đọc file từ URL ở luồng nền (tránh đơ giao diện khi chọn file từ Tệp/iCloud và không nhân đôi bộ nhớ .xlsx).
    func load(url: URL) async throws {
        let name = url.lastPathComponent
        isReading = true
        readingDetail = "Đang đọc \(name)…"
        defer {
            isReading = false
            readingDetail = ""
        }
        let (wb, hi, guessed, dates) = try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let mb = String(format: "%.1f", Double(size) / 1_048_576)
            await MainActor.run {
                CrashTrail.mark("đọc file \(name) (\(mb) MB)")
                self.readingDetail = size > 0 ? "Đang đọc \(name) (\(mb) MB)…" : "Đang đọc \(name)…"
            }
            let wb = try SpreadsheetReader.read(url: url)
            guard !wb.sheets.isEmpty else { throw CasaError.emptyWorkbook }
            let rows = wb.sheets[0].rows
            let hi = ColumnMapper.findHeader(rows)
            let guessed = ColumnMapper.guess(header: rows.indices.contains(hi) ? rows[hi] : [])
            return (wb, hi, guessed, Self.analyze(wb, sheet: 0, header: hi))
        }.value
        applyLoaded(wb: wb, fileName: name, hi: hi, guessed: guessed, dates: dates)
    }

    /// Đọc file ở luồng nền rồi tự nhận dòng tiêu đề và ghép cột.
    func load(data: Data, fileName: String) async throws {
        isReading = true
        readingDetail = "Đang đọc \(fileName)…"
        defer {
            isReading = false
            readingDetail = ""
        }
        CrashTrail.mark("đọc file \(fileName) (\(String(format: "%.1f", Double(data.count) / 1_048_576)) MB)")
        // Đọc file, tìm dòng tiêu đề, ghép cột và tìm ngày báo cáo đều ở luồng nền.
        let (wb, hi, guessed, dates) = try await Task.detached(priority: .userInitiated) {
            let wb = try SpreadsheetReader.read(data: data, fileName: fileName)
            guard !wb.sheets.isEmpty else { throw CasaError.emptyWorkbook }
            let rows = wb.sheets[0].rows
            let hi = ColumnMapper.findHeader(rows)
            let guessed = ColumnMapper.guess(header: rows.indices.contains(hi) ? rows[hi] : [])
            return (wb, hi, guessed, Self.analyze(wb, sheet: 0, header: hi))
        }.value
        applyLoaded(wb: wb, fileName: fileName, hi: hi, guessed: guessed, dates: dates)
    }

    private func applyLoaded(wb: Workbook, fileName: String, hi: Int, guessed: [FieldKey: Int],
                             dates: (ReportDate.Found?, DataDate.Found?)) {
        analysisGeneration += 1
        self.workbook = wb
        self.fileName = fileName
        sheetIndex = 0
        headerIndex = hi
        map = guessed
        result = nil
        reportDate = dates.0
        column5Date = dates.1
        isAnalyzing = false
        step = .mapping
        CrashTrail.mark("ghép cột – file \(fileName), \(wb.sheets.map(\.rows.count).reduce(0, +)) dòng, \(wb.sheets.count) trang")
    }

    func selectSheet(_ i: Int) {
        sheetIndex = i
        headerIndex = ColumnMapper.findHeader(rows)
        map = ColumnMapper.guess(header: header)
        result = nil
        refreshDates()
    }

    func selectHeader(_ i: Int) {
        headerIndex = i
        map = ColumnMapper.guess(header: header)
        result = nil
        refreshDates()
    }

    func validate(employees: [Employee]) async {
        isValidating = true
        defer { isValidating = false }
        CrashTrail.mark("kiểm tra \(max(rows.count - headerIndex - 1, 0)) dòng – file \(fileName)")
        let rows = rows, hi = headerIndex, map = map
        result = await Task.detached(priority: .userInitiated) {
            Validator.validate(rows: rows, headerIndex: hi, map: map, employees: employees)
        }.value
        statusFilter = nil
        step = .preview
        if let r = result { CrashTrail.mark("xem trước – \(r.rows.count) dòng hợp lệ, file \(fileName)") }
    }

    var filteredStatus: [RowReport] {
        guard let r = result else { return [] }
        guard let f = statusFilter else { return Array(r.status.prefix(200)) }
        var out: [RowReport] = []
        out.reserveCapacity(200)
        for item in r.status where item.status == f {
            out.append(item)
            if out.count >= 200 { break }
        }
        return out
    }

    func reset() {
        analysisGeneration += 1
        reportDate = nil
        column5Date = nil
        isAnalyzing = false
        workbook = nil
        fileName = ""
        result = nil
        map = [:]
        step = .choose
    }
}
