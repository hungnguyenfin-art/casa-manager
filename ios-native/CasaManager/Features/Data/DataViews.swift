import SwiftUI
import UniformTypeIdentifiers
import CasaCore

/// B. QUẢN LÝ DỮ LIỆU (chỉ ADMIN)
struct DataView: View {
    @Environment(CasaStore.self) private var store
    @State private var showImport = false
    @State private var showRestorePicker = false
    @State private var pendingDelete: Period?
    @State private var pendingRestore: BackupFile?
    @State private var confirmDemo = false
    @State private var share: SharedFile?
    @State private var error: String?
    @State private var success = 0
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Button {
                    showImport = true
                } label: {
                    Label("Nhập file Excel / CSV", systemImage: "square.and.arrow.down.on.square")
                        .font(.headline)
                }
                Text("Chỉ tính dòng có GL 421100000. CASA cuối kỳ lấy cột Số tiền nguyên tệ; cán bộ nhận diện theo MISCODE (AC1_SEGMT).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if store.periods.isEmpty {
                Section("Lịch sử nhập theo ngày") {
                    Text("Chưa có bản nào.").foregroundStyle(.secondary)
                }
            }
            ForEach(store.months.reversed(), id: \.self) { m in
                let snaps = store.snapshots(inMonth: m)
                Section {
                ForEach(Array(snaps.enumerated()), id: \.element.id) { i, p in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(PeriodID.dayLabel(p.id)).font(.subheadline.weight(.semibold))
                            if i == 0 { Chip(text: "Dùng cho báo cáo", color: Theme.up, background: Theme.upSoft) }
                            if p.isDemo { Chip(text: "DEMO", color: Color(hex: 0x2A1A00), background: Theme.gold) }
                            Spacer()
                            Text("\(Fmt.int(p.rows.count)) dòng").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Text(p.fileName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text("Nhập lúc \(p.importedAt) · đơn vị nguồn \(p.unit == .dong ? "đồng" : "triệu đồng") · loại bỏ \(p.excluded) dòng")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .opacity(i == 0 ? 1 : 0.75)
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = p } label: { Label("Xoá", systemImage: "trash") }
                    }
                    .contextMenu {
                        Button(role: .destructive) { pendingDelete = p } label: { Label("Xoá bản này", systemImage: "trash") }
                    }
                }
                } header: {
                    Text("\(PeriodID.label(m)) · \(snaps.count) bản")
                } footer: {
                    if m == store.months.first {
                        Text("Mỗi file là một bản theo ngày báo cáo (câu “Đến ngày …” trong file). Báo cáo tháng dùng bản mới nhất; kỳ trước là file tải lên ngay trước đó. "
                             + (store.isDemoMode ? "Chế độ DEMO: dữ liệu lưu trên máy này." : "Dữ liệu lưu trên Supabase, phân quyền bằng Row Level Security."))
                    }
                }
            }

            Section("Công cụ") {
                if store.isDemoMode {
                    Button { confirmDemo = true } label: { Label("Nạp dữ liệu DEMO (2 kỳ)", systemImage: "wand.and.stars") }
                }
                if store.isDemoMode {
                    Button { shareSample() } label: { Label("Tải file mẫu DEMO (.xlsx)", systemImage: "doc.badge.arrow.up") }
                }
                Button { Task { await backup() } } label: { Label("Sao lưu (.json)", systemImage: "externaldrive.badge.checkmark") }
                Button { showRestorePicker = true } label: { Label("Khôi phục từ sao lưu", systemImage: "arrow.counterclockwise") }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Quản lý dữ liệu")
        .overlay { if busy { ProgressView().controlSize(.large) } }
        .disabled(busy)
        .sheet(isPresented: $showImport) { ImportFlowView() }
        .sheet(item: $share) { ShareSheet(items: [$0.url]) }
        .fileImporter(isPresented: $showRestorePicker, allowedContentTypes: [.json]) { result in
            handleRestorePick(result)
        }
        .alert("Xoá bản số liệu?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { p in
            Button("Xoá bản này", role: .destructive) { Task { await delete(p) } }
            Button("Huỷ", role: .cancel) {}
        } message: { p in
            let snaps = store.snapshots(inMonth: PeriodID.month(of: p.id))
            let fallback = snaps.first?.id == p.id && snaps.count > 1 ? " Báo cáo \(p.label) sẽ chuyển sang dùng bản \(PeriodID.dayLabel(snaps[1].id))." : ""
            Text("Xoá bản \(PeriodID.dayLabel(p.id)) của \(p.label).\(fallback) Không thể hoàn tác — nên sao lưu trước.")
        }
        .alert("Nạp dữ liệu DEMO?", isPresented: $confirmDemo) {
            Button("Nạp DEMO") { Task { await loadDemo() } }
            Button("Huỷ", role: .cancel) {}
        } message: {
            let ids = store.demoPeriodsToLoad
            Text(ids.isEmpty ? "Các kỳ DEMO trùng kỳ dữ liệu thật — sẽ không nạp."
                 : "Tạo \(ids.count) kỳ giả lập (\(ids.map(PeriodID.label).joined(separator: ", "))) với khách hàng “KH DEMO”. Kỳ có dữ liệu thật không bị đụng tới.")
        }
        .alert("Khôi phục sao lưu?", isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
               presenting: pendingRestore) { f in
            Button("Khôi phục", role: .destructive) { Task { await restore(f) } }
            Button("Huỷ", role: .cancel) {}
        } message: { f in
            Text("Nạp \(f.periods.count) kỳ từ sao lưu. Kỳ trùng tháng sẽ bị thay bằng bản trong sao lưu; kỳ khác giữ nguyên.")
        }
        .errorAlert($error)
        .sensoryFeedback(.success, trigger: success)
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do { try await work(); success += 1 } catch { self.error = error.localizedDescription }
    }

    private func delete(_ p: Period) async { await run { try await store.deletePeriod(p.id) } }
    private func loadDemo() async { await run { try await store.loadDemo() } }
    private func restore(_ f: BackupFile) async { await run { try await store.restore(f) } }

    private func backup() async {
        await run {
            let data = try await store.backupData()
            share = try SharedFile.write(data, name: "CASA_saoluu_\(Clock.dayString()).json")
        }
    }

    private func shareSample() {
        do {
            let data = try DemoData.sampleWorkbook(employees: store.employees)
            share = try SharedFile.write(data, name: "CASA_file_mau_DEMO.xlsx")
        } catch { self.error = error.localizedDescription }
    }

    private func handleRestorePick(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let data = try SharedFile.read(url)
            pendingRestore = try BackupFile.decode(data)
        } catch {
            self.error = "Khôi phục thất bại: \(error.localizedDescription)"
        }
    }
}

/// Luồng nhập 3 bước.
struct ImportFlowView: View {
    @Environment(CasaStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model = ImportModel()
    @State private var showPicker = false
    @State private var confirmImport = false
    @State private var error: String?
    @State private var importing = false

    private static let fileTypes: [UTType] = {
        var t: [UTType] = [.commaSeparatedText, .plainText, .spreadsheet]
        for ext in ["xlsx", "xlsm"] { if let u = UTType(filenameExtension: ext) { t.append(u) } }
        return t
    }()

    var body: some View {
        NavigationStack {
            Form {
                stepHeader
                switch model.step {
                case .choose: chooseStep
                case .mapping: mappingStep
                case .preview: previewStep
                }
            }
            .navigationTitle("Nhập dữ liệu CASA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() }.disabled(importing) }
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: Self.fileTypes) { result in
                Task { await pick(result) }
            }
            .alert("Xác nhận nhập dữ liệu", isPresented: $confirmImport) {
                Button(existing == nil ? "Nhập dữ liệu" : "Thay bản ngày này", role: existing == nil ? nil : ButtonRole.destructive) {
                    Task { await commit() }
                }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text(confirmMessage)
            }
            .errorAlert($error)
            .interactiveDismissDisabled(importing || model.isReading || model.isValidating)
            .onDisappear {
                // Đóng màn nhập: chờ màn báo cáo vẽ xong rồi mới xoá dấu (crash lúc vẽ báo cáo vẫn được ghi lại).
                CrashTrail.clearLater(seconds: 3)
            }
        }
    }

    private var existing: Period? { model.periodID.isEmpty ? nil : store.period(model.periodID) }

    private var confirmMessage: String {
        guard let r = model.result else { return "" }
        var s = "Nhập \(r.rows.count) dòng hợp lệ thành bản số liệu ngày \(PeriodID.dayLabel(model.periodID)) của \(PeriodID.label(model.periodID)) (đơn vị nguồn: \(model.unit == .dong ? "đồng" : "triệu đồng")). Báo cáo tháng sẽ dùng bản này."
        if r.stats.err + r.stats.dup > 0 { s += "\n\(r.stats.err) dòng lỗi và \(r.stats.dup) dòng trùng sẽ KHÔNG được nhập." }
        let others = store.snapshots(inMonth: PeriodID.month(of: model.periodID)).filter { $0.id != model.periodID }
        if !others.isEmpty { s += "\nGiữ nguyên \(others.count) bản đã nhập trước trong tháng (\(others.map { PeriodID.dayLabel($0.id) }.joined(separator: ", ")))." }
        if let e = existing { s += "\nĐã có bản số liệu ngày \(PeriodID.dayLabel(model.periodID)) (nhập lúc \(e.importedAt), \(e.rows.count) dòng). Bản đó sẽ được thay bằng bản này; các ngày khác giữ nguyên." }
        return s
    }

    private var stepHeader: some View {
        Section {
            HStack(spacing: Theme.Space.s) {
                stepChip("1. Chọn file", .choose)
                stepChip("2. Ghép cột", .mapping)
                stepChip("3. Kiểm tra", .preview)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private func stepChip(_ title: String, _ s: ImportModel.Step) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .foregroundStyle(model.step == s ? .white : Theme.brandText)
            .background(model.step == s ? Theme.brand : Theme.brandSoft, in: Capsule())
    }

    @ViewBuilder
    private var chooseStep: some View {
        Section {
            Picker("Đơn vị số tiền trong file", selection: $model.unit) {
                ForEach(SourceUnit.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Bản số liệu")
        } footer: {
            Text("Ngày báo cáo lấy từ câu “Đến ngày …” trong file (không có thì dùng ngày ở cột 5). Mỗi ngày một bản số liệu; báo cáo tháng dùng bản mới nhất trong tháng.")
        }
        Section {
            Button {
                showPicker = true
            } label: {
                HStack(spacing: 10) {
                    if model.isReading { ProgressView() }
                    Label(model.isReading ? (model.readingDetail.isEmpty ? "Đang đọc file…" : model.readingDetail) : "Chọn file Excel (.xlsx) hoặc CSV",
                          systemImage: "doc.text.magnifyingglass")
                }
            }
            .disabled(model.isReading)
            if model.isReading {
                Text("Đang tách dữ liệu và nhận diện ngày báo cáo, vui lòng giữ màn hình mở…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Cột bắt buộc: AC1_SEGMT (MISCODE), CIF, GL, Số tiền nguyên tệ; ngày báo cáo lấy từ câu “Đến ngày …” trong file (không có thì dùng cột 5). File .xls cũ hãy lưu lại thành .xlsx.")
        }
    }

    @ViewBuilder
    private var mappingStep: some View {
        Section {
            LabeledContent("File", value: model.fileName)
            if model.isAnalyzing {
                LabeledContent("Ngày báo cáo") {
                    HStack(spacing: 6) { ProgressView(); Text("Đang tìm…").foregroundStyle(.secondary) }
                }
            } else if let d = model.dataDate {
                LabeledContent("Ngày báo cáo") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(PeriodID.dayLabel(d.id)).fontWeight(.semibold)
                        if d.source == .denNgay, let r = model.reportDate {
                            Text("câu “\(r.text)” ở ô \(r.cell)").font(.caption).foregroundStyle(.secondary)
                        } else if let c = model.column5Date {
                            Text("ô \(c.cell), cột 5 của file").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("Thuộc tháng", value: PeriodID.label(d.id))
            } else {
                MessageBox(text: "Không tìm thấy câu “Đến ngày …” trong file và cột 5 cũng không có ngày. Ngày báo cáo quyết định bản số liệu thuộc ngày/tháng nào nên không thể nhập file này.", kind: .error)
            }
            if let d = model.dataDate, d.source == .column5 {
                MessageBox(text: "Không thấy câu “Đến ngày …” trong file — tạm dùng ngày ở cột 5 (\(PeriodID.dayLabel(d.id))). Kiểm tra lại file trước khi nhập.", kind: .warn)
            }
            if let r = model.reportDate, !r.others.isEmpty {
                MessageBox(text: "File có nhiều câu “Đến ngày” với ngày khác nhau (\(([r.id] + r.others).map(PeriodID.dayLabel).joined(separator: ", "))). Dùng câu đầu tiên: \(PeriodID.dayLabel(r.id)) (ô \(r.cell)).", kind: .warn)
            }
            if let r = model.reportDate, let c = model.column5Date, c.id != r.id {
                MessageBox(text: "Cột 5 ghi ngày \(PeriodID.dayLabel(c.id)), khác câu “Đến ngày” (\(PeriodID.dayLabel(r.id))). Dùng ngày trong câu “Đến ngày”.", kind: .warn)
            }
            if model.reportDate == nil, let c = model.column5Date, !c.others.isEmpty {
                MessageBox(text: "Cột 5 có nhiều ngày khác nhau (\(([c.id] + c.others).map(PeriodID.dayLabel).joined(separator: ", "))). Dùng ngày xuất hiện nhiều nhất: \(PeriodID.dayLabel(c.id)).", kind: .warn)
            }
            if model.dataDateInFuture {
                MessageBox(text: "Ngày báo cáo ở sau hôm nay — kiểm tra lại file.", kind: .warn)
            }
            if existing != nil {
                MessageBox(text: "Đã có bản số liệu ngày \(PeriodID.dayLabel(model.periodID)). Nhập tiếp sẽ thay bản đó (ứng dụng sẽ hỏi lại); các ngày khác giữ nguyên.", kind: .warn)
            }
            if let wb = model.workbook, wb.sheets.count > 1 {
                Picker("Trang tính", selection: Binding(get: { model.sheetIndex }, set: { model.selectSheet($0) })) {
                    ForEach(wb.sheets.indices, id: \.self) { Text(wb.sheets[$0].name).tag($0) }
                }
            }
            Picker("Dòng tiêu đề", selection: Binding(get: { model.headerIndex }, set: { model.selectHeader($0) })) {
                ForEach(0..<min(15, model.rows.count), id: \.self) { Text(model.rowPreview($0)).tag($0) }
            }
        } footer: {
            Text("Ứng dụng tự nhận cột; kiểm tra lại các trường có dấu *.")
        }
        Section("Ghép cột") {
            ForEach(ColumnMapper.fields, id: \.key) { f in
                Picker(selection: Binding(get: { model.map[f.key] ?? -1 }, set: { model.map[f.key] = $0; model.result = nil })) {
                    Text("— Không có —").tag(-1)
                    ForEach(model.columnChoices, id: \.self) { Text(model.columnTitle($0)).tag($0) }
                } label: {
                    Text(f.label + (f.required ? " *" : ""))
                        .foregroundStyle(f.required && (model.map[f.key] ?? -1) < 0 ? Theme.down : .primary)
                }
            }
        }
        Section {
            if !model.missing.isEmpty {
                MessageBox(text: "Thiếu cột bắt buộc: \(model.missing.map(\.label).joined(separator: ", ")).", kind: .error)
            }
            if model.hasDuplicateColumns {
                MessageBox(text: "Có hai trường đang ghép vào cùng một cột — hãy kiểm tra lại.", kind: .warn)
            }
            Button {
                Task { await model.validate(employees: store.employees) }
            } label: {
                HStack {
                    if model.isValidating { ProgressView() }
                    Text(model.isValidating ? "Đang kiểm tra…" : "Kiểm tra dữ liệu")
                }
            }
            .disabled(!model.missing.isEmpty || model.dataDate == nil || model.isAnalyzing || model.isValidating)
            Button("Chọn file khác", role: .destructive) { model.reset() }
        }
    }

    @ViewBuilder
    private var previewStep: some View {
        if let r = model.result {
            Section("Kết quả kiểm tra") {
                LabeledContent("Dòng đọc được", value: Fmt.int(r.stats.total))
                LabeledContent("Hợp lệ (GL 421100000)") { Text(Fmt.int(r.stats.valid)).foregroundStyle(Theme.up) }
                LabeledContent("Cảnh báo", value: Fmt.int(r.stats.warn))
                LabeledContent("Lỗi (loại bỏ)") { Text(Fmt.int(r.stats.err)).foregroundStyle(Theme.down) }
                LabeledContent("Trùng (không cộng)") { Text(Fmt.int(r.stats.dup)).foregroundStyle(Theme.down) }
                LabeledContent("GL khác 421100000", value: Fmt.int(r.stats.skip))
                if r.rows.isEmpty {
                    MessageBox(text: r.stats.skip > 0 && r.stats.err == 0
                               ? "Không có dòng nào thuộc GL 421100000 (tài khoản thanh toán) – có \(Fmt.int(r.stats.skip)) dòng GL khác. Kiểm tra lại file hoặc cột GL ở bước 2."
                               : "Không có dòng hợp lệ để nhập. Kiểm tra lại file và cách ghép cột ở bước 2.", kind: .error)
                } else if r.stats.err > 0 {
                    MessageBox(text: "Có \(r.stats.err) dòng không hợp lệ (MISCODE không có trong danh mục, thiếu CIF hoặc số tiền không đọc được). Các dòng này sẽ không được nhập.", kind: .error)
                } else {
                    MessageBox(text: "Không có dòng lỗi. Số liệu được giữ nguyên như file nguồn.", kind: .ok)
                }
            }
            Section {
                Picker("Lọc", selection: $model.statusFilter) {
                    Text("Tất cả").tag(RowStatus?.none)
                    ForEach(RowStatus.allCases, id: \.self) { Text($0.title).tag(RowStatus?.some($0)) }
                }
                .disabled(importing)
                ForEach(model.filteredStatus) { s in
                    PreviewRow(row: s, staffName: s.mis.isEmpty ? s.staff : store.name(s.mis))
                }
            } header: {
                Text("Xem trước (tối đa 200 dòng)")
            }
            Section {
                Button {
                    confirmImport = true
                } label: {
                    HStack(spacing: 10) {
                        if importing { ProgressView() }
                        Text(importing
                             ? "Đang gửi \(Fmt.int(r.rows.count)) dòng lên máy chủ…"
                             : "Nhập \(r.rows.count) dòng — bản ngày \(PeriodID.dayLabel(model.periodID))")
                            .fontWeight(.semibold)
                    }
                }
                .disabled(importing || r.rows.isEmpty || model.periodID.isEmpty)
                if importing {
                    Text("Đang lưu số liệu lên máy chủ, vui lòng giữ màn hình mở cho tới khi xong.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Quay lại ghép cột") { model.step = .mapping }
                    .disabled(importing)
            }
        }
    }

    private func pick(_ result: Result<URL, Error>) async {
        do {
            let url = try result.get()
            try await model.load(url: url)
        } catch {
            CrashTrail.clear()   // lỗi đã báo cho người dùng – không phải app bị đóng
            self.error = error.localizedDescription
        }
    }

    private func commit() async {
        guard let r = model.result else { return }
        importing = true
        defer { importing = false }
        CrashTrail.mark("gửi \(r.rows.count) dòng lên máy chủ – bản ngày \(PeriodID.dayLabel(model.periodID))")
        do {
            try await store.importPeriod(dataDate: model.periodID, unit: model.unit, fileName: model.fileName, result: r)
            CrashTrail.mark("tính báo cáo sau khi nhập \(r.rows.count) dòng")
            dismiss()
        } catch {
            CrashTrail.clear()
            self.error = error.localizedDescription
        }
    }
}

private struct PreviewRow: View {
    let row: RowReport
    let staffName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Dòng \(row.line)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Chip(text: row.status.title, color: fg, background: bg)
                Spacer()
                Text(Fmt.money(row.end)).font(.caption.monospacedDigit())
            }
            Text("\(row.mis.isEmpty ? row.rawMis : row.mis) · \(staffName)")
                .font(.subheadline.weight(.semibold)).lineLimit(1)
            Text("\(row.cif) \(row.cname)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            if !row.notes.isEmpty {
                Text(row.notes.joined(separator: "; ")).font(.caption2).foregroundStyle(fg)
            }
        }
    }

    private var fg: Color {
        switch row.status {
        case .ok: return Theme.up
        case .err, .dup: return Theme.down
        case .warn: return Theme.warnText
        case .skip: return .secondary
        }
    }
    private var bg: Color {
        switch row.status {
        case .ok: return Theme.upSoft
        case .err, .dup: return Theme.downSoft
        case .warn: return Theme.warnSoft
        case .skip: return Color.secondary.opacity(0.12)
        }
    }
}
