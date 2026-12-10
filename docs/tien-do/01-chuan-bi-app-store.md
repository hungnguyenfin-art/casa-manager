# 01 – Chuẩn bị App Store

**Thuộc:** `docs/ke-hoach-app-store.md` mục 2.7–2.9, 3, 4 · **Trạng thái:** xong phần trong repo

## Đã làm
- Kế hoạch đầy đủ `docs/ke-hoach-app-store.md`.
- `www/` chạy không cần mạng: React, htm, SheetJS, html2canvas, jsPDF, font Be Vietnam Pro lưu trong `www/vendor/`; `scripts/build_www.py` tạo `www/index.html` từ bản Claude và thêm safe-area cho iPhone/iPad.
- Xuất file: thứ tự Claude (downloads) → app iOS (Capacitor Filesystem + Share) → trình duyệt thường (tải trực tiếp).
- Capacitor 7 (`capacitor.config.json`, `package.json`), `codemagic.yaml` workflow `ios-appstore` đẩy TestFlight.
- Icon trung tính `resources/icon-1024.png` (1024×1024, không trong suốt).
- Website `site/`: Giới thiệu, Hỗ trợ, Quyền riêng tư, Điều khoản, Xoá tài khoản + GitHub Pages workflow.
- `supabase/schema.sql`: 6 bảng, bảng mã GL, RLS.

## Kiểm thử
- `node --check` script bản Claude: đạt.
- Playwright `www/index.html` với **mọi request mạng bị chặn**: mở được, font Be Vietnam Pro nạp được, nạp DEMO, tổng quan, xuất Excel tải file `CASA_ChiNhanh_2026-11_DEMO.xlsx`; không lỗi console.
- `npx cap add ios` (Capacitor 7) chạy trên Linux tạo đúng `ios/App/App.xcworkspace`, nhận 2 plugin filesystem, share.

## Chưa thử
- **Chưa build trên Codemagic/Xcode**, chưa chạy trên iPhone/iPad thật.
- Chưa thử bảng Chia sẻ khi xuất file trong app iOS.
- Chưa áp schema lên Supabase thật, chưa có bộ test RLS.

## Còn lại
Chờ quyết định mục 1 của kế hoạch; sau đó làm mục 2.1–2.6, 2.10–2.11.

## Nhật ký
- 10/12/2026: tạo repo, kế hoạch, đóng gói iOS, website, thư viện offline.
