import SwiftUI
import CasaCore

/// Quản trị tổng: danh sách chi nhánh (người đăng ký chọn từ danh sách này).
struct BranchesView: View {
    @Environment(SessionController.self) private var session
    @State private var editing: Branch?
    @State private var adding = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                ForEach(session.branches) { b in
                    Button { editing = b } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.name).foregroundStyle(.primary).fontWeight(.semibold)
                                Text(b.code).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if b.id == session.branch?.id {
                                Chip(text: "Đang xem", color: Theme.brandText, background: Theme.brandSoft)
                            }
                            if !b.active {
                                Chip(text: "Đã ẩn", color: .secondary, background: Color.secondary.opacity(0.12))
                            }
                        }
                    }
                }
            } footer: {
                Text("Chi nhánh đã ẩn không còn hiện ở màn mở tài khoản; số liệu và tài khoản cũ vẫn giữ nguyên.")
            }
        }
        .navigationTitle("Chi nhánh")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("Thêm chi nhánh", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { b in BranchEditor(branch: b) }
        .sheet(isPresented: $adding) { BranchEditor(branch: nil) }
        .errorAlert($error)
    }
}

private struct BranchEditor: View {
    @Environment(SessionController.self) private var session
    @Environment(\.dismiss) private var dismiss
    let branch: Branch?
    @State private var code = ""
    @State private var name = ""
    @State private var active = true
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tên chi nhánh (vd TPBank Hà Nội)", text: $name)
                    TextField("Mã chi nhánh (vd CN01)", text: $code)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    if branch != nil {
                        Toggle("Đang hoạt động", isOn: $active)
                    }
                } footer: {
                    Text("Mã gồm chữ, số, \"-\" hoặc \"_\" (tối đa 20 ký tự) và không trùng chi nhánh khác.")
                }
            }
            .navigationTitle(branch == nil ? "Thêm chi nhánh" : "Sửa chi nhánh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { Task { await save() } }.disabled(busy || code.isEmpty || name.isEmpty)
                }
            }
            .onAppear {
                if let b = branch { code = b.code; name = b.name; active = b.active }
            }
            .errorAlert($error)
            .interactiveDismissDisabled(busy)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            if var b = branch {
                b.code = code; b.name = name; b.active = active
                try await session.updateBranch(b)
            } else {
                try await session.createBranch(code: code, name: name)
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
