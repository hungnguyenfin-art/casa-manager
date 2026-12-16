# 08 – Sửa lỗi theo bản rà soát 16/12 (`docs/de-xuat-nang-cap.md`, mục 2)

| Mục | Đã sửa |
|---|---|
| 2.1 MISCODE trùng giữa chi nhánh | Migration `009_employees_per_branch.sql`: khoá danh mục cán bộ = (chi nhánh, MISCODE); dòng CASA và STAFF phải gắn MISCODE đúng chi nhánh. iOS `saveEmployees` chỉ gửi cán bộ mới/đổi tên (`on_conflict=branch_id,miscode`), không gửi lại cả danh mục. Xoá cán bộ → chuyển ngay sang `formerEmployees` (báo cáo kỳ cũ vẫn hiện họ tên). |
| 2.2 Timeout 8 giây khi nhập file lớn | Migration 009: thời gian chờ lệnh của người dùng đăng nhập 8 → 60 giây. (Tải dữ liệu theo kỳ + cache, nhập chia lô: để đợt nâng cấp sau.) |
| 2.3 File toàn GL khác / `.xlsm` | iOS: báo lỗi rõ khi không có dòng nào để nhập (không hiện "Không có dòng lỗi"); nhận `.xlsm`. Web: nhận `.xlsm`, `.txt`. Nhãn bước 1 → "1. Chọn file". |
| 2.4 PDF cột CIF / Poster | PDF: cột căn phải ghi rõ theo từng bảng (CIF toàn chữ số vẫn căn trái). Poster nhận `isBranch` trực tiếp. |
| 2.5 Cán bộ đã nghỉ | Tab Cán bộ và ô Phạm vi khi xuất báo cáo có cả cán bộ đã nghỉ nhưng có số liệu ở kỳ đang xem, ghi "(đã nghỉ)" (`CasaStore.staffChoices`, `isFormer`). |
| 2.6.1 CrashTrail | Xoá hẹn giờ theo "thế hệ": mở lại màn nhập trong 3 giây không bị xoá nhầm dấu. |
| 2.6.2 Cập nhật quyền | Tài khoản đã duyệt: form điền sẵn vai trò, chi nhánh, MISCODE đang có. |
| 2.6.3 Nhật ký quản trị tổng | Duyệt/từ chối tài khoản, tạo/sửa chi nhánh ghi nhật ký vào chi nhánh bị tác động. |
| 2.6.4 DEMO | `startDemo` xoá trạng thái chi nhánh cũ. |
| 2.6.5 Excel web | Số tiền tròn (vd 1500) cũng định dạng `#,##0.00`; số khách hàng định dạng số nguyên. |
| Câu chữ | "quản trị tổng duyệt" ở màn đăng nhập/mở tài khoản; ẩn "nạp DEMO", "Tải file mẫu DEMO" khi nối Supabase thật; hướng dẫn Supabase bản web cập nhật 002–009 + quản trị tổng. |

## Kiểm thử
- RLS: 70 kiểm tra đạt (thêm: cùng MISCODE ở 2 chi nhánh, bản ghi CN01 giữ nguyên tên; dòng CASA phải có MISCODE trong danh mục đúng chi nhánh).
- Swift: 74/74 (thêm kiểm tra chỉ gửi cán bộ thay đổi, khoá theo chi nhánh, cán bộ đã nghỉ trong danh sách chọn).
- Web: `node --check` bản gốc và `www/`; SQL nhúng đồng bộ.
- Chưa build Xcode / chưa thử trên iPhone; chưa chạy Playwright (xuất Excel web).

## Chưa làm (để đợt sau, theo mục 3–4 bản rà soát)
Tải dữ liệu theo kỳ + cache, nhập chia lô; xuất Excel/PDF chạy nền; đổi chi nhánh nhanh ở Tổng quan, đếm yêu cầu chờ duyệt;
App Store (trang `site/` 404 do repo private, Quên/Đổi mật khẩu, màn xử lý yêu cầu xoá tài khoản, Open In, codemagic Capacitor).

## Áp dụng Supabase (16/12)
Migration 009 đã áp dụng (chủ dự án duyệt). Đối chiếu: 17.755 dòng, tổng cuối kỳ 84.890.324.844, 3 bản, 10 cán bộ, 3 tài khoản – giữ nguyên;
khoá `employees` = (branch_id, miscode); `statement_timeout` của `authenticated` = 60s.
App bản cũ trên iPhone: xem/nhập vẫn chạy; sửa danh mục cán bộ cần bản mới.
