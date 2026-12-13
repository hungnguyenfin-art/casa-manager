# 05 – Sửa crash khi tải file Excel + Mở tài khoản mới (12/12/2026)

## 1. Crash khi tải file Excel lên app

**Nguyên nhân:** khi đọc file, mọi dòng bị kéo dài bằng dòng rộng nhất. File xuất từ hệ thống hay có một ô lạc ở rất xa
(cột XFD = cột 16.384). File 30.000 dòng → 30.000 × 16.384 ≈ 490 triệu ô → **hơn 6 GB bộ nhớ** → iOS đóng app (crash);
bản web treo tab.

Ngoài ra màn ghép cột của iOS tìm lại ngày báo cáo (quét toàn file, bỏ dấu từng ô) **mỗi lần vẽ màn hình**, và ô chọn cột
liệt kê tới 16.384 cột → treo.

**Đã sửa:**
- iOS `XMLSheet` và web `sheetAOA`: mỗi dòng chỉ dài tới ô có dữ liệu cuối cùng của dòng đó; bỏ ô vượt giới hạn Excel.
- iOS: đọc file, tìm dòng tiêu đề, ghép cột, tìm ngày báo cáo và kiểm tra dữ liệu đều chạy nền; ngày báo cáo tính một lần
  (khi đổi file / trang / dòng tiêu đề), có vòng quay "Đang tìm…", "Đang kiểm tra…".
- iOS: ô chọn cột chỉ liệt kê tới cột cuối có tiêu đề (tối đa 200).
- Tìm "Đến ngày": lọc nhanh ô không có chữ "y" trước khi bỏ dấu.

**Kiểm thử:** file 30.000 dòng có ô lạc ở XFD:
- iOS CasaCore (Linux, bản debug): bộ nhớ **6,2 GB (bị hệ điều hành đóng) → 168 MB**; đọc 2,5 s; tìm ngày 0,3 s.
- Web (Playwright): trước: treo quá 120 s; sau: đọc 2,4 s, kiểm tra 0,2 s, nhập 24.000 dòng hợp lệ, bộ nhớ JS 177 MB.
- Test mới `testStrayFarCellDoesNotExpandRows` (file mẫu `stray_far_cell.xlsx`, dữ liệu DEMO).

## 2. Mở tài khoản mới (màn đăng nhập iOS)

- Nút **"Mở tài khoản mới"** → form: họ tên, email, MISCODE (cán bộ bán hàng), ghi chú, mật khẩu (≥ 8 ký tự, có chữ và số), nhập lại,
  đồng ý điều khoản.
- Tài khoản mới **không xem được số liệu** cho tới khi ADMIN duyệt. Đăng nhập trước khi duyệt báo "đang chờ quản trị viên duyệt".
- ADMIN: **Cài đặt → Quản trị → Duyệt tài khoản mới**: chọn vai trò (STAFF bắt buộc chọn MISCODE trong danh mục), duyệt / từ chối / thu hồi.
- Supabase (migration 007, **đã áp dụng lên project thật**): bảng `account_requests`, trigger `handle_new_user` chép họ tên/MISCODE
  từ lúc đăng ký (chạy được cả khi bật xác nhận email), hàm `approve_account` / `reject_account` (chỉ ADMIN, không tự duyệt mình).
- Bản web (artifact) không có đăng nhập – chỉ chọn vai trò thử nghiệm – nên tính năng này ở app iOS.

**Kiểm thử:**
- RLS: 43 kiểm tra đạt (thêm 14: tài khoản chưa duyệt không thấy số liệu, không tự duyệt / tự sửa trạng thái / tự thêm quyền,
  MANAGER không duyệt được, STAFF phải có MISCODE, sau duyệt STAFF chỉ thấy khách của mình, metadata lạ không làm hỏng đăng ký).
- Supabase thật: thử trigger trong giao dịch rồi huỷ (không để lại tài khoản thử).
- Swift: 60/60 (thêm kiểm tra form, đăng ký chờ duyệt, cần xác nhận email, email đã có, máy chủ tắt đăng ký, thông báo khi đăng nhập
  lúc đang chờ, gọi hàm duyệt).

## Chưa làm / cần anh chị
- Chưa chạy giao diện trên Simulator (chờ GitHub Actions "iOS native" build lại).
- **Supabase phải BẬT đăng ký** (Authentication → Sign In / Providers → Allow new users to sign up) – trước đây khuyên tắt, nay cần bật
  cho tính năng này. Nếu bật "Confirm email", link xác nhận dẫn về Site URL (đặt Site URL là trang site/ khi đã có link công khai).
- Chưa có tài khoản nào trên Supabase: người đầu tiên đăng ký trong app → báo email để cấp ADMIN (bằng SQL), sau đó ADMIN tự duyệt
  những người khác trong app.

## Cập nhật 13/12/2026
- Đã tạo tài khoản đầu tiên (chủ dự án, tạo trên Supabase Dashboard) và cấp **ADMIN** bằng SQL (`user_roles` + `account_requests` = APPROVED).
  Từ nay ADMIN duyệt các tài khoản khác trong app: Cài đặt → Quản trị → Duyệt tài khoản mới.
- Supabase chưa có số liệu CASA: lần đầu đăng nhập cần nhập file ở màn Dữ liệu (app nối Supabase thật không nạp DEMO).
