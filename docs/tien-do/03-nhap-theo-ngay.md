# 03 – Quản lý dữ liệu theo ngày nhập báo cáo

**Yêu cầu (11/12/2026):** nhiều lần nhập trong tháng, giữ cả; áp dụng cả web và iOS.
**Cập nhật (11/12/2026, 21:00):** ngày báo cáo được **xác nhận bằng câu "Đến ngày …"** ở bất kỳ ô nào của mọi trang tính (trang đang chọn quét trước). Không có câu này mới dùng ngày ở cột 5, kèm cảnh báo; không có cả hai thì chặn nhập. Golden 16 trường hợp khớp giữa web và iOS (cùng ô, ô kế bên, trang khác, "30 tháng 11 năm 2026", "Ngày 30 tháng 11…", nhiều câu khác ngày, ngày sai, giờ ISO). File mẫu DEMO (web và iOS) có dòng "Đến ngày 30/11/2026" phía trên tiêu đề. iOS: 44/44 test đạt.

**Trước đó (11/12/2026, 20:30):** ngày của bản số liệu lấy từ **cột 5 (cột E) của file Excel**, thay cho ngày tải lên.

## Quy tắc
- Mỗi file tạo **một bản** mã `YYYY-MM-DD` = **ngày dữ liệu ở cột 5 (cột E)**. Ngày lặp lại trên mọi dòng của cột 5. Nhận số ngày Excel (ô định dạng ngày), `dd/mm/yyyy`, `dd/mm/yy` (cả `-` `.`), `yyyy-mm-dd`, `yyyymmdd`, `dd-MON-yy(yy)` (vd `30-NOV-26`, `30NOV2026`), bỏ phần giờ. Quét cả cột, lấy ngày xuất hiện nhiều nhất (bằng nhau lấy ngày sau); có nhiều ngày thì cảnh báo; ngày sau hôm nay thì cảnh báo; **không có ngày thì chặn nhập**.
- Cùng ngày dữ liệu nhập lại: thay bản của ngày đó (hỏi xác nhận). Các ngày khác trong tháng giữ nguyên.
- Báo cáo, xuất file chọn theo **tháng**, dùng **bản mới nhất** trong tháng. Biến động so với **file tải lên ngay trước đó** (cập nhật 11/12/2026 21:10; trước đây so với bản mới nhất của tháng trước).
- Dữ liệu cũ mã `YYYY-MM` (kể cả DEMO) đọc như bản "cả tháng", xếp trước các bản theo ngày của cùng tháng.
- File dữ liệu 30/11 tải lên ngày 11/12 vẫn thuộc **tháng 11** (đã thử).

## Đã làm
- Web (`claude-artifact/index.html`, artifact trên Claude, `www/`): `mkey`, `months`, `snapOf`, `prevSnap`, `dlabel`, `todayID`; Quản lý dữ liệu hiện ngày báo cáo cố định, hộp xác nhận nói rõ bản nào được giữ/thay; lịch sử nhóm theo tháng, gắn nhãn "Dùng cho báo cáo"; xoá bản mới nhất thì quay về bản trước; ô chọn kỳ theo tháng; Excel/PDF ghi "số liệu ngày …".
- iOS: `PeriodID.month/dayLabel/dataLabel/months/latest`, `Clock.todayID`; `CasaStore.importPeriod` không nhận mã kỳ nữa (lấy ngày tải lên), `report(periodID:)` nhận tháng; màn Dữ liệu nhóm theo tháng; chọn kỳ/xuất theo tháng.
- Supabase: `005_daily_snapshots.sql` (cho phép mã `YYYY-MM-DD`, `import_period` chỉ thay bản cùng ngày) – đã áp lên project thật.

## Kiểm thử
- Web (Playwright, giả lập ngày máy): 28/11 → 02/12 → 11/12 → nhập lại 11/12 → xoá 11/12: 1.500 → 2.000 (+500 so với CK 11/2026) → 2.500 (+1.000) → 3.500 → 2.000; hộp xác nhận, lịch sử, ô chọn kỳ, tiêu đề báo cáo đúng; không lỗi console. Cùng kịch bản trên `www/` khi chặn mạng: đạt.
- iOS `swift test`: 39/39 (thêm `testDailySnapshotSelectionMatchesWeb` đối chiếu golden từ JS web, `testDailySnapshotsMonthlyReportUsesLatest` cùng kịch bản và cùng số liệu như web).
- Supabase: 26/26 kiểm tra RLS (thêm: giữ 2 bản/tháng, cùng ngày thì thay, mã sai định dạng bị từ chối); trên project thật ràng buộc mới đã có hiệu lực.

## Kiểm thử ngày ở cột 5
- Web (Playwright, giả lập tải lên ngày 11/12): ô ngày Excel 30/11/2026 → bản 30/11 thuộc tháng 11; chữ `05/12/2026` → 05/12; số `20261210` → 10/12 (báo cáo tháng 12 dùng 10/12, +1.000 so với CK 11/2026); cột có 2 ngày → cảnh báo, dùng ngày nhiều nhất; không có ngày → báo lỗi, khoá nút. Bản `www/` cho kết quả giống hệt.
- iOS: `DataDate` đối chiếu 20 ô + 5 bảng với `parseDateCell`/`findDataDate` của web; đọc file Excel thật có ô ngày ở cột E; `importPeriod(dataDate:)` từ chối khi thiếu ngày; `swift test` 43/43.

- Sửa lỗi: chữ `T` trong tên tháng (OCT) từng bị hiểu là dấu tách giờ ISO → nay chỉ cắt ở `T` nằm giữa hai chữ số. Đã thử file có `30-OCT-26` và `30/11/26` ở mọi dòng cột 5: vào đúng tháng 10 và 11, biến động +200. Golden 35 ô ngày khớp giữa web và iOS.

## Chưa thử
- Phần SwiftUI chưa build Xcode (như mục 02).

## Báo cáo chuyên viên: so sánh 3 kỳ (11/12/2026, 21:00)
- Nhãn "CASA kỳ trước" → **"CASA ngày 30/11/2026"** (ngày của bản dùng làm mốc). Chênh lệch ghi "CK − ngày 30/11/2026".
- Thêm cột **kỳ thứ 3**: file tải lên ngay trước kỳ trước (vd đang xem 11/12, kỳ trước 05/12 thì kỳ thứ 3 là 30/11). Không có file đó thì không hiện cột; khách hàng không có ở kỳ đó hiện "—" (không tự tạo số).
- Cột CASA CK ghi kèm ngày của bản hiện tại. iOS: thẻ KPI thêm kỳ thứ 3, mỗi dòng khách hàng có dòng phụ "31/10/2026: … · 30/11/2026: …".
- Kiểm thử: web Playwright 3 file (31/10, 30/11, 11/12) ra đúng 3 cột; iOS 45/45 test đạt.

## Kỳ trước = file tải lên ngay trước đó (11/12/2026, 21:10)
- "CASA kỳ trước" lấy từ file có ngày báo cáo liền trước bản đang xem, kể cả cùng tháng (vd 11/12 so với 05/12). Áp dụng cho mọi màn hình và file xuất. Web Playwright (30/11, 05/12, 11/12) và iOS 45/45 test đạt.
