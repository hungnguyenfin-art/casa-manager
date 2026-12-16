-- Bộ test phân quyền (RLS) cho CASA Manager. Chạy sau schema.sql + migrations.
-- Mọi kiểm tra sai sẽ dừng với lỗi "KIỂM TRA THẤT BẠI".
\set ON_ERROR_STOP on
set client_min_messages = warning;

insert into auth.users values
  ('00000000-0000-0000-0000-00000000000a', 'admin@demo.vn'),
  ('00000000-0000-0000-0000-00000000000b', 'manager@demo.vn'),
  ('00000000-0000-0000-0000-00000000000c', 'vu@demo.vn'),
  ('00000000-0000-0000-0000-00000000000d', 'chua-cap-quyen@demo.vn');
-- Chi nhánh mặc định CN01 (migration 008) chứa dữ liệu cũ; mọi tài khoản thử ở CN01.
insert into public.user_roles (user_id, role, miscode, branch_id) values
  ('00000000-0000-0000-0000-00000000000a', 'ADMIN', null, (select id from public.branches where code = 'CN01')),
  ('00000000-0000-0000-0000-00000000000b', 'MANAGER', null, (select id from public.branches where code = 'CN01')),
  ('00000000-0000-0000-0000-00000000000c', 'STAFF', 'D01800420', (select id from public.branches where code = 'CN01'));
-- Quản trị tổng: tài khoản ADMIN ở trên.
insert into public.platform_admins values ('00000000-0000-0000-0000-00000000000a');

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
  perform public.approve_account('00000000-0000-0000-0000-0000000000e1', 'STAFF', null, (select id from public.branches where code = 'CN01'));
  raise exception 'KIỂM TRA THẤT BẠI: STAFF thiếu MISCODE';
exception when raise_exception then
  if sqlerrm like 'KIỂM TRA%' then raise; end if;
end $$;
select pg_temp.check(true, 'STAFF phải có MISCODE');
select public.approve_account('00000000-0000-0000-0000-0000000000e1', 'STAFF', 'd01800420', (select id from public.branches where code = 'CN01'));
select pg_temp.check((select role = 'STAFF' and miscode = 'D01800420' from public.user_roles where user_id = '00000000-0000-0000-0000-0000000000e1'), 'ADMIN duyệt: cấp STAFF + MISCODE');
select public.reject_account('00000000-0000-0000-0000-0000000000e2');
select pg_temp.check((select status from public.account_requests where user_id = '00000000-0000-0000-0000-0000000000e2') = 'REJECTED', 'ADMIN từ chối');

reset role;
select pg_temp.login('00000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) from public.casa_records) = (select count(*) from public.casa_records where miscode = 'D01800420'), 'sau khi duyệt: STAFF chỉ thấy khách hàng của mình');
reset role;
\echo 'TẤT CẢ KIỂM TRA MỞ TÀI KHOẢN ĐỀU ĐẠT'

-- ===== Nhiều chi nhánh (migration 008) =====
reset role;
select pg_temp.check((select count(*) from public.reporting_periods where branch_id = (select id from public.branches where code = 'CN01'))
  = (select count(*) from public.reporting_periods), 'dữ liệu cũ thuộc chi nhánh mặc định CN01');

-- Chỉ quản trị tổng tạo chi nhánh
select pg_temp.login('00000000-0000-0000-0000-00000000000b');
do $$ begin
  insert into public.branches (code, name) values ('CN99', 'Lén tạo');
  raise exception 'KIỂM TRA THẤT BẠI: MANAGER tạo chi nhánh';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'chỉ quản trị tổng tạo được chi nhánh');
reset role;
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
insert into public.branches (code, name) values ('CN02', 'Chi nhánh Hai'), ('CN03', 'Chi nhánh Ba (đã ẩn)');
update public.branches set active = false where code = 'CN03';
select pg_temp.check((select count(*) from public.branches) = 3, 'quản trị tổng thấy mọi chi nhánh, kể cả đã ẩn');
reset role;

-- Màn đăng ký (chưa đăng nhập): chỉ thấy chi nhánh đang hoạt động
set role anon;
select pg_temp.check((select count(*) from public.branches) = 2, 'chưa đăng nhập: thấy 2 chi nhánh đang hoạt động');
select pg_temp.check(not exists (select 1 from public.branches where code = 'CN03'), 'không thấy chi nhánh đã ẩn');
reset role;

-- Đăng ký vào CN02; chi nhánh lạ / đã ẩn bị bỏ
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000f1', 'admin2@demo.vn',
   jsonb_build_object('full_name', 'Quản trị CN02', 'branch_id', (select id from public.branches where code = 'CN02'))),
  ('00000000-0000-0000-0000-0000000000f2', 'la2@demo.vn', '{"full_name":"Lạ","branch_id":"không-phải-uuid"}'),
  ('00000000-0000-0000-0000-0000000000f3', 'an@demo.vn',
   jsonb_build_object('full_name', 'Chọn CN ẩn', 'branch_id', (select id from public.branches where code = 'CN03')));
select pg_temp.check((select branch_id = (select id from public.branches where code = 'CN02') from public.account_requests
  where user_id = '00000000-0000-0000-0000-0000000000f1'), 'yêu cầu lưu chi nhánh đã chọn');
select pg_temp.check((select bool_and(branch_id is null) from public.account_requests
  where user_id in ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f3')), 'chi nhánh lạ / đã ẩn bị bỏ, đăng ký không lỗi');

-- ADMIN chi nhánh (không phải quản trị tổng) không duyệt được
insert into public.user_roles (user_id, role, miscode, branch_id) values
  ('00000000-0000-0000-0000-0000000000f2', 'ADMIN', null, (select id from public.branches where code = 'CN02'));
select pg_temp.login('00000000-0000-0000-0000-0000000000f2');
do $$ begin
  perform public.approve_account('00000000-0000-0000-0000-0000000000f1', 'ADMIN', null, null);
  raise exception 'KIỂM TRA THẤT BẠI: ADMIN chi nhánh duyệt tài khoản';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'chỉ quản trị tổng duyệt tài khoản');
reset role;
delete from public.user_roles where user_id = '00000000-0000-0000-0000-0000000000f2';

-- Quản trị tổng duyệt ADMIN cho CN02 (theo chi nhánh trong yêu cầu)
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
select public.approve_account('00000000-0000-0000-0000-0000000000f1', 'ADMIN', null, null);
select pg_temp.check((select branch_id = (select id from public.branches where code = 'CN02') from public.user_roles
  where user_id = '00000000-0000-0000-0000-0000000000f1'), 'duyệt: gắn đúng chi nhánh của yêu cầu');
reset role;

-- ADMIN CN02: nhập cùng ngày với CN01 không đè; không thấy / không ghi được CN01
select pg_temp.login('00000000-0000-0000-0000-0000000000f1');
select pg_temp.check((select count(*) from public.reporting_periods) = 0, 'CN02 chưa thấy kỳ nào của CN01');
select pg_temp.check((select count(*) from public.casa_records) = 0, 'CN02 không thấy dòng CASA của CN01');
select pg_temp.check((select count(*) from public.employees) = 0, 'CN02 không thấy danh mục cán bộ CN01');
insert into public.employees (miscode, full_name) values ('D55555555', 'Cán bộ CN02');
select public.import_period('{"id":"2026-12","unit":"dong","file":"cn02.xlsx","rows":[{"mis":"D55555555","cif":"X1","gl":"421100000","end":77}]}'::jsonb);
select pg_temp.check((select count(*) from public.reporting_periods) = 1 and (select sum(casa_end) from public.casa_records) = 77,
  'CN02 nhập kỳ 2026-12 của mình');
do $$ begin
  perform public.import_period(jsonb_build_object('id', '2026-12', 'unit', 'dong', 'file', 'x', 'rows', '[]'::jsonb,
                                                  'branch_id', (select id from public.branches where code = 'CN01')));
  raise exception 'KIỂM TRA THẤT BẠI: ADMIN CN02 nhập vào CN01';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'ADMIN chi nhánh không nhập được vào chi nhánh khác');
do $$ begin
  insert into public.employees (miscode, full_name, branch_id) values ('D66666666', 'X', (select id from public.branches where code = 'CN01'));
  raise exception 'KIỂM TRA THẤT BẠI: ADMIN CN02 thêm cán bộ vào CN01';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'không thêm cán bộ vào chi nhánh khác');
delete from public.reporting_periods;
do $$ begin
  insert into public.audit_logs (user_id, action, branch_id) values (auth.uid(), 'x', (select id from public.branches where code = 'CN01'));
  raise exception 'KIỂM TRA THẤT BẠI: ghi nhật ký vào chi nhánh khác';
exception when insufficient_privilege then null; end $$;
select pg_temp.check(true, 'không ghi nhật ký vào chi nhánh khác');
insert into public.audit_logs (user_id, action) values (auth.uid(), 'Nhập kỳ');
select pg_temp.check((select count(*) from public.audit_logs) = 1, 'nhật ký mặc định đúng chi nhánh, chỉ thấy của CN02');
reset role;
select pg_temp.check((select count(*) from public.reporting_periods where branch_id = (select id from public.branches where code = 'CN02')) = 0,
  'ADMIN CN02 xoá được kỳ của chính mình');
select pg_temp.check((select count(*) from public.reporting_periods where branch_id = (select id from public.branches where code = 'CN01')) >= 1,
  'xoá ở CN02 không đụng CN01');

-- MANAGER CN01 không thấy CN02
select public.import_period(jsonb_build_object('id', '2026-12', 'unit', 'dong', 'file', 'cn02', 'branch_id',
  (select id from public.branches where code = 'CN02'),
  'rows', '[{"mis":"D55555555","cif":"X1","gl":"421100000","end":5}]'::jsonb));
select pg_temp.login('00000000-0000-0000-0000-00000000000b');
select pg_temp.check(not exists (select 1 from public.casa_records where miscode = 'D55555555'), 'MANAGER CN01 không thấy dữ liệu CN02');
select pg_temp.check(not exists (select 1 from public.employees where miscode = 'D55555555'), 'MANAGER CN01 không thấy cán bộ CN02');
reset role;

-- Quản trị tổng: xem mọi chi nhánh, nhập cho chi nhánh khác bằng branch_id
select pg_temp.login('00000000-0000-0000-0000-00000000000a');
select pg_temp.check((select count(distinct branch_id) from public.reporting_periods) = 2, 'quản trị tổng thấy kỳ của cả 2 chi nhánh');
select public.import_period(jsonb_build_object('id', '2026-12-15', 'unit', 'dong', 'file', 'qt', 'branch_id',
  (select id from public.branches where code = 'CN02'), 'rows', '[{"mis":"D55555555","cif":"X2","gl":"421100000","end":9}]'::jsonb));
select pg_temp.check(exists (select 1 from public.reporting_periods p join public.branches b on b.id = p.branch_id
  where b.code = 'CN02' and p.id = '2026-12-15'), 'quản trị tổng nhập cho CN02');
-- STAFF ở CN02 phải có MISCODE trong danh mục CN02 (không dùng được MISCODE của CN01)
do $$ begin
  perform public.approve_account('00000000-0000-0000-0000-0000000000f3', 'STAFF', 'D01800420',
                                  (select id from public.branches where code = 'CN02'));
  raise exception 'KIỂM TRA THẤT BẠI: gắn MISCODE CN01 cho STAFF CN02';
exception when raise_exception then
  if sqlerrm like 'KIỂM TRA%' then raise; end if;
end $$;
select pg_temp.check(true, 'STAFF chỉ gắn MISCODE thuộc danh mục chi nhánh của mình');
reset role;
-- 009: cùng MISCODE ở 2 chi nhánh (cán bộ chuyển chi nhánh) – mỗi chi nhánh giữ bản ghi riêng
select pg_temp.login('00000000-0000-0000-0000-0000000000f1');
do $$ begin
  perform public.import_period('{"id":"2026-12-20","unit":"dong","file":"x","rows":[{"mis":"D01800420","cif":"Z","gl":"421100000","end":1}]}'::jsonb);
  raise exception 'KIỂM TRA THẤT BẠI: CN02 nhập dòng của MISCODE chưa có trong danh mục CN02';
exception when foreign_key_violation then null; end $$;
select pg_temp.check(true, 'dòng CASA phải gắn MISCODE trong danh mục đúng chi nhánh');
insert into public.employees (miscode, full_name) values ('D01800420', 'Chuyển sang CN02')
  on conflict (branch_id, miscode) do update set full_name = excluded.full_name, active = true;
select pg_temp.check((select count(*) from public.employees where miscode = 'D01800420') = 1,
  'ADMIN CN02 thêm được cán bộ đã có ở CN01');
reset role;
select pg_temp.check((select count(*) from public.employees where miscode = 'D01800420') = 2
  and (select full_name <> 'Chuyển sang CN02' from public.employees e join public.branches b on b.id = e.branch_id
       where b.code = 'CN01' and miscode = 'D01800420'), 'bản ghi CN01 giữ nguyên họ tên');
\echo 'TẤT CẢ KIỂM TRA CHI NHÁNH ĐỀU ĐẠT'
