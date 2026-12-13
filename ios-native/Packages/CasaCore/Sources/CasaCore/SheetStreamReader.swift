import Foundation

/// Đọc XML của một trang tính .xlsx theo TỪNG ĐOẠN, trong lúc giải nén.
///
/// Trước đây cả trang tính được giải nén vào bộ nhớ rồi mới đọc bằng XMLParser: file 150.000 dòng × 30 cột
/// (17 MB nén, 318 MB XML) cần ~1,3 GB RAM → iOS đóng app trên nhiều iPhone. Bộ đọc này chỉ giữ một đoạn nhỏ
/// cùng kết quả đã đọc. Kết quả giống hệt bộ đọc XMLParser cũ (test so sánh trên nhiều file).
///
/// Chỉ xử lý những gì cần cho bảng dữ liệu: `<row r>`, `<c r t>`, `<v>`, `<is><t>` (kể cả nhiều đoạn `<r><t>`),
/// thực thể `&amp; &lt; &gt; &quot; &apos; &#n; &#xh;`, CDATA, chú thích. Tiền tố namespace (`x:row`) được bỏ qua.
final class SheetStreamReader {
    private let shared: [String]
    private(set) var out: [[CellValue]] = []

    // Trạng thái bảng
    private var rowIndex = -1
    private var nextCol = 0
    private var cellCol = 0
    private var cellType: [UInt8] = []
    private var value: [UInt8] = []
    private var text: [UInt8] = []
    private var inV = false
    private var inT = false

    // Trạng thái bộ tách thẻ
    private enum Mode { case text, tag }
    private var mode = Mode.text
    private var tag: [UInt8] = []
    private var quote: UInt8 = 0

    /// Chữ lặp lại (tên cán bộ, loại sản phẩm, ghi chú…) dùng chung một bản trong bộ nhớ.
    private var interned: [String: String] = [:]

    @inline(__always)
    private func intern(_ s: String) -> String {
        if s.utf8.count <= 15 { return s }            // chữ ngắn Swift lưu ngay trong giá trị, không tốn bộ nhớ heap
        if let e = interned[s] { return e }
        if interned.count < 500_000 { interned[s] = s }
        return s
    }

    init(shared: [String]) {
        self.shared = shared
        tag.reserveCapacity(256)
    }

    static func parse(_ data: Data, shared: [String]) -> SheetRows {
        let r = SheetStreamReader(shared: shared)
        r.feed(data)
        return r.out
    }

    func feed(_ chunk: Data) {
        chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for b in raw.bindMemory(to: UInt8.self) { consume(b) }
        }
    }

    @inline(__always)
    private func consume(_ b: UInt8) {
        switch mode {
        case .text:
            if b == 0x3C {                       // '<'
                mode = .tag
                tag.removeAll(keepingCapacity: true)
                quote = 0
            } else if inV {
                value.append(b)
            } else if inT {
                text.append(b)
            }
        case .tag:
            if tag.first == 0x21 {                // '!': chú thích hoặc CDATA – kết thúc theo dấu riêng
                tag.append(b)
                if b == 0x3E { finishBang() }
                return
            }
            if quote != 0 {
                if b == quote { quote = 0 }
                tag.append(b)
                return
            }
            if b == 0x22 || b == 0x27 { quote = b; tag.append(b); return }
            if b == 0x3E {                        // '>'
                mode = .text
                handleTag()
                return
            }
            tag.append(b)
        }
    }

    /// `<!-- … -->`, `<![CDATA[ … ]]>`, `<!DOCTYPE …>`
    private func finishBang() {
        let comment: [UInt8] = Array("!--".utf8), cdata: [UInt8] = Array("![CDATA[".utf8)
        if tag.starts(with: comment) {
            // chỉ kết thúc khi gặp "-->"
            guard tag.count >= 5, tag[tag.count - 2] == 0x2D, tag[tag.count - 3] == 0x2D else { return }
            mode = .text
        } else if tag.starts(with: cdata) {
            guard tag.count >= cdata.count + 3, tag[tag.count - 2] == 0x5D, tag[tag.count - 3] == 0x5D else { return }
            let content = tag[cdata.count..<(tag.count - 3)]
            // CDATA là chữ thô (không giải thực thể): đánh dấu bằng cách thoát '&' để giải mã sau vẫn đúng.
            let escaped = content.flatMap { $0 == 0x26 ? Array("&amp;".utf8) : [$0] }
            if inV { value.append(contentsOf: escaped) } else if inT { text.append(contentsOf: escaped) }
            mode = .text
        } else {
            mode = .text
        }
    }

    private func handleTag() {
        guard let first = tag.first else { return }
        if first == 0x3F { return }               // <?xml … ?>
        let isEnd = first == 0x2F                 // '/'
        let selfClosing = !isEnd && tag.last == 0x2F
        // tên thẻ (bỏ tiền tố namespace)
        var i = isEnd ? 1 : 0
        var nameStart = i
        while i < tag.count, !Self.isSpace(tag[i]), tag[i] != 0x2F {
            if tag[i] == 0x3A { nameStart = i + 1 }   // ':'
            i += 1
        }
        let name = tag[nameStart..<i]
        if isEnd {
            endElement(name)
        } else {
            startElement(name, attrsFrom: i)
            if selfClosing { endElement(name) }
        }
    }

    private static let kRow = Array("row".utf8), kC = Array("c".utf8), kV = Array("v".utf8), kT = Array("t".utf8)

    private func startElement(_ name: ArraySlice<UInt8>, attrsFrom start: Int) {
        if name.elementsEqual(Self.kRow) {
            if let r = attribute("r", from: start), let n = Int(String(decoding: r, as: UTF8.self)) { rowIndex = n - 1 }
            else { rowIndex += 1 }
            nextCol = 0
        } else if name.elementsEqual(Self.kC) {
            if let r = attribute("r", from: start) {
                let c = XLSXReader.columnIndex(String(decoding: r, as: UTF8.self))
                cellCol = c >= 0 ? c : nextCol
            } else {
                cellCol = nextCol
            }
            nextCol = cellCol + 1
            cellType = attribute("t", from: start).map(Array.init) ?? []
            value.removeAll(keepingCapacity: true)
            text.removeAll(keepingCapacity: true)
        } else if name.elementsEqual(Self.kV) {
            inV = true
        } else if name.elementsEqual(Self.kT) {
            inT = true
        }
    }

    private func endElement(_ name: ArraySlice<UInt8>) {
        if name.elementsEqual(Self.kV) {
            inV = false
        } else if name.elementsEqual(Self.kT) {
            inT = false
        } else if name.elementsEqual(Self.kC) {
            storeCell()
        }
    }

    /// Giá trị thuộc tính `key` trong thẻ hiện tại (chưa giải thực thể – chỉ dùng cho r, t).
    private func attribute(_ key: String, from start: Int) -> ArraySlice<UInt8>? {
        let k = Array(key.utf8)
        var i = start
        let n = tag.count
        while i < n {
            while i < n, Self.isSpace(tag[i]) || tag[i] == 0x2F { i += 1 }
            let ks = i
            while i < n, tag[i] != 0x3D, !Self.isSpace(tag[i]) { i += 1 }   // '='
            let kname = tag[ks..<i]
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x3D else { return nil }
            i += 1
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x22 || tag[i] == 0x27 else { return nil }
            let q = tag[i]
            i += 1
            let vs = i
            while i < n, tag[i] != q { i += 1 }
            let v = tag[vs..<min(i, n)]
            i += 1
            // bỏ tiền tố namespace của tên thuộc tính
            var local = kname
            if let colon = kname.lastIndex(of: 0x3A) { local = kname[(colon + 1)...] }
            if local.elementsEqual(k) && !kname.contains(0x3A) { return v }
        }
        return nil
    }

    @inline(__always)
    private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D }

    private static let tS = Array("s".utf8), tInline = Array("inlineStr".utf8), tStr = Array("str".utf8),
                       tE = Array("e".utf8), tB = Array("b".utf8)

    private func storeCell() {
        let v = Self.decode(value)
        let cell: CellValue
        if cellType == Self.tS {
            let idx = Int(v.trimmingCharacters(in: .whitespaces)) ?? -1
            cell = (idx >= 0 && idx < shared.count) ? .text(shared[idx]) : .empty
        } else if cellType == Self.tInline {
            cell = .text(intern(Self.decode(text)))
        } else if cellType == Self.tStr || cellType == Self.tE {
            cell = v.isEmpty ? .empty : .text(intern(v))
        } else if cellType == Self.tB {
            cell = .number(v == "1" ? 1 : 0)
        } else if v.isEmpty {
            cell = .empty
        } else if let d = Double(v.trimmingCharacters(in: .whitespaces)) {
            cell = .number(d)
        } else {
            cell = .text(intern(v))
        }
        guard cell != .empty, rowIndex >= 0, rowIndex < XMLSheet.maxRows, cellCol >= 0, cellCol < XMLSheet.maxCols else { return }
        if rowIndex >= out.count { out.append(contentsOf: repeatElement([], count: rowIndex - out.count + 1)) }
        let n = out[rowIndex].count
        if cellCol >= n { out[rowIndex].append(contentsOf: repeatElement(CellValue.empty, count: cellCol - n + 1)) }
        out[rowIndex][cellCol] = cell
    }

    /// UTF-8 → String, giải các thực thể XML.
    static func decode(_ input: [UInt8]) -> String {
        var bytes = input
        // Chuẩn hoá xuống dòng như bộ đọc XML (CRLF / CR → LF)
        if bytes.contains(0x0D) {
            var n: [UInt8] = []; n.reserveCapacity(bytes.count)
            var i = 0
            while i < bytes.count {
                if bytes[i] == 0x0D { n.append(0x0A); if i + 1 < bytes.count, bytes[i + 1] == 0x0A { i += 1 } }
                else { n.append(bytes[i]) }
                i += 1
            }
            bytes = n
        }
        guard bytes.contains(0x26) else { return String(decoding: bytes, as: UTF8.self) }
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            guard b == 0x26, let semi = bytes[i...].prefix(12).firstIndex(of: 0x3B) else { out.append(b); i += 1; continue }
            let ent = String(decoding: bytes[(i + 1)..<semi], as: UTF8.self)
            var scalar: Unicode.Scalar?
            switch ent {
            case "amp": scalar = "&"
            case "lt": scalar = "<"
            case "gt": scalar = ">"
            case "quot": scalar = "\""
            case "apos": scalar = "'"
            default:
                if ent.hasPrefix("#x") || ent.hasPrefix("#X") { scalar = UInt32(ent.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init) }
                else if ent.hasPrefix("#") { scalar = UInt32(ent.dropFirst()).flatMap(Unicode.Scalar.init) }
            }
            if let scalar {
                out.append(contentsOf: Array(String(Character(scalar)).utf8))
                i = semi + 1
            } else {
                out.append(b); i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
