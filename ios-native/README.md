# CASA Manager – app iOS native (SwiftUI)

Bản iOS viết lại bằng Swift + SwiftUI từ bản web (`claude-artifact/index.html`), iOS 18+, iPhone và iPad.
Bundle ID `com.cuongtran.casamanager` · tên hiển thị **CASA Manager** · backend **Supabase** (đăng nhập + RLS) hoặc chế độ **DEMO** trên máy.

## Cấu trúc

```
ios-native/
├── project.yml                     XcodeGen – nguồn gốc của CasaManager.xcodeproj
├── CasaManager.xcodeproj           Mở bằng Xcode (đã tạo sẵn, scheme CasaManager)
├── Config/Supabase.xcconfig        SUPABASE_URL, SUPABASE_ANON_KEY (để trống = chỉ chạy DEMO)
├── Packages/CasaCore/              Swift Package – toàn bộ logic, test được cả trên Linux
│   ├── Sources/CasaCore/
│   │   ├── Models.swift            Employee, Role, Period, CasaRow, BackupFile (đọc được sao lưu của bản web)
│   │   ├── TextFormat.swift        norm (bỏ dấu), định dạng số Việt Nam, mã kỳ, sắp xếp ổn định
│   │   ├── Import.swift            đọc số, ghép cột (AC1_SEGMT…), kiểm tra dòng: GL 421100000, MISCODE, trùng
│   │   ├── Calculator.swift        tổng hợp CASA, biến động so với kỳ trước, top 10, lọc/sắp xếp khách hàng
│   │   ├── Spreadsheet.swift       đọc .xlsx/.csv, ghi .xlsx (chỉ dùng ZIPFoundation)
│   │   ├── Reports.swift           file Excel 4 sheet, dữ liệu DEMO (trùng khớp bản web), file mẫu
│   │   ├── Supabase.swift          client REST Auth + PostgREST, đổi lỗi sang tiếng Việt
│   │   ├── Repository.swift        lưu trên máy (DEMO) / lưu Supabase (thật)
│   │   ├── Store.swift             CasaStore – trạng thái chung, kiểm quyền mọi thao tác ghi
│   │   └── Session.swift           đăng nhập, khôi phục phiên, chế độ DEMO, yêu cầu xoá tài khoản
│   └── Tests/CasaCoreTests/        36 test, đối chiếu với số liệu chuẩn sinh từ chính bản web
├── CasaManager/                    App SwiftUI
│   ├── App/                        điểm vào, DI (AppEnvironment), Keychain, khoá Face ID
│   ├── DesignSystem/               màu sáng/tối, chữ, khoảng cách, KPI, chip, hàng khách hàng
│   ├── Features/
│   │   ├── Auth/LoginView          đăng nhập email/mật khẩu, nút dùng thử DEMO
│   │   ├── Root/                   RootView, khoá app, TabView 5 tab theo vai trò
│   │   ├── Overview/               A. Tổng quan: KPI, biểu đồ (Swift Charts), xếp hạng, top 10
│   │   ├── Staff/                  C. Báo cáo chuyên viên, chi tiết khách hàng
│   │   ├── Movers/                 D. Top tăng / giảm / số dư lớn nhất / theo cán bộ
│   │   ├── Data/                   B. Nhập file 3 bước, lịch sử kỳ, DEMO, sao lưu/khôi phục (ADMIN)
│   │   ├── Export/                 F. Excel, PDF A4 nhiều trang, poster PNG → bảng Chia sẻ
│   │   └── Settings/               tài khoản, vai trò thử (DEMO), khoá app, danh mục, nhật ký, xoá tài khoản
│   └── Resources/                  AppIcon, AccentColor, PrivacyInfo.xcprivacy
└── CasaManagerTests/               test phần chỉ chạy trên iOS: PDF, poster, Keychain, phiên DEMO
```

## Khác biệt so với bản web (chuyển sang cách dùng chuẩn iOS)

| Web | iOS |
|---|---|
| Menu trái + chọn vai trò ở thanh trên | TabView 5 tab theo vai trò; vai trò lấy từ máy chủ (DEMO: chọn trong Cài đặt) |
| Hộp thoại tự vẽ | `alert` / `confirmationDialog` chuẩn |
| Bảng HTML | `List`, tìm kiếm `.searchable`, vuốt để xoá, `LabeledContent` |
| Biểu đồ tự vẽ | Swift Charts |
| Tải file | Bảng Chia sẻ iOS (Lưu vào Tệp, Zalo, Mail…) |
| Lưu IndexedDB | Supabase (thật) hoặc JSON trong Application Support (DEMO) |
| — | Khoá Face ID khi mở lại, che màn hình trong trình chuyển app, phiên lưu Keychain |
| File .xls cũ (SheetJS) | Không hỗ trợ – báo rõ "hãy lưu thành .xlsx" |

## Chạy và kiểm thử

**Có máy Mac:** mở `CasaManager.xcodeproj` → chọn simulator → ⌘R. Test: ⌘U (chạy cả `CasaCoreTests` và `CasaManagerTests`).

**Không có Mac:**
- Codemagic → workflow **`ios-native-test`**: build + chạy toàn bộ test trên iOS Simulator, không cần khoá Apple.
- GitHub Actions `.github/workflows/ios-native.yml` tự chạy khi đẩy code vào `ios-native/` hoặc `supabase/`.
- Logic lõi trên Linux/macOS: `cd Packages/CasaCore && swift test`.

Sửa `project.yml` thì tạo lại project: `xcodegen generate` (trong `ios-native/`).

## Kết nối Supabase

Project **casa-manager** (`pskrttnrqokonlnvdzxr`, vùng ap-southeast-2) đã được dựng ngày 11/12/2026:
`schema.sql` → `002_ios_native` → `003_revoke_anon_helpers` → `004_table_grants`. `Config/Supabase.xcconfig` đã điền URL và khoá **publishable**.

Dựng lại ở project khác: chạy lần lượt `supabase/schema.sql` rồi các file trong `supabase/migrations/` theo số thứ tự.

Việc còn lại trên trang Supabase:
1. **Authentication → Sign In / Providers → tắt "Allow new users to sign up"** (hiện đang bật; người tự đăng ký vẫn không thấy dữ liệu vì chưa có vai trò, nhưng nên tắt).
2. **Authentication → Users → Add user → Create new user** cho từng người (tích *Auto Confirm User*).
3. Gắn vai trò (SQL Editor):
   ```sql
   insert into public.user_roles (user_id, role, miscode)
   select id, 'ADMIN', null from auth.users where email = 'email-cua-ban@...';
   -- STAFF bắt buộc có MISCODE:  select id, 'STAFF', 'D01800420' from auth.users where email = '...';
   ```

Chỉ dùng khoá **publishable/anon** trong app. Không bao giờ đưa khoá `service_role`/secret vào app hay repo.
Kiểm tra phân quyền trên Postgres trống: `PGHOST=... ./supabase/tests/run_tests.sh` (23 kiểm tra).

## Giữ logic web và iOS giống nhau

Sửa logic trong `claude-artifact/index.html` → chạy `scripts/golden/make_golden.sh` (sinh lại số liệu chuẩn từ chính JavaScript của web) → sửa CasaCore tới khi `swift test` đạt.

## Việc thủ công còn lại

- Xcode → Signing & Capabilities: chọn Team (hoặc để Codemagic ký tự động).
- Tạo App ID `com.cuongtran.casamanager` + app trong App Store Connect, thêm API Key vào Codemagic tên `CASA ASC Key`.
- Tắt đăng ký công khai, tạo tài khoản và gắn vai trò trên Supabase (bước trên).
- Thử trên iPhone/iPad thật: Face ID, mở file từ app Tệp/Zalo, bảng Chia sẻ.
