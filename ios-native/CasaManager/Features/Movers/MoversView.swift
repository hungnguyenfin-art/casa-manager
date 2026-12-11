import SwiftUI
import CasaCore

/// D. TOP KHÁCH HÀNG BIẾN ĐỘNG
struct MoversView: View {
    @Environment(CasaStore.self) private var store
    @State private var section: Section = .up
    @State private var staffPick = "all"
    @State private var selected: CustomerSummary?

    enum Section: String, CaseIterable, Identifiable {
        case up, down, balance, byStaff
        var id: String { rawValue }
        var title: String {
            switch self {
            case .up: return "Tăng"
            case .down: return "Giảm"
            case .balance: return "Số dư lớn"
            case .byStaff: return "Theo cán bộ"
            }
        }
    }

    private var sections: [Section] {
        store.role.seesWholeBranch ? Section.allCases : [.up, .down, .balance]
    }

    var body: some View {
        Group {
            if let r = store.report() {
                content(r)
            } else {
                EmptyState(title: "Chưa có dữ liệu", message: "Chưa có kỳ báo cáo nào.", systemImage: "arrow.up.arrow.down")
            }
        }
        .navigationTitle("Top biến động")
        .toolbar { ToolbarItem(placement: .topBarLeading) { PeriodMenu() } }
        .sheet(item: $selected) { CustomerDetailView(customer: $0) }
        // Đổi vai trò (vd ADMIN → STAFF) khi đang ở mục "Theo cán bộ": quay về mục được phép xem.
        .onChange(of: store.role, initial: true) { _, _ in
            if !sections.contains(section) { section = .up }
        }
    }

    private func content(_ r: CasaReport) -> some View {
        let showStaff = store.role.seesWholeBranch
        return List {
            SwiftUI.Section {
                if r.isDemo { DemoBanner() }
                Picker("Danh sách", selection: $section) {
                    ForEach(sections) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: section)
                if r.noBase && section != .balance {
                    MessageBox(text: "Chưa có kỳ trước nên chưa tính được biến động.", kind: .warn)
                }
            }
            switch section {
            case .up:
                rankedSection("Top 10 khách hàng tăng CASA", Calculator.topIncreases(r.customers), showStaff: showStaff)
            case .down:
                rankedSection("Top 10 khách hàng giảm CASA", Calculator.topDecreases(r.customers), showStaff: showStaff)
            case .balance:
                rankedSection("Top 10 khách hàng có số dư lớn nhất \(showStaff ? "toàn chi nhánh" : "của bạn")",
                              Calculator.topBalances(r.customers), showStaff: showStaff)
            case .byStaff:
                SwiftUI.Section {
                    Picker("Chuyên viên", selection: $staffPick) {
                        Text("Tất cả chuyên viên").tag("all")
                        ForEach(r.staff) { Text(store.name($0.mis)).tag($0.mis) }
                    }
                } footer: {
                    Text("Xếp theo trị tuyệt đối của biến động (CK − \(r.baseShort)), giữ dấu tăng/giảm.")
                }
                ForEach(r.staff.stableSorted { store.name($0.mis) < store.name($1.mis) }.filter { staffPick == "all" || $0.mis == staffPick }) { s in
                    let top = Calculator.topMovers(r.customers.filter { $0.mis == s.mis })
                    let up = top.filter { $0.diff > 0 }.reduce(0) { $0 + $1.diff }
                    let down = top.filter { $0.diff < 0 }.reduce(0) { $0 + $1.diff }
                    SwiftUI.Section {
                        if top.isEmpty { Text("Chưa có biến động để xếp hạng.").foregroundStyle(.secondary) }
                        ForEach(Array(top.enumerated()), id: \.element.id) { i, c in
                            Button { selected = c } label: { CustomerRow(customer: c, rank: i + 1) }.buttonStyle(.plain)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.name(s.mis)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("\(s.mis) · \(s.customerCount) KH · CK \(Fmt.money(s.end)) · tăng \(Fmt.signed(up)) · giảm \(Fmt.signed(down))")
                                .font(.caption2)
                        }
                        .textCase(nil)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func rankedSection(_ title: String, _ items: [CustomerSummary], showStaff: Bool) -> some View {
        SwiftUI.Section(title) {
            if items.isEmpty { Text("Không có khách hàng.").foregroundStyle(.secondary) }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, c in
                Button { selected = c } label: {
                    CustomerRow(customer: c, rank: i + 1, staffName: showStaff ? Fmt.shortName(store.name(c.mis)) : nil)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
