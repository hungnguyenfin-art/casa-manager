import SwiftUI
import CasaCore

/// ADMIN duyệt yêu cầu mở tài khoản: chọn vai trò (STAFF gắn MISCODE) hoặc từ chối.
struct AccountRequestsView: View {
    @Environment(SessionController.self) private var session
    @State private var requests: [AccountRequest] = []
    @State private var loading = false
    @State private var error: String?
    @State private var reviewing: AccountRequest?

    var body: some View {
        List {
            let pending = requests.filter(\.isPending)
            Section {
                if loading && requests.isEmpty {
                    HStack { ProgressView(); Text("Đang tải…").foregroundStyle(.secondary) }
                } else if pending.isEmpty {
                    Text("Không có yêu cầu nào đang chờ.").foregroundStyle(.secondary)
                }
                ForEach(pending) { r in
                    Button { reviewing = r } label: { RequestRow(request: r, branch: branchName(r.branch_id)) }
                }
            } header: {
                Text("Chờ duyệt (\(pending.count))")
            } footer: {
                Text("Tài khoản chưa duyệt không xem được số liệu nào. Khi duyệt, chọn chi nhánh và vai trò; STAFF chỉ xem khách hàng của MISCODE được gắn.")
            }
            let done = requests.filter { !$0.isPending }
            if !done.isEmpty {
                Section("Đã xử lý") {
                    ForEach(done) { r in
                        Button { reviewing = r } label: { RequestRow(request: r, branch: branchName(r.branch_id)) }
                    }
                }
            }
        }
        .navigationTitle("Duyệt tài khoản mới")
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $reviewing) { r in
            ApproveSheet(request: r) { await load() }
        }
        .errorAlert($error)
    }

    private func branchName(_ id: String?) -> String? {
        id.flatMap { id in session.branches.first { $0.id == id }?.name }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do { requests = try await session.accountRequests() } catch { self.error = error.localizedDescription }
    }
}

private struct RequestRow: View {
    let request: AccountRequest
    let branch: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(request.full_name).foregroundStyle(.primary).fontWeight(.semibold)
                Spacer()
                Chip(text: request.statusTitle,
                     color: request.isPending ? Theme.brandText : .secondary,
                     background: request.isPending ? Theme.brandSoft : Color.secondary.opacity(0.12))
            }
            Text(request.email).font(.caption).foregroundStyle(.secondary)
            Label(branch ?? "Chưa chọn chi nhánh", systemImage: "building.2")
                .font(.caption)
                .foregroundStyle(branch == nil ? Theme.down : .secondary)
            HStack(spacing: 8) {
                if let m = request.miscode { Text("MISCODE \(m)").font(.caption.monospaced()) }
                if let n = request.note { Text(n).font(.caption).lineLimit(1) }
            }
            .foregroundStyle(.secondary)
        }
    }
}

private struct ApproveSheet: View {
    @Environment(SessionController.self) private var session
    @Environment(\.dismiss) private var dismiss
    let request: AccountRequest
    let onChange: () async -> Void
    @State private var role: Role = .staff
    @State private var miscode = ""
    @State private var branchID = ""
    /// Danh mục cán bộ đang hoạt động của chi nhánh được chọn.
    @State private var employees: [Employee] = []
    @State private var loadingEmployees = false
    @State private var busy = false
    @State private var error: String?
    @State private var confirmReject = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Người đăng ký") {
                    LabeledContent("Họ tên", value: request.full_name)
                    LabeledContent("Email", value: request.email)
                    LabeledContent("MISCODE khai", value: request.miscode ?? "—")
                    if let n = request.note { LabeledContent("Ghi chú", value: n) }
                    LabeledContent("Trạng thái", value: request.statusTitle)
                }
                Section {
                    Picker("Chi nhánh", selection: $branchID) {
                        Text("— Chọn chi nhánh —").tag("")
                        ForEach(session.branches) { b in Text(b.active ? b.title : "\(b.title) – đã ẩn").tag(b.id) }
                    }
                    Picker("Vai trò", selection: $role) {
                        Text("Cán bộ (STAFF)").tag(Role.staff)
                        Text("Quản lý (MANAGER)").tag(Role.manager)
                        Text("Quản trị (ADMIN)").tag(Role.admin)
                    }
                    if role == .staff {
                        if loadingEmployees {
                            HStack { ProgressView(); Text("Đang tải danh mục cán bộ…").foregroundStyle(.secondary) }
                        } else {
                            Picker("MISCODE", selection: $miscode) {
                                Text("— Chọn cán bộ —").tag("")
                                ForEach(employees) { e in Text("\(e.mis) · \(e.name)").tag(e.mis) }
                            }
                        }
                        if !loadingEmployees, !branchID.isEmpty, let m = request.miscode, !employees.contains(where: { $0.mis == m }) {
                            MessageBox(text: "MISCODE \(m) người đăng ký khai không có trong danh mục cán bộ của chi nhánh này. Thêm vào danh mục chi nhánh trước, hoặc chọn đúng cán bộ.", kind: .warn)
                        }
                    }
                } header: {
                    Text("Cấp quyền")
                } footer: {
                    Text(role == .staff ? "STAFF chỉ xem khách hàng của MISCODE được gắn, trong chi nhánh đã chọn."
                         : role == .manager ? "MANAGER xem toàn bộ chi nhánh đã chọn, không nhập/xoá dữ liệu."
                         : "ADMIN của chi nhánh: nhập dữ liệu, danh mục cán bộ, nhật ký – chỉ trong chi nhánh đã chọn.")
                }
                Section {
                    Button {
                        Task { await approve() }
                    } label: {
                        HStack { if busy { ProgressView() }; Text(request.isPending ? "Duyệt và cấp quyền" : "Cập nhật quyền").fontWeight(.semibold) }
                    }
                    .disabled(busy || branchID.isEmpty || (role == .staff && miscode.isEmpty))
                    if request.status != "REJECTED" {
                        Button("Từ chối / thu hồi quyền", role: .destructive) { confirmReject = true }
                            .disabled(busy)
                    }
                }
            }
            .navigationTitle("Duyệt tài khoản")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .task {
                // Tài khoản đã duyệt: điền sẵn vai trò, chi nhánh, MISCODE đang có thay vì mặc định STAFF.
                if !request.isPending, let g = try? await session.grantedRole(of: request) {
                    role = g.role
                    miscode = g.miscode ?? ""
                    if let b = g.branch_id { branchID = b }
                }
                if branchID.isEmpty { branchID = request.branch_id ?? "" }
            }
            .task(id: branchID) { await loadEmployees() }
            .confirmationDialog("Từ chối tài khoản \(request.email)?", isPresented: $confirmReject, titleVisibility: .visible) {
                Button("Từ chối", role: .destructive) { Task { await reject() } }
                Button("Huỷ", role: .cancel) {}
            } message: {
                Text("Người này sẽ không xem được số liệu. Có thể duyệt lại sau.")
            }
            .errorAlert($error)
        }
    }

    private func approve() async {
        busy = true
        defer { busy = false }
        do {
            try await session.approveAccount(request, role: role, miscode: role == .staff ? miscode : nil, branchID: branchID)
            await onChange()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func loadEmployees() async {
        guard !branchID.isEmpty else { employees = []; return }
        loadingEmployees = true
        defer { loadingEmployees = false }
        do {
            employees = try await session.employees(ofBranch: branchID)
            if !employees.contains(where: { $0.mis == miscode }) { miscode = "" }
            if miscode.isEmpty, let m = request.miscode, employees.contains(where: { $0.mis == m }) { miscode = m }
        } catch { self.error = error.localizedDescription }
    }

    private func reject() async {
        busy = true
        defer { busy = false }
        do {
            try await session.rejectAccount(request)
            await onChange()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
