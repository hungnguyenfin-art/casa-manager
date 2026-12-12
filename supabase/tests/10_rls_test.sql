-- Bộ test phân quyền (RLS) cho CASA Manager. Chạy sau schema.sql + migrations.
-- Mọi kiểm tra sai sẽ dừng với lỗi "KIỂM TRA THẤT BẠI".
\set ON_ERROR_STOP on
set client_min_messages = warning;

insert into auth.users values
  ('00000000-0000-0000-0000-00000000000a', 'admin@demo.vn'),
  ('00000000-0000-0000-0000-00000000000b', 'manager@demo.vn'),
  ('00000000-0000-0000-0000-00000000000c', 'vu@demo.vn'),
  ('00000000-0000-0000-0000-00000000000d', 'chua-cap-quyen@demo.vn');
insert into public.user_roles values
  ('00000000-0000-0000-0000-00000000000a', 'ADMIN', null),
  ('00000000-0000-0000-0000-00000000000b', 'MANAGER', null),
  ('00000000-0000-0000-0000-00000000000c', 'STAFF', 'D01800420');

create or replace function pg_temp.login(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid, false);
  execute 'set role authenticated';
end $$;
create or replace function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not coalesce(ok, false) then raise exception 'KIỂM TRA THẤT BẠI: %', what; end if;
  raise notice 'đạt: %', what;
end $$;
set client_min_messages = notice;

-- ADMIN nhập một kỳ (một giao dịch)
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
select public.import_period('{"id":"2026-12","unit":"dong","file":"t12.xlsx","is_demo":false,"has_avg":false,"excluded":2,
  "rows":[{"mis":"D19961009","cif":"C1","cname":"KH 1","acct":"A1","type":"","gl":"421100000","avg":null,"end":2600000000.5},
          {"mis":"D01800420","cif":"C2","cname":"KH 2","acct":"A2","type":"","gl":"421100000","avg":null,"end":900000000},
          {"mis":"D01800420","cif":"C3","cname":"KH 3","acct":"A3","type":"","gl":"421100000","avg":null,"end":400000000}]}'::jsonb);
select pg_temp.check((select count(*) from public.casa_records) = 3, 'ADMIN nhập được 3 dòng');
select pg_temp.check((select casa_end from public.casa_records where cif = 'C1') = 2600000000.5, 'giữ nguyên số lẻ của file nguồn');
select pg_temp.check((select has_avg = false and excluded_rows = 2 from public.reporting_periods where id = '2026-12'), 'kỳ lưu has_avg và số dòng loại bỏ');
-- Nhập lại cùng kỳ: ghi đè, không cộng dồn
select public.import_period('{"id":"2026-12","unit":"dong","file":"t12b.xlsx","rows":[{"mis":"D01800420","cif":"C2","gl":"421100000","end":1}]}'::jsonb);
select pg_temp.check((select count(*) from public.casa_records where period_id = '2026-12') = 1, 'nhập lại cùng kỳ thì ghi đè');
select public.import_period('{"id":"2026-12","unit":"dong","file":"t12.xlsx","rows":[
  {"mis":"D19961009","cif":"C1","gl":"421100000","end":2600000000},{"mis":"D01800420","cif":"C2","gl":"421100000","end":900000000},{"mis":"D01800420","cif":"C3","gl":"421100000","end":400000000}]}'::jsonb);
-- Lỗi giữa chừng (MISCODE không tồn tại) thì không ghi gì
do $$ begin
  perform public.import_period('{"id":"2026-11","unit":"dong","file":"x","rows":[{"mis":"D01800420","cif":"C9","gl":"421100000","end":1},{"mis":"D00000000","cif":"C8","gl":"421100000","end":1}]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: phải lỗi khoá ngoại';
exception when foreign_key_violation then null; end $$;
select pg_temp.check(not exists (select 1 from public.reporting_periods where id = '2026-11'), 'lỗi giữa chừng không để lại kỳ dở dang');
-- Bản số liệu theo ngày: hai ngày trong cùng tháng cùng tồn tại, cùng ngày thì thay
select public.import_period('{"id":"2026-11-05","unit":"dong","file":"n05","rows":[{"mis":"D01800420","cif":"C2","gl":"421100000","end":1}]}'::jsonb);
select public.import_period('{"id":"2026-11-28","unit":"dong","file":"n28","rows":[{"mis":"D01800420","cif":"C2","gl":"421100000","end":2}]}'::jsonb);
select public.import_period('{"id":"2026-11-28","unit":"dong","file":"n28b","rows":[{"mis":"D01800420","cif":"C2","gl":"421100000","end":3}]}'::jsonb);
select pg_temp.check((select count(*) from public.reporting_periods where id like '2026-11%') = 2, 'giữ 2 bản ngày trong tháng 11');
select pg_temp.check((select casa_end from public.casa_records where period_id = '2026-11-28') = 3, 'nhập lại cùng ngày thì thay bản cũ');
do $$ begin
  perform public.import_period('{"id":"2026-11-5","unit":"dong","file":"x","rows":[]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: mã ngày sai định dạng phải bị từ chối';
exception when raise_exception then
  if sqlerrm like 'KIỂM TRA%' then raise; end if;
end $$;
select pg_temp.check(true, 'mã bản sai định dạng bị từ chối');
do $$ begin
  perform public.import_period('{"id":"2026-02-31","unit":"dong","file":"x","rows":[]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: ngày không có thật phải bị từ chối';
exception when raise_exception then
  if sqlerrm like 'KIỂM TRA%' then raise; end if;
end $$;
select pg_temp.check(true, 'ngày không có thật (31/02) bị từ chối');
-- Thiếu số tài khoản: 2 dòng cùng CIF + cán bộ, khác số dư -> giữ cả hai (khớp bước kiểm tra của app)
select public.import_period('{"id":"2026-11-10","unit":"dong","file":"n10","rows":[{"mis":"D01800420","cif":"C2","gl":"421100000","end":5},{"mis":"D01800420","cif":"C2","gl":"421100000","end":7}]}'::jsonb);
select pg_temp.check((select sum(casa_end) from public.casa_records where period_id = '2026-11-10') = 12, 'dòng thiếu STK không bị khoá trùng từ chối');
do $$ begin
  perform public.import_period('{"id":"2026-11-11","unit":"dong","file":"x","rows":[{"mis":"D01800420","cif":"C2","acct":"T1","gl":"421100000","end":1},{"mis":"D01800420","cif":"C2","acct":"T1","gl":"421100000","end":2}]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: trùng CIF + STK phải bị từ chối';
exception when unique_violation then null; end $$;
select pg_temp.check(true, 'trùng CIF + số tài khoản vẫn bị chặn');
delete from public.reporting_periods where id like '2026-11%';
reset role;

-- STAFF chỉ thấy khách hàng của mình
select pg_temp.login('00000000-0000-0000-0000-00000000000c');
select pg_temp.check((select count(*) from public.casa_records) = 2, 'STAFF chỉ đọc 2 dòng của MISCODE D01800420');
select pg_temp.check((select bool_and(miscode = 'D01800420') from public.casa_records), 'STAFF không thấy MISCODE khác');
select pg_temp.check((select count(*) from public.customer_movements) = 2, 'view tổng hợp cũng tuân RLS');
select pg_temp.check((select count(*) from public.employees) = 1, 'STAFF chỉ thấy chính mình trong danh mục');
select pg_temp.check((select count(*) from public.audit_logs) = 0, 'STAFF không đọc được nhật ký');
do $$ begin
  perform public.import_period('{"id":"2026-10","unit":"dong","file":"x","rows":[]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: STAFF không được nhập';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'STAFF bị chặn nhập dữ liệu');
do $$ begin
  update public.casa_records set casa_end = 0;    -- bị chặn bởi quyền bảng hoặc RLS
exception when insufficient_privilege then null; end $$;
delete from public.reporting_periods;              -- RLS: không có dòng nào được phép xoá
insert into public.account_deletion_requests (email, reason) values ('vu@demo.vn', 'nghỉ việc');
reset role;
select pg_temp.check((select sum(casa_end) from public.casa_records) = 3900000000, 'STAFF không sửa được số liệu');
select pg_temp.check((select count(*) from public.reporting_periods) = 1, 'STAFF không xoá được kỳ');
select pg_temp.check((select count(*) from public.account_deletion_requests) = 1, 'STAFF gửi được yêu cầu xoá tài khoản');

-- MANAGER xem toàn chi nhánh nhưng không ghi
select pg_temp.login('00000000-0000-0000-0000-00000000000b');
select pg_temp.check((select count(*) from public.casa_records) = 3, 'MANAGER xem toàn chi nhánh');
select pg_temp.check((select count(*) from public.employees) = 10, 'MANAGER xem đủ danh mục');
do $$ begin
  perform public.import_period('{"id":"2026-10","unit":"dong","file":"x","rows":[]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: MANAGER không được nhập';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'MANAGER bị chặn nhập dữ liệu');
reset role;

-- Tài khoản chưa được cấp vai trò không thấy gì
select pg_temp.login('00000000-0000-0000-0000-00000000000d');
select pg_temp.check((select count(*) from public.casa_records) = 0, 'tài khoản chưa cấp vai trò không đọc được dữ liệu');
select pg_temp.check((select count(*) from public.reporting_periods) = 0, 'tài khoản chưa cấp vai trò không thấy kỳ báo cáo');
reset role;

-- Khách chưa đăng nhập (anon) không đọc được gì
set role anon;
do $$ begin
  perform count(*) from public.casa_records;
  raise exception 'KIỂM TRA THẤT BẠI: anon không được đọc';
exception when insufficient_privilege then null; end $$;
reset role;
select pg_temp.check(true, 'người chưa đăng nhập bị chặn');

-- ADMIN ngừng hoạt động cán bộ (không xoá)
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
update public.employees set active = false where miscode = 'D14074796';
do $$ begin
  delete from public.employees where miscode = 'D19961009';
  if found then raise exception 'KIỂM TRA THẤT BẠI: không được xoá cứng cán bộ'; end if;
exception when insufficient_privilege then null;   -- không cấp quyền DELETE: đúng chủ ý
end $$;
reset role;
select pg_temp.check((select active = false from public.employees where miscode = 'D14074796'), 'ADMIN ngừng hoạt động được cán bộ');
select pg_temp.check((select count(*) from public.employees) = 10, 'không xoá cứng cán bộ có dữ liệu');
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
do $$ begin
  truncate public.casa_records;
  raise exception 'KIỂM TRA THẤT BẠI: TRUNCATE bỏ qua RLS, không được phép';
exception when insufficient_privilege then null; end $$;
reset role;
select pg_temp.check((select count(*) from public.casa_records) = 3, 'không ai TRUNCATE được bảng (TRUNCATE bỏ qua RLS)');
\echo 'TẤT CẢ KIỂM TRA RLS ĐỀU ĐẠT'

-- ===== Mở tài khoản mới (migration 007) =====
reset role;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e1', 'moi@demo.vn', '{"full_name":"  Cán Bộ Mới ","miscode":" d01800420 ","note":"PGD 1"}'),
  ('00000000-0000-0000-0000-0000000000e2', 'la@demo.vn', '{"full_name":123,"miscode":"x; drop table"}');
select pg_temp.check((select full_name = 'Cán Bộ Mới' and miscode = 'D01800420' and status = 'PENDING'
  from public.account_requests where user_id = '00000000-0000-0000-0000-0000000000e1'), 'đăng ký tạo yêu cầu chờ duyệt (đã làm sạch)');
select pg_temp.check((select miscode is null from public.account_requests where user_id = '00000000-0000-0000-0000-0000000000e2'), 'MISCODE lạ bị bỏ, đăng ký không lỗi');

select pg_temp.login('00000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) from public.casa_records) = 0, 'tài khoản mới chưa duyệt: không thấy số liệu');
select pg_temp.check((select count(*) from public.reporting_periods) = 0, 'tài khoản mới chưa duyệt: không thấy kỳ');
select pg_temp.check((select count(*) from public.account_requests) = 1, 'người đăng ký chỉ thấy yêu cầu của mình');
do $$ begin
  perform public.approve_account('00000000-0000-0000-0000-0000000000e1', 'ADMIN', null);
  raise exception 'KIỂM TRA THẤT BẠI: tự duyệt mình';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'người chưa có quyền không tự duyệt được');
update public.account_requests set status = 'APPROVED';
select pg_temp.check((select status from public.account_requests where user_id = auth.uid()) = 'PENDING', 'không tự sửa trạng thái yêu cầu');
do $$ begin
  insert into public.user_roles values (auth.uid(), 'ADMIN', null);
  raise exception 'KIỂM TRA THẤT BẠI: tự cấp quyền';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'không tự thêm user_roles');

reset role;
select pg_temp.login('00000000-0000-0000-0000-00000000000b');
do $$ begin
  perform public.approve_account('00000000-0000-0000-0000-0000000000e1', 'STAFF', 'D01800420');
  raise exception 'KIỂM TRA THẤT BẠI: MANAGER duyệt';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'MANAGER không duyệt được');

reset role;
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
select pg_temp.check((select count(*) from public.account_requests where status = 'PENDING') >= 2, 'ADMIN thấy các yêu cầu chờ duyệt');
do $$ begin
  perform public.approve_account('00000000-0000-0000-0000-0000000000e1', 'STAFF', null);
  raise exception 'KIỂM TRA THẤT BẠI: STAFF thiếu MISCODE';
exception when raise_exception then
  if sqlerrm like 'KIỂM TRA%' then raise; end if;
end $$;
select pg_temp.check(true, 'STAFF phải có MISCODE');
select public.approve_account('00000000-0000-0000-0000-0000000000e1', 'STAFF', 'd01800420');
select pg_temp.check((select role = 'STAFF' and miscode = 'D01800420' from public.user_roles where user_id = '00000000-0000-0000-0000-0000000000e1'), 'ADMIN duyệt: cấp STAFF + MISCODE');
select public.reject_account('00000000-0000-0000-0000-0000000000e2');
select pg_temp.check((select status from public.account_requests where user_id = '00000000-0000-0000-0000-0000000000e2') = 'REJECTED', 'ADMIN từ chối');

reset role;
select pg_temp.login('00000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) from public.casa_records) = (select count(*) from public.casa_records where miscode = 'D01800420'), 'sau khi duyệt: STAFF chỉ thấy khách hàng của mình');
reset role;
\echo 'TẤT CẢ KIỂM TRA MỞ TÀI KHOẢN ĐỀU ĐẠT'
