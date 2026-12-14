# 02 – App iOS native (SwiftUI)

**Thuộc:** `docs/ke-hoach-app-store.md` mục 2–3 · **Trạng thái:** xong code, đã test phần lõi + Supabase; **chưa build Xcode thật**

## Quyết định đã chốt (11/12/2026)
- Backend: **Supabase ngay** (đăng nhập email/mật khẩu, vai trò từ bảng `user_roles`, RLS). Khi chưa cấu hình máy chủ: **chế độ DEMO** trên máy, khoá Face ID, chọn vai trò thử trong Cài đặt.
- Tên **CASA Manager**, Bundle ID **com.cuongtran.casamanager**, **iOS 18+**, iPhone + iPad.
- Thư mục `ios-native/` (bản Capacitor `www/` vẫn giữ, cùng Bundle ID – chỉ phát hành một bản).

## Đã làm
- `ios-native/Packages/CasaCore`: port 1:1 logic web (ghép cột, lọc GL 421100000, MISCODE, trùng CIF+TK, biến động so với kỳ trước, top 10, Excel 4 sheet, DEMO), đọc/ghi .xlsx/.csv, Supabase REST client, repository, store kiểm quyền, phiên đăng nhập.
- App SwiftUI: đăng nhập/DEMO, khoá Face ID + che màn hình, 5 tab (Tổng quan, Cán bộ, Biến động, Dữ liệu, Cài đặt), nhập file 3 bước, xuất Excel/PDF/poster qua bảng Chia sẻ, danh mục, nhật ký, yêu cầu xoá tài khoản.
- `CasaManager.xcodeproj` tạo bằng XcodeGen từ `project.yml`.
- `supabase/migrations/002_ios_native.sql`: `import_period` (một giao dịch, chỉ ADMIN), số liệu không làm tròn, ngừng hoạt động cán bộ thay vì xoá, bảng yêu cầu xoá tài khoản.
- `supabase/tests/`: giả lập Supabase + 22 kiểm tra RLS.
- Codemagic `ios-native-test` (build + test simulator, không cần khoá Apple), `ios-native` (TestFlight); GitHub Actions `ios-native.yml`.

## Kiểm thử thực tế
- `swift test` CasaCore trên Linux (Swift 6.4.3): **36/36 đạt**. Số liệu chuẩn sinh từ chính JavaScript bản web (`scripts/golden/`): đọc số, bỏ dấu, định dạng, ghép cột, kiểm tra 10 dòng mẫu (cả từ .xlsx và .csv), DEMO trùng khớp từng số, tổng hợp 247 KH / 4.967,39 triệu, top 10.
- File Excel do Swift ghi mở được bằng openpyxl, số và sheet "Cán bộ bán hàng" khớp bản web.
- `ImportModel.swift` (không dùng SwiftUI) biên dịch được cùng CasaCore.
- Tất cả file Swift của app qua bước phân tích cú pháp `swiftc -parse`.
- Supabase: `schema.sql` + `002_ios_native.sql` + 22 kiểm tra RLS chạy trên PostgreSQL 16: **đạt hết** (STAFF chỉ thấy MISCODE của mình, MANAGER/STAFF không ghi được, nhập lỗi giữa chừng không để lại dữ liệu dở, anon bị chặn…).

## Chưa thử
- **Chưa build bằng Xcode** (môi trường không có máy Mac): phần SwiftUI chưa được biên dịch/kiểm tra kiểu. Chạy Codemagic `ios-native-test` hoặc GitHub Actions để có kết quả build + test thật.
- Chưa chạy trên iPhone/iPad thật (Face ID, mở file từ Tệp/Zalo, bảng Chia sẻ).
- Chưa có tài khoản đăng nhập nào trên Supabase thật nên chưa thử đăng nhập/nhập dữ liệu đầu-cuối từ app.
- Đăng ký công khai trên Supabase đang bật – cần tắt trong Dashboard.

## Supabase thật (11/12/2026)
- Project `casa-manager` (`pskrttnrqokonlnvdzxr`, ap-southeast-2) do chủ tài khoản tạo. Đã áp `001_schema`, `002_ios_native`, `003_revoke_anon_helpers`, `004_table_grants`.
- Phát hiện: project Supabase mới **không tự cấp quyền bảng** cho `authenticated` → app sẽ lỗi "permission denied" sau đăng nhập. Sửa bằng `004_table_grants` (cấp tối thiểu, thu hồi TRUNCATE vì TRUNCATE bỏ qua RLS). Bản giả lập test đổi theo (không cấp quyền mặc định) để bắt được lỗi này về sau.
- Kiểm tra trực tiếp trên máy chủ thật bằng khoá publishable khi chưa đăng nhập: mọi bảng và hàm `import_period`, `my_role` đều bị từ chối; sai mật khẩu trả `invalid_credentials` (app đổi thành "Email hoặc mật khẩu không đúng.").
- Security Advisor: còn 1 cảnh báo chủ ý (`my_role`/`my_miscode` gọi được khi đã đăng nhập – cần cho RLS, chỉ trả về vai trò của chính người gọi). Performance Advisor: vài gợi ý tối ưu cho dữ liệu lớn, chưa cần ở quy mô chi nhánh.
- `ios-native/Config/Supabase.xcconfig` đã điền URL + khoá publishable; test `ConfigFileTests` bảo đảm app đọc đúng và không có khoá secret.
- Test RLS cục bộ: 23/23 đạt; `swift test`: 37/37 đạt.

## Nhật ký
- 11/12/2026: tạo app iOS native, CasaCore, migration, test RLS, workflow build.
- 11/12/2026 (tối): dựng Supabase thật, thêm migration 003–004, điền cấu hình app.
