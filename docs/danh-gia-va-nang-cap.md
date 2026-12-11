# Đánh giá toàn diện & Đề xuất nâng cấp dự án CASA Manager

**Ngày kiểm tra:** 11/12/2026  
**Phạm vi đọc & kiểm thử:** Toàn bộ mã nguồn (`claude-artifact/index.html`, `www/`, `ios-native/`, `supabase/`, `site/`, `scripts/`, `docs/`, `.github/workflows/`, `codemagic.yaml`).

---

## 1. Tóm tắt kết quả Build & Tự kiểm thử (Self-Test)

| Hạng mục | Lệnh / Công cụ đã chạy | Kết quả | Ghi chú quan trọng |
|---|---|---|---|
| **Build bản Web offline (`www/`)** | `python3 scripts/build_www.py` + `node --check` | **Đạt** | File `www/index.html` khớp 100% nguồn `claude-artifact/index.html`, không có lỗi cú pháp JS. |
| **Đồng bộ Golden Web ↔ iOS** | `scripts/golden/extract_web.py` + `gen.js` | **Đạt** | `golden.json` khớp hoàn toàn với fixture đã commit. |
| **Test lõi Swift (`CasaCore`)** | `cd ios-native/Packages/CasaCore && swift test` | **45/45 đạt** | Bao gồm parse số/ngày, validate, compute, Excel 4 sheet, Mock Supabase, 3 kỳ so sánh. |
| **Build app iOS (`CasaManager`)** | `xcodebuild build -project CasaManager.xcodeproj -scheme CasaManager -destination id=... CODE_SIGNING_ALLOWED=NO` | **BUILD SUCCEEDED** | Biên dịch được trên iOS Simulator (Xcode 27.2), khởi chạy được trên Simulator iPhone 18 Pro. |
| **Test target `CasaManagerTests`** | `xcodebuild test -project CasaManager.xcodeproj -scheme CasaManager ...` | **THẤT BẠI (lỗi biên dịch)** | Lỗi tại `ios-native/CasaManagerTests/AppLayerTests.swift:44` do `AuthSession` chưa có `public init`. **Cả workflow Codemagic `ios-native-test` và GitHub Actions `ios-native.yml` đều sẽ fail ở bước này.** |
| **Self-test giao diện Web (`www/`)** | `dev-browser --headless` trên `http://127.0.0.1:8765/` | **Chạy đủ các luồng, phát hiện nhiều lỗi UI mobile** | Không có request CDN ra ngoài; font `Be Vietnam Pro` tải cục bộ OK; nạp DEMO, nhập CSV/XLSX (`date_col5.xlsx`, `validate.xlsx`, 3 kỳ CSV), tìm kiếm, lọc, đổi vai trò, xuất Excel/PDF/Poster đều chạy không crash JS; nhưng **mobile 390px bị lỗi đè chữ nặng và cắt khung export**. |
| **Self-test giao diện iOS Simulator** | `xcrun simctl install/launch` + chụp màn hình `LoginView` | **Phát hiện lỗi hiển thị nghiêm trọng** | Ô nhập `Email` và `Mật khẩu` bị **trùng màu nền trắng với thẻ chứa**, không thấy viền ô nhập liệu. |
| **Trang web tĩnh (`site/`)** | `dev-browser --headless` trên `http://127.0.0.1:8766/` | **Đạt về hiển thị, lệch nội dung** | 5 trang tải sạch, link mail hoạt động; nhưng nội dung `ho-tro.html` và `index.html` đã lỗi thời so với quy tắc "theo ngày báo cáo / file liền trước". |

---

## 2. Các lỗi nghiêm trọng cần sửa ngay (P0 — Blocker / Hỏng hiển thị / Sai dữ liệu)

### 2.1. Lỗi biên dịch `CasaManagerTests` làm gãy toàn bộ CI iOS
- **Vị trí:**
  - `ios-native/Packages/CasaCore/Sources/CasaCore/Supabase.swift:28-36` (`AuthSession`)
  - `ios-native/CasaManagerTests/AppLayerTests.swift:44-45`
- **Nguyên nhân:** `AuthSession` không khai báo `public init(...)`, nên Swift tự sinh `internal init`. Ở `CasaCoreTests` dùng `@testable import CasaCore` nên test vẫn qua được `swift test`; nhưng `AppLayerTests` chỉ `import CasaCore` nên báo lỗi `extra arguments at positions #1..#5` / `missing argument for parameter 'from'`.
- **Hậu quả:** Job `app-simulator` trong `.github/workflows/ios-native.yml` và workflow `ios-native-test` trên `codemagic.yaml` đều không chạy được `xcodebuild test`.
- **Đề xuất sửa:** Thêm `public init(accessToken:refreshToken:expiresAt:userID:email:)` cho `AuthSession`.

### 2.2. Ô nhập Email & Mật khẩu trên màn hình đăng nhập iOS "tàng hình"
- **Vị trí:** `ios-native/CasaManager/Features/Auth/LoginView.swift:56-73` và `.card()` tại dòng 90.
- **Hiện trạng (đã kiểm chứng trên Simulator):** Cả `TextField`/`SecureField` và thẻ `.card()` bọc ngoài đều dùng nền `Theme.card` (`#FFFFFF` ở Light Mode) mà **không có viền (stroke) hay độ tương phản nền**. Người dùng chỉ thấy chữ placeholder lơ lửng trên nền trắng, không biết ranh giới ô nhập.
- **Đề xuất sửa:** Đổi nền ô nhập sang `Theme.background` hoặc `Color(.secondarySystemBackground)` kèm `.overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))`, hoặc thêm icon dẫn (`envelope`, `lock`) và nút hiện/ẩn mật khẩu.

### 2.3. Lỗi đè chữ nghiêm trọng trên bản Web Mobile (≤ 600px)
- **Vị trí:** `claude-artifact/index.html:88` (`.stack td`, `.stack td::before`) và dòng 426 (`MoverTable`).
- **Hiện trạng (đã kiểm chứng ở viewport 390×844):** CSS cố định `.stack td::before { width: 8em; margin-inline-start: -8.5em; }` và `padding-inline-start: 8.5em`. Khi áp dụng nhãn mới dài như `"CASA ngày 05/12/2026"` hoặc `"CASA CK ⇅ ngày 11/12/2026"`, nhãn cột bên trái tràn sang phải và **đè trực tiếp lên số tiền**, khiến các số liệu không thể đọc được trên điện thoại.
- **Đề xuất sửa:**
  - Chuyển layout `.stack td` trên mobile sang `display: flex; justify-content: space-between; align-items: baseline; gap: 12px` (hoặc Grid `grid-template-columns: minmax(110px, 46%) 1fr`) với `padding-inline-start: 0`, để nhãn dài tự xuống dòng gọn bên trái và số liệu căn phải không bao giờ đè nhau.
  - Ở `MoverTable`, tách phần `ckSub` hoặc không để ký tự nút sort `⇅` lọt vào `data-l` (dùng `data-label` tường minh thay vì đọc `cells[i].textContent` qua `MutationObserver`).

### 2.4. Bản Web xuất PDF và Poster bị cắt khung trên Mobile & cắt ngang dòng bảng
- **Vị trí:** `claude-artifact/index.html:92-101, 578-582, 588-601`.
- **Hiện trạng (đã kiểm chứng ở 390×844):**
  - `.paper` và `.poster` dùng `width: 100%` nằm trực tiếp trong lưới hiển thị. Trên màn hình 390px, bảng "Xếp hạng chuyên viên" và số liệu `"+650,00 · +24,07%"` trên Poster **bị cắt mất phần bên phải**.
  - Khi bấm **Xuất PDF** hoặc **Tạo poster (PNG)** từ điện thoại, `html2canvas(repRef.current)` / `html2canvas(posRef.current)` chụp đúng DOM đang bị co hẹp 356px đó → file PDF/PNG xuất ra cũng bị cắt mất chữ!
  - Ngoài ra, vòng lặp cắt ảnh PDF theo chiều cao cố định `ph = (297 - 2*m)*ppm` cắt bitmap mù theo pixel nên có thể **cắt đôi dòng chữ trong bảng** khi sang trang.
- **Đề xuất sửa:**
  - Khi xuất (`shot`), render bản clone/offscreen có chiều rộng cố định (`820px` cho báo cáo A4, `1080px × 1440px` cho poster) thay vì chụp phần tử đang thu phóng trên màn hình nhỏ; phần xem trước trên UI mobile dùng CSS `transform: scale(...)` hoặc `overflow-x: auto`.
  - Với PDF web, tránh cắt ngang `<tr>` (tính vị trí ngắt trang theo `tr.offsetTop`/`offsetHeight` hoặc dựng PDF dạng vector/bảng bằng `jspdf-autotable` giống cách `PDFReportBuilder` của iOS làm).

### 2.5. Trộn lẫn dữ liệu DEMO với dữ liệu thật làm sai lệch biến động & nguy cơ ghi nhầm lên Supabase
- **Vị trí:**
  - Web: `claude-artifact/index.html:267` (`prevSnap`), dòng 637 (`onDemo`), dòng 659
  - iOS: `CasaStore.swift:147-158` (`loadDemo`), `DataViews.swift:72`, `LoginView.swift:24`
- **Vấn đề:**
  1. Nếu đã nạp DEMO (`2026-10`, `2026-11`, `isDemo: true`) rồi nhập file thật ngày `30/11/2026` hoặc `05/12/2026`, hàm `prevSnap` / `PeriodID.base` vẫn lấy kỳ `2026-11` (DEMO) làm **"kỳ trước"**! Hệ quả là báo cáo số liệu thật bị trừ cho 247 khách hàng DEMO ảo (đã kiểm chứng thực tế trên web).
  2. Trên app iOS khi đã đăng nhập Supabase thật (`!store.isDemoMode`), mục `Công cụ` trong tab `Dữ liệu` vẫn hiện nút **"Nạp dữ liệu DEMO (2 kỳ)"**. Nếu ADMIN bấm nhầm, dữ liệu DEMO giả lập sẽ được đẩy thẳng lên database Supabase sản xuất của chi nhánh!
- **Đề xuất sửa:**
  - `prevSnap` / `PeriodID.base`: **không bao giờ** so sánh kỳ thật (`isDemo == false`) với kỳ DEMO (`isDemo == true`), hoặc tự động hỏi xoá toàn bộ kỳ DEMO khi nhập kỳ thật đầu tiên.
  - Ẩn hoàn toàn nút **"Nạp dữ liệu DEMO"** (và cân nhắc ẩn nút DEMO ở màn Login bằng cờ build `#if DEBUG` hoặc tuỳ chọn cấu hình riêng cho bản Apple Review) khi đang kết nối Supabase thật.

### 2.6. Lỗi xung đột ràng buộc duy nhất giữa Validator (Web/iOS) và Supabase khi thiếu Số tài khoản
- **Vị trí:**
  - `claude-artifact/index.html:376` & `ios-native/Packages/CasaCore/Sources/CasaCore/Import.swift:274-275`
  - `supabase/schema.sql:152` (`casa_records_uq`)
- **Nguyên nhân:** Khi file nguồn không có cột `acct` (hoặc ô `acct` để trống), `Validator` dùng khoá chống trùng là `[cif, mis, "", end]`, cho phép 2 dòng cùng `(cif, mis)` nhưng khác `end` cùng đi qua bước kiểm tra là `Hợp lệ`. Tuy nhiên, bảng Supabase `casa_records` đặt `create unique index casa_records_uq on public.casa_records (period_id, cif, coalesce(account_no,''), miscode);` (không chứa `casa_end`).
- **Hậu quả:** Khi đẩy lên Supabase qua `import_period`, PostgreSQL ném lỗi `23505 unique_violation` và rollback toàn bộ kỳ nhập dù ở bước Xem trước báo "Không có dòng lỗi".
- **Đề xuất sửa:** Thống nhất quy tắc giữa client và SQL: nếu `account_no` trống, hoặc gán chỉ số dòng / cảnh báo gộp số dư ở `Validator`, hoặc đưa chính sách xử lý dòng thiếu `STK` rõ ràng vào `casa_records_uq`.

---

## 3. Lỗi logic code & Đồng bộ Web / iOS / Supabase (P1)

### 3.1. SQL nhúng trong giao diện Web (`#cai-dat`) đã lỗi thời nghiêm trọng
- **Vị trí:** `claude-artifact/index.html:106-237` (`<script type="text/plain" id="sql">`).
- **Vấn đề:** Đoạn SQL hiển thị trong mục "Hướng dẫn cấu hình Supabase → Sao chép SQL" trên bản Web là bản cũ từ giai đoạn đầu, **thiếu toàn bộ các migration `002`–`005`**:
  - Vẫn ràng buộc `id ~ '^[0-9]{4}-[0-9]{2}$'` (chặn mã ngày `YYYY-MM-DD`).
  - Vẫn đặt `casa_avg numeric(22,2) not null` (chặn dữ liệu mới không có CASA bình quân).
  - Thiếu `import_period(jsonb)`, `account_deletion_requests`, `003_revoke_anon_helpers.sql` và đặc biệt là `004_table_grants.sql` (nếu thiếu file này, user đăng nhập trên project Supabase mới sẽ gặp lỗi `permission denied`).
- **Đề xuất sửa:** Hợp nhất/đồng bộ lại đoạn SQL mẫu hoặc dẫn chiếu trực tiếp thứ tự chạy `supabase/schema.sql` + `migrations/002..005`.

### 3.2. Race condition khi làm mới Access Token (`refreshIfNeeded`) trên iOS
- **Vị trí:** `ios-native/Packages/CasaCore/Sources/CasaCore/Supabase.swift:99-109`.
- **Nguyên nhân:** `SupabaseClient` không khoá/gom (coalesce) các request `refreshIfNeeded()` chạy song song. Với Supabase Auth (mặc định bật *Refresh Token Rotation*), nếu 2 API call chạy đồng thời khi token sắp hết hạn, cả 2 cùng gửi `refresh_token` cũ; call đầu thành công và vô hiệu hoá token cũ, call thứ 2 thất bại rồi chạy vào `catch { setSession(nil) }`, làm **văng đăng nhập người dùng đột ngột**.
- **Đề xuất sửa:** Dùng `actor` hoặc lưu `refreshTask: Task<Void, Error>?` dùng chung cho mọi request đến cùng lúc.

### 3.3. Tải toàn bộ dữ liệu lịch sử & làm mất tên cán bộ đã nghỉ việc (`active = false`)
- **Vị trí:** `ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift:134-166`.
- **Hai vấn đề:**
  1. `loadAll()` chỉ truy vấn `employees` với `active=eq.true`. Khi ADMIN ngừng hoạt động một cán bộ cũ (`active = false`), mọi báo cáo các kỳ cũ vẫn có dữ liệu của người đó nhưng `store.name(mis)` sẽ trả về mã `Dxxxxxxxx` thay vì họ tên!
  2. `loadAll()` tải tuần tự **toàn bộ `casa_records` của mọi kỳ trong lịch sử** (mỗi trang 1.000 dòng) ngay lúc đăng nhập và mỗi lần kéo làm mới (`pull-to-refresh`). Khi chi nhánh tích luỹ 1–2 năm dữ liệu theo ngày (hàng trăm nghìn dòng), app sẽ khởi động cực chậm hoặc timeout trên mạng 4G.
- **Đề xuất sửa:**
  - Tải cả cán bộ `active = false` để hiển thị tên trong báo cáo lịch sử (chỉ lọc `active == true` khi chọn cán bộ mới / đối chiếu import mới nếu cần, hoặc thêm cờ `active` vào `Employee`).
  - Chuyển sang tải theo kỳ (`reporting_periods` trước, rồi tải `casa_records` cho kỳ đang xem + kỳ trước + kỳ thứ 3, kèm cache cục bộ và phân trang song song).

### 3.4. Lỗi giải mã `AuditRow.detail` làm mất sạch nhật ký trên iOS
- **Vị trí:** `ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift:128-132, 168-172`.
- **Nguyên nhân:** `AuditRow` khai báo `detail: [String: String]?` nhưng cột PostgreSQL là `jsonb`. Chỉ cần có 1 dòng audit log chứa số hoặc boolean trong `detail` (vd `{"rows": 250}`), `JSONDecoder` ném lỗi và `try?` nuốt lỗi khiến **toàn bộ danh sách nhật ký trả về rỗng `[]`**.
- **Đề xuất sửa:** Decode `detail` qua một wrapper `AnyJSON` hoặc trích riêng trường `role` an toàn mà không fail cả mảng.

### 3.5. Lỗi kiểm tra hợp lệ ngày (`PeriodID.isValid` & SQL regex) và thông báo lỗi cũ
- **Vị trí:**
  - `ios-native/Packages/CasaCore/Sources/CasaCore/TextFormat.swift:185-193`
  - `ios-native/Packages/CasaCore/Sources/CasaCore/Store.swift:123-125`
  - `supabase/migrations/005_daily_snapshots.sql:17`
- **Vấn đề:**
  - `PeriodID.isValid("2026-02-31")` trả về `true` (chỉ check `1...31`, không check số ngày trong tháng); SQL chỉ check regex `^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$` nên nhận cả `"2026-99-99"`.
  - `CasaStore.importPeriod` khi lỗi mã ngày vẫn báo chuỗi cũ: `"Không tìm thấy ngày dữ liệu ở cột 5 (cột E) của file..."` dù luật mới ưu tiên câu `"Đến ngày …"`.

### 3.6. Sai lệch logic nhỏ trong `parseNum`, `findReportDate`, `XLSXReader`, `CSVReader`, `Excel` khi `noBase`
1. **`parseNum("VNĐ 500.000")` trả về `NaN`** (cả Web dòng 349 và iOS `Import.swift:41`): vì bỏ `vnd` trước khi bỏ `đ`/`Đ`, nên `"VNĐ"` bị biến thành `"VN"` còn dư rồi fail kiểm tra số. Ngoài ra, chuỗi kiểu `"1.2.3"` (nhiều dấu chấm nhưng không phải nhóm 3 chữ số) vẫn bị ghép thành `123` thay vì `NaN`.
2. **`findReportDate` (Web & iOS):**
   - Chỉ nhận cụm `"đến ngày"`, chưa nhận các mẫu phổ biến trong báo cáo ngân hàng như `"tại ngày"`, `"ngày chốt"`, `"ngày báo cáo"`.
   - Không kiểm tra ô nằm ngay **phía dưới** chữ `"Đến ngày"` (trường hợp tiêu đề 2 dòng).
   - Quét toàn bộ mọi dòng của mọi sheet: nếu file không có dòng `"Đến ngày"` ở phần đầu nhưng một dòng dữ liệu khách hàng có ghi chú `"thu phí đến ngày 01/01/2025"`, bộ quét có thể nhận nhầm ngày đó làm ngày báo cáo! Nên ưu tiên quét vùng header/trên dòng tiêu đề bảng trước khi quét toàn trang.
3. **`XLSXReader` & `CSVReader` (iOS `Spreadsheet.swift`):**
   - `XLSXReader` ghép `"xl/" + target` sẽ lỗi nếu `workbook.xml.rels` ghi `Target="./worksheets/sheet1.xml"` hoặc `Target="xl/worksheets/sheet1.xml"` (tạo thành `xl/./...` hoặc `xl/xl/...`).
   - `CSVReader` chỉ nhận UTF-8, sẽ báo lỗi với file CSV xuất từ Excel Windows (thường là UTF-16LE / Windows-1252).
   - Cả Web và iOS đều mặc định hệ ngày Excel 1900 (`1899-12-30`), chưa kiểm tra cờ `date1904="1"` trong `xl/workbook.xml`.
4. **Số `NaN` và `-0,00` khi tính & xuất Excel:**
   - Ở Web `Exporter` (`claude-artifact/index.html:565`), khi nhập kỳ đầu tiên (`noBase == true`, `avg` và `diff` là `NaN`), `r2(NaN)` tạo ô `{ v: null, t: "n" }` trong SheetJS thay vì để trống hoặc `"—"`.
   - Ở `fm` / `fs` / `fp`, sai số dấu phẩy động rất nhỏ âm (vd `-1e-9`) in ra `"-0,00"` màu đỏ (trông như giảm dù thực tế bằng 0). Nên chuẩn hoá `Math.abs(v) < 0.005` (khi hiển thị 2 chữ số thập phân) hoặc `1e-9` tuỳ ngưỡng nghiệp vụ.
5. **Khác biệt nội dung Poster giữa Web và iOS (cần thống nhất):**
   - Khi chọn phạm vi là **một chuyên viên**: Web Poster (`claude-artifact/index.html:600`) in **Top 5 khách hàng biến động**, còn iOS Poster (`ExportViews.swift:233`) lại in **Top 5 khách hàng có số dư lớn nhất**.
6. **Lỗi căn lề cột trong PDF iOS:**
   - `ExportViews.swift:393`: Điều kiện `right: i > 1 && i >= cells.count - 3` trong bảng 5 cột `"Top 10 khách hàng có số dư lớn nhất"` làm cột **CIF** (cột 2) và **Chuyên viên** (cột 3) bị căn phải cùng với số tiền!
7. **Gộp nhầm cột trong Swift Charts khi trùng tên:**
   - `OverviewView.swift:177, 181, 201` và `StaffViews.swift:130`: `BarMark` dùng tên hiển thị ngắn (`shortName` hoặc tên KH) làm giá trị trục Y. Nếu 2 cán bộ có 2 chữ cuối giống nhau hoặc 2 khách hàng trùng tên, Swift Charts sẽ gộp/chồng cột của họ vào cùng một hàng. Nên dùng `mis` / `cif` làm ID trục Y rồi map label hiển thị qua `.chartYAxis`.
8. **Chuyển vai trò thử nghiệm trên iOS `MoversView`:**
   - `MoversView.swift:24-26`: Nếu ADMIN mở tab `Theo cán bộ` (`.byStaff`) rồi sang Cài đặt đổi vai trò DEMO thành `STAFF`, state `section` vẫn giữ `.byStaff` dù Picker đã ẩn mục đó.

---

## 4. Đánh giá & Đề xuất nâng cấp UI/UX

### 4.1. Giao diện Web (`claude-artifact/index.html` & `www/`)
1. **Lưới KPI không đều ở màn hình Báo cáo chuyên viên (3 kỳ):** Khi thêm KPI kỳ thứ 3, tổng số thẻ KPI tăng từ 5 lên **6 thẻ**, trong khi `.kpis` cứng `repeat(5, minmax(0, 1fr))` khiến thẻ thứ 6 (`Tăng trưởng`) rớt xuống dòng 2 đứng lẻ loi 1 cột, thừa 4 ô trống bên cạnh (đã thấy ở `web_10_staff_3period_light.png`). **Đề xuất:** Dùng `grid-template-columns: repeat(auto-fit, minmax(180px, 1fr))` hoặc lưới 3×2 / 6 cột linh hoạt.
2. **Nhãn bước nhập dữ liệu & căn lề Step 1–2:**
   - Bước 1 vẫn ghi `"1. Chọn kỳ & file"` dù đã bỏ chọn kỳ thủ công → đổi thành `"1. Chọn file & đơn vị"`.
   - Trong Bước 2 (`web_08_import_step2.png`), nhãn `"MISCODE cán bộ quản lý (AC1_SEGMT) *"` dài khiến dấu `*` bị đẩy xuống một dòng riêng → đặt `white-space: nowrap` cho cụm chữ cuối hoặc gọn nhãn lại (ví dụ để `(AC1_SEGMT)` làm phụ đề nhỏ).
   - Ô `"Ngày báo cáo"` ở góc trên bên trái căn đáy lệch với thẻ `<select>` bên cạnh → dùng `align-items: start` hoặc `align-items: center`.
3. **Cảnh báo nhầm khi file bị lọc hết GL:** Khi tất cả dòng đều có `GL != 421100000` (`err === 0` nhưng `rows.length === 0`), bước 3 vẫn hiện hộp thông báo xanh `"Không có dòng lỗi"` trong khi nút `Nhập` bị khoá không giải thích lý do. Cần hiện hộp cảnh báo rõ `"Không có dòng nào có GL = 421100000 để nhập"`.
4. **Reset `<input type="file">` khi đọc lỗi & xem trước lỗi ở cuối file:**
   - Nếu chọn file lỗi ở bước 1 (`stage === 0`), `fileRef.current.value` không được reset nên người dùng sửa file cùng tên và chọn lại sẽ không kích hoạt `onChange`.
   - Bộ lọc xem trước bước 3 giới hạn 200 dòng nên thêm số lượng ngay trong option (`Lỗi (12)`, `Cảnh báo (5)`) và mặc định ưu tiên hiện dòng `Lỗi`/`Trùng` lên trên hoặc có nút nhảy nhanh tới dòng lỗi.
5. **Biểu đồ `DivBars` khi giá trị lớn trên màn hình hẹp:** Độ rộng thanh kéo tối đa `32%` từ tâm `50%`, chừa `18%` hai bên cho nhãn số. Nếu số biến động lớn (vd `-12.345,67`) ở tablet/mobile, nhãn có nguy cơ tràn khung. Nên giảm hệ số thanh hoặc đặt `overflow` / bố cục nhãn hợp lý hơn.
6. **Chuyển vai trò khi đang đứng ở trang bị ẩn:** Khi đang ở `#cai-dat` hoặc `#du-lieu` rồi đổi vai trò sang `MANAGER`/`STAFF`, giao diện chuyển về Tổng quan nhưng `location.hash` vẫn giữ `#cai-dat`. Nên cập nhật `location.hash = "#tong-quan"`.
7. **Thương hiệu trên bản Web (`docs/ke-hoach-app-store.md` Mục 1.2):** Bản Web vẫn để `"TPBANK CASA MANAGER"` / `"TPBank"` ở tiêu đề trang, sidebar, header Excel, footer PDF và Poster. Nếu phát hành ngoài phạm vi cho phép của TPBank (hoặc dùng bản Capacitor), cần đổi đồng bộ sang tên trung tính `"CASA Manager"` như bản iOS native.

### 4.2. Giao diện iOS Native (`ios-native/CasaManager`)
1. **Sửa gấp ô nhập ở `LoginView`** (đã nêu ở 2.2) và bổ sung nút hiện/ẩn mật khẩu + nút `"Quên mật khẩu?"`.
2. **Bảo mật `AppLock` & `LockView`:**
   - Hiện tại chỉ khoá khi app đi vào nền rồi quay lại (`scenePhase == .background`), **không khoá khi mở app từ trạng thái tắt hẳn (cold launch)** dù đã lưu phiên đăng nhập trong Keychain! Cần tuỳ chọn hoặc mặc định yêu cầu Face ID ngay sau khi `session.restore()` thành công nếu `appLock.isEnabled` đang bật.
   - Bổ sung nút **"Đăng xuất"** trên `LockView` phòng trường hợp lỗi sinh trắc học hoặc muốn đổi tài khoản.
3. **Bắt sự kiện mở file trực tiếp từ Zalo / Mail / Tệp (`Open In`):**
   - Trong `docs/ke-hoach-app-store.md` có nêu tính năng mở file từ Zalo/Mail, nhưng `Info.plist` chưa khai báo `CFBundleDocumentTypes` / `LSSupportsOpeningDocumentsInPlace` và `CasaManagerApp.swift` chưa có `.onOpenURL` để tự mở `ImportFlowView` khi người dùng chọn *"Mở bằng CASA Manager"*.
4. **Trải nghiệm khi xuất file nặng & iPad layout:**
   - `makeExcel`, `makePDF`, `makePoster` đang chạy đồng bộ trên `@MainActor` → nên chuyển tính toán/render sang background task để spinner quay mượt không đứng UI khi xuất vài nghìn khách hàng.
   - Trên iPad (`regular` horizontal size class), `TabView` hiện tại có thể nâng cấp lên `TabView` dạng sidebar (iOS 18 `.tabViewStyle(.sidebarAdaptable)`) hoặc `NavigationSplitView` cho màn `Cán bộ` (`StaffListView` → `StaffDetailView`) để tận dụng màn hình rộng iPad.
5. **Làm sạch file tạm `tmp/share/`:** `SharedFile.write` tạo file trong `temporaryDirectory/share/` nhưng không dọn các file xuất của các phiên trước.

---

## 5. Đề xuất nâng cấp Tính năng & Kiến trúc hệ thống (P1–P2)

### 5.1. Hoàn thiện luồng Tài khoản & Quản trị trên Supabase (theo đúng thiết kế đã đặt ra)
1. **Đổi mật khẩu & Quên mật khẩu trong app:** `docs/ke-hoach-app-store.md` Mục 2.5 yêu cầu có chức năng đổi mật khẩu, nhưng cả Web và iOS đều chưa làm (`PUT /auth/v1/user` và `POST /auth/v1/recover`).
2. **Màn hình quản trị `user_roles` & `account_deletion_requests` cho ADMIN:** Hiện ADMIN phải vào Supabase SQL Editor thủ công để gắn vai trò và kiểm tra yêu cầu xoá tài khoản. Nên có giao diện (hoặc Edge Function an toàn) cho ADMIN xem danh sách yêu cầu xoá tài khoản, đánh dấu `handled_at`, xem/cập nhật trạng thái cán bộ nghỉ việc (bật lại `active = true`).
3. **Kết nối bảng `kkh_gl_codes` hoặc bỏ bảng thừa:** `supabase/schema.sql` đã tạo bảng `kkh_gl_codes` và cấp quyền ở `004_table_grants.sql`, nhưng cả Web lẫn iOS đều đang hardcode `"421100000"`. Cần thống nhất: hoặc app đọc danh sách GL từ `kkh_gl_codes` (có fallback `"421100000"`), hoặc dọn bỏ bảng chưa dùng để đỡ gây hiểu nhầm.
4. **Đưa Supabase Auth & RLS lên bản Web (`claude-artifact/` hoặc tách bản web sản xuất):** Bản Web hiện vẫn chạy thuần IndexedDB + ô chọn vai trò thử nghiệm. Nếu chi nhánh vẫn dùng bản Web trên máy tính nội bộ song song với app iOS, cần kết nối cùng backend Supabase để dữ liệu đồng nhất giữa máy tính (ADMIN nhập file) và iPhone/iPad (MANAGER/STAFF xem báo cáo).

### 5.2. Nâng cấp tính năng nghiệp vụ CASA cho chi nhánh
1. **So sánh tuỳ chọn 2 bản bất kỳ (không chỉ bản mới nhất của tháng):** Hiện báo cáo tháng luôn cố định so *bản mới nhất trong tháng* với *file tải lên ngay trước đó*. Thực tế ngân hàng thường cần so:
   - *Cuối ngày hôm nay vs Cuối tháng trước* (MoM / MTD) — tránh trường hợp nhập nhiều ngày trong tháng (02/12, 05/12, 11/12) thì biến động trên Tổng quan chỉ là biến động ngắn hạn `11/12 − 05/12` thay vì biến động cả tháng so với `30/11`!
   - Gợi ý: Thêm bộ chuyển mốc so sánh nhanh ở thanh trên (`So với kỳ trước liền kề` / `So với cuối tháng trước`).
2. **Theo dõi biến động Khách hàng Mới / Rời đi & Biến động theo ngày (Trend Line):**
   - Trong `Calculator`, ứng dụng đã phân biệt được khách hàng mới (`base == 0, end > 0`) và khách hàng không còn (`lost == true`). Nên bổ sung bộ lọc hoặc thẻ KPI nhỏ **"KH mới / KH rời đi"** để cán bộ chăm sóc kịp thời.
   - Khi đã có dữ liệu nhiều ngày trong tháng (`YYYY-MM-DD`), thêm **biểu đồ đường (Line Chart) diễn biến tổng CASA qua các ngày** ở tab Tổng quan — tận dụng trực tiếp dữ liệu theo ngày vừa mới xây dựng!
3. **Kiểm tra & cảnh báo Ngoại tệ (`Loại tiền != VND`):** Vì quy tắc bắt buộc lấy cột `Số tiền nguyên tệ`, nếu file nguồn có lẫn tài khoản ngoại tệ (`USD`, `EUR`...) mang GL `421100000`, cộng thẳng vào triệu VND sẽ lệch đơn vị. Nên thêm cột tuỳ chọn `Loại tiền` (không bắt buộc) trong `guessMap` chỉ để **phát hiện và cảnh báo** ở bước Xem trước nếu có dòng ngoại tệ khác `VND`.
4. **Lưu cấu hình ghép cột (`mapping`) của đơn vị:** Nếu file của chi nhánh luôn cố định vị trí cột nhưng tên cột hơi khác danh mục từ đồng nghĩa, lưu lại lựa chọn ghép cột gần nhất vào `UserDefaults` / `IndexedDB`.

---

## 6. Bảo mật, Tuân thủ App Store & Tài liệu (P1–P2)

1. **Rủi ro Apple Review 5.1.1(v) (Xoá tài khoản):** Hiện `AccountDeletionView` mới gửi một bản ghi yêu cầu cho ADMIN xử lý trong 30 ngày. Một số đợt duyệt Apple yêu cầu người dùng tự xoá được tài khoản đăng nhập ngay lập tức (hoặc phải giải trình rõ đây là tài khoản doanh nghiệp do tổ chức quản lý trong *App Review Notes*). Nên cân nhắc viết 1 Supabase Edge Function tự xoá `auth.users` của chính user đang gọi (giữ lại báo cáo của chi nhánh) để vượt qua 5.1.1(v) chắc chắn hơn.
2. **Tuỳ chỉnh chế độ DEMO cho bản nộp Apple (`docs/ke-hoach-app-store.md` Mục 2.11 & 5):**
   - Bản chính thức phát hành cho chi nhánh không nên hiện nút `"Dùng thử với dữ liệu DEMO"` công khai ở màn Login (nếu dùng TestFlight nội bộ / Custom App) hoặc nên tách thành 1 tài khoản demo riêng trên Supabase cho Apple Reviewer đăng nhập theo đúng Guideline 2.1.
   - Đảm bảo đã tắt **"Allow new users to sign up"** trên Supabase Dashboard (`Authentication → Providers`).
3. **Cập nhật nội dung trang web tĩnh `site/`:**
   - `site/ho-tro.html:23` và `site/index.html:18` vẫn ghi mô tả cũ *"nhập theo tháng"* và *"tháng gần nhất trước đó"* — cần sửa lại cho khớp logic mới *"theo ngày báo cáo (câu Đến ngày …)"* và *"file tải lên ngay trước đó"*.
   - `site/site.js:2` đang dùng email cá nhân `Hungnguyen.fin@gmail.com` làm địa chỉ liên hệ hỗ trợ & quyền riêng tư; cân nhắc đổi sang email công việc/hỗ trợ chính thức của app trước khi nộp App Store.
4. **Dọn dẹp quy trình build kép (`ios-native` vs `Capacitor www/`):** Hiện `package.json`, `capacitor.config.json` và workflow `ios-appstore` trong `codemagic.yaml` vẫn dùng chung `Bundle ID vn.casamanager.app` với `ios-native`. Nếu đã chốt đi theo `ios-native` SwiftUI, nên đánh dấu rõ hoặc vô hiệu hoá trigger nhầm workflow Capacitor `ios-appstore` trên Codemagic để tránh ghi đè nhầm bản build lên TestFlight.

---

## 7. Lộ trình thực hiện khuyến nghị

- **Đợt 1 — Vá lỗi build & hiển thị khẩn (làm ngay):**
  1. Thêm `public init` cho `AuthSession` để `CasaManagerTests` biên dịch và chạy được trên Xcode/CI.
  2. Sửa viền/nền 2 ô nhập trong `LoginView.swift`.
  3. Sửa CSS `.stack` mobile và tách kích thước cố định khi export `html2canvas` PDF/Poster trên bản Web; sửa lưới `.kpis` 6 thẻ trên `StaffReport`.
  4. Chặn trộn kỳ DEMO với kỳ thật trong `prevSnap`/`PeriodID.base` và ẩn nút nạp DEMO khi kết nối Supabase thật.
  5. Đồng bộ lại `<script id="sql">` trong `claude-artifact/index.html` với `schema.sql` + `migrations/002..005`.
- **Đợt 2 — Gia cố logic & hiệu năng:**
  1. Xử lý đồng bộ khoá trùng khi thiếu số tài khoản giữa `Validator` và `casa_records_uq`.
  2. Thêm actor/task gom `refreshIfNeeded()`, sửa decode `AuditRow.detail`, giữ tên cán bộ `active = false` cho báo cáo lịch sử, và tối ưu `loadAll()` tải theo kỳ thay vì tải toàn bộ lịch sử.
  3. Sửa lỗi `parseNum("VNĐ ...")`, `PeriodID.isValid`, `PDFWriter` căn lề bảng 5 cột, `Chart` trùng tên, và thống nhất nội dung Poster giữa Web và iOS.
  4. Bổ sung `AppLock` trên cold launch + nút Đăng xuất trên `LockView`, và hỗ trợ mở file `.xlsx`/`.csv` từ Zalo/Mail (`CFBundleDocumentTypes` + `.onOpenURL`).
- **Đợt 3 — Nâng cấp tính năng & Chuẩn bị App Store:**
  1. Thêm Đổi mật khẩu / Quên mật khẩu, màn hình xử lý `account_deletion_requests` cho ADMIN, và tuỳ chọn so sánh *cuối tháng trước* vs *lần nhập liền trước*.
  2. Thêm biểu đồ xu hướng CASA theo ngày và cảnh báo ngoại tệ khi nhập file.
  3. Cập nhật `site/ho-tro.html`, tắt Public Signup trên Supabase, chạy lại full test (`swift test`, `xcodebuild test`, Playwright desktop + mobile, `supabase/tests/run_tests.sh`) trước khi đẩy TestFlight.
