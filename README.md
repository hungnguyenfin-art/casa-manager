# CASA Manager (TPBANK CASA MANAGER)

Ứng dụng quản lý, phân tích và báo cáo CASA cho chi nhánh ngân hàng: nhập báo cáo Excel/CSV theo tháng, lọc tài khoản thanh toán (GL 421100000), tổng quan, báo cáo theo cán bộ, top khách hàng biến động và có số dư lớn nhất, xuất Excel/PDF/poster.

- **Bản chạy trên Claude:** https://claude.ai/artifact/MH8sVxDSAmmd3UequScUnT (nguồn: `claude-artifact/index.html`)
- **Kế hoạch lên App Store:** [`docs/ke-hoach-app-store.md`](docs/ke-hoach-app-store.md)
- **Tiến độ:** [`docs/tien-do/README.md`](docs/tien-do/README.md)
- **App iOS native (SwiftUI):** [`ios-native/README.md`](ios-native/README.md)

## Cấu trúc

| Thư mục | Nội dung |
|---|---|
| `claude-artifact/` | Bản gốc (một file HTML, React + htm), dùng thư viện từ CDN |
| `www/` | Bản cho app iOS, tạo bằng `python3 scripts/build_www.py`; thư viện và font lưu trong `www/vendor/` để chạy không cần mạng |
| `scripts/build_www.py` | Chuyển bản Claude thành bản `www/` |
| `resources/icon-1024.png` | Icon app (trung tính, không logo ngân hàng) |
| `capacitor.config.json`, `package.json` | Capacitor 7 bọc `www/` thành app iOS |
| `codemagic.yaml` | Build iOS trên Mac đám mây của Codemagic: `ios-native-test`, `ios-native`, `ios-appstore` |
| `supabase/schema.sql` | Bảng, hàm phân quyền, Row Level Security |
| `site/` | Trang Quyền riêng tư, Hỗ trợ, Điều khoản, Xoá tài khoản (GitHub Pages) |
| `ios-native/` | App iOS native SwiftUI (iOS 18+), gói logic CasaCore, project Xcode |
| `supabase/migrations/`, `supabase/tests/` | Migration cho app iOS, bộ test phân quyền RLS |
| `scripts/golden/` | Sinh số liệu chuẩn từ bản web cho unit test iOS |

## Chạy thử trên máy

Mở `www/index.html` bằng trình duyệt, vào **Quản lý dữ liệu → Nạp dữ liệu DEMO**.

## Build iOS (không cần Mac)

Xem mục 3 của kế hoạch. Tóm tắt: tạo Bundle ID + app trong App Store Connect → thêm App Store Connect API Key vào Codemagic tên `CASA ASC Key` → chạy workflow `ios-appstore`.

## Bảo mật

Không đưa dữ liệu khách hàng thật, mật khẩu hay khoá `service_role` của Supabase vào repo. Chỉ dùng dữ liệu DEMO để thử và để Apple duyệt.
