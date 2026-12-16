-- CASA Manager – Danh mục cán bộ theo chi nhánh + nới thời gian chờ khi nhập file lớn.
--
-- • Trước đây MISCODE là khoá chính toàn hệ thống: cán bộ chuyển từ chi nhánh này sang chi nhánh khác không thêm được
--   (hoặc bị chuyển hẳn chi nhánh, làm báo cáo cũ của chi nhánh cũ mất họ tên). Nay khoá là (chi nhánh, MISCODE):
--   cùng một MISCODE có thể có ở nhiều chi nhánh, mỗi chi nhánh giữ bản ghi riêng.
-- • Dòng CASA và tài khoản STAFF phải gắn MISCODE có trong danh mục của ĐÚNG chi nhánh đó.
-- • Người dùng đăng nhập: thời gian chờ mỗi lệnh 8 giây → 60 giây (file 100.000+ dòng mất ~4–5 giây, dễ vượt khi máy chủ bận).
-- App bản cũ (gửi on_conflict=miscode khi sửa danh mục cán bộ) cần cập nhật bản mới để sửa danh mục.

alter table public.casa_records drop constraint if exists casa_records_miscode_fkey;
alter table public.user_roles   drop constraint if exists user_roles_miscode_fkey;
alter table public.employees    drop constraint if exists employees_pkey;
alter table public.employees    add primary key (branch_id, miscode);

alter table public.casa_records drop constraint if exists casa_records_employee_fkey;
alter table public.casa_records add constraint casa_records_employee_fkey
  foreign key (branch_id, miscode) references public.employees (branch_id, miscode);
alter table public.user_roles drop constraint if exists user_roles_employee_fkey;
alter table public.user_roles add constraint user_roles_employee_fkey
  foreign key (branch_id, miscode) references public.employees (branch_id, miscode);

alter role authenticated set statement_timeout = '60s';
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
