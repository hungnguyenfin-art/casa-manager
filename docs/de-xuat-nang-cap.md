# Đánh giá hiện trạng & Đề xuất nâng cấp CASA Manager

**Ngày rà soát:** 16/12/2026 (tại commit `79878ad`)  
**Phạm vi kiểm tra:** Toàn bộ mã nguồn (`claude-artifact/index.html`, `www/`, `ios-native/`, `supabase/`, `site/`, `scripts/`, `.github/workflows/`, `codemagic.yaml`, `docs/`).  
**Ghi chú:** Tài liệu [danh-gia-va-nang-cap.md](danh-gia-va-nang-cap.md) (11/12/2026) phản ánh giai đoạn trước; đa số lỗi P0/P1 cũ (`AuthSession`, `LoginView`, `.stack` mobile, export PDF/Poster web, `RefreshTests`, `AuditRow.detail`, `PeriodID.isValid`, `SheetStreamReader`…) đã được sửa trong các ngày 12–16/12. Tài liệu này tổng hợp **những điểm còn tồn tại và các hạng mục nên nâng cấp tiếp**.

---

## 1. Tóm tắt kết quả kiểm tra hiện tại

| Hạng mục | Lệnh / Phạm vi kiểm tra | Kết quả | Ghi chú |
|---|---|---|---|
| **Logic lõi Swift (`CasaCore`)** | `cd ios-native/Packages/CasaCore && swift test` | **74/74 đạt** | Bao gồm parse số/ngày, validate, compute, Excel 4 sheet, 3 kỳ, `RefreshTests`, `SignUpTests`, `BranchTests`, `SheetStreamReaderTests`. |
| **App SwiftUI & Simulator** | `xcodebuild test -project CasaManager.xcodeproj -scheme CasaManager -destination "id=..." CODE_SIGNING_ALLOWED=NO` | **TEST SUCCEEDED (82/82)** | `CasaManagerTests`: **8/8 đạt**; `CasaCoreTests`: **74/74 đạt** trên Simulator `iPhone Duo` (iOS 27.2). |
| **Bản Web (`claude-artifact/` & `www/`)** | `node --check` + đối chiếu `sync_sql.py` / `build_www.py` | **Đạt** | Không lỗi cú pháp JS; SQL nhúng khớp 100% `schema.sql` + `migrations/002..008`; `www/index.html` khớp đầu ra `build_www.py`. |
| **Project Xcode** | Đối chiếu `.swift` với `project.pbxproj` | **Đạt** | Không thiếu file `.swift` nào trong target. |
| **Supabase RLS (`run_tests.sh`)** | — | *Chưa chạy trong phiên này* | Postgres local chưa bật (`/tmp:5432 - no response`); cần chạy trước khi sửa migration mới. |
| **Playwright bản Web** | — | *Chưa chạy trong phiên này* | Máy hiện tại chưa cài `playwright`. |

---

## 2. Lỗi Logic Code & Kiến trúc cần sửa (P0–P1)

### 2.1. Xung đột khoá chính `miscode` giữa các chi nhánh (`008_branches.sql` ↔ `Repository.swift`)
* **Vị trí:**
  * [supabase/schema.sql](../supabase/schema.sql#L7-L12) (`miscode text primary key`)
  * [supabase/migrations/008_branches.sql](../supabase/migrations/008_branches.sql#L114-L116) (`emp_admin_update`)
  * [ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift#L306-L323) (`saveEmployees`)
  * [ios-native/Packages/CasaCore/Sources/CasaCore/Store.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Store.swift#L186-L193) (`removeEmployee`)
* **Nguyên nhân & hệ quả:**
  1. `employees` đặt `miscode` là khoá chính toàn hệ thống, trong khi RLS `emp_admin_update` chỉ cho ADMIN sửa dòng có `branch_id = my_branch()`. `SupabaseRepository.saveEmployees` lại gửi `POST /employees?on_conflict=miscode` với **toàn bộ danh sách cán bộ** mỗi lần thêm/sửa 1 người.
  2. Nếu cán bộ có `miscode` cũ từ `CN01` (kể cả đã `active = false`) chuyển sang `CN02`: ADMIN của `CN02` thêm người đó sẽ bị lỗi `42501` (vì `ON CONFLICT DO UPDATE` đụng dòng của `CN01`); nếu Quản trị tổng thêm thì `branch_id` bị ghi đè sang `CN02`, làm mất tên cán bộ trong toàn bộ báo cáo lịch sử của `CN01`.
  3. Ngoài ra, `CasaStore.removeEmployee` mới lọc khỏi `employees` mà chưa chuyển sang `formerEmployees` trong bộ nhớ, khiến báo cáo kỳ cũ hiện mã MISCODE thay vì họ tên cho tới lần `reload()` kế tiếp.
* **Đề xuất sửa:**
  * Chốt rõ quy tắc nghiệp vụ: nếu một `MISCODE` có thể thuộc các chi nhánh khác nhau theo thời gian, đổi khoá chính `employees` (hoặc tách bảng chi nhánh–cán bộ) theo `(branch_id, miscode)`; tối thiểu ở client cần chỉ upsert cán bộ vừa thêm/sửa thay vì gửi lại toàn bộ danh sách, báo lỗi rõ nếu `miscode` đang thuộc chi nhánh khác, và cập nhật `formerEmployees` ngay khi `removeEmployee`.

### 2.2. Tải toàn bộ dữ liệu lịch sử & nguy cơ timeout 8 giây khi nhập file lớn lên Supabase
* **Vị trí:**
  * [ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Repository.swift#L151-L222) (`loadAll`, `savePeriod`)
  * [supabase/migrations/008_branches.sql](../supabase/migrations/008_branches.sql#L181-L213) (`import_period`)
* **Vấn đề:**
  1. `loadAll()` tải toàn bộ `casa_records` của **mọi ngày trong lịch sử** chi nhánh mỗi lần đăng nhập, kéo làm mới hoặc đổi chi nhánh. Khi dữ liệu ngày tăng lên (ví dụ 20 ngày/tháng × 10.000 dòng = 200.000 dòng/tháng), ứng dụng sẽ mở rất chậm và tốn hàng trăm request phân trang 1.000 dòng.
  2. `savePeriod` gửi toàn bộ dòng trong 1 lần gọi RPC `import_period`. Theo đo đạc ở [06-crash-tren-iphone.md](../docs/tien-do/06-crash-tren-iphone.md#L32-L33), 100.000 dòng đã mất ~4,4 giây trên giới hạn `statement_timeout` 8 giây của user đăng nhập — file lớn hơn hoặc lúc mạng/DB bận sẽ bị lỗi `57014`.
* **Đề xuất nâng cấp:**
  * **Đọc theo kỳ + cache:** Tải danh sách `reporting_periods` và `employees` trước, sau đó chỉ tải `casa_records` cho 3 kỳ cần tính (kỳ đang xem, kỳ trước và kỳ thứ 3) kết hợp lưu cache theo `(branch_id, period_id)` trên máy.
  * **Gửi theo lô (chunked import):** Với file > 30.000–50.000 dòng, tách bước ghi qua bảng tạm / phiên nhập (hoặc chia gói N dòng/request rồi chốt giao dịch).

### 2.3. Lệch xử lý file "Toàn GL khác" & hỗ trợ `.xlsm` khi nhập dữ liệu
* **Vị trí:**
  * [ios-native/CasaManager/Features/Data/DataViews.swift](../ios-native/CasaManager/Features/Data/DataViews.swift#L162-L166) (`fileTypes`) và [L361-L365](../ios-native/CasaManager/Features/Data/DataViews.swift#L361-L365) (`previewStep`)
  * [ios-native/Packages/CasaCore/Sources/CasaCore/Spreadsheet.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Spreadsheet.swift#L27-L39)
  * [claude-artifact/index.html](../claude-artifact/index.html#L1165) (`accept`)
* **Vấn đề:**
  1. Trên iOS, khi mọi dòng trong file đều có `GL != 421100000` (`stats.err == 0` nhưng `rows.isEmpty`), màn Xem trước vẫn hiện hộp thông báo xanh `"Không có dòng lỗi..."` trong khi nút `Nhập 0 dòng` bị khoá không giải thích lý do (bản web đã sửa ở [index.html](../claude-artifact/index.html#L1181)).
  2. `SpreadsheetReader` đã hỗ trợ đọc `.xlsm`, nhưng `ImportFlowView.fileTypes` trên iOS và `<input accept>` trên Web chưa khai báo đuôi `.xlsm` (và `.txt` trên web).
* **Đề xuất sửa:** Đồng bộ thông báo lỗi khi `r.rows.isEmpty` lên iOS và bổ sung `UTType(filenameExtension: "xlsm")` / `.xlsm,.txt`.

### 2.4. Lỗi căn lề cột CIF trong PDF iOS & `isBranch` trên Poster
* **Vị trí:** [ios-native/CasaManager/Features/Export/ExportViews.swift](../ios-native/CasaManager/Features/Export/ExportViews.swift#L180) (`PosterView.isBranch`) và [L390-L403](../ios-native/CasaManager/Features/Export/ExportViews.swift#L390-L403) (`PDFWriter.numericColumns`, `isNumberText`).
* **Vấn đề:**
  * `PDFWriter.numericColumns` suy đoán cột số dựa trên nội dung từng ô. Với dữ liệu DEMO (`DEMO00001`), cột CIF căn trái; nhưng với dữ liệu ngân hàng thật có **CIF toàn chữ số** (ví dụ `10482951`), `isNumberText` trả `true` làm cột **CIF bị căn phải** sát vào cột số tiền bên cạnh.
  * `PosterView` đang nhận biết phạm vi chi nhánh bằng so sánh chuỗi `title == "Toàn chi nhánh"` thay vì truyền biến `isBranch: Bool` tường minh như `PDFReportBuilder`.
* **Đề xuất sửa:** Truyền tập chỉ số cột căn phải `numeric: Set<Int>` tường minh cho từng bảng trong `PDFReportBuilder`, và truyền `isBranch: Bool` trực tiếp vào `PosterView`.

### 2.5. Cán bộ đã nghỉ việc (`formerEmployees`) thiếu trong màn Cán bộ & Xuất báo cáo
* **Vị trí:**
  * [ios-native/CasaManager/Features/Staff/StaffViews.swift](../ios-native/CasaManager/Features/Staff/StaffViews.swift#L26) (`StaffListView`)
  * [ios-native/CasaManager/Features/Export/ExportViews.swift](../ios-native/CasaManager/Features/Export/ExportViews.swift#L71-L74) (`Picker("Phạm vi")`)
  * [claude-artifact/index.html](../claude-artifact/index.html#L1213-L1265) (`StaffReport`, `Exporter`)
* **Vấn đề:** Khi xem kỳ lịch sử có số liệu của cán bộ đã ngừng hoạt động (`active = false`), `OverviewView` vẫn hiện họ trong bảng xếp hạng, nhưng tab `Cán bộ` (`StaffListView`) và menu `Phạm vi` trong `ExportView` chỉ duyệt `store.employees` (đang hoạt động). Nếu bấm xuất báo cáo từ màn chi tiết của cán bộ đã nghỉ, Picker phạm vi bị lệch tag.
* **Đề xuất sửa:** Bổ sung những `mis` có phát sinh trong `report.staff` của kỳ đang chọn vào danh sách chọn ở `StaffListView` và `ExportView` (gắn chú thích `(đã nghỉ)` nếu thuộc `formerEmployees`).

### 2.6. Các lỗi nhỏ khác về trạng thái & xuất file
1. **`ImportFlowView.onDisappear` xoá nhầm `CrashTrail`:** Dùng `Task.sleep(for: .seconds(3))` gọi `CrashTrail.clear()` ([DataViews.swift](../ios-native/CasaManager/Features/Data/DataViews.swift#L196-L199)). Nếu đóng rồi mở lại màn nhập trong vòng 3 giây, tác vụ ngủ của lần trước sẽ xoá nhầm dấu vết của lần nhập mới. Nên gắn cờ `committed` hoặc thế hệ (`generation`) cho `CrashTrail`.
2. **`ApproveSheet` không nạp vai trò hiện tại của tài khoản đã duyệt:** Khi Quản trị tổng bấm vào một tài khoản ở mục `"Đã xử lý"` để cập nhật quyền, form luôn mặc định `role = .staff`, `miscode = ""` ([AccountRequestsView.swift](../ios-native/CasaManager/Features/Settings/AccountRequestsView.swift#L88-L90)). Nên đọc từ `user_roles` để điền sẵn vai trò/MISCODE hiện hành.
3. **Nhật ký thao tác của Quản trị tổng ghi nhầm chi nhánh:** Khi duyệt tài khoản ở chi nhánh khác hoặc tạo/sửa chi nhánh, `SessionController` gọi `store?.log(...)` ([Session.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Session.swift#L133-L166)), làm nhật ký ghi vào `branch_id` đang mở trên tab Tổng quan thay vì chi nhánh mục tiêu.
4. **`SessionController.startDemo()` chưa dọn trạng thái chi nhánh cũ:** Cần reset `branch = nil; branches = []; isSuper = false` ở [Session.swift](../ios-native/Packages/CasaCore/Sources/CasaCore/Session.swift#L208-L216).
5. **Định dạng số nguyên khi xuất Excel bản Web:** Hàm `num` trong [index.html](../claude-artifact/index.html#L1242) bỏ qua các số thoả `Number.isInteger(ws[k].v)`, khiến số tiền tròn (ví dụ `1500`) không được định dạng `#,##0.00`.

---

## 3. Đề xuất nâng cấp UI/UX

### 3.1. App iOS (`ios-native/CasaManager`)
1. **Xuất Excel/PDF trên luồng nền & thêm tên chi nhánh vào báo cáo:**
   * `makeExcel()` và `makePDF()` đang chạy đồng bộ trên `@MainActor` ([ExportViews.swift](../ios-native/CasaManager/Features/Export/ExportViews.swift#L114-L164)); file lớn sẽ làm đứng UI và vòng xoay `ProgressView` không quay. Chuyển sang `Task.detached`, đồng thời đưa tên chi nhánh (`session.branch?.name`) vào tiêu đề Excel, PDF và Poster.
2. **Tối ưu thao tác nhiều chi nhánh & duyệt tài khoản:**
   * Cho phép Quản trị tổng **đổi chi nhánh nhanh ngay trên `OverviewView`** (bấm vào nhãn chi nhánh ở [OverviewView.swift](../ios-native/CasaManager/Features/Overview/OverviewView.swift#L50-L54)) thay vì phải sang tab `Cài đặt`.
   * Hiện **số lượng yêu cầu đang chờ (`PENDING`)** ngay bên cạnh mục `"Duyệt tài khoản mới"` trong [SettingsViews.swift](../ios-native/CasaManager/Features/Settings/SettingsViews.swift#L345-L347).
3. **Cải thiện bước Xem trước khi nhập file & Danh mục cán bộ:**
   * Thêm số lượng vào bộ lọc bước 3 (`Tất cả`, `Lỗi (5)`, `Trùng (2)`, `Cảnh báo (3)`) tương tự bản web và ưu tiên đưa dòng lỗi/trùng lên đầu thay vì cắt cứng 200 dòng đầu ([ImportModel.swift](../ios-native/CasaManager/Features/Data/ImportModel.swift#L196-L206)).
   * Cập nhật nhãn `"1. Kỳ & file"` → `"1. Chọn file & đơn vị"` ([DataViews.swift](../ios-native/CasaManager/Features/Data/DataViews.swift#L218)) cho khớp quy tắc lấy ngày tự động.
   * Trong `EmployeesView` ([SettingsViews.swift](../ios-native/CasaManager/Features/Settings/SettingsViews.swift#L139-L196)), bổ sung mục xem/khôi phục các cán bộ đã ngừng hoạt động (`formerEmployees`).
4. **Chi tiết khách hàng & Biểu đồ:**
   * `CustomerDetailView` ([StaffViews.swift](../ios-native/CasaManager/Features/Staff/StaffViews.swift#L175-L223)): bổ sung số dư **kỳ thứ 3** (`earlierSnapshot`) vào thẻ chi tiết khách hàng và truyền `baseLabel` từ màn đang xem thay vì gọi lại `store.report()` toàn chi nhánh.
   * `DiffChart` ([OverviewView.swift](../ios-native/CasaManager/Features/Overview/OverviewView.swift#L207-L234)): thêm khoảng đệm hai đầu trục X để nhãn số gắn ở đầu/cuối cột tăng/giảm lớn nhất không bị cắt chữ.
5. **Hoàn thiện câu chữ theo cơ chế hiện tại & giao diện iPad:**
   * Đổi *"quản trị viên chi nhánh"* → *"quản trị viên"* / *"quản trị tổng"* ở [LoginView.swift](../ios-native/CasaManager/Features/Auth/LoginView.swift#L124) và [SignUpView.swift](../ios-native/CasaManager/Features/Auth/SignUpView.swift#L153).
   * Bỏ nhắc *"hoặc nạp dữ liệu DEMO"* ở [OverviewView.swift](../ios-native/CasaManager/Features/Overview/OverviewView.swift#L21) và ẩn `"Tải file mẫu DEMO (.xlsx)"` trong [DataViews.swift](../ios-native/CasaManager/Features/Data/DataViews.swift#L75) khi đang nối Supabase thật (`!store.isDemoMode`).
   * Trên iPad, nâng cấp `MainTabView` ([RootView.swift](../ios-native/CasaManager/Features/Root/RootView.swift#L107)) với `.tabViewStyle(.sidebarAdaptable)` và dùng `NavigationSplitView` cho `StaffListView`.

### 3.2. Bản Web (`claude-artifact/index.html` & `www/`)
1. **Đồng bộ nội dung hướng dẫn Supabase:** Cập nhật đoạn liệt kê ở [index.html](../claude-artifact/index.html#L1296) (hiện vẫn ghi *"migrations 002–006"* và *"tắt đăng ký công khai"* dù khối SQL bên dưới đã chứa `007`–`008`).
2. **Thương hiệu trung tính (nếu phát hành ngoài TPBank):** Đổi chuỗi `"TPBANK CASA MANAGER"` / `"TPBank"` ở [index.html](../claude-artifact/index.html#L6) (cùng sidebar, Excel header, PDF footer, Poster header) sang `"CASA Manager"` như app iOS.
3. **Sắp xếp tháng & hiệu năng giao diện:**
   * Đảo danh sách tháng trong ô chọn kỳ ở thanh trên ([index.html](../claude-artifact/index.html#L1334)) và màn Xuất ([index.html](../claude-artifact/index.html#L1264)) sang **mới nhất trước** cho đồng nhất với Lịch sử và app iOS.
   * Tách `useMemo` chuyển `aoa` các trang khác khỏi biến `hi` ([index.html](../claude-artifact/index.html#L1137)) để việc đổi dòng tiêu đề ở Bước 2 không đọc lại toàn workbook.
   * Thêm cắt chữ `text-overflow: ellipsis` cho tên khách hàng trong `.poster .rank div` ([index.html](../claude-artifact/index.html#L100)) để không phá tỷ lệ `3:4` khi tên dài.

---

## 4. Nâng cấp Tính năng & Sẵn sàng App Store

### 4.1. Các điểm chặn duyệt App Store (cần xử lý trước khi nộp Apple)
1. **Trang web `site/` bị 404 do repo để Private:**
   * App đang nhúng URL `https://hungnguyenfin-art.github.io/casa-manager/...` ([CasaManagerApp.swift](../ios-native/CasaManager/App/CasaManagerApp.swift#L48-L54)), nhưng `.github/workflows/pages.yml` bỏ qua việc đăng vì GitHub Free không hỗ trợ Pages cho repo Private. Nếu link Quyền riêng tư / Hỗ trợ trả 404, Apple sẽ từ chối theo mục 1.5 và 5.1.1. Cần đưa `site/` lên một repo public riêng hoặc Cloudflare Pages / Netlify rồi cập nhật lại URL trong app.
2. **Cập nhật nội dung `site/` theo phiên bản nhiều chi nhánh:**
   * [site/ho-tro.html](../site/ho-tro.html#L20): bổ sung bước chọn **Chi nhánh** khi mở tài khoản và ghi rõ Quản trị tổng duyệt.
   * [site/xoa-tai-khoan.html](../site/xoa-tai-khoan.html#L19): sửa `"Tài khoản → Yêu cầu xoá tài khoản"` thành `"Cài đặt → Yêu cầu xoá tài khoản"`.
   * [site/site.js](../site/site.js#L2): cân nhắc đổi email hỗ trợ cá nhân (`Hungnguyen.fin@gmail.com`) sang email hỗ trợ chính thức trước khi phát hành.
3. **Hoàn thiện luồng Xoá tài khoản (Apple 5.1.1(v)):**
   * Sau migration 008, bảng `account_deletion_requests` chỉ cho `is_super()` đọc ([008_branches.sql](../supabase/migrations/008_branches.sql#L162-L164)), chưa có quyền `UPDATE` và **chưa có màn hình quản trị trong app** để xem/đánh dấu đã xử lý (`handled_at`).
   * Nên bổ sung màn hình quản lý yêu cầu xoá tài khoản cho Quản trị tổng, hoặc viết 1 Supabase Edge Function cho phép người dùng tự xoá ngay tài khoản `auth.users` của chính mình (vẫn giữ lại số liệu CASA chi nhánh) để vượt qua kiểm duyệt 5.1.1(v) chắc chắn hơn.
4. **Tự phục hồi & đổi mật khẩu (`Quên mật khẩu` / `Đổi mật khẩu`):**
   * Bổ sung `"Quên mật khẩu?"` ở `LoginView` (`POST /auth/v1/recover`) và `"Đổi mật khẩu"` ở `SettingsView` (`PUT /auth/v1/user`) theo đúng kế hoạch ở [ke-hoach-app-store.md](../docs/ke-hoach-app-store.md#L65).
5. **Chế độ DEMO & tránh đẩy nhầm bản Capacitor:**
   * Cân nhắc ẩn/chuyển nút `"Dùng thử với dữ liệu DEMO"` trên `LoginView` ([LoginView.swift](../ios-native/CasaManager/Features/Auth/LoginView.swift#L132-L146)) khỏi bản phát hành thật (dùng 1 tài khoản demo riêng trên Supabase cho Apple Reviewer thay vì nút public trên màn hình đăng nhập).
   * Trong [codemagic.yaml](../codemagic.yaml), cả `ios-native` và `ios-appstore` (Capacitor) đều dùng chung `com.cuongtran.casamanager` và `submit_to_testflight: true` — nên vô hiệu hoá hoặc tách riêng workflow Capacitor để tránh ghi đè nhầm bản build SwiftUI trên TestFlight.

### 4.2. Nâng cấp tính năng nghiệp vụ CASA
1. **Mở file trực tiếp từ Zalo / Mail / Tệp (`Open In`):**
   * Khai báo `CFBundleDocumentTypes` / `LSSupportsOpeningDocumentsInPlace` trong [project.yml](../ios-native/project.yml) + [Info.plist](../ios-native/CasaManager/Info.plist) và thêm `.onOpenURL` tại [CasaManagerApp.swift](../ios-native/CasaManager/App/CasaManagerApp.swift) để khi nhận file `.xlsx`/`.csv` từ Zalo/Mail sẽ mở thẳng vào `ImportFlowView`.
2. **So sánh linh hoạt ("Cuối tháng trước / MoM" vs "File liền trước") & xem từng bản ngày:**
   * Hiện báo cáo tháng luôn lấy bản mới nhất của tháng trừ cho **file tải lên ngay trước đó** (vd `16/12 − 15/12`), chưa hỗ trợ xem biến động luỹ kế từ đầu tháng (`16/12 − 30/11`) và `PeriodMenu` chưa cho chọn xem lại một bản ngày cụ thể giữa tháng (vd `05/12`). Nên thêm bộ chuyển mốc so sánh và cho phép chọn bản ngày trong tháng.
3. **Biểu đồ diễn biến CASA theo ngày & Bộ lọc KH mới / rời đi:**
   * Tận dụng dữ liệu `YYYY-MM-DD` đã có để vẽ biểu đồ đường (Line Chart) xu hướng tổng CASA qua từng ngày trong tháng tại `OverviewView`.
   * Bổ sung bộ lọc/chip `"KH mới"` (`base == 0 && end > 0`) bên cạnh `"Không còn"` (`lost == true`) ở màn `StaffDetailView`.
4. **Cảnh báo ngoại tệ (`Loại tiền != VND`) & Lưu cấu hình ghép cột:**
   * Thêm cột tuỳ chọn `Loại tiền` trong `ColumnMapper` chỉ để **cảnh báo** ở bước Xem trước nếu phát hiện dòng ngoại tệ (`USD`, `EUR`…) bị trộn vào cột `Số tiền nguyên tệ` cùng GL `421100000`.
   * Lưu ghép cột thủ công gần nhất vào `UserDefaults` / `IndexedDB` cho các file có tiêu đề cột đặc thù.
5. **Kết nối Supabase cho bản Web (tuỳ chọn theo nhu cầu vận hành):**
   * Hiện bản Web vẫn lưu cục bộ bằng IndexedDB; nếu cán bộ/ADMIN vẫn nhập file trên máy tính qua trình duyệt và muốn đồng bộ thẳng lên app iPhone, cần bổ sung đăng nhập Supabase Auth + gọi RPC/PostgREST cho bản web.
6. **Đồng bộ hoặc dọn bảng `kkh_gl_codes`:**
   * Bảng `kkh_gl_codes` ([schema.sql](../supabase/schema.sql#L61-L64)) hiện chưa được app đọc (cả web và iOS đều cố định `"421100000"`). Nên quyết định đọc từ DB có fallback `"421100000"` hoặc dọn bỏ ở migration sau.

---

## 5. Thứ tự ưu tiên triển khai khuyến nghị

1. **Đợt 1 — Vá lỗi logic & UI/UX nhanh (1–2 ngày):**
   * Sửa `saveEmployees` + phương án `employees` theo chi nhánh (`migration 009`) + cập nhật `formerEmployees` khi xoá.
   * Sửa căn lề cột CIF trong `PDFWriter`, truyền `isBranch` vào `PosterView`, thêm `formerEmployees` vào `StaffListView` & `ExportView`.
   * Sửa cảnh báo "Toàn GL khác" trên iOS, thêm `.xlsm`, sửa `CrashTrail` generation, đưa `makeExcel`/`makePDF` ra background, thêm badge chờ duyệt & đổi chi nhánh nhanh ở `OverviewView`.
   * Đồng bộ câu chữ trên iOS (`quản trị tổng`, bước 1 nhập file) và bản Web (hướng dẫn SQL 007–008, sắp xếp tháng, `cache` sheet khi đổi `hi`, `num` Excel, ellipsis Poster).
2. **Đợt 2 — Hoàn thiện App Store & bảo mật (2–3 ngày):**
   * Đưa `site/` lên host công khai không bị 404 và sửa nội dung `ho-tro.html`, `xoa-tai-khoan.html`.
   * Thêm `Open In` (`.onOpenURL`), `Quên mật khẩu` / `Đổi mật khẩu`, màn hình/Edge Function xử lý yêu cầu xoá tài khoản (5.1.1(v)).
   * Tắt nhầm workflow Capacitor trong `codemagic.yaml` và xử lý nút DEMO ở bản phát hành thật.
3. **Đợt 3 — Tối ưu dữ liệu lớn & nâng cấp nghiệp vụ:**
   * Tải dữ liệu theo kỳ + cache trong `SupabaseRepository` và chunked `import_period` cho file > 100.000 dòng.
   * Thêm tuỳ chọn so sánh *Cuối tháng trước (MoM)* vs *File liền trước*, chọn bản ngày để xem, biểu đồ xu hướng theo ngày và cảnh báo ngoại tệ.
