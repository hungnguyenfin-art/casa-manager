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
    private enum CellKind: UInt8 { case auto, shared, inline, str, bool }

    private let shared: [String]
    private(set) var out: [[CellValue]] = []

    // Trạng thái bảng
    private var rowIndex = -1
    private var nextCol = 0
    private var cellCol = 0
    private var cellKind = CellKind.auto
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
        if interned.count < 250_000 { interned[s] = s }
        return s
    }

    init(shared: [String]) {
        self.shared = shared
        tag.reserveCapacity(256)
        value.reserveCapacity(64)
        text.reserveCapacity(128)
    }

    static func parse(_ data: Data, shared: [String]) -> SheetRows {
        let r = SheetStreamReader(shared: shared)
        r.feed(data)
        return r.out
    }

    func feed(_ chunk: Data) {
        chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let buf = raw.bindMemory(to: UInt8.self)
            let n = buf.count
            var i = 0
            while i < n {
                if mode == .text {
                    var j = i
                    while j < n && buf[j] != 0x3C { j += 1 }   // '<'
                    if j > i {
                        if inV { value.append(contentsOf: buf[i..<j]) }
                        else if inT { text.append(contentsOf: buf[i..<j]) }
                    }
                    if j < n {
                        mode = .tag
                        tag.removeAll(keepingCapacity: true)
                        quote = 0
                        i = j + 1
                    } else {
                        i = n
                    }
                } else {
                    if tag.first == 0x21 || (tag.isEmpty && buf[i] == 0x21) { // '!': chú thích hoặc CDATA
                        var j = i
                        while j < n && buf[j] != 0x3E { j += 1 }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n {
                            tag.append(0x3E)
                            i = j + 1
                            finishBang()
                        } else {
                            i = n
                        }
                    } else if quote != 0 {
                        let q = quote
                        var j = i
                        while j < n && buf[j] != q { j += 1 }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n {
                            tag.append(q)
                            quote = 0
                            i = j + 1
                        } else {
                            i = n
                        }
                    } else {
                        var j = i
                        while j < n {
                            let b = buf[j]
                            if b == 0x3E || b == 0x22 || b == 0x27 { break }
                            j += 1
                        }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n {
                            let b = buf[j]
                            i = j + 1
                            if b == 0x22 || b == 0x27 {
                                quote = b
                                tag.append(b)
                            } else {                           // '>'
                                mode = .text
                                handleTag()
                            }
                        } else {
                            i = n
                        }
                    }
                }
            }
        }
    }

    private static let commentPrefix = Array("!--".utf8)
    private static let cdataPrefix = Array("![CDATA[".utf8)
    private static let ampEscaped = Array("&amp;".utf8)

    /// `<!-- … -->`, `<![CDATA[ … ]]>`, `<!DOCTYPE …>`
    private func finishBang() {
        if tag.starts(with: Self.commentPrefix) {
            guard tag.count >= 5, tag[tag.count - 2] == 0x2D, tag[tag.count - 3] == 0x2D else { return }
            mode = .text
        } else if tag.starts(with: Self.cdataPrefix) {
            let ccount = Self.cdataPrefix.count
            guard tag.count >= ccount + 3, tag[tag.count - 2] == 0x5D, tag[tag.count - 3] == 0x5D else { return }
            let content = tag[ccount..<(tag.count - 3)]
            // CDATA là chữ thô (không giải thực thể): thoát '&' để giải mã sau vẫn giữ nguyên.
            if inV || inT {
                let targetHasAmp = content.contains(0x26)
                if !targetHasAmp {
                    if inV { value.append(contentsOf: content) } else { text.append(contentsOf: content) }
                } else {
                    for b in content {
                        if b == 0x26 {
                            if inV { value.append(contentsOf: Self.ampEscaped) } else { text.append(contentsOf: Self.ampEscaped) }
                        } else {
                            if inV { value.append(b) } else { text.append(b) }
                        }
                    }
                }
            }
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
        var i = isEnd ? 1 : 0
        var nameStart = i
        while i < tag.count, !Self.isSpace(tag[i]), tag[i] != 0x2F {
            if tag[i] == 0x3A { nameStart = i + 1 }   // ':'
            i += 1
        }
        let nameLen = i - nameStart
        if isEnd {
            endElement(nameStart: nameStart, len: nameLen)
        } else {
            startElement(nameStart: nameStart, len: nameLen, attrsFrom: i)
            if selfClosing { endElement(nameStart: nameStart, len: nameLen) }
        }
    }

    private func startElement(nameStart: Int, len: Int, attrsFrom start: Int) {
        if len == 1 {
            let b = tag[nameStart]
            if b == 0x63 { // 'c'
                var rVal: ArraySlice<UInt8>?
                var tVal: ArraySlice<UInt8>?
                scanRTAttributes(from: start, r: &rVal, t: &tVal)
                if let rVal {
                    let c = Self.columnIndex(rVal)
                    cellCol = c >= 0 ? c : nextCol
                } else {
                    cellCol = nextCol
                }
                nextCol = cellCol + 1
                cellKind = tVal.map(Self.parseCellKind) ?? .auto
                value.removeAll(keepingCapacity: true)
                text.removeAll(keepingCapacity: true)
            } else if b == 0x76 { // 'v'
                inV = true
            } else if b == 0x74 { // 't'
                inT = true
            }
        } else if len == 3, tag[nameStart] == 0x72, tag[nameStart + 1] == 0x6F, tag[nameStart + 2] == 0x77 { // "row"
            if let r = findRAttribute(from: start), let n = Self.parseAsciiInt(r) {
                rowIndex = n - 1
            } else {
                rowIndex += 1
            }
            nextCol = 0
        }
    }

    private func endElement(nameStart: Int, len: Int) {
        if len == 1 {
            let b = tag[nameStart]
            if b == 0x76 { inV = false }
            else if b == 0x74 { inT = false }
            else if b == 0x63 { storeCell() }
        }
    }

    /// Quét 1 lần tìm thuộc tính `r` và `t` không có tiền tố namespace (không cấp phát mảng).
    private func scanRTAttributes(from start: Int, r: inout ArraySlice<UInt8>?, t: inout ArraySlice<UInt8>?) {
        var i = start
        let n = tag.count
        while i < n {
            while i < n, Self.isSpace(tag[i]) || tag[i] == 0x2F { i += 1 }
            let ks = i
            var hasColon = false
            while i < n, tag[i] != 0x3D, !Self.isSpace(tag[i]) {
                if tag[i] == 0x3A { hasColon = true }
                i += 1
            }
            let klen = i - ks
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x3D else { return }
            i += 1
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x22 || tag[i] == 0x27 else { return }
            let q = tag[i]
            i += 1
            let vs = i
            while i < n, tag[i] != q { i += 1 }
            let ve = min(i, n)
            i += 1
            if !hasColon && klen == 1 {
                let kb = tag[ks]
                if kb == 0x72 && r == nil {
                    r = tag[vs..<ve]
                    if t != nil { return }
                } else if kb == 0x74 && t == nil {
                    t = tag[vs..<ve]
                    if r != nil { return }
                }
            }
        }
    }

    private func findRAttribute(from start: Int) -> ArraySlice<UInt8>? {
        var i = start
        let n = tag.count
        while i < n {
            while i < n, Self.isSpace(tag[i]) || tag[i] == 0x2F { i += 1 }
            let ks = i
            var hasColon = false
            while i < n, tag[i] != 0x3D, !Self.isSpace(tag[i]) {
                if tag[i] == 0x3A { hasColon = true }
                i += 1
            }
            let klen = i - ks
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x3D else { return nil }
            i += 1
            while i < n, Self.isSpace(tag[i]) { i += 1 }
            guard i < n, tag[i] == 0x22 || tag[i] == 0x27 else { return nil }
            let q = tag[i]
            i += 1
            let vs = i
            while i < n, tag[i] != q { i += 1 }
            let ve = min(i, n)
            i += 1
            if !hasColon && klen == 1 && tag[ks] == 0x72 { return tag[vs..<ve] }
        }
        return nil
    }

    @inline(__always)
    private static func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D }

    @inline(__always)
    private static func columnIndex(_ bytes: ArraySlice<UInt8>) -> Int {
        var n = 0
        for v in bytes {
            if v >= 65 && v <= 90 { n = n &* 26 &+ Int(v - 64) }
            else if v >= 97 && v <= 122 { n = n &* 26 &+ Int(v - 96) }
            else { break }
        }
        return n - 1
    }

    private static let tInline = Array("inlineStr".utf8)
    private static let tStr = Array("str".utf8)

    private static func parseCellKind(_ slice: ArraySlice<UInt8>) -> CellKind {
        switch slice.count {
        case 1:
            let b = slice[slice.startIndex]
            if b == 0x73 { return .shared } // "s"
            if b == 0x62 { return .bool }   // "b"
            if b == 0x65 { return .str }    // "e"
            return .auto
        case 3:
            return slice.elementsEqual(tStr) ? .str : .auto
        case 9:
            return slice.elementsEqual(tInline) ? .inline : .auto
        default:
            return .auto
        }
    }

    @inline(__always)
    private static func parseAsciiInt<C: BidirectionalCollection>(_ bytes: C) -> Int? where C.Element == UInt8 {
        var i = bytes.startIndex
        let end = bytes.endIndex
        while i < end && isSpace(bytes[i]) { i = bytes.index(after: i) }
        var j = end
        while j > i {
            let prev = bytes.index(before: j)
            if isSpace(bytes[prev]) { j = prev } else { break }
        }
        guard i < j else { return nil }
        var neg = false
        if bytes[i] == 0x2D { neg = true; i = bytes.index(after: i) }
        else if bytes[i] == 0x2B { i = bytes.index(after: i) }
        guard i < j else { return nil }
        var acc = 0
        var count = 0
        while i < j {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            count += 1
            guard count <= 15 else { return nil }
            acc = acc &* 10 &+ Int(b - 0x30)
            i = bytes.index(after: i)
        }
        return neg ? -acc : acc
    }

    private func storeCell() {
        let cell: CellValue
        switch cellKind {
        case .shared:
            if !value.contains(0x26), !value.contains(where: { $0 >= 0x80 }) {
                if let idx = Self.parseAsciiInt(value) {
                    cell = (idx >= 0 && idx < shared.count) ? .text(shared[idx]) : .empty
                } else {
                    cell = .empty
                }
            } else {
                let v = Self.decode(value)
                let idx = Int(v.trimmingCharacters(in: .whitespaces)) ?? -1
                cell = (idx >= 0 && idx < shared.count) ? .text(shared[idx]) : .empty
            }
        case .inline:
            cell = .text(intern(Self.decode(text)))
        case .str:
            cell = value.isEmpty ? .empty : .text(intern(Self.decode(value)))
        case .bool:
            if value.count == 1 && value[0] == 0x31 {
                cell = .number(1)
            } else if !value.contains(0x26) && !value.contains(0x0D) {
                cell = .number(0)
            } else {
                cell = .number(Self.decode(value) == "1" ? 1 : 0)
            }
        case .auto:
            if value.isEmpty {
                cell = .empty
            } else if !value.contains(0x26), !value.contains(0x0D), !value.contains(where: { $0 >= 0x80 }) {
                // Fast path ASCII không thực thể XML
                var lo = 0, hi = value.count
                while lo < hi && (value[lo] == 0x20 || value[lo] == 0x09 || value[lo] == 0x0A) { lo += 1 }
                while hi > lo && (value[hi - 1] == 0x20 || value[hi - 1] == 0x09 || value[hi - 1] == 0x0A) { hi -= 1 }
                if lo < hi, let intVal = Self.parseAsciiInt(value[lo..<hi]) {
                    cell = .number(Double(intVal))
                } else if lo < hi, let first = value[lo] as UInt8?,
                          (first >= 0x30 && first <= 0x39) || first == 0x2D || first == 0x2B || first == 0x2E,
                          let d = Double(String(decoding: value[lo..<hi], as: UTF8.self)) {
                    cell = .number(d)
                } else {
                    cell = .text(intern(String(decoding: value, as: UTF8.self)))
                }
            } else {
                let v = Self.decode(value)
                if let d = Double(v.trimmingCharacters(in: .whitespaces)) { cell = .number(d) }
                else { cell = .text(intern(v)) }
            }
        }
        guard cell != .empty, rowIndex >= 0, rowIndex < XMLSheet.maxRows, cellCol >= 0, cellCol < XMLSheet.maxCols else { return }
        if rowIndex >= out.count { out.append(contentsOf: repeatElement([], count: rowIndex - out.count + 1)) }
        let n = out[rowIndex].count
        if cellCol >= n { out[rowIndex].append(contentsOf: repeatElement(CellValue.empty, count: cellCol - n + 1)) }
        out[rowIndex][cellCol] = cell
    }

    /// UTF-8 → String, giải các thực thể XML.
    static func decode(_ input: [UInt8]) -> String {
        if !input.contains(0x0D) && !input.contains(0x26) {
            return String(decoding: input, as: UTF8.self)
        }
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

/// Bộ đọc `xl/sharedStrings.xml` theo từng đoạn khi giải nén (tránh giữ cả file XML lớn trong RAM và XMLParser Objective-C).
final class SharedStringsStreamReader {
    private(set) var items: [String] = []
    private var current: [UInt8] = []
    private var inT = false
    private var inPhonetic = false

    private enum Mode { case text, tag }
    private var mode = Mode.text
    private var tag: [UInt8] = []
    private var quote: UInt8 = 0

    init() {
        tag.reserveCapacity(128)
        current.reserveCapacity(256)
    }

    static func parse(_ data: Data) -> [String] {
        let r = SharedStringsStreamReader()
        r.feed(data)
        return r.items
    }

    func feed(_ chunk: Data) {
        chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let buf = raw.bindMemory(to: UInt8.self)
            let n = buf.count
            var i = 0
            while i < n {
                if mode == .text {
                    var j = i
                    while j < n && buf[j] != 0x3C { j += 1 }
                    if j > i, inT && !inPhonetic {
                        current.append(contentsOf: buf[i..<j])
                    }
                    if j < n {
                        mode = .tag
                        tag.removeAll(keepingCapacity: true)
                        quote = 0
                        i = j + 1
                    } else {
                        i = n
                    }
                } else {
                    if tag.first == 0x21 || (tag.isEmpty && buf[i] == 0x21) {
                        var j = i
                        while j < n && buf[j] != 0x3E { j += 1 }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n {
                            tag.append(0x3E)
                            i = j + 1
                            finishBang()
                        } else {
                            i = n
                        }
                    } else if quote != 0 {
                        let q = quote
                        var j = i
                        while j < n && buf[j] != q { j += 1 }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n { tag.append(q); quote = 0; i = j + 1 } else { i = n }
                    } else {
                        var j = i
                        while j < n {
                            let b = buf[j]
                            if b == 0x3E || b == 0x22 || b == 0x27 { break }
                            j += 1
                        }
                        if j > i { tag.append(contentsOf: buf[i..<j]) }
                        if j < n {
                            let b = buf[j]
                            i = j + 1
                            if b == 0x22 || b == 0x27 { quote = b; tag.append(b) }
                            else { mode = .text; handleTag() }
                        } else {
                            i = n
                        }
                    }
                }
            }
        }
    }

    private static let commentPrefix = Array("!--".utf8)
    private static let cdataPrefix = Array("![CDATA[".utf8)
    private static let ampEscaped = Array("&amp;".utf8)

    private func finishBang() {
        if tag.starts(with: Self.commentPrefix) {
            guard tag.count >= 5, tag[tag.count - 2] == 0x2D, tag[tag.count - 3] == 0x2D else { return }
            mode = .text
        } else if tag.starts(with: Self.cdataPrefix) {
            let ccount = Self.cdataPrefix.count
            guard tag.count >= ccount + 3, tag[tag.count - 2] == 0x5D, tag[tag.count - 3] == 0x5D else { return }
            if inT && !inPhonetic {
                let content = tag[ccount..<(tag.count - 3)]
                if !content.contains(0x26) {
                    current.append(contentsOf: content)
                } else {
                    for b in content {
                        if b == 0x26 { current.append(contentsOf: Self.ampEscaped) } else { current.append(b) }
                    }
                }
            }
            mode = .text
        } else {
            mode = .text
        }
    }

    private func handleTag() {
        guard let first = tag.first, first != 0x3F else { return }
        let isEnd = first == 0x2F
        let selfClosing = !isEnd && tag.last == 0x2F
        var i = isEnd ? 1 : 0
        var nameStart = i
        while i < tag.count, !(tag[i] == 0x20 || tag[i] == 0x09 || tag[i] == 0x0A || tag[i] == 0x0D), tag[i] != 0x2F {
            if tag[i] == 0x3A { nameStart = i + 1 }
            i += 1
        }
        let len = i - nameStart
        if isEnd {
            endElement(nameStart: nameStart, len: len)
        } else {
            startElement(nameStart: nameStart, len: len)
            if selfClosing { endElement(nameStart: nameStart, len: len) }
        }
    }

    private func startElement(nameStart: Int, len: Int) {
        if len == 1, tag[nameStart] == 0x74 { inT = true }                                                      // "t"
        else if len == 2, tag[nameStart] == 0x73, tag[nameStart + 1] == 0x69 { current.removeAll(keepingCapacity: true) } // "si"
        else if len == 3, tag[nameStart] == 0x72, tag[nameStart + 1] == 0x50, tag[nameStart + 2] == 0x68 { inPhonetic = true } // "rPh"
    }

    private func endElement(nameStart: Int, len: Int) {
        if len == 1, tag[nameStart] == 0x74 { inT = false }                                                     // "t"
        else if len == 2, tag[nameStart] == 0x73, tag[nameStart + 1] == 0x69 { items.append(SheetStreamReader.decode(current)) } // "si"
        else if len == 3, tag[nameStart] == 0x72, tag[nameStart + 1] == 0x50, tag[nameStart + 2] == 0x68 { inPhonetic = false } // "rPh"
    }
}
