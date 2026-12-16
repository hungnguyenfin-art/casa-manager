-- CASA Manager – Nhiều chi nhánh.
--
-- • Mỗi chi nhánh có số liệu, danh mục cán bộ, nhật ký riêng. Tài khoản thuộc một chi nhánh và chỉ xem chi nhánh đó
--   (STAFF vẫn chỉ xem khách hàng của MISCODE mình). Khác chi nhánh: hoàn toàn tách biệt (Row Level Security).
-- • Danh sách chi nhánh do QUẢN TRỊ TỔNG tạo; người đăng ký chọn từ danh sách (không gõ tay).
-- • Chỉ quản trị tổng duyệt / từ chối tài khoản, chọn chi nhánh + vai trò khi duyệt. Quản trị tổng xem được mọi
--   chi nhánh (đổi chi nhánh đang xem trong app).
-- • Dữ liệu và tài khoản đã có trước được gom vào chi nhánh mặc định "Chi nhánh hiện tại" (mã CN01) – quản trị tổng
--   đổi tên / mã trong app.
-- • MISCODE là mã nhân viên toàn hệ thống nên vẫn là khoá của danh mục cán bộ; mỗi cán bộ thuộc một chi nhánh.
-- • Mã bản số liệu (ngày báo cáo) chỉ duy nhất TRONG một chi nhánh: hai chi nhánh cùng nhập ngày 12/12 không đè nhau.

-- ===== 1. Bảng chi nhánh & quản trị tổng =====
create table if not exists public.branches (
  id          uuid primary key default gen_random_uuid(),
  code        text not null unique check (code ~ '^[A-Z0-9_-]{1,20}$'),
  name        text not null check (length(btrim(name)) between 2 and 120),
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);
alter table public.branches enable row level security;

create table if not exists public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.platform_admins enable row level security;   -- không cấp quyền bảng nào: chỉ đọc qua is_super()

create or replace function public.is_super() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

-- ===== 2. Chi nhánh mặc định cho dữ liệu đã có =====
insert into public.branches (code, name) values ('CN01', 'Chi nhánh hiện tại') on conflict (code) do nothing;

-- ===== 3. Cột chi nhánh =====
alter table public.user_roles add column if not exists branch_id uuid references public.branches(id);
update public.user_roles set branch_id = (select id from public.branches where code = 'CN01') where branch_id is null;

create or replace function public.my_branch() returns uuid
language sql stable security definer set search_path = public as $$
  select branch_id from public.user_roles where user_id = auth.uid()
$$;

-- Người đang đăng nhập được xem chi nhánh b không (quản trị tổng: mọi chi nhánh).
create or replace function public.can_see_branch(b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_super() or (b is not null and b = public.my_branch())
$$;

alter table public.employees add column if not exists branch_id uuid references public.branches(id);
update public.employees set branch_id = (select id from public.branches where code = 'CN01') where branch_id is null;
alter table public.employees alter column branch_id set not null;
alter table public.employees alter column branch_id set default public.my_branch();

alter table public.reporting_periods add column if not exists branch_id uuid references public.branches(id);
update public.reporting_periods set branch_id = (select id from public.branches where code = 'CN01') where branch_id is null;
alter table public.reporting_periods alter column branch_id set not null;

alter table public.casa_records add column if not exists branch_id uuid;
update public.casa_records c set branch_id = (select id from public.branches where code = 'CN01') where branch_id is null;
alter table public.casa_records alter column branch_id set not null;

alter table public.audit_logs add column if not exists branch_id uuid references public.branches(id);
update public.audit_logs set branch_id = (select id from public.branches where code = 'CN01') where branch_id is null;
alter table public.audit_logs alter column branch_id set default public.my_branch();

alter table public.account_requests add column if not exists branch_id uuid references public.branches(id);
update public.account_requests r set branch_id = coalesce(
  (select branch_id from public.user_roles u where u.user_id = r.user_id),
  (select id from public.branches where code = 'CN01')) where branch_id is null;

-- Mã bản số liệu duy nhất theo chi nhánh
alter table public.casa_records drop constraint if exists casa_records_period_id_fkey;
alter table public.reporting_periods drop constraint if exists reporting_periods_pkey;
alter table public.reporting_periods add primary key (branch_id, id);
alter table public.casa_records add constraint casa_records_period_fkey
  foreign key (branch_id, period_id) references public.reporting_periods (branch_id, id) on delete cascade;
drop index if exists public.casa_records_uq;
create unique index casa_records_uq on public.casa_records (branch_id, period_id, cif, account_no, miscode)
  where account_no is not null;
create index if not exists casa_records_branch_period on public.casa_records (branch_id, period_id, miscode);

-- View tổng hợp: thêm chi nhánh
drop view if exists public.customer_movements;
create view public.customer_movements with (security_invoker = true) as
select branch_id, period_id, miscode, cif,
       max(customer_name) as customer_name,
       sum(casa_avg) as casa_avg,
       sum(casa_end) as casa_end
from public.casa_records
group by branch_id, period_id, miscode, cif;

-- ===== 4. Quyền (RLS) theo chi nhánh =====
drop policy if exists branch_anon_read on public.branches;
drop policy if exists branch_read on public.branches;
drop policy if exists branch_super on public.branches;
-- Danh sách chi nhánh đang hoạt động: ai cũng xem được (màn đăng ký cần, chưa đăng nhập). Chỉ có mã và tên.
create policy branch_anon_read on public.branches for select to anon using (active);
create policy branch_read on public.branches for select to authenticated
  using (active or public.is_super() or id = public.my_branch());
create policy branch_super on public.branches for all to authenticated
  using (public.is_super()) with check (public.is_super());

drop policy if exists emp_read on public.employees;
drop policy if exists emp_admin on public.employees;
drop policy if exists emp_admin_insert on public.employees;
drop policy if exists emp_admin_update on public.employees;
create policy emp_read on public.employees for select to authenticated
  using (public.can_see_branch(branch_id)
         and (public.is_super() or public.my_role() in ('ADMIN', 'MANAGER') or miscode = public.my_miscode()));
create policy emp_admin_insert on public.employees for insert to authenticated
  with check (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()));
create policy emp_admin_update on public.employees for update to authenticated
  using (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()))
  with check (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()));

-- Vai trò: chỉ quản trị tổng cấp / đổi (qua hàm duyệt). Mỗi người xem vai trò của mình.
drop policy if exists role_self on public.user_roles;
drop policy if exists role_admin on public.user_roles;
create policy role_self on public.user_roles for select to authenticated
  using (user_id = auth.uid() or public.is_super());
create policy role_super on public.user_roles for all to authenticated
  using (public.is_super()) with check (public.is_super());

drop policy if exists per_read on public.reporting_periods;
drop policy if exists per_admin on public.reporting_periods;
create policy per_read on public.reporting_periods for select to authenticated
  using (public.my_role() is not null and public.can_see_branch(branch_id));
create policy per_admin on public.reporting_periods for all to authenticated
  using (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()))
  with check (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()));

drop policy if exists casa_read on public.casa_records;
drop policy if exists casa_admin on public.casa_records;
create policy casa_read on public.casa_records for select to authenticated
  using (public.is_super()
         or (branch_id = public.my_branch()
             and (public.my_role() in ('ADMIN', 'MANAGER') or miscode = public.my_miscode())));
create policy casa_admin on public.casa_records for all to authenticated
  using (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()))
  with check (public.is_super() or (public.my_role() = 'ADMIN' and branch_id = public.my_branch()));

drop policy if exists audit_insert on public.audit_logs;
drop policy if exists audit_read on public.audit_logs;
create policy audit_insert on public.audit_logs for insert to authenticated
  with check (user_id = auth.uid() and public.can_see_branch(branch_id));
create policy audit_read on public.audit_logs for select to authenticated
  using (public.is_super() or (public.my_role() in ('ADMIN', 'MANAGER') and branch_id = public.my_branch()));

drop policy if exists gl_admin on public.kkh_gl_codes;
create policy gl_admin on public.kkh_gl_codes for all to authenticated
  using (public.is_super()) with check (public.is_super());

drop policy if exists acc_req_select on public.account_requests;
drop policy if exists acc_req_admin_update on public.account_requests;
create policy acc_req_select on public.account_requests for select to authenticated
  using (user_id = auth.uid() or public.is_super());
create policy acc_req_super_update on public.account_requests for update to authenticated
  using (public.is_super()) with check (public.is_super());

drop policy if exists del_req_admin on public.account_deletion_requests;
create policy del_req_admin on public.account_deletion_requests for select to authenticated
  using (public.is_super());

-- Quyền bảng (RLS vẫn quyết định từng dòng)
grant select (id, code, name, active) on public.branches to anon;
grant select, insert, update on public.branches to authenticated;
grant select on public.customer_movements to authenticated;
revoke all on public.platform_admins from anon, authenticated;

-- ===== 5. Hàm =====
revoke all on function public.is_super() from public, anon;
revoke all on function public.my_branch() from public, anon;
revoke all on function public.can_see_branch(uuid) from public, anon;
grant execute on function public.is_super() to authenticated;
grant execute on function public.my_branch() to authenticated;
grant execute on function public.can_see_branch(uuid) to authenticated;

-- Nhập một bản số liệu cho chi nhánh: ADMIN của chi nhánh, hoặc quản trị tổng (gửi kèm branch_id).
create or replace function public.import_period(p jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  b uuid := coalesce(nullif(p->>'branch_id', '')::uuid, public.my_branch());
begin
  if not (public.is_super() or (public.my_role() = 'ADMIN' and b = public.my_branch())) then
    raise exception 'Chỉ ADMIN của chi nhánh được nhập dữ liệu' using errcode = '42501';
  end if;
  if b is null or not exists (select 1 from public.branches where id = b) then
    raise exception 'Chưa xác định chi nhánh';
  end if;
  if not public.is_valid_period_id(p->>'id') then
    raise exception 'Mã bản số liệu không hợp lệ: %', p->>'id';
  end if;

  -- Chỉ thay đúng bản cùng ngày của CHI NHÁNH này; các bản khác giữ nguyên.
  delete from public.reporting_periods where branch_id = b and id = p->>'id';

  insert into public.reporting_periods (branch_id, id, source_file, source_unit, is_demo, has_avg, excluded_rows)
  values (b, p->>'id', p->>'file', p->>'unit', coalesce((p->>'is_demo')::boolean, false),
          coalesce((p->>'has_avg')::boolean, false), coalesce((p->>'excluded')::int, 0));

  insert into public.casa_records
    (branch_id, period_id, miscode, cif, customer_name, account_no, product_type, gl_code, casa_avg, casa_end)
  select b, p->>'id', r->>'mis', r->>'cif', nullif(r->>'cname', ''), nullif(r->>'acct', ''),
         nullif(r->>'type', ''), nullif(r->>'gl', ''), (r->>'avg')::numeric, (r->>'end')::numeric
  from jsonb_array_elements(p->'rows') as r;
end;
$$;
revoke all on function public.import_period(jsonb) from public, anon;
grant execute on function public.import_period(jsonb) to authenticated;

-- Đăng ký: chép họ tên / MISCODE / chi nhánh (phải là chi nhánh đang hoạt động) sang yêu cầu chờ duyệt.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  fname text := left(btrim(coalesce(meta->>'full_name', '')), 120);
  mis text := upper(btrim(coalesce(meta->>'miscode', '')));
  br uuid;
begin
  if mis !~ '^[A-Z0-9]{3,20}$' then mis := null; end if;
  begin
    br := nullif(meta->>'branch_id', '')::uuid;
  exception when others then
    br := null;
  end;
  if br is not null and not exists (select 1 from public.branches where id = br and active) then br := null; end if;
  insert into public.account_requests (user_id, email, full_name, miscode, note, branch_id)
  values (new.id, coalesce(new.email, ''), case when fname = '' then coalesce(new.email, '') else fname end,
          mis, nullif(left(btrim(coalesce(meta->>'note', '')), 300), ''), br)
  on conflict (user_id) do nothing;
  return new;
exception when others then
  return new;   -- không chặn đăng ký vì lỗi ghi yêu cầu
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Duyệt (chỉ quản trị tổng): chọn vai trò + chi nhánh; STAFF phải có MISCODE thuộc danh mục của chi nhánh đó.
drop function if exists public.approve_account(uuid, app_role, text);
create or replace function public.approve_account(p_user uuid, p_role app_role, p_miscode text default null,
                                                  p_branch uuid default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  mis text := nullif(upper(btrim(coalesce(p_miscode, ''))), '');
  br uuid := coalesce(p_branch, (select branch_id from public.account_requests where user_id = p_user));
begin
  if not public.is_super() then
    raise exception 'Chỉ quản trị tổng được duyệt tài khoản' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'Không tự đổi quyền của chính mình';
  end if;
  if not exists (select 1 from public.account_requests where user_id = p_user) then
    raise exception 'Không có yêu cầu mở tài khoản này';
  end if;
  if br is null or not exists (select 1 from public.branches where id = br) then
    raise exception 'Chọn chi nhánh cho tài khoản';
  end if;
  if p_role = 'STAFF' and (mis is null or not exists
      (select 1 from public.employees where miscode = mis and active and branch_id = br)) then
    raise exception 'STAFF phải gắn MISCODE có trong danh mục cán bộ đang hoạt động của chi nhánh';
  end if;
  insert into public.user_roles (user_id, role, miscode, branch_id) values (p_user, p_role, mis, br)
  on conflict (user_id) do update set role = excluded.role, miscode = excluded.miscode, branch_id = excluded.branch_id;
  update public.account_requests
     set status = 'APPROVED', decided_at = now(), decided_by = auth.uid(),
         miscode = coalesce(mis, miscode), branch_id = br
   where user_id = p_user;
end;
$$;

create or replace function public.reject_account(p_user uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if not public.is_super() then
    raise exception 'Chỉ quản trị tổng được từ chối tài khoản' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'Không tự gỡ quyền của chính mình';
  end if;
  delete from public.user_roles where user_id = p_user;
  update public.account_requests
     set status = 'REJECTED', decided_at = now(), decided_by = auth.uid()
   where user_id = p_user;
end;
$$;
revoke all on function public.approve_account(uuid, app_role, text, uuid) from public, anon;
revoke all on function public.reject_account(uuid) from public, anon;
grant execute on function public.approve_account(uuid, app_role, text, uuid) to authenticated;
grant execute on function public.reject_account(uuid) to authenticated;
