# 07 – Nhiều chi nhánh (16/12/2026)

Yêu cầu: "phần đăng ký tài khoản thêm mục chi nhánh, các account có điền chi nhánh giống nhau cho phép link với nhau để theo dõi số liệu".

## Quyết định (chủ dự án chốt 16/12)
- Chi nhánh **chọn từ danh sách** do quản trị tổng tạo (không gõ tay).
- **Chỉ quản trị tổng duyệt** tài khoản; khi duyệt chọn chi nhánh + vai trò.
- Quản trị tổng: tài khoản chủ dự án (bảng `platform_admins`, không lưu email trong repo).
- Dữ liệu và tài khoản đã có gom vào chi nhánh mặc định **CN01 – "Chi nhánh hiện tại"** (chưa có tên thật – đổi trong app).

## Thiết kế
- Supabase migration `008_branches.sql`: bảng `branches`, `platform_admins`; cột `branch_id` cho `user_roles`, `employees`,
  `reporting_periods` (khoá chính `(branch_id, id)` – hai chi nhánh nhập cùng ngày không đè nhau), `casa_records`, `audit_logs`,
  `account_requests`. RLS: mỗi tài khoản chỉ đọc/ghi chi nhánh của mình (STAFF vẫn chỉ MISCODE mình); quản trị tổng mọi chi nhánh.
  `import_period` nhận `branch_id` (chỉ quản trị tổng được ghi chi nhánh khác); `approve_account(p_user, p_role, p_miscode, p_branch)`
  chỉ quản trị tổng; STAFF phải gắn MISCODE thuộc danh mục chi nhánh đó. Người chưa đăng nhập chỉ đọc được mã + tên chi nhánh đang hoạt động.
- **Tương thích app cũ:** app chưa cập nhật không gửi chi nhánh → máy chủ tự dùng chi nhánh của tài khoản; vẫn chạy đúng.
- iOS: màn Mở tài khoản có ô **Chi nhánh** (bắt buộc); Cài đặt hiện chi nhánh; quản trị tổng có mục **Quản trị tổng**: đổi chi nhánh
  đang xem, **Danh sách chi nhánh** (thêm / sửa tên, mã / ẩn), **Duyệt tài khoản mới** (chọn chi nhánh, vai trò, MISCODE theo danh mục
  chi nhánh). Tổng quan hiện tên chi nhánh. Mọi truy vấn và lần ghi đều kèm `branch_id`.

## Kiểm thử
- RLS: 67 kiểm tra đạt (thêm 22 về chi nhánh: tách biệt dữ liệu, danh mục, nhật ký; nhập cùng ngày ở 2 chi nhánh; không nhập/ghi sang
  chi nhánh khác; chỉ quản trị tổng tạo chi nhánh và duyệt; chưa đăng nhập chỉ thấy chi nhánh đang hoạt động; chi nhánh lạ/đã ẩn bị bỏ khi đăng ký).
- Nâng cấp từ dữ liệu có sẵn (Postgres thử): 800 dòng, 2 bản, nhật ký, cán bộ giữ nguyên, tất cả vào CN01.
- Swift: 74/74 (thêm lọc theo chi nhánh, đổi chi nhánh + nhớ lựa chọn, ghi kèm chi nhánh, đăng ký bắt buộc chi nhánh, kiểm tra mã/tên).

## Trạng thái
- Migration 008 **chưa áp dụng** lên Supabase thật: máy chủ yêu cầu xác nhận thao tác thay đổi cấu trúc – chờ chủ dự án đồng ý.
- Chưa build Xcode / chưa thử trên iPhone.
