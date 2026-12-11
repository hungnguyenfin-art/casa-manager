-- CASA Manager – mỗi lần tải file lên là một bản số liệu theo ngày tải lên.
-- Mã bản: "YYYY-MM-DD" (dữ liệu cũ "YYYY-MM" vẫn hợp lệ). Báo cáo tháng do app chọn bản mới nhất trong tháng.
alter table public.reporting_periods drop constraint if exists reporting_periods_id_check;
alter table public.reporting_periods
  add constraint reporting_periods_id_check check (id ~ '^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$');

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
  if (p->>'id') !~ '^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$' then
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
