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
    var result: ValidationResult?
    var statusFilter: RowStatus?

    /// Ngày báo cáo được xác nhận bằng câu "Đến ngày …" – quét mọi ô của mọi trang tính
    /// (trang đang chọn trước, giống bản web).
    var reportDate: ReportDate.Found? {
        guard let wb = workbook, wb.sheets.indices.contains(sheetIndex) else { return nil }
        let ordered = [wb.sheets[sheetIndex]] + wb.sheets.enumerated().filter { $0.offset != sheetIndex }.map(\.element)
        return ReportDate.find(in: ordered, headerRow: headerIndex, date1904: wb.date1904)
    }

    /// Ngày ở cột 5 (cột E) – chỉ dùng khi không có câu "Đến ngày", hoặc để đối chiếu.
    var column5Date: DataDate.Found? { DataDate.find(in: rows, date1904: workbook?.date1904 ?? false) }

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

    func columnTitle(_ i: Int) -> String {
        let h = header.indices.contains(i) ? header[i].string : ""
        return h.isEmpty ? "(cột \(i + 1))" : h
    }

    /// Đọc file ở luồng nền rồi tự nhận dòng tiêu đề và ghép cột.
    func load(data: Data, fileName: String) async throws {
        isReading = true
        defer { isReading = false }
        let wb = try await Task.detached(priority: .userInitiated) {
            try SpreadsheetReader.read(data: data, fileName: fileName)
        }.value
        guard !wb.sheets.isEmpty else { throw CasaError.emptyWorkbook }
        self.workbook = wb
        self.fileName = fileName
        selectSheet(0)
        step = .mapping
    }

    func selectSheet(_ i: Int) {
        sheetIndex = i
        headerIndex = ColumnMapper.findHeader(rows)
        map = ColumnMapper.guess(header: header)
        result = nil
    }

    func selectHeader(_ i: Int) {
        headerIndex = i
        map = ColumnMapper.guess(header: header)
        result = nil
    }

    func validate(employees: [Employee]) {
        result = Validator.validate(rows: rows, headerIndex: headerIndex, map: map, employees: employees)
        statusFilter = nil
        step = .preview
    }

    var filteredStatus: [RowReport] {
        guard let r = result else { return [] }
        let list = statusFilter.map { f in r.status.filter { $0.status == f } } ?? r.status
        return Array(list.prefix(200))
    }

    func reset() {
        workbook = nil
        fileName = ""
        result = nil
        map = [:]
        step = .choose
    }
}
