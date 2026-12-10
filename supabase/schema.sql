-- TPBANK CASA MANAGER – Supabase schema (giai đoạn 5–6)
-- Chạy toàn bộ trong Supabase SQL Editor. Không chứa mật khẩu hay khoá bí mật.

create type app_role as enum ('ADMIN','MANAGER','STAFF');

-- 1. Employees: danh mục chuyên viên, khoá = MISCODE
create table public.employees (
  miscode    text primary key check (miscode ~ '^D[0-9]{8}$'),
  full_name  text not null,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

-- 2. UserRoles: gắn tài khoản đăng nhập với vai trò (STAFF bắt buộc có MISCODE)
create table public.user_roles (
  user_id  uuid primary key references auth.users(id) on delete cascade,
  role     app_role not null,
  miscode  text references public.employees(miscode),
  check (role <> 'STAFF' or miscode is not null)
);

-- 3. ReportingPeriods: mỗi tháng một kỳ
create table public.reporting_periods (
  id          text primary key check (id ~ '^[0-9]{4}-[0-9]{2}$'),
  source_file text,
  source_unit text not null check (source_unit in ('dong','trieu')),
  is_demo     boolean not null default false,
  imported_by uuid references auth.users(id) default auth.uid(),
  imported_at timestamptz not null default now()
);

-- 4. CASARecords: dòng KKH hợp lệ, giữ nguyên số liệu nguồn
create table public.casa_records (
  id            bigint generated always as identity primary key,
  period_id     text not null references public.reporting_periods(id) on delete cascade,
  miscode       text not null references public.employees(miscode),
  cif           text not null,
  customer_name text,
  account_no    text,
  product_type  text,          -- Loại TK trong file nguồn (nếu có)
  gl_code       text,          -- Mã tài khoản GL (nếu lọc KKH theo GL)
  check (product_type is not null or gl_code is not null),
  casa_avg      numeric(22,2) not null,
  casa_end      numeric(22,2) not null
);
create unique index casa_records_uq on public.casa_records (period_id, cif, coalesce(account_no,''), miscode);
create index on public.casa_records (period_id, miscode);

-- 5. CustomerMovements: tổng hợp theo khách hàng (không cộng trùng)
create view public.customer_movements with (security_invoker = true) as
select period_id, miscode, cif,
       max(customer_name) as customer_name,
       sum(casa_avg) as casa_avg,
       sum(casa_end) as casa_end,
       sum(casa_end) - sum(casa_avg) as movement
from public.casa_records
group by period_id, miscode, cif;

-- 6. AuditLogs
-- Danh sách mã GL được tính là KKH (ADMIN quản lý)
create table public.kkh_gl_codes (
  code text primary key,
  note text
);

create table public.audit_logs (
  id         bigint generated always as identity primary key,
  user_id    uuid not null default auth.uid(),
  action     text not null,
  detail     jsonb,
  created_at timestamptz not null default now()
);

-- Hàm phân quyền
create or replace function public.my_role() returns app_role
language sql stable security definer set search_path = public as $$
  select role from public.user_roles where user_id = auth.uid()
$$;
create or replace function public.my_miscode() returns text
language sql stable security definer set search_path = public as $$
  select miscode from public.user_roles where user_id = auth.uid()
$$;

-- Bật Row Level Security
alter table public.employees         enable row level security;
alter table public.user_roles        enable row level security;
alter table public.reporting_periods enable row level security;
alter table public.casa_records      enable row level security;
alter table public.audit_logs        enable row level security;
alter table public.kkh_gl_codes      enable row level security;
create policy gl_read on public.kkh_gl_codes for select to authenticated using (public.my_role() is not null);
create policy gl_admin on public.kkh_gl_codes for all to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- Employees: ADMIN/MANAGER xem tất cả, STAFF chỉ xem chính mình; chỉ ADMIN sửa
create policy emp_read on public.employees for select to authenticated
  using (public.my_role() in ('ADMIN','MANAGER') or miscode = public.my_miscode());
create policy emp_admin on public.employees for all to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- UserRoles: mỗi người xem vai trò của mình; ADMIN quản lý
create policy role_self on public.user_roles for select to authenticated
  using (user_id = auth.uid() or public.my_role() = 'ADMIN');
create policy role_admin on public.user_roles for all to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- ReportingPeriods: ai đăng nhập cũng xem được danh sách kỳ; chỉ ADMIN nhập/xoá
create policy per_read on public.reporting_periods for select to authenticated using (public.my_role() is not null);
create policy per_admin on public.reporting_periods for all to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- CASARecords: STAFF chỉ thấy dòng có MISCODE của mình
create policy casa_read on public.casa_records for select to authenticated
  using (public.my_role() in ('ADMIN','MANAGER') or miscode = public.my_miscode());
create policy casa_admin on public.casa_records for all to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- AuditLogs: ai cũng ghi được nhật ký của chính mình; ADMIN/MANAGER xem
create policy audit_insert on public.audit_logs for insert to authenticated with check (user_id = auth.uid());
create policy audit_read on public.audit_logs for select to authenticated using (public.my_role() in ('ADMIN','MANAGER'));

-- Dữ liệu danh mục ban đầu (không có dữ liệu khách hàng)
insert into public.employees (miscode, full_name) values
 ('D19961009','Nguyễn Thị Chinh'),('D96951198','Nguyễn Thị Thu Hiền'),('D84668562','Nguyễn Văn Chương'),
 ('D01800420','Hàn Đức Vũ'),('D02664463','Đào Thị Minh'),('D03837446','Lê Xuân Trường'),
 ('D88880701','Nguyễn Thị Kim Xuân'),('D09985964','Nguyễn Thị Dung'),('D07200446','Bùi Trung Kiên'),
 ('D14074796','Vũ Đình Dương');

-- Sau khi tạo tài khoản ADMIN đầu tiên trong Authentication, chạy (thay UUID):
-- insert into public.user_roles (user_id, role) values ('<UUID-ADMIN>', 'ADMIN');
