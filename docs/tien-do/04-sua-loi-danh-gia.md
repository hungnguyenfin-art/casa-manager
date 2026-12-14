# 04 – Sửa lỗi theo bản đánh giá `docs/danh-gia-va-nang-cap.md` (12/12/2026)

Đánh dấu: ✅ đã sửa và đã kiểm thử · ⏳ chưa làm (tính năng mới hoặc cần anh/chị quyết định).

## P0 – lỗi chặn / hỏng hiển thị / sai số liệu

| Mục | Trạng thái | Đã làm | Kiểm thử |
|---|---|---|---|
| 2.1 `CasaManagerTests` không biên dịch | ✅ | `AuthSession` có `public init` | Biên dịch API public không `@testable` (Linux). **Chưa chạy `xcodebuild test`** (cần máy Mac / CI) |
| 2.2 Ô Email/Mật khẩu "tàng hình" | ✅ | Nền khác thẻ + viền (viền tím khi đang nhập), icon, nút hiện/ẩn mật khẩu | `swiftc -parse`; **chưa xem trên Simulator** |
| 2.3 Đè chữ bảng trên điện thoại | ✅ | Nhãn ô chiếm tối đa 42%, tự xuống dòng; số căn phải; nhãn cột tính lại khi cột thay đổi, bỏ ký hiệu ⇅ | Playwright 390×844: 0 ô bị đè |
| 2.4 PDF/Poster bị cắt trên điện thoại | ✅ | Xuất từ bản sao rộng cố định (A4 820px, poster 720px → PNG 1440×1920); PDF ngắt trang ở ranh giới dòng; xem trước cuộn ngang | Playwright 390px: PDF A4 đủ cột, poster 1440×1920 |
| 2.5 DEMO lẫn số liệu thật | ✅ | Kỳ trước chỉ lấy bản cùng loại (DEMO↔DEMO, thật↔thật) – web `prevOf`, iOS `PeriodID.before(_:Period)`; iOS ẩn nút nạp DEMO và `CasaStore.loadDemo` từ chối khi nối Supabase thật | Swift test + Playwright: DEMO rồi nhập 30/11 thật → "chưa có kỳ trước" |
| 2.6 Khoá trùng Supabase khi thiếu STK | ✅ | Migration `006`: `casa_records_uq` chỉ áp dụng khi có số tài khoản. **Đã chạy trên Supabase thật** | RLS test thêm 2 ca (thiếu STK giữ cả 2 dòng; trùng CIF+STK vẫn chặn) |

## P1 – lỗi logic

| Mục | Trạng thái | Đã làm |
|---|---|---|
| 3.1 SQL nhúng bản web lỗi thời | ✅ | `scripts/sync_sql.py` (build_www tự gọi) chép schema + migrations 002–006; đã chạy thử trên Postgres trống + RLS test đạt |
| 3.2 Làm mới token song song | ✅ | Gom về một lần làm mới; mất mạng không đăng xuất, chỉ đăng xuất khi máy chủ từ chối token. Test: 5 yêu cầu cùng lúc → 1 lần gọi |
| 3.3 Tên cán bộ đã nghỉ | ✅ | Tải cả cán bộ `active=false` để hiện tên ở kỳ cũ (không đưa vào danh mục chọn) |
| 3.3 Tải toàn bộ lịch sử | ⏳ | Đổi kiến trúc (tải theo kỳ + cache). Chưa cần khi dữ liệu còn ít; làm khi bắt đầu chậm |
| 3.4 Nhật ký rỗng khi `detail` có số | ✅ | `detail` đọc linh hoạt, chỉ lấy chuỗi |
| 3.5 Ngày không có thật (31/02) | ✅ | iOS `PeriodID.isValid` + SQL `is_valid_period_id` (migration 006); thông báo lỗi đổi theo quy tắc "Đến ngày" |
| 3.6.1 `parseNum("VNĐ 500.000")`, "1.2.3" | ✅ | Bỏ "VNĐ" trước "đ"; nhóm hàng nghìn phải đúng 3 chữ số (web + iOS, golden) |
| 3.6.2 "Đến ngày" | ✅ | Ưu tiên câu ở phần đầu báo cáo/trang khác; câu nằm trong dòng dữ liệu khách hàng chỉ dùng khi không có câu nào khác; xem thêm ô ngay dưới |
| 3.6.2 Nhận "tại ngày", "ngày chốt", "ngày báo cáo" | ⏳ | Đổi quy tắc nghiệp vụ – cần anh/chị xác nhận |
| 3.6.3 Đường dẫn sheet `./`, `/xl/`; CSV UTF-16/Windows; hệ ngày 1904 | ✅ | iOS `XLSXReader.resolvePart`; CSV tự nhận UTF-8/UTF-16/Windows-1258 (web + iOS); hệ 1904 (web + iOS, file thật trong test) |
| 3.6.4 NaN trong Excel, "-0,00" | ✅ | Ô trống khi chưa có kỳ trước; số làm tròn về 0 hiện "0,00"; chênh lệch bỏ sai số dấu phẩy động (khách hàng không đổi không bị đếm tăng/giảm) |
| 3.6.5 Poster web ≠ iOS | ✅ | iOS theo web: một chuyên viên → Top 5 khách hàng biến động |
| 3.6.6 Căn lề PDF iOS | ✅ | Chỉ cột toàn số mới căn phải |
| 3.6.7 Biểu đồ gộp người trùng tên | ✅ | Trục dọc theo MISCODE / mã KH, hiện tên ở nhãn |
| 3.6.8 Mục "Theo cán bộ" khi đổi sang STAFF | ✅ | Tự quay về "Tăng" |

## Giao diện & bảo mật

| Mục | Trạng thái |
|---|---|
| Lưới KPI 6 thẻ | ✅ tự dàn đều |
| Bước 1 "Chọn file & đơn vị", dấu * không rớt dòng, ô Ngày báo cáo căn trên | ✅ |
| File toàn GL khác: báo rõ + khoá nút nhập; bộ lọc có số lượng | ✅ |
| Reset ô chọn file sau khi đọc (chọn lại đúng file đã sửa) | ✅ |
| Đổi vai trò ở trang bị ẩn: địa chỉ về `#tong-quan` | ✅ |
| iOS khoá Face ID khi mở app từ trạng thái tắt hẳn; nút Đăng xuất trên màn khoá; không lặp lại Face ID khi bấm Huỷ | ✅ (đã test `AppLock` qua unit test; chờ thử máy thật) |
| iOS giữ phiên trong Keychain khi mất mạng lúc mở app + nút "Thử kết nối lại" (chỉ đăng xuất khi 401/thu hồi vai trò) | ✅ (đã test mock offline/401/khôi phục lại) |
| iOS dọn file xuất tạm (sau 1 giờ và khi đăng xuất) | ✅ |
| `site/` nội dung theo quy tắc mới | ✅ |
| Mở file từ Zalo/Mail, iPad sidebar, xuất file chạy nền, đổi/quên mật khẩu, màn quản trị, so sánh "cuối tháng trước", biểu đồ theo ngày, cảnh báo ngoại tệ, lưu ghép cột, Edge Function xoá tài khoản, đổi email liên hệ, tắt workflow Capacitor | ⏳ tính năng mới / cần quyết định |

## Đã chạy
- `swift test` CasaCore: **65/65 đạt** (sau khi gộp `origin/main`: thêm test `SessionController.restore` giữ phiên khi mất mạng, xoá phiên khi 401/mất vai trò, cùng các test `SignUp` và `SheetStreamReader`).
- `xcodebuild test` trên iOS Simulator (`iPhone 18 Pro`): **72/72 đạt** (`CasaManagerTests`: 7/7 gồm test `AppLock` không lặp Face ID sau Huỷ; `CasaCoreTests`: 65/65).
- `xcodebuild archive` (`Release`, `generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`, Bundle ID `com.cuongtran.casamanager`): **`ARCHIVE SUCCEEDED`**.
- Golden web ↔ iOS tạo lại: parseNum, định dạng số, Đến ngày (+ dòng dữ liệu, ô dưới), hệ 1904.
- RLS: 29 kiểm tra đạt (local); SQL nhúng chạy sạch trên Postgres trống.
- Supabase thật: migration 006 đã áp dụng; kiểm tra `is_valid_period_id` và index mới.
- Playwright / `dev-browser`: nhập theo ngày/Đến ngày/cột 5, 3 kỳ, điện thoại 390px (không đè chữ, PDF + poster đủ khổ), DEMO + thật, file toàn GL khác, hệ 1904, CSV UTF-16, Excel kỳ đầu, đổi vai trò, `www/` chặn mạng; `LoginView` trên Simulator hiển thị rõ ô nhập.

## Chưa chạy
- Thử trực tiếp trên iPhone/iPad thật sau khi đẩy TestFlight (Face ID phần cứng, mở file từ Tệp, bảng Chia sẻ, đăng nhập tài khoản Supabase thật).

## Cập nhật 12/12/2026 (tối)
- GitHub Actions **iOS native** đã chạy đạt trên máy macOS của GitHub, sau commit sửa lỗi `c65ba2a`: `swift test` (Linux), Supabase RLS, và **build + test app SwiftUI trên iOS Simulator**. Các lần trước bị lỗi vì `CasaManagerTests` không biên dịch được.
- Workflow **Website (GitHub Pages)** luôn lỗi vì repo để Private, mà gói GitHub miễn phí không có Pages cho repo private. Đã sửa: kiểm tra trước, Pages chưa bật thì bỏ qua và ghi chú (không còn báo đỏ). Muốn có link Quyền riêng tư/Hỗ trợ cho App Store thì cần bật Pages (gói Pro), hoặc đăng thư mục `site/` ở chỗ công khai khác.
