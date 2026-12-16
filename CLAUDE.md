# Quy tắc làm việc cho dự án CASA Manager

## Trước khi làm
1. Đọc [`docs/ke-hoach-app-store.md`](docs/ke-hoach-app-store.md) để biết việc đang ở giai đoạn nào và các quyết định đã chốt.
2. `git pull` từ `origin main` trước khi sửa.

## Nguồn code
- **Sửa ở `claude-artifact/index.html`** (bản gốc), rồi chạy `python3 scripts/build_www.py` để cập nhật `www/index.html`. Không sửa tay `www/index.html`.
- SQL hiển thị ở màn "Nhân viên & Supabase" của bản web được `scripts/sync_sql.py` chép từ `supabase/schema.sql` + `supabase/migrations/*` (build_www.py tự gọi). Không sửa tay khối `<script id="sql">`.
- Sửa bản Claude thì cập nhật cả artifact trên Claude lẫn file trong repo.

## App iOS native (`ios-native/`)
- Logic nằm ở `ios-native/Packages/CasaCore` – không viết logic nghiệp vụ trong View.
- Sửa logic ở bản web thì chạy `scripts/golden/make_golden.sh` rồi sửa CasaCore tới khi `swift test` đạt.
- Sửa `ios-native/project.yml` thì chạy `xcodegen generate` trong `ios-native/` và commit cả `CasaManager.xcodeproj`.
- Supabase: thay đổi schema bằng file mới trong `supabase/migrations/`, chạy `supabase/tests/run_tests.sh` trước khi đẩy.
- Không đưa khoá `service_role` vào app/repo; `Config/Supabase.xcconfig` chỉ chứa khoá publishable.

## Quy tắc nghiệp vụ (không tự ý đổi)
- Chỉ tính dòng có **GL = 421100000** (tài khoản thanh toán). CASA cuối kỳ = cột **Số tiền nguyên tệ**.
- Nhận diện cán bộ bằng **MISCODE (AC1_SEGMT)**; tên (AC1_SEGMT_DESC) chỉ để đối chiếu, chỉ ghép theo tên khi thiếu MISCODE.
- Số tài khoản = **TK KH có liên quan**; trùng CIF + số tài khoản thì không cộng.
- **Mỗi file = một bản số liệu theo NGÀY BÁO CÁO, xác nhận bằng câu "Đến ngày …"**: quét mọi ô chữ của mọi trang tính (không phân biệt dấu/hoa thường), lấy ngày ngay sau cụm "đến ngày" hoặc ở ô có dữ liệu kế bên phải (dd/mm/yyyy, "30 tháng 11 năm 2026", 30-NOV-26, số ngày Excel…); nhiều câu khác ngày thì dùng câu đầu tiên và cảnh báo; cột 5 khác ngày thì cảnh báo. Logic: web `findReportDate`, iOS `ReportDate.find`. **Không có câu "Đến ngày" thì mới dùng ngày ở cột 5 (cột E), kèm cảnh báo** (mã `YYYY-MM-DD`; ngày lặp lại trên mọi dòng; nhận số ngày Excel, dd/mm/yyyy, dd/mm/yy, yyyy-mm-dd, yyyymmdd, dd-MON-yy(yy); nhiều ngày thì lấy ngày xuất hiện nhiều nhất và cảnh báo; không có ngày thì chặn nhập). Các bản ngày khác trong tháng giữ nguyên; cùng ngày thì thay bản cũ (hỏi xác nhận). Dữ liệu cũ mã `YYYY-MM` = bản cả tháng.
- **Báo cáo chuyên viên so sánh 3 kỳ**: cột "CASA ngày dd/mm/yyyy" của bản kỳ trước (thay nhãn "CASA kỳ trước"; bản cả tháng cũ hiện "CASA CK mm/yyyy"), thêm cột kỳ thứ 3 = file tải lên ngay trước kỳ trước (chỉ hiện khi có dữ liệu thật; khách hàng không có ở kỳ đó hiện "—"), rồi CASA CK (ghi ngày) và biến động (CK − kỳ trước). Web `casaLbl`, iOS `PeriodID.casaLabel` + `CasaStore.earlierSnapshot`.
- Báo cáo theo **tháng**, dùng **bản mới nhất** trong tháng. Biến động = CK bản này − CK của **file tải lên ngay trước đó** (bản có ngày báo cáo liền trước, có thể cùng tháng; web `prevSnap`/`prevOf`, iOS `PeriodID.base(forMonth:)`/`before`) (kỳ cũ có CASA bình quân thì dùng bình quân). **Bản số liệu thật không bao giờ lấy bản DEMO làm kỳ trước** (và ngược lại); app nối Supabase thật không cho nạp DEMO.
- Không thay đổi số liệu nguồn; hiển thị triệu đồng, 2 chữ số thập phân; Excel sheet “Cán bộ bán hàng”: top 10 KH số dư lớn nhất gộp 1 cột, tỷ đồng.
- Không đưa dữ liệu khách hàng thật vào repo hay dữ liệu demo.
- **Mở tài khoản mới** (iOS, màn đăng nhập): ai cũng tạo được tài khoản đăng nhập (chọn **chi nhánh** từ danh sách), nhưng **không có quyền gì** tới khi **quản trị tổng** duyệt (bảng `account_requests`, hàm `approve_account`/`reject_account`, migration 007–008). App không bao giờ tự gửi vai trò; STAFF phải gắn MISCODE có trong danh mục của chi nhánh.
- **Nhiều chi nhánh** (migration 008): mỗi chi nhánh có số liệu, danh mục cán bộ, nhật ký riêng; tài khoản chỉ xem chi nhánh của mình; quản trị tổng (`platform_admins`) xem mọi chi nhánh, tạo chi nhánh, duyệt tài khoản. Mã bản số liệu duy nhất theo chi nhánh. Mọi truy vấn/ghi của app kèm `branch_id`. Danh mục cán bộ khoá theo (chi nhánh, MISCODE) (migration 009): cùng MISCODE có thể ở nhiều chi nhánh; lưu danh mục chỉ gửi cán bộ thay đổi.
- Đọc file Excel: mỗi dòng chỉ dài tới ô có dữ liệu cuối của dòng đó (web `sheetAOA`, iOS `SheetStreamReader` – đọc trang tính theo từng đoạn trong lúc giải nén, không giữ cả XML trong bộ nhớ) – không dùng `sheet_to_json(defval)` hay ma trận đặc theo vùng trang tính (ô lạc ở cột XFD làm hết bộ nhớ).

## Mỗi lần cập nhật: kiểm tra rồi đẩy lên GitHub
1. `node --check` phần script; Playwright các luồng bị ảnh hưởng (nhập file, báo cáo, xuất Excel), cả bản `www/` khi **chặn mạng**.
2. Supabase/phân quyền: chạy bộ test RLS (khi đã có).
3. Cập nhật file tiến độ trong `docs/tien-do/` (đã thử gì, chưa thử gì, ví dụ chưa build Xcode).
4. Commit ghi rõ đã sửa và đã kiểm tra gì, push `origin main`.

Viết tài liệu và giao diện bằng tiếng Việt.
