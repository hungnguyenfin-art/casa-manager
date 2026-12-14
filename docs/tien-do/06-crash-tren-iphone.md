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

## Cập nhật 14/12/2026 – Tăng tốc đọc file Excel & gửi lên Supabase
- **Nguyên nhân chậm khi tải file Excel:**
  1. `ImportFlowView.pick` đọc toàn bộ `Data(contentsOf: url)` đồng bộ trên luồng chính trước khi hiện vòng quay `isReading`.
  2. `ReportDate.find` gọi `Foundation.decomposedStringWithCanonicalMapping` trên hàng trăm nghìn ô có chữ `"y"` (như `"Công ty..."`, `"Không kỳ hạn"`) → **3,81 s** cho 100.000 dòng × 25 cột ở bản Release trên Mac (tốn thời gian hơn cả đọc toàn bộ file Excel).
  3. `DataDate.find` tạo mới `Calendar` + `TimeZone` trên mọi dòng cột 5 thay vì gộp ô giống nhau và dùng toán học lịch Gregorian.
  4. `SheetStreamReader` và `XMLSharedStrings` cấp phát nhiều mảng thuộc tính, chuyển `String`/`.trimmingCharacters` Objective-C trên hàng triệu ô và dùng `XMLParser` cho `sharedStrings.xml`.
  5. `Validator.validate` chuyển mọi ô số sang `String(format:)` khi kiểm tra `isBlank` và lặp lại chuẩn hoá tên cán bộ; `filteredStatus` lọc lại cả mảng khi vẽ giao diện.
  6. `SupabaseRepository.savePeriod` tạo hàng trăm nghìn `NSDictionary` cho `JSONSerialization`, gửi cả trường rỗng (`"type": ""`, `"acct": ""`...), timeout mặc định 60 s; `loadAll()` tải tuần tự từng trang 1.000 dòng.
- **Đã tối ưu:**
  - Mở file trực tiếp theo URL ở luồng nền (`SpreadsheetReader.read(url:)` qua `Archive(url:)`), hiện ngay tiến trình đọc/gửi và khoá nút quay lại khi đang gửi lên Supabase.
  - Stream `xl/sharedStrings.xml` (`SharedStringsStreamReader`) và quét byte theo khối trong `SheetStreamReader` không cấp phát mảng thuộc tính/chuyển chuỗi thừa cho ô số & `t="s"`.
  - Lọc byte UTF-8 nhanh trong `ReportDate.find`, gộp ô cột 5 & tính ngày Excel bằng số nguyên trong `DataDate.find`/`serial`, sửa `CellValue.isBlank` + cache chuẩn hoá cán bộ trong `Validator`, giới hạn `filteredStatus` dừng ở 200 dòng.
  - Ghi thẳng JSON UTF-8 gọn nhẹ trong `savePeriod` (timeout 120 s, dịch lỗi SQL `57014` timeout rõ ràng), tải song song theo nhóm 4 trang trong `loadAll()`.
- **Đo lại (Release `-O`, 100.000 dòng × 25 cột, 9,03 MB `.xlsx`):**
  - Đọc + tìm ngày + kiểm tra dữ liệu: **6,92 s → 1,70 s** (riêng `ReportDate.find`: 3,81 s → 0,027 s; `DataDate.find`: 0,38 s → 0,007 s). File 100.000 dòng × 8 cột với 80.000 `sharedStrings`: 1,04 s → **0,61 s**.
- **Kiểm thử sau khi sửa:** `swift test` **69/69 đạt**; `xcodebuild test` (`iPhone 18 Pro`, iOS 27.2) **77/77 đạt**.

### Ghi chú 14/12 (sau khi kéo commit 3117c6c)
- GitHub Actions "iOS native" lỗi ở bước `swift test` trên Linux: test `testSharedStringsStreamMatchesXMLParserAcrossChunks`
  lấy XMLParser làm chuẩn cho mục CDATA, nhưng XMLParser trên Linux bỏ qua CDATA (trên Mac thì trả nội dung).
  App không lỗi – đã đổi test sang so với kết quả đúng ghi sẵn. `swift test` (Linux) 69/69 đạt.
