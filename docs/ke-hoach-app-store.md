# Kế hoạch đưa CASA Manager lên App Store

Cập nhật: 10/12/2026 · Trạng thái: **chuẩn bị** (app web chạy được, chưa có backend thật, chưa build iOS)

## Tóm tắt

Ứng dụng đã làm xong giai đoạn 1–4 (giao diện, nhập Excel/CSV, công thức CASA, báo cáo, xuất file). Muốn lên App Store cần thêm ba khối việc:

1. **Ba quyết định phải chốt trước** (mục 1): kênh phát hành, tên/thương hiệu, và sự cho phép của ngân hàng về dữ liệu khách hàng. Đây là ba lý do dễ bị Apple từ chối hoặc vi phạm quy định nhất. Chưa chốt thì không nộp.
2. **Hoàn thiện app** (mục 2): đăng nhập + phân quyền thật bằng Supabase (giai đoạn 5–6), lưu dữ liệu trên máy chủ thay vì trình duyệt, yêu cầu xoá tài khoản trong app.
3. **Đóng gói và nộp** (mục 3–6): bọc Capacitor, build trên Codemagic (không cần Mac), TestFlight, hồ sơ App Store Connect, kiểm thử, nộp duyệt.

Ước tính: **4–6 tuần** nếu các quyết định ở mục 1 được chốt trong tuần đầu.

| Tuần | Việc chính | Ai làm |
|---|---|---|
| 1 | Chốt kênh phát hành, tên app, xin phép dữ liệu; tạo Bundle ID, app trong App Store Connect, Supabase project | Bạn (Claude soạn sẵn văn bản) |
| 2–3 | Đăng nhập, RLS, lưu dữ liệu lên Supabase, xoá tài khoản, khoá app | Claude, bạn kiểm thử |
| 3 | Build Codemagic → TestFlight nội bộ, sửa lỗi trên iPhone/iPad thật | Claude + bạn |
| 4 | Ảnh màn hình, mô tả, nhãn quyền riêng tư, tài khoản demo cho Apple | Claude soạn, bạn nhập vào App Store Connect |
| 4–5 | Nộp duyệt, xử lý phản hồi của Apple | Bạn nộp, Claude sửa |

---

## 1. Ba quyết định phải chốt trước (chặn mọi bước sau)

### 1.1 Kênh phát hành — rủi ro lớn nhất

App này chỉ dùng cho cán bộ một chi nhánh, không cho người dùng phổ thông. Với loại app này Apple thường từ chối bản phát hành công khai theo **mục 3.2 (Business)** và yêu cầu chọn kênh dành cho tổ chức.

| Lựa chọn | Cách cài | Điều kiện | Đánh giá |
|---|---|---|---|
| **A. TestFlight nội bộ** | Mời qua email, cài app TestFlight | Tối đa 100 người, phải là thành viên nhóm trong App Store Connect; mỗi bản build dùng được 90 ngày | Nhanh nhất, không qua duyệt đầy đủ. Hợp cho chi nhánh ≤ 100 người. Phải build lại ít nhất mỗi 90 ngày |
| **B. Custom App (Apple Business Manager)** | Ngân hàng nhận app riêng qua Apple Business Manager | **TPBank** (hoặc đơn vị) phải đăng ký Apple Business Manager; app vẫn qua duyệt | Đúng kênh Apple dành cho app nội bộ doanh nghiệp. Cần ngân hàng tham gia |
| **C. App Store công khai** | Ai cũng tải được | Phải phục vụ được nhiều tổ chức, không chỉ một chi nhánh; mở đăng ký hoặc mô tả rõ đối tượng | Dễ bị từ chối theo 3.2 nếu app chỉ dành cho một đơn vị |

**Đề xuất:** đi **A (TestFlight nội bộ)** trước để dùng thật ngay; song song hỏi chi nhánh/hội sở về **B**. Chỉ chọn **C** nếu muốn biến app thành sản phẩm dùng được cho nhiều ngân hàng/chi nhánh (khi đó phải bỏ danh mục cán bộ cố định, cho mỗi đơn vị tự cấu hình).

### 1.2 Tên và thương hiệu

Tên “TPBANK CASA MANAGER”, chữ TPBank và màu tím đặc trưng là thương hiệu của ngân hàng. Nộp dưới tài khoản Apple Developer cá nhân mà dùng thương hiệu này sẽ vướng **mục 5.2.1 (Sở hữu trí tuệ)**, trừ khi có văn bản cho phép của TPBank.

- **Đã làm trong repo:** tên app hiển thị trên iPhone là **CASA Manager**, icon trung tính (biểu đồ cột, không logo ngân hàng), Bundle ID `com.cuongtran.casamanager`.
- **Còn phải làm:** đổi chữ “TPBANK CASA MANAGER” trong giao diện app thành tên trung tính (hoặc giữ nếu có văn bản cho phép), quyết định Bundle ID cuối cùng (**không đổi được sau khi tạo app trong App Store Connect**).

### 1.3 Sự cho phép xử lý dữ liệu khách hàng

File nhập vào có CIF, tên khách hàng, số tài khoản và số dư — đều là dữ liệu cá nhân và bí mật ngân hàng. Đưa lên máy chủ Supabase thuộc tài khoản cá nhân cần:

- Văn bản đồng ý của chi nhánh/khối CNTT–tuân thủ của ngân hàng (nơi lưu, ai truy cập, thời gian giữ).
- Chọn vùng máy chủ (Supabase có Singapore) và ghi rõ trong chính sách quyền riêng tư.
- Cân nhắc **ẩn bớt**: chỉ lưu CIF + số dư, bỏ tên khách hàng và số tài khoản nếu báo cáo không thật sự cần.

**Trước khi có văn bản này: chỉ dùng dữ liệu DEMO** trên TestFlight và khi nộp Apple duyệt.

---

## 2. Hoàn thiện ứng dụng (giai đoạn 5–7 của yêu cầu gốc)

| # | Việc | Vì sao bắt buộc | Trạng thái |
|---|---|---|---|
| 2.1 | Đăng nhập email + mật khẩu bằng Supabase Auth; tắt đăng ký công khai; ADMIN tạo tài khoản | Phân quyền hiện chỉ là chế độ thử | Chưa làm |
| 2.2 | Áp `supabase/schema.sql` (6 bảng + RLS), viết bộ test RLS: STAFF không đọc được MISCODE khác | Yêu cầu “không để nhân viên xem ngoài phạm vi” | Có schema, chưa test |
| 2.3 | Lưu kỳ báo cáo lên Supabase thay IndexedDB; nhập trong 1 giao dịch (RPC) để không mất/ghi nửa chừng | Dữ liệu trên iPhone có thể bị iOS xoá; nhiều người cần xem chung | Chưa làm |
| 2.4 | Vai trò lấy từ máy chủ, bỏ ô chọn vai trò thử nghiệm | Bản phát hành không được có lối tắt quyền | Chưa làm |
| 2.5 | Màn hình Tài khoản: đổi mật khẩu, đăng xuất, **yêu cầu xoá tài khoản** | Apple mục 5.1.1(v); trang web `xoa-tai-khoan.html` đang hướng dẫn chỗ này | Chưa làm |
| 2.6 | Tự đăng xuất khi hết phiên; khoá app bằng Face ID khi mở lại (plugin sinh trắc học) | Dữ liệu ngân hàng trên điện thoại | Chưa làm |
| 2.7 | Xuất file trên iPhone qua bảng Chia sẻ (Lưu vào Tệp, gửi Zalo/Mail) | Trình duyệt tải file không chạy trong app iOS | **Đã code** (Capacitor Filesystem + Share), chưa thử trên máy thật |
| 2.8 | Thư viện và font lưu trong app, không tải từ CDN | App phải mở được khi mạng yếu; bớt phụ thuộc bên ngoài | **Đã làm** (`www/vendor/`) |
| 2.9 | Chừa tai thỏ/thanh Home, xoay ngang iPad | Giao diện không bị che | **Đã làm** trong `build_www.py`, chưa thử máy thật |
| 2.10 | Đổi tên hiển thị theo quyết định 1.2 | Mục 5.2.1 | Chờ quyết định |
| 2.11 | Ẩn nút “Nạp DEMO” và “Tải file mẫu” khỏi bản phát hành (hoặc chỉ ADMIN thấy) | Tránh lẫn số liệu giả với thật | Chưa làm |

**Giảm rủi ro mục 4.2 (app chỉ là trang web bọc lại):** app có tính năng riêng cho iPhone — mở file Excel từ app Tệp, chia sẻ báo cáo qua bảng Chia sẻ, khoá Face ID, chạy không cần mạng với dữ liệu đã tải. Ghi rõ những điểm này trong phần ghi chú gửi Apple.

---

## 3. Đóng gói iOS không cần máy Mac

> **Cập nhật 11/12/2026:** đã có **app native SwiftUI** trong `ios-native/` (khuyên dùng thay bản Capacitor, giảm rủi ro mục 4.2). Build bằng Codemagic workflow `ios-native` (TestFlight) hoặc `ios-native-test` (chỉ build + test). Xem `ios-native/README.md`. Phần dưới đây là cách bọc bản web bằng Capacitor, giữ làm phương án dự phòng.


Cách giống dự án Sổ Địa Bàn: **Capacitor 7** bọc thư mục `www/`, **Codemagic** build trên Mac đám mây rồi đẩy lên TestFlight.

```
claude-artifact/index.html  --(scripts/build_www.py)-->  www/index.html + www/vendor/
www/  --(npx cap sync ios, chạy trên Codemagic)-->  ios/App (không lưu trong git)
```

Các bước một lần:

1. **developer.apple.com → Identifiers:** tạo App ID `com.cuongtran.casamanager` (hoặc Bundle ID đã chốt ở 1.2). Không cần bật Capability nào.
2. **App Store Connect → Apps → (+) New App:** chọn Bundle ID trên, tên app, ngôn ngữ chính Tiếng Việt, SKU tuỳ ý (vd `casa-manager-ios`).
3. **App Store Connect → Users and Access → Integrations → App Store Connect API:** tạo khoá vai trò *App Manager*, tải file `.p8` (chỉ tải được một lần), ghi Issuer ID và Key ID.
4. **Codemagic:** thêm khoá ở Team settings → Integrations → Developer Portal, đặt tên **CASA ASC Key**; kết nối repo GitHub này; bật *Automatic code signing* cho Bundle ID.
5. **Start new build → workflow `ios-appstore`.** Build xong tự lên TestFlight (thường 10–20 phút, rồi Apple xử lý thêm 5–30 phút).
6. **App Store Connect → TestFlight:** thêm nhóm tester nội bộ, mời email từng người.

Đã cấu hình sẵn trong `codemagic.yaml`: tạo `www` từ bản Claude, thêm icon, tên hiển thị, `ITSAppUsesNonExemptEncryption = false` (app chỉ dùng HTTPS — không phải khai báo xuất khẩu mã hoá), tự tăng số build.

---

## 4. Hồ sơ App Store Connect

| Mục | Nội dung đề xuất | Ghi chú |
|---|---|---|
| Tên app | CASA Manager | ≤ 30 ký tự, không chứa tên ngân hàng nếu chưa được phép |
| Phụ đề | Báo cáo CASA cho chi nhánh | ≤ 30 ký tự |
| Danh mục | Kinh doanh (Business); phụ: Tài chính | |
| Giá | Miễn phí | |
| Độ tuổi | Trả lời “Không” toàn bộ bảng câu hỏi → mức thấp nhất | |
| URL quyền riêng tư | `https://hungnguyenfin-art.github.io/casa-manager/chinh-sach-rieng-tu.html` | Từ thư mục `site/` qua GitHub Pages |
| URL hỗ trợ | `.../ho-tro.html` | Bắt buộc |
| | | Repo nên để **riêng tư** vì mã nguồn chứa họ tên và MISCODE cán bộ. GitHub Pages trên repo riêng tư cần gói GitHub Pro; nếu không, đưa thư mục `site/` sang một repo công khai riêng (chỉ chứa 5 trang web) |
| Mô tả | Xem mẫu bên dưới | |
| Từ khoá | casa,tiền gửi,báo cáo,ngân hàng,chi nhánh,cán bộ,số dư,excel | ≤ 100 ký tự |
| Ảnh màn hình | iPhone 6,9 inch (1320 × 2868) và iPad 13 inch (2064 × 2752), 3–5 ảnh mỗi loại, **chỉ dữ liệu DEMO** | Claude chụp tự động được từ bản web |
| Tài khoản demo cho Apple | 1 tài khoản MANAGER trên dữ liệu DEMO, ghi trong App Review Information | Thiếu là bị từ chối 2.1 |
| Ghi chú gửi Apple | Giải thích đối tượng dùng, cách nhập file mẫu, tính năng iOS (mục 2) | Claude soạn khi nộp |

**Nhãn quyền riêng tư (App Privacy):**

| Loại dữ liệu | Mục đích | Gắn với danh tính | Theo dõi |
|---|---|---|---|
| Thông tin liên hệ → Email | Chức năng app | Có | Không |
| Nội dung người dùng → Nội dung khác (báo cáo nhập vào) | Chức năng app | Có | Không |

Không thu thập vị trí, danh bạ, định danh quảng cáo; không dùng SDK phân tích.

**Mô tả mẫu:**

> CASA Manager giúp chi nhánh ngân hàng theo dõi số dư tiền gửi thanh toán. Nhập báo cáo Excel hoặc CSV mỗi tháng, ứng dụng tự lọc tài khoản thanh toán, kiểm tra dòng lỗi và dòng trùng, rồi tổng hợp: CASA cuối kỳ theo cán bộ, biến động so với tháng trước, 10 khách hàng biến động lớn nhất và có số dư lớn nhất. Xuất báo cáo Excel, PDF hoặc poster và chia sẻ ngay từ iPhone. Phân quyền ba cấp: quản trị, quản lý, cán bộ — mỗi cán bộ chỉ xem khách hàng của mình. Ứng dụng dành cho người được đơn vị cấp tài khoản.

---

## 5. Kiểm thử trước khi nộp

**Trên TestFlight, iPhone thật và iPad thật:**

- [ ] Mở app lần đầu khi tắt mạng: giao diện, font tiếng Việt hiện đúng
- [ ] Nhập file Excel từ app Tệp và từ Zalo/Mail; file CSV có dấu tiếng Việt
- [ ] File có dòng lỗi, dòng trùng, GL khác 421100000 → báo đúng, không nhập
- [ ] Đăng nhập ADMIN / MANAGER / STAFF: STAFF không thấy khách của người khác (kiểm cả bằng gọi API trực tiếp)
- [ ] Xuất Excel, PDF, poster → bảng Chia sẻ → Lưu vào Tệp mở được
- [ ] Xoay ngang iPad, chia đôi màn hình; tai thỏ không che chữ
- [ ] Hết phiên đăng nhập → quay về màn hình đăng nhập, không mất dữ liệu đã nhập
- [ ] Yêu cầu xoá tài khoản chạy hết luồng
- [ ] Chế độ tối hiển thị đọc được
- [ ] Không còn nút/nhãn “chế độ thử”, không còn số liệu DEMO trong bản phát hành thật

**Tự động (Claude chạy mỗi lần sửa):** `node --check`, Playwright cho các luồng nhập–báo cáo–xuất, bộ test RLS của Supabase.

---

## 6. Rủi ro bị từ chối và cách xử lý

| Mục Apple | Lý do có thể bị từ chối | Phòng tránh |
|---|---|---|
| 3.2 Business | App chỉ cho một tổ chức mà chọn phát hành công khai | Chọn TestFlight hoặc Custom App (mục 1.1) |
| 5.2.1 Sở hữu trí tuệ | Dùng tên/logo TPBank không có giấy phép | Tên trung tính hoặc có văn bản cho phép (mục 1.2) |
| 2.1 Đầy đủ thông tin | Không đăng nhập được để duyệt | Tài khoản demo + dữ liệu DEMO + hướng dẫn |
| 4.2 Tính năng tối thiểu | Chỉ là trang web bọc lại | Tính năng iOS ở mục 2; ghi rõ trong ghi chú |
| 5.1.1 Quyền riêng tư | Thiếu chính sách, thiếu xoá tài khoản | Trang `site/`, màn hình Tài khoản (2.5) |

---

## 7. Sau khi phát hành

- Build lại ít nhất mỗi 90 ngày nếu dùng TestFlight (bản cũ hết hạn).
- Mỗi lần sửa bản Claude: chạy `python3 scripts/build_www.py`, kiểm tra, push → Codemagic build bản mới.
- Theo dõi email của Apple về yêu cầu Xcode/SDK mới; `codemagic.yaml` dùng `xcode: latest`.
- Gia hạn Apple Developer Program hằng năm.

## Việc bạn cần làm ngay

1. Chọn kênh phát hành (1.1) và tên app/Bundle ID (1.2).
2. Hỏi chi nhánh về việc lưu dữ liệu khách hàng trên máy chủ (1.3) — Claude soạn sẵn tờ trình nếu cần.
3. Làm bước 1–4 ở mục 3 (Apple + Codemagic).
4. Tạo Supabase project (vùng Singapore) và gửi Claude Project URL + khoá publishable (không gửi khoá service_role).
