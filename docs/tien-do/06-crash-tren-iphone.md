# 06 – Tìm nguyên nhân app iPhone bị đóng khi nhập dữ liệu (13/12/2026)

## Bằng chứng
- Nhật ký Supabase 19:02–19:11 (13/12): app bản build 2 khởi động lại 4 lần, mỗi lần chỉ đăng nhập + tải dữ liệu,
  **không lần nào gọi `import_period`**. Supabase chưa có kỳ nào, chưa có nhật ký thao tác.
  → App bị đóng **trên máy** ở bước đọc file / ghép cột / kiểm tra, trước khi gửi lên máy chủ.
- Chưa có báo cáo crash từ iPhone (cần file `.ips` hoặc TestFlight → Crashes để biết chắc).

## Nguyên nhân có khả năng cao nhất: hết bộ nhớ khi đọc file Excel lớn
Đo trên file thử 150.000 dòng × 30 cột (17 MB, trang tính giải nén 318 MB XML – cỡ file xuất toàn chi nhánh):

| | Bộ nhớ đỉnh | Thời gian đọc (release, máy chủ 2 lõi) |
|---|---|---|
| Trước (giải nén cả trang rồi XMLParser) | **1.331 MB** | – |
| Đọc theo đoạn khi giải nén (`SheetStreamReader`) | 541 MB | 15 s |
| + dùng chung chữ lặp lại | **289 MB** | 16 s |

iOS đóng app khi vượt giới hạn bộ nhớ (thường 1,4–3 GB tuỳ đời máy; còn ít hơn khi máy đang chạy app khác),
nên mức 1,3 GB đủ để bị đóng trên nhiều iPhone. Mức 289 MB an toàn.

## Đã sửa
- `SheetStreamReader`: đọc XML trang tính theo đoạn 64 KB trong lúc giải nén (không giữ cả trang trong bộ nhớ);
  chữ lặp lại (> 15 byte) dùng chung một bản. Kết quả **giống hệt** bộ đọc cũ: test so sánh trên XML khó (cắt đoạn 1 byte,
  thực thể, namespace, chú thích, rich text, ô tự đóng), các file mẫu, và file 30.000 dòng có ô lạc ở cột XFD.
- CSV: duyệt theo Unicode scalar thay vì tạo mảng Character cho cả file (từng tốn ~16 lần dung lượng file).
- Gửi Supabase: chặn số NaN/vô cực trước `JSONSerialization` (lỗi đó là NSException → app bị đóng, `try` không bắt được).
- **Ghi dấu bước đang làm** (`CrashTrail`): đọc file / ghép cột / kiểm tra / xem trước / gửi lên máy chủ / tính báo cáo,
  kèm tên file, dung lượng, số dòng và bộ nhớ còn trống. Nếu app bị đóng giữa chừng, lần mở sau hiện thông báo
  "App đã bị đóng đột ngột khi: …" để chụp gửi hỗ trợ. Lỗi Objective-C chưa bắt cũng được ghi lý do. Không ghi số liệu khách hàng.

## Đã đo thêm
- Supabase thật: chèn 100.000 dòng (13,5 MB) mất 4,4 s (giới hạn 8 s/lệnh cho người dùng đăng nhập) – thử trong giao dịch rồi huỷ.
  File lớn hơn nữa có thể bị báo lỗi quá thời gian (báo lỗi, không đóng app) → nếu gặp thì chia gói gửi.

## Chưa làm / cần
- Chưa chạy trên iPhone thật: cần build mới (TestFlight). Nếu vẫn bị đóng, màn "App đã bị đóng đột ngột" sẽ cho biết bước nào.
- Nếu có: file `.ips` trong Cài đặt → Quyền riêng tư & Bảo mật → Phân tích & Cải tiến → Dữ liệu phân tích → `CasaManager-…`.
