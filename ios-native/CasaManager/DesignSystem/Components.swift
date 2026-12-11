import SwiftUI
import CasaCore

/// Khung thẻ dùng chung.
struct CardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

extension View {
    func card() -> some View { modifier(CardModifier()) }

    /// Hiện lỗi bằng hộp thoại chuẩn iOS.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Không thực hiện được", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Ô chỉ số (KPI).
struct KPICard: View {
    let label: String
    let value: String
    var sub: String? = nil
    var trend: Double? = nil
    var onBrand = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(label)
                .font(.caption)
                .foregroundStyle(onBrand ? Color.white.opacity(0.85) : .secondary)
            Text(value)
                .font(Typo.kpiValue)
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let sub {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(onBrand ? Color.white.opacity(0.75) : .secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.m)
        .background(onBrand ? Color.white.opacity(0.10) : Theme.brandSoft,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var valueColor: Color {
        guard let trend, trend.isFinite, trend != 0 else { return onBrand ? .white : .primary }
        if onBrand { return trend > 0 ? Color(hex: 0x86EFAC) : Color(hex: 0xFCA5A5) }
        return Theme.trend(trend)
    }
}

/// Lưới KPI tự xuống dòng theo bề rộng (iPhone 2 cột, iPad nhiều cột).
struct KPIGrid<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
            content
        }
    }
}

/// Nhãn tăng/giảm.
struct TrendChip: View {
    let diff: Double
    var body: some View {
        let t = Fmt.trend(diff)
        Text(t > 0 ? "Tăng" : t < 0 ? "Giảm" : (diff.isFinite ? "Không đổi" : "Chưa có"))
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(t > 0 ? Theme.up : t < 0 ? Theme.down : .secondary)
            .background(t > 0 ? Theme.upSoft : t < 0 ? Theme.downSoft : Color.secondary.opacity(0.12), in: Capsule())
    }
}

struct Chip: View {
    let text: String
    var color: Color = Theme.brandText
    var background: Color = Theme.brandSoft
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(color)
            .background(background, in: Capsule())
    }
}

/// Băng cảnh báo dữ liệu DEMO.
struct DemoBanner: View {
    var body: some View {
        Label("Dữ liệu DEMO giả lập — không dùng làm số liệu báo cáo thật", systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(hex: 0x2A1A00))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.m)
            .background(Theme.gold, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

struct MessageBox: View {
    enum Kind { case info, warn, error, ok }
    let text: String
    var kind: Kind = .info
    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.m)
            .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    private var fg: Color {
        switch kind { case .info: return Theme.brandText; case .warn: return Theme.warnText; case .error: return Theme.down; case .ok: return Theme.up }
    }
    private var bg: Color {
        switch kind { case .info: return Theme.brandSoft; case .warn: return Theme.warnSoft; case .error: return Theme.downSoft; case .ok: return Theme.upSoft }
    }
}

/// Một dòng khách hàng trong danh sách.
struct CustomerRow: View {
    let customer: CustomerSummary
    var rank: Int? = nil
    var staffName: String? = nil
    /// Số dư các kỳ trước để so sánh (báo cáo chuyên viên).
    var history: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            if let rank {
                Text("\(rank)")
                    .font(.footnote.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 22, alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(customer.name.isEmpty ? "(không tên)" : customer.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(customer.cif)
                    if let staffName { Text("· \(staffName)") }
                    if customer.lost { Chip(text: "Không còn") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if let history {
                    Text(history).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.money(customer.end))
                    .font(.subheadline.monospacedDigit())
                Text(Fmt.signed(customer.diff))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.trend(customer.diff))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Màn hình trống chuẩn iOS.
struct EmptyState: View {
    let title: String
    let message: String
    var systemImage = "tray"
    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(message))
    }
}

/// Chọn kỳ báo cáo trên thanh công cụ.
struct PeriodMenu: View {
    @Environment(CasaStore.self) private var store
    var body: some View {
        @Bindable var store = store
        if store.periods.isEmpty {
            EmptyView()
        } else {
            Menu {
                Picker("Kỳ báo cáo", selection: $store.currentPeriodID) {
                    ForEach(store.months.reversed(), id: \.self) { m in
                        let snap = store.latest(inMonth: m)
                        Text(PeriodID.label(m) + " · bản " + PeriodID.dayLabel(snap?.id ?? m) + (snap?.isDemo == true ? " (DEMO)" : "")).tag(m)
                    }
                }
            } label: {
                Label(PeriodID.short(store.currentPeriodID), systemImage: "calendar")
                    .labelStyle(.titleAndIcon)
            }
            .accessibilityLabel("Kỳ báo cáo \(PeriodID.label(store.currentPeriodID))")
        }
    }
}

/// Điều hướng tới báo cáo một cán bộ.
struct StaffRoute: Hashable {
    let mis: String
}
