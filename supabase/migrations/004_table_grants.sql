-- CASA Manager – cấp quyền bảng tường minh.
-- Project Supabase mới không tự cấp SELECT/INSERT… cho anon/authenticated nữa.
-- Quyền bảng chỉ là lớp ngoài: từng dòng vẫn do Row Level Security quyết định.

-- Người chưa đăng nhập: không có quyền gì.
revoke all on all tables in schema public from anon;
revoke all on all sequences in schema public from anon;

-- TRUNCATE bỏ qua RLS nên thu hồi; REFERENCES/TRIGGER không cần.
revoke truncate, references, trigger on all tables in schema public from authenticated;

-- Đọc: RLS lọc theo vai trò (STAFF chỉ thấy MISCODE của mình).
grant select on public.employees, public.user_roles, public.reporting_periods, public.casa_records,
                public.customer_movements, public.audit_logs, public.kkh_gl_codes,
                public.account_deletion_requests to authenticated;

-- Ghi: RLS chỉ cho ADMIN (riêng nhật ký và yêu cầu xoá tài khoản: chính người dùng).
grant insert, update        on public.employees                 to authenticated;  -- không DELETE: chỉ ngừng hoạt động
grant insert, update, delete on public.user_roles               to authenticated;
grant insert, delete        on public.reporting_periods         to authenticated;
grant insert, delete        on public.casa_records              to authenticated;
grant insert, update, delete on public.kkh_gl_codes             to authenticated;
grant insert                on public.audit_logs                to authenticated;
grant insert                on public.account_deletion_requests to authenticated;
grant usage, select on all sequences in schema public to authenticated;
