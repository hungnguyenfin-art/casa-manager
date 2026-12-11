-- CASA Manager – bổ sung cho app iOS native (chạy SAU supabase/schema.sql).
-- Nội dung:
--   • Kỳ nhập theo file mới không có CASA bình quân (biến động so với kỳ trước)
--   • Giữ nguyên số liệu nguồn (không làm tròn 2 chữ số)
--   • Hàm import_period: ghi cả một kỳ trong MỘT giao dịch, chỉ ADMIN
--   • Ngừng hoạt động cán bộ thay vì xoá (không mất dữ liệu đã nhập)
--   • Bảng yêu cầu xoá tài khoản (App Store mục 5.1.1(v))

-- 1. Kỳ báo cáo
alter table public.reporting_periods
  add column if not exists has_avg boolean not null default true,
  add column if not exists excluded_rows integer not null default 0;

-- 2. Dòng CASA: bình quân không bắt buộc, giữ đủ số lẻ của file nguồn
drop view if exists public.customer_movements;   -- view phụ thuộc cột, phải xoá trước khi đổi kiểu
alter table public.casa_records alter column casa_avg drop not null;
alter table public.casa_records alter column casa_avg type numeric;
alter table public.casa_records alter column casa_end type numeric;
create view public.customer_movements with (security_invoker = true) as
select period_id, miscode, cif,
       max(customer_name) as customer_name,
       sum(casa_avg) as casa_avg,
       sum(casa_end) as casa_end
from public.casa_records
group by period_id, miscode, cif;

-- 3. Nhập cả một kỳ trong một giao dịch (lỗi giữa chừng thì không ghi gì)
create or replace function public.import_period(p jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if public.my_role() is distinct from 'ADMIN' then
    raise exception 'Chỉ ADMIN được nhập dữ liệu' using errcode = '42501';
  end if;
  if (p->>'id') !~ '^[0-9]{4}-[0-9]{2}$' then
    raise exception 'Mã kỳ không hợp lệ: %', p->>'id';
  end if;

  delete from public.reporting_periods where id = p->>'id';

  insert into public.reporting_periods (id, source_file, source_unit, is_demo, has_avg, excluded_rows)
  values (p->>'id', p->>'file', p->>'unit', coalesce((p->>'is_demo')::boolean, false),
          coalesce((p->>'has_avg')::boolean, false), coalesce((p->>'excluded')::int, 0));

  insert into public.casa_records
    (period_id, miscode, cif, customer_name, account_no, product_type, gl_code, casa_avg, casa_end)
  select p->>'id', r->>'mis', r->>'cif', nullif(r->>'cname', ''), nullif(r->>'acct', ''),
         nullif(r->>'type', ''), nullif(r->>'gl', ''), (r->>'avg')::numeric, (r->>'end')::numeric
  from jsonb_array_elements(p->'rows') as r;

end;
$$;

revoke all on function public.import_period(jsonb) from public, anon;
grant execute on function public.import_period(jsonb) to authenticated;

-- 4. Cán bộ: chỉ ngừng hoạt động, không xoá (giữ khoá ngoại của dữ liệu cũ)
drop policy if exists emp_admin on public.employees;
create policy emp_admin_insert on public.employees for insert to authenticated
  with check (public.my_role() = 'ADMIN');
create policy emp_admin_update on public.employees for update to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');

-- 5. Yêu cầu xoá tài khoản
create table if not exists public.account_deletion_requests (
  id           bigint generated always as identity primary key,
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  email        text,
  reason       text,
  requested_at timestamptz not null default now(),
  handled_at   timestamptz
);
alter table public.account_deletion_requests enable row level security;
create policy del_req_insert on public.account_deletion_requests for insert to authenticated
  with check (user_id = auth.uid());
create policy del_req_admin on public.account_deletion_requests for select to authenticated
  using (public.my_role() = 'ADMIN' or user_id = auth.uid());

-- 6. Chỉ mục phục vụ đọc theo trang
create index if not exists casa_records_period_id_idx on public.casa_records (period_id, id);
