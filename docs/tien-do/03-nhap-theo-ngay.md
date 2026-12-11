# 03 – Quản lý dữ liệu theo ngày nhập báo cáo

**Yêu cầu (11/12/2026):** nhiều lần nhập trong tháng, giữ cả; ngày báo cáo luôn là ngày tải lên; áp dụng cả web và iOS.

## Quy tắc
- Mỗi lần tải file lên tạo **một bản** mã `YYYY-MM-DD` = ngày tải lên (giờ máy). Không chọn/sửa ngày.
- Cùng ngày tải lại: thay bản của ngày đó (hỏi xác nhận). Các ngày khác trong tháng giữ nguyên.
- Báo cáo, xuất file chọn theo **tháng**, dùng **bản mới nhất** trong tháng. Biến động so với bản mới nhất của tháng trước gần nhất.
- Dữ liệu cũ mã `YYYY-MM` (kể cả DEMO) đọc như bản "cả tháng", xếp trước các bản theo ngày của cùng tháng.
- Lưu ý: file của tháng trước tải lên vào ngày 1 tháng sau sẽ thuộc tháng sau (vì lấy theo ngày tải lên).

## Đã làm
- Web (`claude-artifact/index.html`, artifact trên Claude, `www/`): `mkey`, `months`, `snapOf`, `prevSnap`, `dlabel`, `todayID`; Quản lý dữ liệu hiện ngày báo cáo cố định, hộp xác nhận nói rõ bản nào được giữ/thay; lịch sử nhóm theo tháng, gắn nhãn "Dùng cho báo cáo"; xoá bản mới nhất thì quay về bản trước; ô chọn kỳ theo tháng; Excel/PDF ghi "số liệu ngày …".
- iOS: `PeriodID.month/dayLabel/dataLabel/months/latest`, `Clock.todayID`; `CasaStore.importPeriod` không nhận mã kỳ nữa (lấy ngày tải lên), `report(periodID:)` nhận tháng; màn Dữ liệu nhóm theo tháng; chọn kỳ/xuất theo tháng.
- Supabase: `005_daily_snapshots.sql` (cho phép mã `YYYY-MM-DD`, `import_period` chỉ thay bản cùng ngày) – đã áp lên project thật.

## Kiểm thử
- Web (Playwright, giả lập ngày máy): 28/11 → 02/12 → 11/12 → nhập lại 11/12 → xoá 11/12: 1.500 → 2.000 (+500 so với CK 11/2026) → 2.500 (+1.000) → 3.500 → 2.000; hộp xác nhận, lịch sử, ô chọn kỳ, tiêu đề báo cáo đúng; không lỗi console. Cùng kịch bản trên `www/` khi chặn mạng: đạt.
- iOS `swift test`: 39/39 (thêm `testDailySnapshotSelectionMatchesWeb` đối chiếu golden từ JS web, `testDailySnapshotsMonthlyReportUsesLatest` cùng kịch bản và cùng số liệu như web).
- Supabase: 26/26 kiểm tra RLS (thêm: giữ 2 bản/tháng, cùng ngày thì thay, mã sai định dạng bị từ chối); trên project thật ràng buộc mới đã có hiệu lực.

## Chưa thử
- Phần SwiftUI chưa build Xcode (như mục 02).
