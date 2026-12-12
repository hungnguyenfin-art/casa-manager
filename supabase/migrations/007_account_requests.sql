-- CASA Manager – Mở tài khoản mới từ màn hình đăng nhập (đăng ký công khai, CHỜ ADMIN DUYỆT).
--
-- Ai cũng có thể tạo tài khoản đăng nhập, nhưng tài khoản mới KHÔNG có dòng trong user_roles nên mọi chính sách
-- RLS (my_role() là null) đều từ chối: không xem được số liệu nào. ADMIN xem danh sách yêu cầu trong app, chọn
-- vai trò (STAFF phải gắn MISCODE) rồi duyệt; lúc đó mới có quyền.
--
-- Họ tên / MISCODE người đăng ký nhập được gửi trong user metadata khi đăng ký; trigger trên auth.users chép sang
-- bảng account_requests (chạy cả khi Supabase bật xác nhận email – lúc đó chưa có phiên để gọi API).

create table if not exists public.account_requests (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  email       text not null,
  full_name   text not null,
  miscode     text,
  note        text,
  status      text not null default 'PENDING' check (status in ('PENDING', 'APPROVED', 'REJECTED')),
  created_at  timestamptz not null default now(),
  decided_at  timestamptz,
  decided_by  uuid
);
alter table public.account_requests enable row level security;

-- Người đăng ký chỉ thấy yêu cầu của mình; ADMIN thấy tất cả. Không ai sửa trực tiếp (chỉ qua hàm duyệt).
create policy acc_req_select on public.account_requests for select to authenticated
  using (user_id = auth.uid() or public.my_role() = 'ADMIN');
create policy acc_req_admin_update on public.account_requests for update to authenticated
  using (public.my_role() = 'ADMIN') with check (public.my_role() = 'ADMIN');
grant select, update on public.account_requests to authenticated;

-- Tạo yêu cầu khi có tài khoản mới. Làm sạch dữ liệu, KHÔNG được làm hỏng việc đăng ký nếu metadata lạ.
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
begin
  if mis !~ '^[A-Z0-9]{3,20}$' then mis := null; end if;
  insert into public.account_requests (user_id, email, full_name, miscode, note)
  values (new.id, coalesce(new.email, ''), case when fname = '' then coalesce(new.email, '') else fname end,
          mis, nullif(left(btrim(coalesce(meta->>'note', '')), 300), ''))
  on conflict (user_id) do nothing;
  return new;
exception when others then
  return new;   -- không chặn đăng ký vì lỗi ghi yêu cầu
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ADMIN duyệt: cấp vai trò (STAFF phải có MISCODE thuộc danh mục cán bộ đang hoạt động).
create or replace function public.approve_account(p_user uuid, p_role app_role, p_miscode text default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  mis text := nullif(upper(btrim(coalesce(p_miscode, ''))), '');
begin
  if public.my_role() is distinct from 'ADMIN' then
    raise exception 'Chỉ ADMIN được duyệt tài khoản' using errcode = '42501';
  end if;
  if p_user = auth.uid() then
    raise exception 'Không tự đổi quyền của chính mình';
  end if;
  if not exists (select 1 from public.account_requests where user_id = p_user) then
    raise exception 'Không có yêu cầu mở tài khoản này';
  end if;
  if p_role = 'STAFF' and (mis is null or not exists (select 1 from public.employees where miscode = mis and active)) then
    raise exception 'STAFF phải gắn MISCODE có trong danh mục cán bộ đang hoạt động';
  end if;
  insert into public.user_roles (user_id, role, miscode) values (p_user, p_role, mis)
  on conflict (user_id) do update set role = excluded.role, miscode = excluded.miscode;
  update public.account_requests
     set status = 'APPROVED', decided_at = now(), decided_by = auth.uid(), miscode = coalesce(mis, miscode)
   where user_id = p_user;
end;
$$;

-- ADMIN từ chối: gỡ mọi quyền (nếu có) và đánh dấu từ chối.
create or replace function public.reject_account(p_user uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if public.my_role() is distinct from 'ADMIN' then
    raise exception 'Chỉ ADMIN được từ chối tài khoản' using errcode = '42501';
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
revoke all on function public.approve_account(uuid, app_role, text) from public, anon;
revoke all on function public.reject_account(uuid) from public, anon;
grant execute on function public.approve_account(uuid, app_role, text) to authenticated;
grant execute on function public.reject_account(uuid) to authenticated;
