-- CASA Manager – khoá hàm phân quyền với người chưa đăng nhập (theo cảnh báo Supabase Security Advisor 0028).
-- my_role()/my_miscode() vẫn cấp cho `authenticated` vì các chính sách RLS gọi tới;
-- hai hàm chỉ trả về vai trò/MISCODE của CHÍNH người gọi nên không lộ dữ liệu người khác.
revoke execute on function public.my_role()    from public, anon;
revoke execute on function public.my_miscode() from public, anon;
grant  execute on function public.my_role()    to authenticated;
grant  execute on function public.my_miscode() to authenticated;
