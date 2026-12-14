import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import ZIPFoundation

/// Một trang tính đã đọc.
public struct Sheet: Sendable {
    public let name: String
    public let rows: SheetRows
}

public struct Workbook: Sendable {
    public let sheets: [Sheet]
    /// File dùng hệ ngày 1904 (Excel Mac cũ, `<workbookPr date1904="1">`): số ngày lệch 1462.
    public var date1904: Bool = false
}

// MARK: - Đọc file

public enum SpreadsheetReader {
    /// Đọc .xlsx hoặc .csv/.txt từ bộ nhớ. File .xls (Excel 97-2003) không hỗ trợ trên iOS – báo lỗi rõ ràng.
    public static func read(data: Data, fileName: String) throws -> Workbook {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch ext {
        case "csv", "txt": return Workbook(sheets: [Sheet(name: "CSV", rows: try CSVReader.parse(data))])
        case "xlsx", "xlsm": return try XLSXReader.read(data)
        default: throw CasaError.unsupportedFile(ext.isEmpty ? "?" : ext)
        }
    }

    /// Đọc từ URL trên đĩa (tránh chép cả file .xlsx hàng chục MB vào RAM khi không cần thiết).
    public static func read(url: URL) throws -> Workbook {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "csv", "txt":
            return Workbook(sheets: [Sheet(name: "CSV", rows: try CSVReader.parse(try Data(contentsOf: url)))])
        case "xlsx", "xlsm":
            return try XLSXReader.read(url: url)
        default:
            throw CasaError.unsupportedFile(ext.isEmpty ? "?" : ext)
        }
    }
}

public enum CSVReader {
    static func decode(_ data: Data) -> String? {
        let b = [UInt8](data.prefix(3))
        if b.count >= 2, (b[0] == 0xFF && b[1] == 0xFE) || (b[0] == 0xFE && b[1] == 0xFF) {
            return String(data: data, encoding: .utf16)
        }
        if let s = String(data: data, encoding: .utf8) { return s }
        // Không phải UTF-8: thử bảng mã tiếng Việt của Windows rồi Latin-1 của Windows.
        #if canImport(Darwin)
        // kCFStringEncodingWindowsVietnamese = 0x0508
        let cp1258 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(0x0508)))
        if let s = String(data: data, encoding: cp1258) { return s }
        #endif
        return String(data: data, encoding: .windowsCP1252)
    }

    /// Đọc CSV, tự nhận dấu phân cách `,` `;` hoặc Tab.
    /// Bảng mã: UTF-8 (có/không BOM), UTF-16 (Excel "Unicode Text", có BOM), Windows-1258/1252 (Excel Windows cũ).
    /// Mọi ô là chữ (giống chế độ `raw` của bản web); số được đọc ở bước kiểm tra.
    public static func parse(_ data: Data) throws -> SheetRows {
        guard var text = decode(data) else {
            throw CasaError.unreadableFile("không đọc được bảng mã của file CSV — hãy lưu lại dạng CSV UTF-8")
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let counts: [(Character, Int)] = [(",", 0), (";", 0), ("\t", 0)].map { d in
            (d.0, firstLine.filter { $0 == d.0 }.count)
        }
        let delim = counts.max { $0.1 < $1.1 }.flatMap { $0.1 > 0 ? $0.0 : nil } ?? ","

        // Duyệt theo Unicode scalar (không tạo mảng Character cho cả file – file CSV lớn từng tốn gấp ~16 lần dung lượng).
        var rows: SheetRows = []
        var row: [CellValue] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        let quote: Unicode.Scalar = "\"", cr: Unicode.Scalar = "\r", lf: Unicode.Scalar = "\n"
        let d = delim.unicodeScalars.first!
        var it = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar? = nil
        func endField() { row.append(field.isEmpty ? .empty : .text(String(field))); field = String.UnicodeScalarView() }
        func endRow() { endField(); rows.append(row); row = [] }
        while let c = pending ?? it.next() {
            pending = nil
            if inQuotes {
                if c == quote {
                    if let n = it.next() { if n == quote { field.append(quote) } else { inQuotes = false; pending = n } }
                    else { inQuotes = false }
                } else { field.append(c) }
            } else if c == quote && field.isEmpty {
                inQuotes = true
            } else if c == d {
                endField()
            } else if c == cr || c == lf {
                endRow()
                if c == cr, let n = it.next(), n != lf { pending = n }
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
        // Bỏ dòng trống cuối file.
        while let last = rows.last, last.allSatisfy({ $0 == .empty }) { rows.removeLast() }
        return pad(rows)
    }

    static func pad(_ rows: SheetRows) -> SheetRows {
        let width = rows.map(\.count).max() ?? 0
        return rows.map { $0 + Array(repeating: .empty, count: max(0, width - $0.count)) }
    }
}

public enum XLSXReader {
    public static func read(_ data: Data) throws -> Workbook {
        let archive: Archive
        do { archive = try Archive(data: data, accessMode: .read) }
        catch { throw CasaError.unreadableFile("không phải file Excel .xlsx hợp lệ") }
        return try read(archive)
    }

    public static func read(url: URL) throws -> Workbook {
        let archive: Archive
        if let direct = try? Archive(url: url, accessMode: .read, pathEncoding: nil) {
            archive = direct
        } else {
            let data: Data
            do { data = try Data(contentsOf: url) }
            catch { throw CasaError.unreadableFile("không mở được file Excel (\(error.localizedDescription))") }
            do { archive = try Archive(data: data, accessMode: .read) }
            catch { throw CasaError.unreadableFile("không phải file Excel .xlsx hợp lệ") }
        }
        return try read(archive)
    }

    private static func read(_ archive: Archive) throws -> Workbook {
        func entry(_ path: String) throws -> Data? {
            let clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
            guard let e = archive[clean] else { return nil }
            var out = Data(capacity: Int(min(e.uncompressedSize, 64 << 20)))
            _ = try archive.extract(e, skipCRC32: true) { out.append($0) }
            return out
        }

        guard let wbData = try entry("xl/workbook.xml") else { throw CasaError.unreadableFile("thiếu xl/workbook.xml") }
        let wbInfo = XMLWorkbook.parse(wbData)
        let sheetsInfo = wbInfo.sheets
        var rels: [String: String] = [:]
        if let relData = try entry("xl/_rels/workbook.xml.rels") { rels = XMLRels.parse(relData) }
        let shared = try archive["xl/sharedStrings.xml"].map { try streamSharedStrings(archive, $0) } ?? []

        var sheets: [Sheet] = []
        for (index, info) in sheetsInfo.enumerated() {
            let target = resolvePart(rels[info.rid] ?? "worksheets/sheet\(index + 1).xml")
            guard let e = archive[target] else { continue }
            // Trang tính được giải nén và đọc CÙNG LÚC từng đoạn (không giữ cả trang XML – có thể hàng trăm MB –
            // trong bộ nhớ). File 150.000 dòng từng cần 1,3 GB RAM → xem docs/tien-do/06.
            sheets.append(Sheet(name: info.name, rows: try streamSheet(archive, e, shared: shared)))
        }
        if sheets.isEmpty { throw CasaError.emptyWorkbook }
        return Workbook(sheets: sheets, date1904: wbInfo.date1904)
    }

    static func parseSharedStrings(_ d: Data) -> [String] { SharedStringsStreamReader.parse(d) }

    static func streamSharedStrings(_ archive: Archive, _ e: Entry) throws -> [String] {
        let reader = SharedStringsStreamReader()
        do {
            _ = try archive.extract(e, bufferSize: 1 << 16, skipCRC32: true) { reader.feed($0) }
        } catch {
            throw CasaError.unreadableFile("không giải nén được bảng chuỗi dùng chung (\(error.localizedDescription))")
        }
        return reader.items
    }

    /// Giải nén một trang tính và đọc dần từng đoạn (không giữ cả trang XML trong bộ nhớ).
    static func streamSheet(_ archive: Archive, _ e: Entry, shared: [String]) throws -> SheetRows {
        let reader = SheetStreamReader(shared: shared)
        do {
            _ = try archive.extract(e, bufferSize: 1 << 16, skipCRC32: true) { reader.feed($0) }
        } catch {
            throw CasaError.unreadableFile("không giải nén được trang tính (\(error.localizedDescription))")
        }
        return reader.out
    }

    /// Đường dẫn phần tử trong gói xlsx từ Target của workbook.xml.rels:
    /// "worksheets/sheet1.xml", "./worksheets/sheet1.xml", "/xl/worksheets/sheet1.xml", "../xl/…" → "xl/worksheets/sheet1.xml".
    static func resolvePart(_ target: String) -> String {
        var parts: [Substring] = target.hasPrefix("/") ? [] : ["xl"]
        for p in target.split(separator: "/", omittingEmptySubsequences: true) {
            if p == "." { continue }
            if p == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(p)
        }
        return parts.joined(separator: "/")
    }

    /// "B12" → cột 1 (đếm từ 0).
    static func columnIndex(_ ref: String) -> Int {
        var n = 0
        for u in ref.unicodeScalars {
            let v = Int(u.value)
            guard (65...90).contains(v) || (97...122).contains(v) else { break }
            n = n * 26 + (v & 0x1F)
        }
        return n - 1
    }
}

// MARK: Bộ đọc XML

private final class XMLWorkbook: NSObject, XMLParserDelegate {
    var sheets: [(name: String, rid: String)] = []
    var date1904 = false
    static func parse(_ d: Data) -> XMLWorkbook {
        let h = XMLWorkbook(); let p = XMLParser(data: d); p.delegate = h; _ = p.parse(); return h
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String] = [:]) {
        if local(name) == "workbookPr", let v = a["date1904"] { date1904 = (v == "1" || v.lowercased() == "true") }
        if local(name) == "sheet" {
            let rid = a["r:id"] ?? a.first { $0.key.hasSuffix(":id") }?.value ?? ""
            sheets.append((a["name"] ?? "Sheet\(sheets.count + 1)", rid))
        }
    }
}

private final class XMLRels: NSObject, XMLParserDelegate {
    var map: [String: String] = [:]
    static func parse(_ d: Data) -> [String: String] {
        let h = XMLRels(); let p = XMLParser(data: d); p.delegate = h; _ = p.parse(); return h.map
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String] = [:]) {
        if local(name) == "Relationship", let id = a["Id"], let t = a["Target"] { map[id] = t }
    }
}

final class XMLSharedStrings: NSObject, XMLParserDelegate {
    var items: [String] = []
    var current = ""
    var inT = false, inPhonetic = false
    static func parse(_ d: Data) -> [String] {
        let h = XMLSharedStrings(); let p = XMLParser(data: d); p.delegate = h; _ = p.parse(); return h.items
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        switch local(name) {
        case "si": current = ""
        case "t": inT = true
        case "rPh": inPhonetic = true
        default: break
        }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(name) {
        case "si": items.append(current)
        case "t": inT = false
        case "rPh": inPhonetic = false
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters s: String) {
        if inT && !inPhonetic { current += s }
    }
}

/// Bộ đọc trang tính cũ bằng XMLParser (cần cả trang XML trong bộ nhớ). Chỉ còn dùng trong test để đối chiếu
/// với `SheetStreamReader`.
final class XMLSheet: NSObject, XMLParserDelegate {
    /// Giới hạn của Excel – ô vượt giới hạn (file hỏng) bị bỏ qua.
    static let maxRows = 1_048_576, maxCols = 16_384
    let shared: [String]
    /// Mỗi dòng chỉ dài tới ô có dữ liệu cuối cùng CỦA DÒNG ĐÓ (không kéo mọi dòng ra bằng dòng rộng nhất).
    /// Trước đây một ô lạc ở cột XFD làm 30.000 dòng × 16.384 cột → hơn 6 GB bộ nhớ → app bị iOS đóng (crash).
    var out: [[CellValue]] = []
    var rowIndex = -1
    var nextCol = 0
    var cellCol = 0
    var cellType = ""
    var text = ""
    var inValue = false, inInlineT = false
    var value = ""
    init(shared: [String]) { self.shared = shared }

    static func parse(_ d: Data, shared: [String]) -> SheetRows {
        let h = XMLSheet(shared: shared); let p = XMLParser(data: d); p.delegate = h; _ = p.parse()
        return h.out
    }



    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String] = [:]) {
        switch local(name) {
        case "row":
            if let r = a["r"], let n = Int(r) { rowIndex = n - 1 } else { rowIndex += 1 }
            nextCol = 0
        case "c":
            cellCol = a["r"].map(XLSXReader.columnIndex) ?? nextCol
            if cellCol < 0 { cellCol = nextCol }
            nextCol = cellCol + 1
            cellType = a["t"] ?? ""
            value = ""; text = ""
        case "v": inValue = true
        case "t": inInlineT = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters s: String) {
        if inValue { value += s }
        if inInlineT { text += s }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(name) {
        case "v": inValue = false
        case "t": inInlineT = false
        case "c":
            let cell: CellValue
            switch cellType {
            case "s":
                let idx = Int(value.trimmingCharacters(in: .whitespaces)) ?? -1
                cell = (idx >= 0 && idx < shared.count) ? .text(shared[idx]) : .empty
            case "inlineStr": cell = .text(text)
            case "str", "e": cell = value.isEmpty ? .empty : .text(value)
            case "b": cell = .number(value == "1" ? 1 : 0)
            default:
                if value.isEmpty { cell = .empty }
                else if let d = Double(value.trimmingCharacters(in: .whitespaces)) { cell = .number(d) }
                else { cell = .text(value) }
            }
            store(cell)
        default: break
        }
    }

    private func store(_ cell: CellValue) {
        // Ô trống (thường chỉ có định dạng) không làm dòng dài thêm.
        guard cell != .empty, rowIndex >= 0, rowIndex < Self.maxRows, cellCol >= 0, cellCol < Self.maxCols else { return }
        if rowIndex >= out.count { out.append(contentsOf: repeatElement([], count: rowIndex - out.count + 1)) }
        let n = out[rowIndex].count
        if cellCol >= n { out[rowIndex].append(contentsOf: repeatElement(CellValue.empty, count: cellCol - n + 1)) }
        out[rowIndex][cellCol] = cell
    }
}

private func local(_ name: String) -> String {
    if let i = name.lastIndex(of: ":") { return String(name[name.index(after: i)...]) }
    return name
}

// MARK: - Ghi file .xlsx

/// Ô khi ghi Excel.
public enum XLSXCell: Hashable, Sendable {
    case text(String)
    /// Số, có định dạng `#,##0.00` nếu `money` = true.
    case number(Double, money: Bool)
    case empty
}

public struct XLSXSheet: Sendable {
    public var name: String
    public var rows: [[XLSXCell]]
    /// Độ rộng cột (số ký tự).
    public var columnWidths: [Double]
    /// Dòng tiêu đề in đậm (chỉ số dòng, đếm từ 0).
    public var boldRows: Set<Int>

    public init(name: String, rows: [[XLSXCell]], columnWidths: [Double] = [], boldRows: Set<Int> = []) {
        self.name = name; self.rows = rows; self.columnWidths = columnWidths; self.boldRows = boldRows
    }
}

public enum XLSXWriter {
    public static func write(_ sheets: [XLSXSheet]) throws -> Data {
        let archive = try Archive(data: Data(), accessMode: .create)
        func add(_ path: String, _ s: String) throws {
            let d = Data(s.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(d.count),
                                 compressionMethod: .deflate) { pos, size in
                d.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }
        let names = uniqueNames(sheets.map(\.name))
        let n = sheets.count
        try add("[Content_Types].xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\((1...max(n, 1)).prefix(n).map { "<Override PartName=\"/xl/worksheets/sheet\($0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined())</Types>
        """)
        try add("_rels/.rels", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """)
        try add("xl/workbook.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>\(names.enumerated().map { "<sheet name=\"\(esc($0.element))\" sheetId=\"\($0.offset + 1)\" r:id=\"rId\($0.offset + 1)\"/>" }.joined())</sheets></workbook>
        """)
        try add("xl/_rels/workbook.xml.rels", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\((0..<n).map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\($0 + 1).xml\"/>" }.joined())<Relationship Id="rId\(n + 1)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>
        """)
        // Kiểu: 0 mặc định, 1 số tiền #,##0.00, 2 chữ đậm, 3 số tiền đậm.
        try add("xl/styles.xml", """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0.00"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
        """)
        for (i, sheet) in sheets.enumerated() {
            try add("xl/worksheets/sheet\(i + 1).xml", sheetXML(sheet))
        }
        guard let data = archive.data else { throw CasaError.unreadableFile("không tạo được file Excel") }
        return data
    }

    static func sheetXML(_ s: XLSXSheet) -> String {
        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
        if !s.columnWidths.isEmpty {
            x += "<cols>" + s.columnWidths.enumerated().map {
                "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>"
            }.joined() + "</cols>"
        }
        x += "<sheetData>"
        for (r, row) in s.rows.enumerated() {
            x += "<row r=\"\(r + 1)\">"
            let bold = s.boldRows.contains(r)
            for (c, cell) in row.enumerated() {
                let ref = columnName(c) + String(r + 1)
                switch cell {
                case .empty: continue
                case .text(let t):
                    x += "<c r=\"\(ref)\" t=\"inlineStr\"\(bold ? " s=\"2\"" : "")><is><t xml:space=\"preserve\">\(esc(t))</t></is></c>"
                case .number(let d, let money):
                    guard d.isFinite else { continue }
                    let style = money ? (bold ? 3 : 1) : (bold ? 2 : 0)
                    x += "<c r=\"\(ref)\"\(style > 0 ? " s=\"\(style)\"" : "")><v>\(numberString(d))</v></c>"
                }
            }
            x += "</row>"
        }
        return x + "</sheetData></worksheet>"
    }

    /// 0 → "A", 26 → "AA".
    public static func columnName(_ index: Int) -> String {
        var n = index + 1, s = ""
        while n > 0 {
            let r = (n - 1) % 26
            s = String(UnicodeScalar(UInt8(65 + r))) + s
            n = (n - 1) / 26
        }
        return s
    }

    static func numberString(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(format: "%.0f", d) }
        return "\(d)"
    }

    static func esc(_ s: String) -> String {
        var o = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            case "\"": o += "&quot;"
            default:
                // Ký tự điều khiển không hợp lệ trong XML thì bỏ.
                if u.value < 0x20 && u != "\t" && u != "\n" && u != "\r" { continue }
                o.unicodeScalars.append(u)
            }
        }
        return o
    }

    /// Tên trang tính: tối đa 31 ký tự, không chứa []:*?/\ và không trùng.
    static func uniqueNames(_ names: [String]) -> [String] {
        var used = Set<String>(), out: [String] = []
        for raw in names {
            var base = String(raw.filter { !"[]:*?/\\".contains($0) }.prefix(31))
            if base.isEmpty { base = "Sheet" }
            var name = base, k = 2
            while used.contains(name.lowercased()) { name = String(base.prefix(28)) + " \(k)"; k += 1 }
            used.insert(name.lowercased()); out.append(name)
        }
        return out
    }
}
