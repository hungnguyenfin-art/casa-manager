import Charts
import SwiftUI
import CasaCore

/// A. TỔNG QUAN CASA
struct OverviewView: View {
    @Environment(CasaStore.self) private var store
    @Environment(SessionController.self) private var session
    var onOpenData: () -> Void = {}
    @State private var selected: CustomerSummary?
    @State private var showExport = false

    var body: some View {
        Group {
            if let report = store.report() {
                content(report)
            } else {
                VStack(spacing: Theme.Space.l) {
                    EmptyState(title: "Chưa có kỳ báo cáo",
                               message: store.role.canManageData
                                   ? (store.isDemoMode ? "Vào tab Dữ liệu để nhập file Excel/CSV hoặc nạp dữ liệu DEMO."
                                                       : "Vào tab Dữ liệu để nhập file Excel/CSV.")
                                   : "Liên hệ quản trị viên để nhập dữ liệu.",
                               systemImage: "chart.bar")
                    if store.role.canManageData {
                        Button("Mở tab Dữ liệu", action: onOpenData).buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .navigationTitle("Tổng quan CASA")
        .background(Theme.background)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { PeriodMenu() }
            if store.role.canExport && store.currentPeriod != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showExport = true } label: { Label("Xuất báo cáo", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .navigationDestination(for: StaffRoute.self) { StaffDetailView(mis: $0.mis) }
        .sheet(item: $selected) { CustomerDetailView(customer: $0) }
        .sheet(isPresented: $showExport) { ExportView() }
        .refreshable { try? await store.reload() }
    }

    private func content(_ r: CasaReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if r.isDemo { DemoBanner() }
                if !store.isDemoMode, let b = session.branch {
                    Label(b.name, systemImage: "building.2")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.brandText)
                }
                hero(r)
                if r.noBase {
                    MessageBox(text: "Kỳ này là kỳ đầu tiên trong lịch sử nên chưa có kỳ trước để tính biến động. Hãy nhập thêm file của ngày trước đó.", kind: .warn)
                }
                chartsSection(r)
                if store.role.seesWholeBranch { ranking(r) }
                topMovers(r)
            }
            .padding(Theme.Space.l)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }

    private func hero(_ r: CasaReport) -> some View {
        let t = r.totals
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("CASA \(PeriodID.label(r.periodID))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text(Fmt.money(t.end))
                .font(Typo.hero.monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text("triệu đồng cuối kỳ · \(t.diff.isFinite ? (t.diff >= 0 ? "tăng " : "giảm ") + Fmt.money(abs(t.diff)) + " so với " + r.baseLabel : "chưa có kỳ so sánh")")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
            Text((store.role.seesWholeBranch ? "Toàn chi nhánh" : "Dữ liệu của bạn") + " · " + PeriodID.dataLabel(r.periodID) + " · chỉ tính GL 421100000")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
            KPIGrid {
                KPICard(label: "Tổng số khách hàng", value: Fmt.int(t.customerCount), sub: "khách hàng", onBrand: true)
                KPICard(label: "Tổng \(r.baseLabel)", value: Fmt.money(t.base), sub: "triệu đồng", onBrand: true)
                KPICard(label: "Tổng CASA cuối kỳ", value: Fmt.money(t.end), sub: "triệu đồng", onBrand: true)
                KPICard(label: "Chênh lệch CK − \(r.baseShort)", value: Fmt.signed(t.diff), sub: "triệu đồng", trend: t.diff, onBrand: true)
                KPICard(label: "Tỷ lệ tăng trưởng", value: Fmt.percent(t.growth), sub: "(CK − \(r.baseShort)) / \(r.baseShort)", trend: t.growth, onBrand: true)
            }
        }
        .padding(Theme.Space.l)
        .background(Theme.brand, in: RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous))
    }

    @ViewBuilder
    private func chartsSection(_ r: CasaReport) -> some View {
        let staff = Calculator.ranking(r.staff)
        if !staff.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text("\(r.baseLabel) và cuối kỳ theo chuyên viên").font(Typo.section)
                BaseEndChart(staff: staff, baseLabel: r.baseLabel, name: { Fmt.shortName(store.name($0)) })
            }
            .card()
            if !r.noBase {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text("Tăng giảm CASA theo chuyên viên").font(Typo.section)
                    Text("CK − \(r.baseShort), triệu đồng").font(.caption).foregroundStyle(.secondary)
                    DiffChart(items: r.staff.stableSorted { $0.diff > $1.diff }.map { .init(id: $0.mis, label: Fmt.shortName(store.name($0.mis)), value: $0.diff) })
                }
                .card()
            }
        }
    }

    private func ranking(_ r: CasaReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Xếp hạng CASA theo chuyên viên").font(Typo.section)
            Text("sắp theo CASA cuối kỳ").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(Calculator.ranking(r.staff).enumerated()), id: \.element.id) { i, s in
                NavigationLink(value: StaffRoute(mis: s.mis)) {
                    HStack(spacing: Theme.Space.m) {
                        Text("\(i + 1)")
                            .font(.footnote.bold().monospacedDigit())
                            .frame(width: 26, height: 26)
                            .background(i < 3 ? Theme.brand : Theme.brandSoft, in: Circle())
                            .foregroundStyle(i < 3 ? .white : Theme.brandText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.name(s.mis)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("\(s.mis) · \(s.customerCount) KH").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.money(s.end)).font(.subheadline.monospacedDigit()).foregroundStyle(.primary)
                            Text("\(Fmt.signed(s.diff)) · \(Fmt.percent(s.growth))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.trend(s.diff))
                        }
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                if i < r.staff.count - 1 { Divider() }
            }
        }
        .card()
    }

    private func topMovers(_ r: CasaReport) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("10 khách hàng biến động lớn nhất").font(Typo.section)
            Text("theo trị tuyệt đối, giữ dấu tăng/giảm").font(.caption).foregroundStyle(.secondary)
            let top = Calculator.topMovers(r.customers)
            if top.isEmpty {
                Text("Chưa có biến động để xếp hạng.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Array(top.enumerated()), id: \.element.id) { i, c in
                Button { selected = c } label: {
                    CustomerRow(customer: c, rank: i + 1,
                                staffName: store.role.seesWholeBranch ? Fmt.shortName(store.name(c.mis)) : nil)
                }
                .buttonStyle(.plain)
                if i < top.count - 1 { Divider() }
            }
        }
        .card()
    }
}

/// Biểu đồ cột ngang: mốc so sánh và cuối kỳ của từng cán bộ.
struct BaseEndChart: View {
    let staff: [StaffSummary]
    let baseLabel: String
    let name: (String) -> String

    var body: some View {
        Chart {
            ForEach(staff) { s in
                if s.base.isFinite {
                    BarMark(x: .value("Triệu đồng", s.base), y: .value("Cán bộ", s.mis))
                        .foregroundStyle(by: .value("Loại", baseLabel))
                        .position(by: .value("Loại", baseLabel))
                }
                BarMark(x: .value("Triệu đồng", s.end), y: .value("Cán bộ", s.mis))
                    .foregroundStyle(by: .value("Loại", "CASA cuối kỳ"))
                    .position(by: .value("Loại", "CASA cuối kỳ"))
            }
        }
        // Trục dọc theo MISCODE (không trùng) rồi hiện họ tên – 2 cán bộ trùng tên không bị gộp cột.
        .chartYAxis {
            AxisMarks { v in
                AxisValueLabel { Text(v.as(String.self).map(name) ?? "") }
            }
        }
        .chartForegroundStyleScale([baseLabel: Theme.brandLight, "CASA cuối kỳ": Theme.brand])
        .chartLegend(position: .bottom)
        .frame(height: CGFloat(max(staff.count, 1)) * 46 + 40)
        .accessibilityLabel("Biểu đồ \(baseLabel) và CASA cuối kỳ theo chuyên viên")
    }
}

/// Biểu đồ tăng (xanh) / giảm (đỏ).
/// `id` (MISCODE / mã KH) làm trục dọc để 2 người trùng tên không bị gộp; `label` là chữ hiện ra.
struct DiffChart: View {
    struct Item { let id: String; let label: String; let value: Double }
    let items: [Item]

    var body: some View {
        let finite = items.filter { $0.value.isFinite }
        let labels = Dictionary(finite.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        Chart {
            ForEach(finite, id: \.id) { item in
                BarMark(x: .value("Biến động", item.value), y: .value("Tên", item.id))
                    .foregroundStyle(item.value >= 0 ? Theme.up : Theme.down)
                    .annotation(position: item.value >= 0 ? .trailing : .leading) {
                        Text(Fmt.signed(item.value))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Theme.trend(item.value))
                    }
            }
            RuleMark(x: .value("Mốc", 0)).foregroundStyle(.secondary)
        }
        .chartYAxis {
            AxisMarks { v in
                AxisValueLabel { Text(v.as(String.self).flatMap { labels[$0] } ?? "") }
            }
        }
        .frame(height: CGFloat(max(finite.count, 1)) * 30 + 24)
        .accessibilityLabel("Biểu đồ tăng giảm CASA")
    }
}
