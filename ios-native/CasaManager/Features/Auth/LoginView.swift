import SwiftUI
import CasaCore

struct LoginView: View {
    @Environment(SessionController.self) private var session
    @Environment(AppLock.self) private var lock
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var error: String?
    @State private var showSignUp = false
    @State private var notice: String?
    @FocusState private var focus: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                header
                if session.isServerConfigured {
                    if let err = session.restoreError {
                        MessageBox(text: err, kind: .warn)
                    }
                    if session.hasSavedSession {
                        savedSessionCard
                    }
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
        .sheet(isPresented: $showSignUp) {
            SignUpView { message, signedUpEmail in
                notice = message
                email = signedUpEmail
            }
        }
        .alert("Mở tài khoản", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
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
                .inputField(icon: "envelope", focused: focus == .email)
            HStack(spacing: Theme.Space.s) {
                Group {
                    if showPassword { TextField("Mật khẩu", text: $password) } else { SecureField("Mật khẩu", text: $password) }
                }
                .textContentType(.password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { Task { await signIn() } }
                Button { showPassword.toggle() } label: {
                    Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showPassword ? "Ẩn mật khẩu" : "Hiện mật khẩu")
            }
            .inputField(icon: "lock", focused: focus == .password)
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
            Button {
                showSignUp = true
            } label: {
                Label("Mở tài khoản mới", systemImage: "person.badge.plus")
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(busy)
            Text("Tài khoản mới cần quản trị viên chi nhánh duyệt và cấp quyền trước khi xem được số liệu.")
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

    private var savedSessionCard: some View {
        VStack(spacing: Theme.Space.m) {
            Text("Phiên đăng nhập trước vẫn được giữ trên máy. Khi có mạng trở lại, bấm thử lại để vào tiếp mà không cần nhập mật khẩu.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await retryRestore() }
            } label: {
                HStack {
                    if busy { ProgressView().tint(.white) }
                    Label("Thử kết nối lại", systemImage: "arrow.clockwise")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(busy)
        }
        .card()
    }

    private func retryRestore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        lock.prepareForRestore()
        await session.restore()
        await lock.afterLaunch(hasSession: session.store != nil)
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

extension View {
    /// Ô nhập có nền khác thẻ và viền rõ, để không "tàng hình" trên nền trắng.
    func inputField(icon: String, focused: Bool) -> some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 20)
                .accessibilityHidden(true)
            self
        }
        .padding(Theme.Space.m)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(focused ? Theme.brand : Color.primary.opacity(0.15), lineWidth: focused ? 1.5 : 1))
    }
}
