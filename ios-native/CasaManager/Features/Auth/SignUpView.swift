import SwiftUI
import CasaCore

/// Mở tài khoản mới. Tài khoản tạo xong CHƯA xem được số liệu: quản trị viên chi nhánh duyệt và cấp vai trò
/// (STAFF gắn MISCODE) trong Cài đặt → Duyệt tài khoản mới.
struct SignUpView: View {
    @Environment(SessionController.self) private var session
    @Environment(\.dismiss) private var dismiss
    /// (thông báo cho màn đăng nhập, email vừa đăng ký)
    let onDone: (String, String) -> Void

    @State private var branches: [Branch] = []
    @State private var branchID = ""
    @State private var loadingBranches = false
    @State private var branchError: String?
    @State private var fullName = ""
    @State private var email = ""
    @State private var miscode = ""
    @State private var note = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var showPassword = false
    @State private var agreed = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field: Hashable { case name, email, mis, note, password, confirm }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Họ và tên", text: $fullName)
                        .textContentType(.name)
                        .submitLabel(.next)
                        .focused($focus, equals: .name)
                        .onSubmit { focus = .email }
                    TextField("Email công việc", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .email)
                        .onSubmit { focus = .mis }
                } header: {
                    Text("Thông tin của bạn")
                }

                Section {
                    if loadingBranches && branches.isEmpty {
                        HStack { ProgressView(); Text("Đang tải danh sách chi nhánh…").foregroundStyle(.secondary) }
                    } else if let branchError {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(branchError).font(.footnote).foregroundStyle(Theme.down)
                            Button("Tải lại") { Task { await loadBranches() } }
                        }
                    } else {
                        Picker("Chi nhánh", selection: $branchID) {
                            Text("— Chọn chi nhánh —").tag("")
                            ForEach(branches) { b in Text(b.title).tag(b.id) }
                        }
                    }
                } header: {
                    Text("Chi nhánh")
                } footer: {
                    Text("Tài khoản cùng chi nhánh xem chung số liệu của chi nhánh đó. Không thấy chi nhánh của bạn: liên hệ quản trị viên.")
                }

                Section {
                    TextField("MISCODE (vd D01800420)", text: $miscode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focus, equals: .mis)
                        .onSubmit { focus = .note }
                    TextField("Phòng / PGD, ghi chú cho quản trị viên", text: $note, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focus, equals: .note)
                } header: {
                    Text("Cán bộ bán hàng")
                } footer: {
                    Text("Cán bộ bán hàng nhập MISCODE của mình để quản trị viên gắn đúng danh mục khách hàng. Quản lý / quản trị có thể để trống.")
                }

                Section {
                    HStack {
                        Group {
                            if showPassword {
                                TextField("Mật khẩu", text: $password)
                            } else {
                                SecureField("Mật khẩu", text: $password)
                            }
                        }
                        .textContentType(.newPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focus = .confirm }
                        Button { showPassword.toggle() } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showPassword ? "Ẩn mật khẩu" : "Hiện mật khẩu")
                    }
                    Group {
                        if showPassword {
                            TextField("Nhập lại mật khẩu", text: $confirm)
                        } else {
                            SecureField("Nhập lại mật khẩu", text: $confirm)
                        }
                    }
                    .textContentType(.newPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .confirm)
                    .submitLabel(.done)
                    if !confirm.isEmpty && confirm != password {
                        Text("Hai lần nhập mật khẩu chưa khớp.").font(.footnote).foregroundStyle(Theme.down)
                    }
                } header: {
                    Text("Mật khẩu")
                } footer: {
                    Text("Ít nhất 8 ký tự, có cả chữ và số.")
                }

                Section {
                    Toggle(isOn: $agreed) {
                        Text("Tôi là cán bộ của đơn vị và đồng ý với Điều khoản sử dụng, Chính sách quyền riêng tư.")
                            .font(.footnote)
                    }
                    HStack(spacing: Theme.Space.l) {
                        Link("Điều khoản", destination: AppEnvironment.Links.terms)
                        Link("Quyền riêng tư", destination: AppEnvironment.Links.privacy)
                    }
                    .font(.footnote)
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if busy { ProgressView() }
                            Text(busy ? "Đang gửi…" : "Gửi yêu cầu mở tài khoản").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!canSubmit)
                } footer: {
                    Text("Sau khi gửi, quản trị viên chi nhánh sẽ duyệt và cấp quyền. Trước đó bạn chưa xem được số liệu.")
                }
            }
            .navigationTitle("Mở tài khoản mới")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
            }
            .errorAlert($error)
            .interactiveDismissDisabled(busy)
            .task { await loadBranches() }
        }
    }

    private func loadBranches() async {
        loadingBranches = true
        branchError = nil
        defer { loadingBranches = false }
        do {
            branches = try await session.signUpBranches()
            if branches.count == 1 { branchID = branches[0].id }
            if branches.isEmpty { branchError = "Chưa có chi nhánh nào để chọn. Liên hệ quản trị viên." }
        } catch {
            branchError = "Không tải được danh sách chi nhánh (\(error.localizedDescription))."
        }
    }

    private var canSubmit: Bool {
        !busy && agreed && !branchID.isEmpty && !fullName.isEmpty && !email.isEmpty && !password.isEmpty && password == confirm
    }

    private func submit() async {
        guard canSubmit else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await session.signUp(email: email, password: password, confirm: confirm,
                                                  fullName: fullName, miscode: miscode, note: note, branchID: branchID)
            let sentTo = TextNorm.trim(email).lowercased()
            switch result {
            case .active:
                dismiss()
            case .pendingApproval:
                onDone("Đã gửi yêu cầu mở tài khoản cho \(sentTo). Quản trị viên chi nhánh sẽ duyệt và cấp quyền; sau đó bạn đăng nhập bằng email và mật khẩu vừa tạo.", sentTo)
                dismiss()
            case .confirmEmail:
                onDone("Đã tạo tài khoản. Hãy mở email gửi tới \(sentTo) và bấm liên kết xác nhận. Sau đó quản trị viên chi nhánh sẽ duyệt và cấp quyền.", sentTo)
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
