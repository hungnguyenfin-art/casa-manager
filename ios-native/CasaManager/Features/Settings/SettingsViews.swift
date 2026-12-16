import SwiftUI
import CasaCore

struct SettingsView: View {
    @Environment(CasaStore.self) private var store
    @Environment(SessionController.self) private var session
    @Environment(AppLock.self) private var lock
    @State private var confirmSignOut = false
    @State private var confirmWipe = false
    @State private var error: String?

    var body: some View {
        @Bindable var lock = lock
        List {
            Section("Tài khoản") {
                if store.isDemoMode {
                    LabeledContent("Chế độ", value: "Dùng thử DEMO")
                } else {
                    LabeledContent("Email", value: session.email ?? "")
                }
                LabeledContent("Vai trò", value: session.isSuper ? "\(store.role.title) · Quản trị tổng" : store.role.title)
                if !store.isDemoMode, let b = session.branch {
                    LabeledContent("Chi nhánh", value: b.title)
                }
                if let mis = store.myMis, store.role == .staff {
                    LabeledContent("MISCODE", value: "\(mis) · \(store.name(mis))")
                }
                Button(store.isDemoMode ? "Thoát chế độ DEMO" : "Đăng xuất", role: .destructive) { confirmSignOut = true }
            }

            if store.isDemoMode {
                DemoRoleSection()
            }

            if session.isSuper && !store.isDemoMode {
                SuperAdminSection()
            }

            Section {
                Toggle("Khoá bằng \(lock.biometryName)", isOn: $lock.isEnabled)
                    .disabled(!lock.isAvailable)
            } header: {
                Text("Bảo mật")
            } footer: {
                Text(lock.isAvailable
                     ? "Khi mở lại app từ nền phải xác thực. Màn hình được che trong trình chuyển app."
                     : "Máy chưa đặt mật mã nên không thể khoá app.")
            }

            if store.role.canManageEmployees {
                Section("Quản trị") {
                    NavigationLink { EmployeesView() } label: {
                        LabeledContent("Danh mục chuyên viên", value: "\(store.employees.count)")
                    }
                    NavigationLink { AuditView() } label: {
                        LabeledContent("Nhật ký thao tác", value: "\(store.audit.count)")
                    }
                }
            }

            Section {
                LabeledContent("Máy chủ", value: store.isDemoMode ? "Không dùng (DEMO trên máy)" : "Supabase")
                if store.isDemoMode {
                    Button("Xoá dữ liệu DEMO trên máy", role: .destructive) { confirmWipe = true }
                }
            } header: {
                Text("Dữ liệu")
            } footer: {
                Text(store.isDemoMode
                     ? "Dữ liệu DEMO chỉ lưu trên máy này, không gửi đi đâu."
                     : "Cán bộ chỉ đọc được khách hàng có MISCODE của mình — do máy chủ kiểm soát bằng Row Level Security.")
            }

            Section("Hỗ trợ") {
                Link(destination: AppEnvironment.Links.support) { Label("Trợ giúp & liên hệ", systemImage: "questionmark.circle") }
                Link(destination: AppEnvironment.Links.privacy) { Label("Chính sách quyền riêng tư", systemImage: "hand.raised") }
                Link(destination: AppEnvironment.Links.terms) { Label("Điều khoản sử dụng", systemImage: "doc.text") }
                if store.isDemoMode {
                    Link(destination: AppEnvironment.Links.deleteAccount) { Label("Xoá tài khoản", systemImage: "person.crop.circle.badge.xmark") }
                } else {
                    NavigationLink { AccountDeletionView() } label: { Label("Yêu cầu xoá tài khoản", systemImage: "person.crop.circle.badge.xmark") }
                }
                LabeledContent("Phiên bản", value: AppEnvironment.appVersion)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Cài đặt")
        .confirmationDialog(store.isDemoMode ? "Thoát chế độ DEMO?" : "Đăng xuất khỏi CASA Manager?",
                            isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(store.isDemoMode ? "Thoát" : "Đăng xuất", role: .destructive) {
                Task {
                    lock.reset()
                    await session.signOut()
                    SharedFile.cleanup()
                }
            }
        }
        .alert("Xoá dữ liệu DEMO?", isPresented: $confirmWipe) {
            Button("Xoá", role: .destructive) { Task { await wipeDemo() } }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Toàn bộ kỳ báo cáo DEMO và danh mục trên máy sẽ bị xoá, rồi nạp lại 2 kỳ DEMO mới.")
        }
        .errorAlert($error)
    }

    private func wipeDemo() async {
        do {
            try session.resetDemoData()
            try await session.startDemo()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Đổi vai trò khi dùng thử – để kiểm tra phân quyền ADMIN / MANAGER / STAFF.
private struct DemoRoleSection: View {
    @Environment(CasaStore.self) private var store

    var body: some View {
        Section {
            Picker("Vai trò thử", selection: Binding(get: { store.role }, set: { store.switchDemoRole($0, mis: store.myMis) })) {
                ForEach(Role.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if store.role == .staff {
                Picker("Đăng nhập thử với", selection: Binding(get: { store.myMis ?? "" }, set: { store.switchDemoRole(.staff, mis: $0) })) {
                    ForEach(store.employees) { Text($0.name).tag($0.mis) }
                }
            }
        } header: {
            Text("Phân quyền (chế độ thử)")
        } footer: {
            Text("Chỉ có ở chế độ DEMO. Khi đăng nhập thật, vai trò do quản trị viên cấp trên máy chủ.")
        }
    }
}

struct EmployeesView: View {
    @Environment(CasaStore.self) private var store
    @State private var editing: EmployeeDraft?
    @State private var pendingDelete: Employee?
    @State private var error: String?

    struct EmployeeDraft: Identifiable {
        var id = UUID()
        var mis = ""
        var name = ""
        var isNew = true
    }

    var body: some View {
        List {
            Section {
                ForEach(store.employees) { e in
                    Button {
                        editing = EmployeeDraft(mis: e.mis, name: e.name, isNew: false)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).foregroundStyle(.primary)
                            Text(e.mis).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = e } label: { Label("Xoá", systemImage: "trash") }
                    }
                }
            } footer: {
                Text("Khoá nhận diện là MISCODE. Xoá khỏi danh mục không xoá dữ liệu đã nhập, nhưng lần nhập sau các dòng có MISCODE đó sẽ báo lỗi.")
            }
        }
        .navigationTitle("Danh mục chuyên viên")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = EmployeeDraft() } label: { Label("Thêm", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { draft in
            EmployeeForm(draft: draft) { mis, name in
                try await store.upsertEmployee(mis: mis, name: name)
            }
        }
        .alert("Xoá chuyên viên?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { e in
            Button("Xoá", role: .destructive) {
                Task {
                    do { try await store.removeEmployee(e.mis) } catch { self.error = error.localizedDescription }
                }
            }
            Button("Huỷ", role: .cancel) {}
        } message: { e in
            Text("Xoá \(e.name) (\(e.mis)) khỏi danh mục.")
        }
        .errorAlert($error)
    }
}

private struct EmployeeForm: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: EmployeesView.EmployeeDraft
    let save: (String, String) async throws -> Void
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("MISCODE (D + 8 chữ số)", text: $draft.mis)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .disabled(!draft.isNew)
                TextField("Họ tên", text: $draft.name)
                    .textContentType(.name)
            }
            .navigationTitle(draft.isNew ? "Thêm chuyên viên" : "Sửa chuyên viên")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        Task {
                            busy = true
                            defer { busy = false }
                            do { try await save(draft.mis, draft.name); dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }
                    .disabled(busy)
                }
            }
            .errorAlert($error)
        }
        .presentationDetents([.medium])
    }
}

struct AuditView: View {
    @Environment(CasaStore.self) private var store

    var body: some View {
        List {
            if store.audit.isEmpty {
                Text("Chưa có thao tác.").foregroundStyle(.secondary)
            }
            ForEach(Array(store.audit.reversed().prefix(200).enumerated()), id: \.offset) { _, a in
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.action).font(.subheadline)
                    HStack {
                        Text(a.t)
                        if !a.role.isEmpty { Chip(text: a.role) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Nhật ký thao tác")
    }
}

/// Yêu cầu xoá tài khoản ngay trong app (App Store mục 5.1.1(v)).
struct AccountDeletionView: View {
    @Environment(SessionController.self) private var session
    @Environment(AppLock.self) private var lock
    @State private var reason = ""
    @State private var confirm = false
    @State private var done = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Text("Tài khoản và thông tin đăng nhập của bạn sẽ bị xoá trong 30 ngày. Báo cáo CASA thuộc về đơn vị và được giữ theo quy định của đơn vị.")
                TextField("Lý do (không bắt buộc)", text: $reason, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section {
                Button("Gửi yêu cầu xoá tài khoản", role: .destructive) { confirm = true }
                    .disabled(busy || done)
            } footer: {
                Link("Xem chính sách xoá tài khoản", destination: AppEnvironment.Links.deleteAccount)
            }
        }
        .navigationTitle("Xoá tài khoản")
        .alert("Gửi yêu cầu xoá tài khoản?", isPresented: $confirm) {
            Button("Gửi yêu cầu", role: .destructive) { Task { await send() } }
            Button("Huỷ", role: .cancel) {}
        }
        .alert("Đã gửi yêu cầu", isPresented: $done) {
            Button("Đăng xuất") {
                Task {
                    lock.reset()
                    await session.signOut()
                    SharedFile.cleanup()
                }
            }
        } message: {
            Text("Quản trị viên sẽ xử lý trong 30 ngày. Bạn sẽ được đăng xuất.")
        }
        .errorAlert($error)
    }

    private func send() async {
        busy = true
        defer { busy = false }
        do {
            try await session.requestAccountDeletion(reason: reason)
            done = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Quản trị tổng: đổi chi nhánh đang xem, quản lý danh sách chi nhánh, duyệt tài khoản.
private struct SuperAdminSection: View {
    @Environment(SessionController.self) private var session
    @State private var switching = false
    @State private var error: String?

    var body: some View {
        Section {
            Picker("Chi nhánh đang xem", selection: Binding(
                get: { session.branch?.id ?? "" },
                set: { id in
                    guard id != session.branch?.id, !id.isEmpty else { return }
                    switching = true
                    Task {
                        defer { switching = false }
                        do { try await session.switchBranch(to: id) } catch { self.error = error.localizedDescription }
                    }
                })) {
                ForEach(session.branches) { b in
                    Text(b.active ? b.title : "\(b.title) – đã ẩn").tag(b.id)
                }
            }
            .disabled(switching)
            if switching {
                HStack { ProgressView(); Text("Đang tải số liệu chi nhánh…").foregroundStyle(.secondary) }
            }
            NavigationLink { BranchesView() } label: {
                LabeledContent("Danh sách chi nhánh", value: "\(session.branches.count)")
            }
            NavigationLink { AccountRequestsView() } label: {
                Label("Duyệt tài khoản mới", systemImage: "person.badge.shield.checkmark")
            }
        } header: {
            Text("Quản trị tổng")
        } footer: {
            Text("Mỗi chi nhánh có số liệu và danh mục cán bộ riêng. Tài khoản chỉ xem được chi nhánh của mình; quản trị tổng xem được mọi chi nhánh.")
        }
        .errorAlert($error)
    }
}
