import Charts
import SwiftUI
import CasaCore

/// C. BÁO CÁO THEO CHUYÊN VIÊN – danh sách cán bộ.
struct StaffListView: View {
    @Environment(CasaStore.self) private var store
    @State private var search = ""

    var body: some View {
        Group {
            if store.role == .staff, let mis = store.myMis {
                StaffDetailView(mis: mis)
            } else if let report = store.report() {
                list(report)
            } else {
                EmptyState(title: "Chưa có dữ liệu", message: "Chưa có kỳ báo cáo nào.", systemImage: "person.2")
            }
        }
        .navigationDestination(for: StaffRoute.self) { StaffDetailView(mis: $0.mis) }
    }

    private func list(_ r: CasaReport) -> some View {
        let byMis = Dictionary(uniqueKeysWithValues: r.staff.map { ($0.mis, $0) })
        let q = TextNorm.norm(search)
        let emps = store.staffChoices(periodID: r.periodID)
            .filter { q.isEmpty || TextNorm.norm($0.name + $0.mis).contains(q) }
            .stableSorted { (byMis[$0.mis]?.end ?? -1) > (byMis[$1.mis]?.end ?? -1) }
        return List {
            if r.isDemo { DemoBanner().listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            Section {
                ForEach(emps) { e in
                    NavigationLink(value: StaffRoute(mis: e.mis)) {
                        let s = byMis[e.mis]
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.name + (store.isFormer(e.mis) ? " (đã nghỉ)" : "")).font(.subheadline.weight(.semibold))
                                Text("\(e.mis) · \(s?.customerCount ?? 0) KH").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Fmt.money(s?.end ?? 0)).font(.subheadline.monospacedDigit())
                                Text(Fmt.signed(s?.diff ?? .nan))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.trend(s?.diff ?? .nan))
                            }
                        }
                    }
                }
            } header: {
                Text("\(PeriodID.label(r.periodID)) · CASA cuối kỳ, triệu đồng")
            }
        }
        .searchable(text: $search, prompt: "Tìm cán bộ hoặc MISCODE")
        .navigationTitle("Báo cáo chuyên viên")
        .toolbar { ToolbarItem(placement: .topBarLeading) { PeriodMenu() } }
    }
}

/// Báo cáo một chuyên viên.
struct StaffDetailView: View {
    @Environment(CasaStore.self) private var store
    let mis: String
    @State private var search = ""
    @State private var filter: CustomerFilter = .all
    @State private var sort: CustomerSort = .movement
    @State private var selected: CustomerSummary?
    @State private var showExport = false
    @State private var limit = 100

    var body: some View {
        Group {
            if let r = store.report(mis: mis) {
                content(r)
            } else {
                EmptyState(title: "Chưa có dữ liệu", message: "Chưa có kỳ báo cáo nào.", systemImage: "person")
            }
        }
        .navigationTitle(store.name(mis))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { PeriodMenu() }
            if store.role.canExport && store.currentPeriod != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showExport = true } label: { Label("Xuất báo cáo", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .sheet(item: $selected) { CustomerDetailView(customer: $0) }
        .sheet(isPresented: $showExport) { ExportView(initialScope: .staff(mis)) }
    }

    /// Dòng so sánh 3 kỳ: "31/10/2026: 1.000,00 · 30/11/2026: 1.500,00" (CK hiện ở cột phải).
    static func history(_ c: CustomerSummary, report r: CasaReport, earlier: CasaStore.EarlierSnapshot?) -> String? {
        guard !r.hasAvg, !r.noBase else { return nil }
        guard let prevID = r.basePeriodID else { return nil }
        let tag: (String) -> String = { $0.count > 7 ? PeriodID.dayLabel($0) : "CK " + PeriodID.short($0) }
        var parts: [String] = []
        if let e = earlier { parts.append("\(tag(e.periodID)): \(e.value(for: c).map(Fmt.money) ?? "—")") }
        parts.append("\(tag(prevID)): \(Fmt.money(c.base))")
        return parts.joined(separator: " · ")
    }

    private func content(_ r: CasaReport) -> some View {
        let s = r.staff.first { $0.mis == mis }
        let list = CustomerQuery.apply(r.customers, search: search, filter: filter, sort: sort)
        let earlier = store.earlierSnapshot(mis: mis)
        let ckLabel = r.periodID.count > 7 ? "CASA cuối kỳ (ngày \(PeriodID.dayLabel(r.periodID)))" : "CASA cuối kỳ"
        return List {
            Section {
                if r.isDemo { DemoBanner() }
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text("MISCODE \(mis) · \(PeriodID.label(r.periodID)) · triệu đồng")
                        .font(.caption).foregroundStyle(.secondary)
                    KPIGrid {
                        KPICard(label: "Số khách hàng", value: Fmt.int(s?.customerCount ?? 0),
                                sub: "\(s?.increased ?? 0) tăng · \(s?.decreased ?? 0) giảm")
                        if let earlier { KPICard(label: earlier.label, value: Fmt.money(earlier.total)) }
                        KPICard(label: r.baseLabel, value: Fmt.money(s?.base ?? .nan))
                        KPICard(label: ckLabel, value: Fmt.money(s?.end ?? 0))
                        KPICard(label: "Chênh lệch CK − \(r.baseShort)", value: Fmt.signed(s?.diff ?? .nan), trend: s?.diff)
                        KPICard(label: "Tăng trưởng", value: Fmt.percent(s?.growth ?? .nan), trend: s?.growth)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }
            let top = Calculator.topMovers(r.customers)
            if !top.isEmpty {
                Section("10 khách hàng biến động lớn nhất trong tháng") {
                    DiffChart(items: top.map { .init(id: $0.id, label: $0.name.isEmpty ? $0.cif : $0.name, value: $0.diff) })
                        .padding(.vertical, 6)
                }
            }
            Section {
                Picker("Lọc", selection: $filter) {
                    ForEach(CustomerFilter.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if list.isEmpty {
                    Text("Không có khách hàng phù hợp.").foregroundStyle(.secondary)
                }
                ForEach(list.prefix(limit)) { c in
                    Button { selected = c } label: {
                        CustomerRow(customer: c, history: Self.history(c, report: r, earlier: earlier))
                    }
                        .buttonStyle(.plain)
                }
                if list.count > limit {
                    Button("Xem thêm (\(list.count - limit) khách hàng)") { limit += 200 }
                }
            } header: {
                HStack {
                    Text("Khách hàng (\(list.count))")
                    Spacer()
                    Menu {
                        Picker("Sắp xếp", selection: $sort) {
                            ForEach(CustomerSort.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    } label: {
                        Label(sort.title, systemImage: "arrow.up.arrow.down")
                            .font(.caption)
                            .textCase(nil)
                    }
                    .accessibilityLabel("Sắp xếp: \(sort.title)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $search, prompt: "Tìm tên hoặc CIF")
        .sensoryFeedback(.selection, trigger: sort)
    }
}

/// Chi tiết một khách hàng và từng tài khoản.
struct CustomerDetailView: View {
    @Environment(CasaStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let customer: CustomerSummary

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("CIF", value: customer.cif)
                    LabeledContent("Chuyên viên", value: "\(store.name(customer.mis)) (\(customer.mis))")
                    if customer.lost { Chip(text: "Không còn trong kỳ này") }
                }
                Section("Số dư (triệu đồng)") {
                    LabeledContent(store.report()?.baseLabel ?? "Mốc so sánh", value: Fmt.money(customer.base))
                    LabeledContent("CASA cuối kỳ", value: Fmt.money(customer.end))
                    LabeledContent("Biến động") {
                        HStack {
                            Text(Fmt.signed(customer.diff)).foregroundStyle(Theme.trend(customer.diff)).monospacedDigit()
                            TrendChip(diff: customer.diff)
                        }
                    }
                }
                Section("Tài khoản (số liệu nguồn)") {
                    if customer.accounts.isEmpty {
                        Text("Không có tài khoản trong kỳ này.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(customer.accounts.enumerated()), id: \.offset) { _, a in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(a.acct.isEmpty ? "—" : a.acct).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(Fmt.money(a.end)).monospacedDigit()
                            }
                            Text("GL \(a.gl.isEmpty ? (a.type.isEmpty ? "—" : a.type) : a.gl)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(customer.name.isEmpty ? customer.cif : customer.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
