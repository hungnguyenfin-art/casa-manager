import SwiftUI
import CasaCore

struct LoginView: View {
    @Environment(SessionController.self) private var session
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                header
                if session.isServerConfigured {
                    loginForm
                } else {
                    MessageBox(text: "Ứng dụng chưa được kết nối máy chủ (Supabase). Bạn vẫn có thể dùng thử với dữ liệu DEMO lưu trên máy.",
                               kind: .warn)
                }
                demoButton
                footer
            }
            .padding(Theme.Space.xl)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .errorAlert($error)
    }

    private var header: some View {
        VStack(spacing: Theme.Space.m) {
            Image(systemName: "chart.bar.fill")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityHidden(true)
            Text("CASA Manager")
                .font(.largeTitle.bold())
            Text("Quản lý, phân tích và báo cáo CASA cho chi nhánh")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Theme.Space.xl)
    }

    private var loginForm: some View {
        VStack(spacing: Theme.Space.m) {
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .padding(Theme.Space.m)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            SecureField("Mật khẩu", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { Task { await signIn() } }
                .padding(Theme.Space.m)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            Button {
                Task { await signIn() }
            } label: {
                HStack {
                    if busy { ProgressView().tint(.white) }
                    Text("Đăng nhập").fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(busy || email.isEmpty || password.isEmpty)
            Text("Tài khoản do quản trị viên chi nhánh cấp. Không có đăng ký công khai.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .card()
    }

    private var demoButton: some View {
        Button {
            Task {
                busy = true
                defer { busy = false }
                do { try await session.startDemo() } catch { self.error = error.localizedDescription }
            }
        } label: {
            Label("Dùng thử với dữ liệu DEMO", systemImage: "play.circle")
                .frame(maxWidth: .infinity, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(busy)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.l) {
            Link("Quyền riêng tư", destination: AppEnvironment.Links.privacy)
            Link("Hỗ trợ", destination: AppEnvironment.Links.support)
            Link("Điều khoản", destination: AppEnvironment.Links.terms)
        }
        .font(.footnote)
    }

    private func signIn() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await session.signIn(email: email, password: password)
            password = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}
