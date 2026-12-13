import SwiftUI
import CasaCore

struct RootView: View {
    @Environment(SessionController.self) private var session
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var phase
    /// Thông báo app bị đóng đột ngột ở lần chạy trước (đang nhập dữ liệu).
    @State private var lastCrash: String? = CrashTrail.takeUnfinished().map(CrashTrail.message)

    var body: some View {
        ZStack {
            switch session.state {
            case .loading:
                ProgressView("Đang mở…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            case .signedOut:
                LoginView()
            case .active(let store):
                MainTabView()
                    .environment(store)
                    .id(ObjectIdentifier(store))
            }
            if session.store != nil && (lock.isLocked || lock.isCovered) {
                LockView()
                    .transition(.opacity)
            }
        }
        .task {
            await session.restore()
            await lock.afterLaunch(hasSession: session.store != nil)
        }
        .onChange(of: phase) { _, newPhase in
            lock.handle(phase: newPhase, hasSession: session.store != nil)
        }
        .alert("App đã bị đóng đột ngột", isPresented: Binding(get: { lastCrash != nil && !(lock.isLocked || lock.isCovered) },
                                                              set: { if !$0 { lastCrash = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(lastCrash ?? "")
        }
    }
}

/// Màn che khi khoá app hoặc khi app đang ở trình chuyển app.
struct LockView: View {
    @Environment(AppLock.self) private var lock
    @Environment(SessionController.self) private var session
    @State private var confirmSignOut = false

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            Image(systemName: "lock.fill")
                .font(.system(size: 44, weight: .semibold))
            Text("CASA Manager")
                .font(.title2.bold())
            if lock.isLocked {
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Mở khoá bằng \(lock.biometryName)", systemImage: "faceid")
                        .frame(maxWidth: 320)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(Theme.brand)
                .controlSize(.large)
                if let err = lock.lastError {
                    Text(err).font(.footnote).foregroundStyle(.white.opacity(0.85))
                }
                // Lỗi sinh trắc học hoặc muốn đổi tài khoản: đăng xuất (phải đăng nhập lại bằng mật khẩu).
                Button("Đăng xuất") { confirmSignOut = true }
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.top, Theme.Space.s)
            }
        }
        .confirmationDialog("Đăng xuất khỏi CASA Manager?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Đăng xuất", role: .destructive) {
                Task {
                    await session.signOut()
                    SharedFile.cleanup()
                    lock.reset()
                }
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Bạn sẽ cần email và mật khẩu để đăng nhập lại.")
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.brand.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }
}

enum AppTab: Hashable {
    case overview, staff, movers, data, settings
}

struct MainTabView: View {
    @Environment(CasaStore.self) private var store
    @State private var tab: AppTab = .overview

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { OverviewView(onOpenData: { tab = .data }) }
                .tabItem { Label("Tổng quan", systemImage: "chart.bar.xaxis") }
                .tag(AppTab.overview)
            NavigationStack { StaffListView() }
                .tabItem { Label(store.role == .staff ? "Của tôi" : "Cán bộ", systemImage: "person.2") }
                .tag(AppTab.staff)
            NavigationStack { MoversView() }
                .tabItem { Label("Biến động", systemImage: "arrow.up.arrow.down") }
                .tag(AppTab.movers)
            if store.role.canManageData {
                NavigationStack { DataView() }
                    .tabItem { Label("Dữ liệu", systemImage: "tray.and.arrow.down") }
                    .tag(AppTab.data)
            }
            NavigationStack { SettingsView() }
                .tabItem { Label("Cài đặt", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .onChange(of: store.role) { _, role in
            if !role.canManageData && tab == .data { tab = .overview }
        }
    }
}
