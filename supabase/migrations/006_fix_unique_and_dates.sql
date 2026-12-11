-- CASA Manager – sửa 2 lỗi lệch giữa app và cơ sở dữ liệu (xem docs/danh-gia-va-nang-cap.md mục 2.6 và 3.5).
--
-- 1. Khoá chống trùng: app chỉ coi "trùng CIF + số tài khoản" là trùng (không cộng). Dòng THIẾU số tài khoản
--    được app giữ lại (trừ khi giống hệt), nhưng index cũ coalesce(account_no,'') làm 2 dòng cùng CIF + cán bộ
--    mà thiếu STK bị Postgres từ chối (23505) và cả lần nhập bị huỷ. Chỉ ràng buộc khi có số tài khoản.
drop index if exists public.casa_records_uq;
create unique index casa_records_uq on public.casa_records (period_id, cif, account_no, miscode)
  where account_no is not null;

-- 2. Mã bản số liệu phải là ngày có thật ("2026-02-31", "2026-99-99" bị từ chối).
create or replace function public.is_valid_period_id(id text)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
begin
  if id ~ '^[0-9]{4}-(0[1-9]|1[0-2])$' then
    return true;
  end if;
  if id !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    return false;
  end if;
  return to_char(id::date, 'YYYY-MM-DD') = id;
exception when others then
  return false;
end;
$$;
revoke all on function public.is_valid_period_id(text) from public, anon;
grant execute on function public.is_valid_period_id(text) to authenticated;

alter table public.reporting_periods drop constraint if exists reporting_periods_id_check;
alter table public.reporting_periods
  add constraint reporting_periods_id_check check (public.is_valid_period_id(id));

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
  if not public.is_valid_period_id(p->>'id') then
    raise exception 'Mã bản số liệu không hợp lệ: %', p->>'id';
  end if;

  -- Chỉ thay đúng bản cùng ngày; các bản ngày khác trong tháng giữ nguyên.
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
