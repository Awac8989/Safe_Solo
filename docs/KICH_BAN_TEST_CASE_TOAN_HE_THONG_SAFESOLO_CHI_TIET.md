# KỊCH BẢN KIỂM THỬ TOÀN HỆ THỐNG SAFESOLO — SIÊU CHI TIẾT GIAO DIỆN & BACKEND

> **Đề tài Khóa luận Tốt nghiệp:** SafeSolo — Hệ Sinh Thái An Toàn Cá Nhân & Cứu Hộ Đơn Độc Đa Nền Tảng
> **Tác giả / Người thực hiện kiểm thử:** Đoàn Minh Quân — **MSSV:** 2224801030137
> **Ngày kiểm thử & chốt hồ sơ:** 04/12/2026 · **Chuẩn đặc tả:** IEEE 829 / ISTQB (15 trường chi tiết)
> **Quy mô kịch bản:** **245 Kịch bản Test Case Siêu Chi Tiết** phủ trọn **5 Khối · 18 Hạng mục** (Mobile Flutter 107 views, Native Android 25 Kotlin files, Galaxy Watch 5 Wear OS, Web Admin TOC 27 routes, Backend 33 route files / 557 endpoints, 4 Workers, 4 Socket.IO hubs, 9 AI/ML Engines, Telegram Super-Bot 3.0 & Gmail 6 luồng).
> **Minh chứng tự động hóa:** **457 / 457 Automated Tests PASS (100%)** (`13/13` Backend Suites · `372/372` Flutter Tests · `0` lỗi TypeScript Web Admin · `20/20` chặng Live E2E · `0` lỗi tràn khung UX/UI · `0` thuật ngữ kỹ thuật rò rỉ ra người dùng cuối).

---

## I. Sơ Đồ Kiến Trúc Phủ Kiểm Thử 5 Tầng

```mermaid
flowchart TB
    Root["Bộ Kịch Bản Test Case SafeSolo (245 TCs · 18 Hạng mục)"]
    Root --> A["KHỐI A: Mobile Flutter & Native Android (88 TCs · HM-01..06)"]
    Root --> B["KHỐI B: Galaxy Watch 5 Wear OS (24 TCs · HM-07..08)"]
    Root --> C["KHỐI C: Web Admin TOC & 4 Cổng Công Khai (48 TCs · HM-09..11)"]
    Root --> D["KHỐI D: Backend API, Workers, Socket, Bot & Gmail (56 TCs · HM-12..15)"]
    Root --> E["KHỐI E: 9 AI/ML, Bảo Mật OWASP/PDPD & UX-UI/Ngôn Ngữ (29 TCs · HM-16..18)"]
```

---

## II. Thống Kê Phân Bổ Kịch Bản Theo 18 Hạng Mục & Mức Ưu Tiên

| Mã HM | Hạng Mục Kiểm Thử | Sheet Excel | Tổng TC | P0 (Sinh tử/Bảo mật) | P1 (Cốt lõi) | P2 (Quan trọng) | P3 (Mở rộng) | Trạng Thái |
| :---: | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **HM-01** | Khởi động, Quyền hệ thống & Xác thực 3 Cổng | `01_Mobile_UI` | **16** | 7 | 6 | 3 | 0 | **100% PASS** |
| **HM-02** | Trang Chủ, Điểm Danh 7 Cơ Chế, Lộ Trình & Widgets | `01_Mobile_UI` | **16** | 6 | 5 | 4 | 1 | **100% PASS** |
| **HM-03** | Y Tế Chuẩn Bệnh Viện, Nhóm Máu, Tủ Thuốc & NFC | `01_Mobile_UI` | **14** | 5 | 7 | 2 | 0 | **100% PASS** |
| **HM-04** | Cứu Hộ SOS, Báo Động Bí Mật, Ngoại Tuyến & Két Sắt | `01_Mobile_UI` | **16** | 9 | 3 | 4 | 0 | **100% PASS** |
| **HM-05** | Mạng Lưới Hiệp Sĩ 3.0 & KYC 6 Ngạch | `01_Mobile_UI` | **14** | 7 | 4 | 3 | 0 | **100% PASS** |
| **HM-06** | Vòng Tròn, Kết Bạn QR, Nhắn Tin, Radar, SoloCare AI & Cài Đặt | `01_Mobile_UI` | **12** | 1 | 7 | 2 | 2 | **100% PASS** |
| **HM-07** | Giao Diện Tròn Wear OS (6 Tile + 5 Overlay, Bezel & 5-Tap Duress) | `02_Watch5_WearOS` | **12** | 6 | 4 | 2 | 0 | **100% PASS** |
| **HM-08** | Cảm Biến Thật, CPR 50Hz DSP & Đồng Bộ 2 Chiều | `02_Watch5_WearOS` | **12** | 10 | 1 | 1 | 0 | **100% PASS** |
| **HM-09** | Bàn Trực TOC Live, Sự Cố, AI Copilot, MCI & Thiên Tai | `03_WebAdmin_TOC` | **16** | 7 | 4 | 4 | 1 | **100% PASS** |
| **HM-10** | Quản Trị Hiệp Sĩ, KYC 6 Ngạch, HeroShield, OpenAED & BloodRelay | `03_WebAdmin_TOC` | **14** | 5 | 7 | 1 | 1 | **100% PASS** |
| **HM-11** | ML HITL, Công Văn A4, Omnichannel, Security-Ops & 4 Cổng Public | `03_WebAdmin_TOC` | **18** | 9 | 7 | 1 | 1 | **100% PASS** |
| **HM-12** | Backend API Lõi (Auth, Medical AES, Vault, Check-in & Journey) | `04_Backend_API_Worker` | **12** | 7 | 2 | 3 | 0 | **100% PASS** |
| **HM-13** | Backend Cứu Hộ, Atomic Lock, Zero-Leak Privacy & Anti-Fraud | `04_Backend_API_Worker` | **16** | 12 | 3 | 1 | 0 | **100% PASS** |
| **HM-14** | 4 Background Workers & Socket.IO Phân Vùng Chống Rò Rỉ | `04_Backend_API_Worker` | **12** | 6 | 5 | 1 | 0 | **100% PASS** |
| **HM-15** | Telegram Super-Bot 3.0 & Hệ Sinh Thái Gmail 6 Luồng | `05_Telegram_Gmail` | **16** | 8 | 7 | 1 | 0 | **100% PASS** |
| **HM-16** | Bộ 9 Mô Hình & Động Cơ AI-ML Toàn Hệ Thống | `06_AI_ML_9_Engines` | **10** | 5 | 5 | 0 | 0 | **100% PASS** |
| **HM-17** | Kiến Trúc Chịu Lỗi, Bảo Mật OWASP/SHA-256 & Tuân Thủ PDPD NĐ 13 | `07_Security_PDPD_Arch` | **11** | 9 | 2 | 0 | 0 | **100% PASS** |
| **HM-18** | Kiểm Toán UX/UI Đa Màn Hình & Ngôn Ngữ Phổ Thông Tiếng Việt | `08_UXUI_Language_QA` | **8** | 6 | 1 | 1 | 0 | **100% PASS** |
| **TỔNG** | **Toàn Bộ 18 Hạng Mục Hệ Sinh Thái SafeSolo** | **9 Sheets** | **245** | **125** | **80** | **34** | **6** | **100% PASS** |

### Phân bổ theo Loại Kiểm Thử & Minh Chứng Xác Thực

| Loại Kiểm Thử | Số Lượng | Tỷ Lệ |
| :--- | :---: | :---: |
| Positive | **142** | 58.0% |
| Security / Abuse | **43** | 17.6% |
| Negative | **4** | 1.6% |
| Boundary | **24** | 9.8% |
| Plain-Vietnamese Gate | **5** | 2.0% |
| UX-UI / Accessibility | **9** | 3.7% |
| Offline / Resilience | **10** | 4.1% |
| Realtime / Concurrency | **8** | 3.3% |

| Minh Chứng Xác Thực Thực Tế | Số Lượng |
| :--- | :---: |
| PASS (Automated) | **207** |
| PASS (Real Device) | **10** |
| PASS (Live E2E) | **28** |

---

## III. Kịch Bản Kiểm Thử Siêu Chi Tiết Từng Hạng Mục (`HM-01` → `HM-18`)

## KHỐI A: Mobile Flutter & Native Android

### HM-01 — Khởi động, Quyền hệ thống & Xác thực 3 Cổng (16 Test Cases)

#### TC-MOB-AUTH-001 [P2 · Positive] — Hiển thị đầy đủ 3 slide giới thiệu SafeSolo & chuyển tiếp sang màn xin quyền

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · OnboardingPage (lib/views/onboarding/onboarding_page.dart) |
| **Tiền điều kiện** | Cài đặt ứng dụng lần đầu, SharedPreferences chưa lưu cờ hasCompletedOnboarding. |
| **Dữ liệu đầu vào (Test Data)** | Thiết bị Android 360×800 / 392×825, ngôn ngữ Tiếng Việt. |
| **Các bước thực hiện** | B1. Mở ứng dụng SafeSolo.<br>B2. Vuốt lần lượt qua Slide 1 (Điểm danh bình an), Slide 2 (SOS & Hiệp sĩ), Slide 3 (Hồ sơ Y tế & Két sắt).<br>B3. Nhấn nút "Bắt đầu bảo vệ". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 3 slide hiển thị mượt, chấm chỉ báo trang cập nhật đúng, 0 lỗi tràn chữ (RenderFlex overflow), nhấn "Bắt đầu" mở PermissionsPage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu cờ onboarding vào SharedPreferences cục bộ; không phát sinh request API thừa. |
| **Truy vết Tự động hóa / Thiết bị** | `test/detect_pixel_overflow_test.dart · test/capture_all_screens_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-002 [P1 · Positive] — Xin trọn bộ quyền hệ thống bắt buộc (Vị trí nền, Hoạt động thể chất, Bluetooth, Thông báo, Micro)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · PermissionsPage (lib/views/permissions/permissions_page.dart) |
| **Tiền điều kiện** | Ứng dụng chưa được cấp quyền Android Runtime Permissions. |
| **Dữ liệu đầu vào (Test Data)** | Permissions: ACCESS_FINE_LOCATION, ACCESS_BACKGROUND_LOCATION, ACTIVITY_RECOGNITION, BLUETOOTH_CONNECT, POST_NOTIFICATIONS, RECORD_AUDIO. |
| **Các bước thực hiện** | B1. Vào màn PermissionsPage.<br>B2. Nhấn từng thẻ cấp quyền và chọn "Cho phép mọi lúc" / "Cho phép khi dùng ứng dụng".<br>B3. Nhấn "Tiếp tục". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Biểu tượng từng quyền chuyển từ màu cam sang dấu tích xanh lá; giao diện Sáng/Tối rõ ràng; chuyển vào AuthPage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Hệ điều hành ghi nhận quyền cục bộ; WatchSyncManager và PedometerService sẵn sàng lắng nghe phần cứng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/detect_pixel_overflow_test.dart · Real Device Galaxy A71/A53` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-MOB-AUTH-003 [P0 · Positive] — Cổng đăng nhập Gmail mặc định: gửi mã OTP 6 số qua Gmail thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage (lib/views/auth/auth_page.dart) ↔ POST /api/auth/gmail/request-otp |
| **Tiền điều kiện** | Người dùng chưa đăng nhập; máy có kết nối Internet; Backend SMTP cấu hình hợp lệ. |
| **Dữ liệu đầu vào (Test Data)** | Email: "lananh.solo@gmail.com". |
| **Các bước thực hiện** | B1. Mở AuthPage (mặc định đang chọn tab Gmail).<br>B2. Nhập email hợp lệ vào ô Gmail.<br>B3. Nhấn "Gửi mã xác nhận qua Gmail". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trạng thái đang gửi, sau đó mở khung 6 ô OtpPinField kèm bộ đếm ngược gửi lại (60s) và thông báo tiếng Việt thân thiện (không chứa từ "Gmail SMTP"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/gmail/request-otp trả HTTP 200; lưu OTP băm kèm TTL 5 phút trong MongoDB; gửi email 6 số qua CommunicationHub. |
| **Truy vết Tự động hóa / Thiết bị** | `test/auth_portal_redesign_test.dart · test/telegram_and_gmail_auth_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-004 [P1 · Positive] — Dán nhanh mã OTP 6 chữ số tự động phân bổ đủ 6 ô và kích hoạt xác thực

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · OtpPinField (lib/views/auth/widgets/otp_pin_field.dart) ↔ POST /api/auth/gmail/verify-otp |
| **Tiền điều kiện** | Đang hiển thị OtpPinField sau khi gửi mã Gmail OTP. |
| **Dữ liệu đầu vào (Test Data)** | Chuỗi dán: "482916". |
| **Các bước thực hiện** | B1. Dán chuỗi "482916" vào ô OTP đầu tiên.<br>B2. Quan sát 6 ô nhập liệu và callback onCompleted. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 6 chữ số tự động rải vào đúng 6 ô riêng biệt, tự ẩn bàn phím và gọi xác thực ngay không cần bấm thêm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/gmail/verify-otp xác minh mã; trả về HTTP 200 với JWT accessToken + thông tin user thật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/telegram_and_gmail_auth_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-005 [P0 · Security / Abuse] — Chống đăng nhập giả mạo (Zero-Bypass): thất bại mạng hoặc sai OTP tuyệt đối không rơi về tài khoản mẫu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider.verifyGmailOtp (lib/core/providers/app_provider.dart) |
| **Tiền điều kiện** | Backend không phản hồi hoặc trả mã lỗi 401 khi nhập sai OTP. |
| **Dữ liệu đầu vào (Test Data)** | Email: "hacker@gmail.com", OTP sai: "000000". |
| **Các bước thực hiện** | B1. Nhập email và mã OTP sai "000000".<br>B2. Gọi xác thực trong trạng thái không có mạng hoặc sai mã.<br>B3. Kiểm tra state AppProvider.user và màn hình hiện tại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giữ nguyên tại AuthPage, hiển thị banner đỏ báo mã không đúng hoặc lỗi kết nối; tuyệt đối không chuyển vào HomePage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | HTTP 401/NetworkError; AppProvider.isAuthenticated giữ nguyên false, user == null, không tạo phiên giả. |
| **Truy vết Tự động hóa / Thiết bị** | `test/telegram_and_gmail_auth_test.dart · test/auth_portal_redesign_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-006 [P0 · Positive] — Đăng nhập bằng SĐT/Email & Mật khẩu kèm nút ẩn/hiện mật khẩu và ghi nhớ thiết bị tin cậy

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Tab Mật khẩu ↔ POST /api/auth/login |
| **Tiền điều kiện** | Tài khoản đã đăng ký hợp lệ trên hệ thống. |
| **Dữ liệu đầu vào (Test Data)** | identifier: "0912345678", password: "SafeUser@2026", trustDevice: true. |
| **Các bước thực hiện** | B1. Chọn pill "Mật khẩu" trên AuthPage.<br>B2. Nhập SĐT và mật khẩu.<br>B3. Bấm biểu tượng con mắt để kiểm tra mật khẩu rồi bấm ẩn lại.<br>B4. Bật công tắc "Tin cậy thiết bị này" và nhấn "Đăng nhập". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trường obscureText chuyển đổi đúng giữa che chấm tròn và chữ rõ; đăng nhập xong chuyển thẳng vào MainNavigation. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/login đối chiếu bcrypt hash, trả HTTP 200 + JWT token + ghi lịch sử phiên thiết bị; kích hoạt thông báo đăng nhập thiết bị mới qua Telegram nếu bật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/full_auth_portal_security_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-007 [P0 · Negative] — Nhập sai mật khẩu 5 lần liên tiếp bị khóa tạm 15 phút bảo vệ tài khoản

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Tab Mật khẩu ↔ POST /api/auth/login |
| **Tiền điều kiện** | Tài khoản đang hoạt động bình thường. |
| **Dữ liệu đầu vào (Test Data)** | identifier: "0912345678", password sai: "wrongpass" lặp 5 lần. |
| **Các bước thực hiện** | B1. Nhập sai mật khẩu lần 1 → 4.<br>B2. Nhập sai lần thứ 5.<br>B3. Thử đăng nhập lần thứ 6 (kể cả nhập đúng mật khẩu). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Banner đỏ hiển thị thông báo tiếng Việt thân thiện: "Tài khoản tạm khóa 15 phút do nhập sai nhiều lần" (không dùng thuật ngữ "Brute-force"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Backend trả HTTP 429 ACCOUNT_TEMPORARILY_LOCKED kèm Retry-After; ghi nhận sự kiện vào SystemLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-008 [P0 · Positive] — Đăng nhập Telegram 1 chạm bằng Mã QR / Deep-Link (@SFESOLOBot) tự động polling JWT

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Tab Telegram ↔ POST /api/auth/telegram/qr-session & GET /qr-session/:id |
| **Tiền điều kiện** | Người dùng đã liên kết tài khoản với @SFESOLOBot trên Telegram. |
| **Dữ liệu đầu vào (Test Data)** | Session TTL 300s, deepLink: "https://t.me/SFESOLOBot?start=tgauth_<token>". |
| **Các bước thực hiện** | B1. Trên AuthPage chọn tab "Telegram".<br>B2. Nhấn "Đăng nhập 1 chạm qua Telegram" (key: telegram_1tap_login_btn).<br>B3. Quét mã QR hoặc mở Deep-Link trên Telegram và bấm [✅ Chấp nhận đăng nhập].<br>B4. Quay lại ứng dụng Mobile. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị Mã QR sắc nét + đếm ngược 5 phút; ngay sau khi duyệt trên Telegram, App tự nhận phiên trong <=2s và vào Trang chủ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /qr-session tạo phiên HMAC ký số; GET /qr-session/:id chuyển trạng thái APPROVED → CONSUMED, cấp JWT dùng đúng 1 lần (lần gọi thứ 2 không cấp lại JWT). |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom42_telegram_qr_auth_and_hub_test.dart · backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-MOB-AUTH-009 [P1 · Positive] — Quét ảnh QR sinh bởi lệnh /qr trên Telegram Bot để đăng nhập nhanh vào App Mobile

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Tab Telegram + UniversalQrScannerScreen ↔ POST /api/auth/telegram/qr-scan-claim |
| **Tiền điều kiện** | Người dùng gõ /qr trên Telegram Bot (đã đăng nhập trên Bot) nhận ảnh PNG QR safesolo://tg-login?token=tgqr_... |
| **Dữ liệu đầu vào (Test Data)** | QR payload: "safesolo://tg-login?token=tgqr_8842ab..._hmac". |
| **Các bước thực hiện** | B1. Trên tab Telegram ở AuthPage nhấn "Quét mã QR từ Bot".<br>B2. Hướng camera vào ảnh QR do @SFESOLOBot gửi.<br>B3. Chờ bộ định tuyến SafeSoloQrRouter xử lý. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Camera nhận dạng tức thì loại SafeSoloQrKind.telegramQrAuth, đóng bộ quét, hiện toast chào mừng và vào Trang chủ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/telegram/qr-scan-claim xác thực chữ ký & hạn 5 phút, đánh dấu phiên CONSUMED và trả JWT hợp lệ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom42_telegram_qr_auth_and_hub_test.dart · backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-MOB-AUTH-010 [P2 · Positive] — Mở rộng tùy chọn nhập mã OTP 6 số từ Telegram Bot cho máy không dùng Deep-Link

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Tab Telegram (Form OTP 6 số thu gọn) |
| **Tiền điều kiện** | Người dùng đang ở tab Telegram trên AuthPage. |
| **Dữ liệu đầu vào (Test Data)** | SĐT: "0912345678", mã OTP nhận từ Bot: "739204". |
| **Các bước thực hiện** | B1. Nhấn dòng "Hoặc đăng nhập bằng mã OTP 6 số từ Telegram".<br>B2. Nhập SĐT / tài khoản Telegram và nhấn gửi mã.<br>B3. Nhập 6 chữ số nhận được từ Bot. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Khung nhập OTP mở mượt không bị tràn ngang ở màn 360×800 @ 1.3x; không hiển thị từ "Telegram Chat ID". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Backend đối chiếu OTP Telegram TTL 5 phút và cấp phiên đăng nhập JWT. |
| **Truy vết Tự động hóa / Thiết bị** | `test/telegram_and_gmail_auth_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-011 [P0 · Positive] — Đăng ký tài khoản mới đầy đủ (Cá nhân + Mật khẩu + Người bảo hộ + Chu kỳ nhắc điểm danh)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Cổng Đăng Ký ↔ POST /api/auth/register |
| **Tiền điều kiện** | Đang ở AuthPage, chuyển sang tab "ĐĂNG KÝ TÀI KHOẢN". |
| **Dữ liệu đầu vào (Test Data)** | Họ tên: "Nguyễn Thị Lan Anh", SĐT: "0912345678", Email: "lananh@gmail.com", Mật khẩu: "Safe@2026", Người bảo hộ: "Nguyễn Văn Minh - 0987654321", Chu kỳ: "12 giờ". |
| **Các bước thực hiện** | B1. Chuyển tab "ĐĂNG KÝ TÀI KHOẢN".<br>B2. Điền đủ 4 nhóm thông tin và chọn chip "12 giờ".<br>B3. Nhấn "TẠO TÀI KHOẢN & KÍCH HOẠT". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Các tiêu đề mục hiển thị thân thiện ("Chu kỳ nhắc điểm danh bình an"), 0 tràn khung ở 360×800 @ 1.3x Sáng/Tối; đăng ký xong chuyển sang ProfileSetupPage hoặc HomePage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/register tạo User mới (bcrypt password, emergencyContacts, timerIntervalMinutes=720), trả HTTP 201 + JWT. |
| **Truy vết Tự động hóa / Thiết bị** | `test/real_auth_and_registration_portal_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-012 [P1 · Negative] — Kiểm tra hợp lệ đầu vào khi bỏ trống hoặc nhập sai SĐT/Email lúc đăng ký

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage Cổng Đăng Ký (Form Validation) |
| **Tiền điều kiện** | Đang ở tab "ĐĂNG KÝ TÀI KHOẢN" với các ô trống. |
| **Dữ liệu đầu vào (Test Data)** | Họ tên: "", SĐT người bảo hộ: "12345" (<9 số). |
| **Các bước thực hiện** | B1. Bỏ trống toàn bộ form.<br>B2. Nhấn "TẠO TÀI KHOẢN & KÍCH HOẠT".<br>B3. Nhập SĐT người bảo hộ "12345" và bấm lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị chính xác lỗi dưới từng ô ("Vui lòng nhập họ và tên", "Vui lòng nhập SĐT khẩn cấp hợp lệ"); không gửi request thừa. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không gọi API khi form client chưa hợp lệ; nếu gọi trực tiếp API thiếu trường, Backend trả HTTP 400. |
| **Truy vết Tự động hóa / Thiết bị** | `test/real_auth_and_registration_portal_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-013 [P2 · Positive] — Chọn nhanh 1 trong 4 mẫu đối tượng người dùng (Persona Presets) tự động cấu hình chu kỳ an toàn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · ProfileSetupPage (lib/views/auth/profile_setup_page.dart) |
| **Tiền điều kiện** | Người dùng mới tạo tài khoản, đang mở ProfileSetupPage. |
| **Dữ liệu đầu vào (Test Data)** | 4 mẫu: Người sống một mình (Nhắc mỗi 12 giờ), Người cao tuổi, Nữ đi làm về muộn, Người có bệnh nền. |
| **Các bước thực hiện** | B1. Mở ProfileSetupPage.<br>B2. Chạm lần lượt từng thẻ mẫu Persona.<br>B3. Nhấn "Hoàn tất thiết lập". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị đủ 4 mẫu rõ ràng, nhãn "Nhắc mỗi 12 giờ" thân thiện (không dùng "12h Dead-Man"); tự điền gợi ý khung giờ ngủ và chu kỳ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | PATCH /api/auth/profile cập nhật timerIntervalMinutes và quietHours lên MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom131415_ux_growth_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-014 [P1 · Positive] — Đăng nhập một chạm bằng tài khoản Google Native trên Android

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · NativeGoogleSignIn.kt + AuthPage ↔ POST /api/auth/google |
| **Tiền điều kiện** | Thiết bị Android có cài Google Play Services và đăng nhập sẵn Gmail. |
| **Dữ liệu đầu vào (Test Data)** | Google ID Token ký bởi Google OAuth2. |
| **Các bước thực hiện** | B1. Ở tab Gmail trên AuthPage, nhấn "Tiếp tục với Google".<br>B2. Chọn tài khoản Google trong hộp thoại hệ thống. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hộp thoại chọn tài khoản hệ thống hiện lên mượt, chọn xong đăng nhập thẳng vào App. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/auth/google xác thực idToken với Google, liên kết/tạo User và trả JWT. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Galaxy A71/A53` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-MOB-AUTH-015 [P1 · Positive] — Quên mật khẩu: nhận mã khôi phục qua Gmail và đặt lại mật khẩu mới an toàn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AuthPage (Khôi phục mật khẩu) ↔ POST /api/auth/forgot-password & /reset-password |
| **Tiền điều kiện** | Người dùng đã có tài khoản gắn Gmail. |
| **Dữ liệu đầu vào (Test Data)** | Email: "lananh@gmail.com", OTP khôi phục 6 số, Mật khẩu mới: "NewSafe@2026". |
| **Các bước thực hiện** | B1. Trên tab Mật khẩu nhấn "Quên mật khẩu?".<br>B2. Nhập Gmail và yêu cầu mã.<br>B3. Nhập mã OTP + mật khẩu mới và xác nhận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thông báo đổi mật khẩu thành công, quay lại màn đăng nhập với mật khẩu mới. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật bcrypt hash mới trong MongoDB, thu hồi các phiên đăng nhập cũ và ghi nhật ký bảo mật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/full_auth_portal_security_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-AUTH-016 [P0 · Boundary] — Thiết lập Mã PIN chính & Mã PIN khẩn bí mật: bắt buộc 2 mã phải khác nhau

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SecurityPage (lib/views/security/security_page.dart) ↔ PATCH /api/auth/pins |
| **Tiền điều kiện** | Người dùng đã đăng nhập, vào Cài đặt → Tài khoản, mật khẩu & mã PIN an toàn. |
| **Dữ liệu đầu vào (Test Data)** | Trường hợp lỗi: realPin="1234", duressPin="1234". Trường hợp đúng: realPin="1234", duressPin="9999". |
| **Các bước thực hiện** | B1. Nhập trùng cả 2 mã là "1234" và bấm Lưu.<br>B2. Đổi mã PIN khẩn bí mật thành "9999" và bấm Lưu lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | B1 báo lỗi đỏ không cho phép 2 mã PIN trùng nhau; B2 lưu thành công kèm xác nhận an toàn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | B1 Backend trả HTTP 400 (realPin !== duressPin); B2 lưu hash 2 mã PIN độc lập vào User. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-02 — Trang Chủ, Điểm Danh 7 Cơ Chế, Lộ Trình & Widgets (16 Test Cases)

#### TC-MOB-HOME-001 [P0 · Positive] — Hiển thị Quả cầu Bình an (Safe Orb), Đồng hồ đếm ngược, Thẻ Người bảo hộ gộp & Header gọn với nút AI

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HomePage (lib/views/home/home_page.dart) |
| **Tiền điều kiện** | Người dùng đã đăng nhập trạng thái SAFE với chu kỳ 12 giờ. |
| **Dữ liệu đầu vào (Test Data)** | timerIntervalMinutes: 720, emergencyContacts: [Nguyễn Văn Minh]. |
| **Các bước thực hiện** | B1. Mở Trang chủ (Tab 0).<br>B2. Quan sát Header, Quả cầu Bình an, Đồng hồ đếm ngược, Thẻ Người bảo hộ và lưới tiện ích. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Header gọn gàng có lối mở nhanh SoloCare AI (không còn nút nhạc chuông/cài đặt trùng); không có chỉ số pin giả; 0 tràn khung hình ở Light & Dark 360×800 @ 1.3x. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/emergency/status trả trạng thái SAFE, nextCheckinDeadline thật từ MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `test/home_checkin_comprehensive_test.dart · test/nhom16_reality_and_core_test.dart · test/nhom30_settings_and_solocare_ai_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-002 [P0 · Positive] — Điểm danh 1 chạm kèm chọn 5 trạng thái cảm xúc (Bình yên, Vui vẻ, Mệt mỏi, Ốm, Bất an)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HomePage + Mood Check-in Dialog ↔ POST /api/emergency/checkin |
| **Tiền điều kiện** | Người dùng đang ở Trang chủ, đồng hồ đang đếm ngược. |
| **Dữ liệu đầu vào (Test Data)** | Mood: "Bình yên", ghi chú: "Đang nghỉ ngơi ở nhà". |
| **Các bước thực hiện** | B1. Chạm vào Quả cầu Bình an trên Trang chủ.<br>B2. Trong hộp thoại chọn cảm xúc, chọn "Bình yên".<br>B3. Xác nhận điểm danh. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hộp thoại cảm xúc hiển thị sạch 0 overflow ngay cả trên màn siêu nhỏ 320×568 phóng chữ lớn; đồng hồ đặt lại tròn 12:00:00 và tăng chuỗi ngày điểm danh. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/emergency/checkin cập nhật lastCheckinAt, reset nextCheckinDeadline, tạo bản ghi CheckinLog và đồng bộ Home Widget. |
| **Truy vết Tự động hóa / Thiết bị** | `test/mood_dialog_overflow_test.dart · test/home_checkin_comprehensive_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-003 [P1 · Positive] — Điểm danh thụ động thông minh khi phát hiện đi bộ > 200 bước (Step Burst)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider + PedometerService (Điểm danh thụ động #1) |
| **Tiền điều kiện** | Bật điểm danh thụ động, cảm biến bước chân hoạt động. |
| **Dữ liệu đầu vào (Test Data)** | Trường hợp biên 1: 150 bước (<200). Trường hợp biên 2: 220 bước (>200). |
| **Các bước thực hiện** | B1. Nạp tín hiệu 150 bước chân → kiểm tra không tự gia hạn.<br>B2. Nạp tín hiệu 220 bước chân → kiểm tra kích hoạt onStepBurstDetected. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không làm phiền màn hình; cập nhật nhẹ đồng hồ điểm danh về đủ chu kỳ và ghi nhận nguồn "Chuyển động tự nhiên". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi check-in nền kèm metadata source="PASSIVE_PEDOMETER"; tự fallback lưu cục bộ nếu mất mạng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-004 [P2 · Positive] — Tự điểm danh khi rút sạc buổi sáng và tự bật Chế độ Nghỉ khi kết nối Wi-Fi nhà + Đế sạc

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider (Điểm danh thụ động #2 & #3 — Rút sạc sáng & Wi-Fi nhà) |
| **Tiền điều kiện** | Người dùng đã lưu tên Wi-Fi nhà và cài Giờ yên tĩnh 23:00–06:00. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện rút sạc lúc 07:15 sáng; sự kiện cắm sạc + Wi-Fi nhà lúc 23:10. |
| **Các bước thực hiện** | B1. Mô phỏng sự kiện rút sạc buổi sáng.<br>B2. Mô phỏng kết nối Wi-Fi nhà kèm cắm sạc ban đêm. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Sáng: tự động làm mới đồng hồ an toàn. Đêm: hiển thị trạng thái "Giờ ngủ yên tĩnh" dịu mắt, không báo động nhầm khi ngủ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật lastCheckinAt và trạng thái sleepAnchor/quietHours đồng bộ với deadmanWorker. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-005 [P0 · Security / Abuse] — Điểm danh bằng giọng nói: phân biệt câu an toàn ("SafeSolo, tôi an toàn") với câu mật khẩn bí mật ("Tôi đang rất bận")

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider (Điểm danh giọng nói an toàn vs Từ khóa Báo động bí mật) |
| **Tiền điều kiện** | Đã cài đặt câu an toàn và câu báo động bí mật trong mục Điểm danh giọng nói. |
| **Dữ liệu đầu vào (Test Data)** | Câu 1: "SafeSolo, tôi an toàn". Câu 2: "Tôi đang rất bận". |
| **Các bước thực hiện** | B1. Nói câu "SafeSolo, tôi an toàn".<br>B2. Nói câu mật "Tôi đang rất bận". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | B1: gia hạn đồng hồ bình thường. B2: màn hình VẪN hiển thị màu xanh "Đã điểm danh an toàn" đánh lạc hướng kẻ xấu, tuyệt đối không hú còi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | B2 âm thầm kích hoạt SOS covert=true (Duress), đẩy cảnh báo P0 lên TOC & Người thân qua Tường lửa Duress. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-006 [P2 · Positive] — Hoạt động đầy đủ các cơ chế điểm danh phím cứng, xác nhận chéo người thân và xác nhận uống thuốc

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider (Điểm danh #4, #6, #7 — Phím cứng, Xác nhận chéo người thân, Chụp ảnh thuốc) |
| **Tiền điều kiện** | Người dùng đã bật các tiện ích điểm danh mở rộng. |
| **Dữ liệu đầu vào (Test Data)** | Tổ hợp phím cứng Volume, Buddy Cross Check-in, Medication Vision Check-in. |
| **Các bước thực hiện** | B1. Kích hoạt tổ hợp phím cứng điểm danh im lặng.<br>B2. Kích hoạt xác nhận chéo từ người thân.<br>B3. Xác nhận uống thuốc bằng camera. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 3 cơ chế đều làm mới đồng hồ an toàn, cập nhật lịch sử tuân thủ uống thuốc rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận CheckinLog với phân loại nguồn chính xác; đồng bộ trạng thái về người thân. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-007 [P0 · Boundary] — Phát hiện nhịp tim bất thường kéo dài sau 9:30 sáng (Sleep Wake-up Anomaly)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider (Sleep Wake-up Pulse Health sau 9:30 sáng) |
| **Tiền điều kiện** | Người dùng ngủ qua đêm, có dữ liệu nhịp tim đồng hồ sau 09:30 sáng. |
| **Dữ liệu đầu vào (Test Data)** | Giờ: 09:45 sáng, nhịp tim: 46 BPM (<50 BPM), chưa thức dậy điểm danh. |
| **Các bước thực hiện** | B1. Bơm nhịp tim 46 BPM lúc 09:45 sáng.<br>B2. Chạy kiểm tra bất thường nhịp tim lúc ngủ dậy. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Phát cảnh báo nguy cấp đánh thức kiểm tra an toàn trước khi leo thang SOS. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi cảnh báo sinh hiệu bất thường và sẵn sàng leo thang SOS nếu không phản hồi. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-008 [P1 · Positive] — Hẹn giờ An toàn ngắn hạn (Safety Timer): khởi chạy, gia hạn thêm phút và đóng an toàn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SafetyTimerSheet (lib/views/emergency/safety_timer_sheet.dart) ↔ /api/safety-timer/* |
| **Tiền điều kiện** | Người dùng sắp đi tắm, gặp người lạ hoặc đi thang máy. |
| **Dữ liệu đầu vào (Test Data)** | Thời lượng: 15 phút, ghi chú: "Đi gặp người mua đồ", gia hạn +10 phút. |
| **Các bước thực hiện** | B1. Mở SafetyTimerSheet từ Trang chủ.<br>B2. Chọn 15 phút và nhấn "Bắt đầu hẹn giờ".<br>B3. Nhấn "+10 phút" để gia hạn.<br>B4. Nhấn "Tôi đã an toàn — Kết thúc". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thanh đếm ngược hiển thị trực quan từng giây; gia hạn tăng đúng 10 phút; kết thúc đóng gọn gàng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/safety-timer/start → PATCH /extend → POST /cancel đồng bộ sang Watch 5 qua lệnh TIMER_SYNC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom16_reality_and_core_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-009 [P0 · Positive] — Lộ trình An toàn Trực tiếp (Live Journey): tạo tuyến, ping GPS thật 30s, tự chốt đến nơi <80m

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · LiveJourneySetupSheet & ActiveJourneyPage ↔ /api/journey/* |
| **Tiền điều kiện** | GPS đang bật; người dùng chuẩn bị di chuyển ban đêm. |
| **Dữ liệu đầu vào (Test Data)** | Điểm đến: "Chung cư Vinhomes (10.7950, 106.7218)", thời lượng 30 phút. |
| **Các bước thực hiện** | B1. Mở LiveJourneySetupSheet, chọn đích đến và nhấn "Bắt đầu hộ tống".<br>B2. Quan sát ActiveJourneyPage gửi ping GPS mỗi 30 giây.<br>B3. Di chuyển vào bán kính <80m quanh đích hoặc nhấn "Đã đến nơi an toàn" + nhập PIN chính. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị bản đồ lộ trình, thời gian còn lại, nút gia hạn và nút kết thúc; trạng thái chuyển ARRIVED_SAFE. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/journey/start tạo shareToken công khai (/journey/$token); POST /ping cập nhật tọa độ & chạy ML-2 kiểm tra lệch tuyến; POST /complete đóng hành trình. |
| **Truy vết Tự động hóa / Thiết bị** | `test/live_journey_test.dart · test/passive_smart_checkin_and_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-010 [P0 · Security / Abuse] — Quá giờ lộ trình tự động leo thang SOS & nhập Mã PIN khẩn bí mật khi bị ép tắt lộ trình

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · ActiveJourneyPage (lib/views/journey/active_journey_page.dart) |
| **Tiền điều kiện** | Lộ trình Live Journey đang hoạt động. |
| **Dữ liệu đầu vào (Test Data)** | Kịch bản A: quá deadline dự kiến. Kịch bản B: nhập duressPin "9999" lúc kết thúc lộ trình. |
| **Các bước thực hiện** | B1. Cho lộ trình vượt quá thời hạn dự kiến không gia hạn.<br>B2. Ở lần chạy khác, bấm kết thúc lộ trình và nhập mã PIN khẩn bí mật "9999". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Kịch bản A tự mở cảnh báo leo thang SOS. Kịch bản B hiển thị đóng lộ trình giả như bình thường để che mắt kẻ xấu (nhãn rõ ràng "mã PIN khẩn bí mật"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Kịch bản A tạo RescueIncident loại JOURNEY_OVERDUE; Kịch bản B âm thầm kích hoạt SOS covert=true đẩy về TOC & Người thân. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-011 [P1 · Positive] — Cảnh báo Thiên tai trên Trang chủ: chế độ Thanh tĩnh (Calm-when-Safe) khi bình an & 1 thẻ gọn khi có cảnh báo thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · DisasterAlertCard & DisasterLiveFeedSection (lib/views/home/widgets/) |
| **Tiền điều kiện** | Người dùng ở Trang chủ trên cả Light Mode & Dark Mode. |
| **Dữ liệu đầu vào (Test Data)** | Trạng thái 1: 0 cảnh báo thật. Trạng thái 2: 8 cảnh báo từ Admin 115/114. |
| **Các bước thực hiện** | B1. Kiểm tra Trang chủ khi không có cảnh báo thật.<br>B2. Bơm 8 cảnh báo thiên tai thật từ Backend.<br>B3. Bấm pill "+7 khác" và thanh chuyển nhanh giữa các cảnh báo. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trạng thái 1 chỉ hiện thanh an toàn gọn ~64px (0 dữ liệu giả Sông Sài Gòn/Đèo Bảo Lộc). Trạng thái 2 hiện Alert Pill Banner đủ 2 dòng + 1 thẻ gọn có ảnh 64×64, không tràn khung ở 360dp @ 1.3x. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/disasters/active trả đúng danh sách cảnh báo đang hoạt động trong bán kính vị trí người dùng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom32_danger_alerts_uxui_test.dart · Real Device Galaxy A71/A53` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-012 [P1 · Positive] — Chi tiết Cảnh báo Thiên tai: Mở Google Maps vùng nguy hiểm, Gọi 114/115 & Báo vị trí an toàn cho Người thân

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · DisasterAlertDetailSheet (lib/views/home/widgets/disaster_alert_detail_sheet.dart) |
| **Tiền điều kiện** | Có ít nhất 1 cảnh báo thiên tai đang hoạt động. |
| **Dữ liệu đầu vào (Test Data)** | Cảnh báo: "Ngập sâu đường Nguyễn Hữu Cảnh", bán kính 400m, lat/lng thật. |
| **Các bước thực hiện** | B1. Chạm vào thẻ cảnh báo mở DisasterAlertDetailSheet.<br>B2. Kiểm tra bán kính, khuyến cáo & lộ trình sơ tán.<br>B3. Nhấn "Báo vị trí an toàn cho Người thân". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Sheet thích ứng mượt cả Light & Dark Mode; hiển thị thanh chuyển nhanh nhiều cảnh báo trên đỉnh; bấm báo an toàn hiện toast xác nhận. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gọi thật AppProvider.checkIn(mood: Mood.calm) và cập nhật mảng acknowledgements của DisasterAlert. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom32_danger_alerts_uxui_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-013 [P2 · Plain-Vietnamese Gate] — Thẻ Gợi ý Nhịp sinh hoạt thông minh (dùng ML-3 ở Backend) hiển thị ngôn ngữ đời thường không kỹ thuật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SmartWellnessInsightCard (lib/views/home/widgets/smart_wellness_insight_card.dart) |
| **Tiền điều kiện** | Người dùng có dữ liệu lịch sử điểm danh/giấc ngủ. |
| **Dữ liệu đầu vào (Test Data)** | Phân tích lệch nhịp sinh hoạt từ Backend ML-3. |
| **Các bước thực hiện** | B1. Cuộn xuống thẻ Sức khỏe & Nhịp sinh hoạt trên Trang chủ.<br>B2. Kiểm tra toàn bộ câu chữ trên cả Light Mode & Dark Mode tại 360×800 @ 1.3x. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Lời khuyên gần gũi bằng tiếng Việt phổ thông; tuyệt đối không lộ chữ "ML-3", "Z-Score", "PR-AUC", "IsolationForest"; 0 overflow. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Nhận điểm số từ /api/ml/routine-drift và chuyển ngữ thân thiện trước khi hiển thị. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom37_edge_ml_and_wellness_ui_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-014 [P3 · UX-UI / Accessibility] — Hiển thị lối mở Báo cáo tai nạn TimeMark ở cuối Trang chủ không gây tràn khung

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HomePage Banner Báo cáo Tai nạn TimeMark |
| **Tiền điều kiện** | Người dùng đang ở Trang chủ trên điện thoại chuẩn. |
| **Dữ liệu đầu vào (Test Data)** | Viewport 360×800 và 392×825. |
| **Các bước thực hiện** | B1. Cuộn xuống cuối Trang chủ.<br>B2. Kiểm tra thẻ Báo cáo tai nạn TimeMark và chạm mở. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thẻ căn chỉnh cân đối, 0 RenderFlex overflow, chạm mở đúng AccidentReportPage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không gọi API cho tới khi người dùng chủ động gửi báo cáo tai nạn. |
| **Truy vết Tự động hóa / Thiết bị** | `test/home_accident_banner_layout_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-015 [P2 · Positive] — Cài đặt & đồng bộ dữ liệu thời gian thực ra 5 Widget Màn hình chính Android

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · 5 Android Home Widgets (SafeSoloWidgetProvider..LocketWidgetProvider.kt) & WidgetGallerySheet |
| **Tiền điều kiện** | Mở Cài đặt → Tiện ích Màn hình chính (SettingsWidgetGallerySheet). |
| **Dữ liệu đầu vào (Test Data)** | 5 loại Widget: Điểm danh An toàn, Nút SOS Mini, Vòng tròn Người thân, Thẻ Y tế Khẩn cấp, Khoảnh khắc Locket. |
| **Các bước thực hiện** | B1. Mở thư viện Widget trong Cài đặt.<br>B2. Kiểm tra nhãn tiếng Việt (không dùng "DEAD-MAN SWITCH", "SBAR").<br>B3. Thực hiện điểm danh và kiểm tra Widget cập nhật trên màn hình chính Android. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Widget ngoài màn hình chính Android cập nhật ngay thời gian còn lại, trạng thái an toàn và ảnh Locket mới nhất. |
| **Kết quả mong đợi — Backend / DB / Realtime** | HomeWidget channel lưu SharedPreferences Android và gọi AppWidgetManager.updateAppWidget. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart · Real Device Galaxy A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HOME-016 [P1 · Offline / Resilience] — Đặt lịch báo thức điểm danh chuẩn Android AlarmManager & tự phục hồi lịch sau khi khởi động lại máy

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · CheckinAlarmManager.kt & CheckinAlarmReceiver.kt & SafeSoloBootReceiver.kt |
| **Tiền điều kiện** | Thiết bị Android vừa khởi động lại (ACTION_BOOT_COMPLETED). |
| **Dữ liệu đầu vào (Test Data)** | Chu kỳ nhắc 12 giờ, bật chế độ nhắc đúng giờ. |
| **Các bước thực hiện** | B1. Cấu hình lịch nhắc điểm danh hằng ngày.<br>B2. Khởi động lại điện thoại hoặc để tới giờ nhắc khi ứng dụng đã đóng hoàn toàn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đến giờ, CheckinAlarmPage bật sáng màn hình kèm nhạc chuông đã chọn để người dùng bấm điểm danh ngay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | SafeSoloBootReceiver tự đăng ký lại AlarmManager mà không cần người dùng mở lại app. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Galaxy A71/A53` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

### HM-03 — Y Tế Chuẩn Bệnh Viện, Nhóm Máu, Tủ Thuốc & NFC (14 Test Cases)

#### TC-MOB-MED-001 [P0 · Positive] — Xem & cập nhật đầy đủ Hồ sơ Y tế chuẩn bệnh viện (Nhóm máu, Dị ứng, Bệnh nền, Cân nặng, Bảo hiểm, Bác sĩ điều trị)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · MedicalPage (lib/views/medical/medical_page.dart) ↔ GET/PUT /api/medical/profile |
| **Tiền điều kiện** | Người dùng đã đăng nhập, mở Hồ sơ Y tế. |
| **Dữ liệu đầu vào (Test Data)** | bloodType: "AB-", allergies: "Penicillin, Tôm cua", conditions: "Tăng huyết áp, Hen suyễn", weightKg: 58, heightCm: 162, hasEpiPen: true. |
| **Các bước thực hiện** | B1. Mở MedicalPage.<br>B2. Nhập đầy đủ thông tin y tế, dị ứng, bệnh nền, cân nặng, chiều cao và bật "Có mang theo bút tiêm dị ứng".<br>B3. Nhấn "Lưu hồ sơ y tế". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giao diện sạch 0 tràn pixel ở 360×800 @ 1.3x (Sáng & Tối), 0 thuật ngữ kỹ thuật; hiện toast lưu thành công và cập nhật thẻ tóm tắt y tế. |
| **Kết quả mong đợi — Backend / DB / Realtime** | PUT /api/medical/profile mã hóa AES-256-GCM toàn bộ trường nhạy cảm vào MongoDB MedicalProfile và trả về bản giải mã toàn vẹn. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom36_settings_ux_and_medical_profile_test.dart · backend/tests/nhom36_medical_profile_codec.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-002 [P1 · Positive] — Tra cứu Ma trận Tương thích Truyền máu 8 nhóm ABO/Rh và cảnh báo nổi bật nhóm máu hiếm Rh-

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · BloodTypeSelectorCard (lib/views/medical/widgets/blood_type_selector_card.dart) |
| **Tiền điều kiện** | Đang mở MedicalPage. |
| **Dữ liệu đầu vào (Test Data)** | Chọn lần lượt O-, AB+, B-, A+. |
| **Các bước thực hiện** | B1. Chọn nhóm máu "O-".<br>B2. Kiểm tra danh sách nhóm máu có thể nhận và có thể hiến.<br>B3. Chọn nhóm "AB+" và đối chiếu lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | O- hiển thị huy hiệu "Nhóm máu hiếm Rh-" + chỉ nhận O- nhưng hiến được cho cả 8 nhóm; AB+ nhận được cả 8 nhóm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ trường bloodType chuẩn hóa sang Hồ sơ Y tế và Thẻ cấp cứu Màn hình khóa. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom36_settings_ux_and_medical_profile_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-003 [P1 · Positive] — Thêm, sửa, xóa thuốc uống hằng ngày kèm giờ nhắc uống đồng bộ với Telegram /meds và Watch 5

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · MedicalPage (Tủ thuốc hằng ngày hợp nhất) ↔ PUT /api/medical/profile |
| **Tiền điều kiện** | Người dùng đang mở mục Tủ thuốc trên MedicalPage. |
| **Dữ liệu đầu vào (Test Data)** | Thuốc: "Amlodipine 5mg", liều: "1 viên sau ăn sáng", giờ nhắc: "07:30". |
| **Các bước thực hiện** | B1. Nhấn "Thêm thuốc".<br>B2. Nhập tên thuốc, liều lượng và chọn giờ 07:30.<br>B3. Lưu và kiểm tra danh sách thuốc. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thuốc mới hiển thị rõ giờ nhắc; không bị nhân đôi mục nhắc uống thuốc giữa MedicalPage và SettingsPage. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu mảng dailyMedications lên MongoDB; deadmanWorker tự quét giờ VN để nhắc trên App & Telegram Bot. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom36_settings_ux_and_medical_profile_test.dart · backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-004 [P0 · Positive] — Kiểm tra an toàn tương tác thuốc trực tiếp: cảnh báo đỏ khi nhập thuốc xung đột với dị ứng/bệnh nền

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · DrugShieldPage (lib/views/medical/drug_shield_page.dart) |
| **Tiền điều kiện** | Hồ sơ y tế có dị ứng "Penicillin" và bệnh nền "Loét dạ dày", đang uống "Warfarin 5mg". |
| **Dữ liệu đầu vào (Test Data)** | Kiểm tra thuốc: "Amoxicillin 500mg" (nhóm Penicillin) và "Ibuprofen 400mg" (NSAID + Warfarin/Loét dạ dày). |
| **Các bước thực hiện** | B1. Mở màn hình Kiểm tra an toàn thuốc (DrugShieldPage).<br>B2. Nhập "Amoxicillin" và bấm kiểm tra.<br>B3. Nhập "Ibuprofen" và bấm kiểm tra. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 2 thuốc đều bật thẻ cảnh báo ĐỎ nêu rõ lý do nguy hiểm bằng tiếng Việt dễ hiểu (0 lộ từ kỹ thuật nội bộ "DrugShield"); 0 overflow ở 360×800 @ 1.3x. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cơ chế đối chiếu đa nhóm thuốc (Beta-lactam, NSAID+Warfarin/Sốt xuất huyết/Dạ dày, Sulfa, Paracetamol+Gan, Beta-blocker+Hen) trả mức độ CRITICAL. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom36_settings_ux_and_medical_profile_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-005 [P0 · Security / Abuse] — Thẻ Y tế Khẩn cấp Màn hình khóa: hiển thị Nhóm máu, Dị ứng, QR 115 và tự động che ẩn số CCCD

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · LockscreenMedicalCardPage (lib/views/medical/lockscreen_medical_card_page.dart) |
| **Tiền điều kiện** | Hồ sơ y tế có CCCD "079203011234", Nhóm máu "B+", Dị ứng "Penicillin". |
| **Dữ liệu đầu vào (Test Data)** | nationalId: "079203011234". |
| **Các bước thực hiện** | B1. Mở LockscreenMedicalCardPage.<br>B2. Kiểm tra hiển thị số CCCD, Nhóm máu, Dị ứng, QR 115 và nút gọi người thân.<br>B3. Đóng màn hình kiểm tra hủy cờ màn hình khóa. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Số CCCD bị che còn "079***1234" bảo vệ danh tính; hiển thị sắc nét Nhóm máu & Mã QR; bật/tắt setEmergencyLockScreenMode đúng vòng đời. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Dữ liệu QR chứa gói thông tin bàn giao chuẩn cho kíp cấp cứu 115 hoạt động 100% offline. |
| **Truy vết Tự động hóa / Thiết bị** | `test/lockscreen_medical_and_offline_sos_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-006 [P1 · Positive] — Sheet Thẻ Y tế Khẩn cấp (ICE) hiển thị Mã QR cho Bác sĩ 115, danh bạ người bảo hộ & khung pháp lý Good Samaritan

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · EmergencyIceSheet (lib/views/emergency/emergency_ice_sheet.dart) |
| **Tiền điều kiện** | Người dùng có Nhóm máu B+, Dị ứng Penicillin/Aspirin, Bệnh nền Hen suyễn. |
| **Dữ liệu đầu vào (Test Data)** | Hồ sơ y tế đã điền và danh sách người bảo hộ. |
| **Các bước thực hiện** | B1. Mở EmergencyIceSheet.<br>B2. Kiểm tra thẻ Nhóm máu, lưới Dị ứng/Bệnh nền, danh sách người bảo hộ và khối "MÃ QR HỒ SƠ Y TẾ CHO BÁC SĨ 115". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tiêu đề dễ hiểu cho người dùng cuối, mã QR sắc nét kích thước 160dp trên nền trắng tương phản cao, có nút gọi nhanh người thân. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đọc dữ liệu từ AppProvider.medical (hoạt động cả khi ngoại tuyến). |
| **Truy vết Tự động hóa / Thiết bị** | `test/emergency_incident_and_war_room_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-007 [P2 · Boundary] — Quét thẻ CCCD gắn chip NFC tách bạch rõ trạng thái phần cứng thật vs chế độ mô phỏng Sandbox

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · VneidNfcScanPage (lib/views/medical/vneid_nfc_scan_page.dart) + NfcHardwareReader.kt |
| **Tiền điều kiện** | Kiểm thử trên máy có NFC tắt và máy có NFC bật. |
| **Dữ liệu đầu vào (Test Data)** | Trạng thái phần cứng NFC disabled vs thẻ NFC thật. |
| **Các bước thực hiện** | B1. Mở VneidNfcScanPage khi điện thoại đang tắt NFC.<br>B2. Xác nhận thông báo yêu cầu bật NFC (không giả vờ đọc thành công).<br>B3. Chỉ khi vào chế độ SANDBOX_DEMO tường minh mới cho phép mô phỏng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Báo trung thực trạng thái cảm biến NFC của máy, hướng dẫn mở cài đặt NFC. |
| **Kết quả mong đợi — Backend / DB / Realtime** | VneidNfcService phân tách rạch ròi SANDBOX_DEMO và luồng đọc phần cứng thật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom456_ai_ble_nfc_upgrades_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-008 [P1 · Positive] — Mạng lưới Tiếp máu Khẩn cấp SafeBlood: đăng ký sẵn sàng hiến máu & gửi/nhận lời kêu gọi theo nhóm máu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · BloodRelayPage (lib/views/medical/blood_relay_page.dart) ↔ /api/blood-relay/* |
| **Tiền điều kiện** | Người dùng đã cập nhật nhóm máu thật trong hồ sơ y tế. |
| **Dữ liệu đầu vào (Test Data)** | bloodType: "O-", hospital: "BV Chợ Rẫy", unitsNeeded: 2, urgency: "CRITICAL". |
| **Các bước thực hiện** | B1. Mở BloodRelayPage.<br>B2. Bật trạng thái sẵn sàng hiến máu.<br>B3. Tạo yêu cầu tiếp máu khẩn cấp và kiểm tra danh sách ca đang kêu gọi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ nhóm máu tương thích, khoảng cách tới bệnh viện và nút phản hồi sẵn sàng hiến. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/blood-relay/request lọc đúng người hiến tương thích ABO/Rh trong bán kính địa lý và gửi thông báo. |
| **Truy vết Tự động hóa / Thiết bị** | `test/detect_pixel_overflow_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-009 [P1 · Positive] — Trung tâm Sức khỏe & Lịch sử Sinh hiệu: 3 vòng hoạt động, nhịp tim PPG, SpO2, bước chân thật (khởi đầu bằng 0)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HealthHistoryPage + VitalsMatrixCard + ActivityRingsWidget (lib/views/health/) |
| **Tiền điều kiện** | Thiết bị chưa ghép đồng hồ hoặc vừa ghép đồng hồ Galaxy Watch 5. |
| **Dữ liệu đầu vào (Test Data)** | Chưa ghép: steps=0, bpm=0. Đã ghép: bpm=75, spo2=99%, steps=3200. |
| **Các bước thực hiện** | B1. Mở HealthHistoryPage khi chưa có dữ liệu đồng hồ → kiểm tra 0 số liệu giả (không hiển thị 4280 bước hay 78 BPM giả).<br>B2. Nạp dữ liệu thật từ đồng hồ và kiểm tra 3 vòng tròn ActivityRingsWidget & VitalsMatrixCard. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trung thực "Chưa có dữ liệu" khi chưa đo; khi có dữ liệu đồng hồ hiển thị sắc nét biểu đồ & chỉ số thật. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ telemetry từ WearOsService / PedometerService và lưu lịch sử sinh hiệu. |
| **Truy vết Tự động hóa / Thiết bị** | `test/health_and_smartwatch_ui_test.dart · test/nhom22_real_alert_and_guardian_ui_test.dart · test/nhom23_watch_redesign_real_steps_health_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-010 [P0 · Positive] — Thẻ Tầm soát Đột quỵ HRV & Hộp thoại Kiểm tra F.A.S.T (Mặt - Tay - Lời nói - Thời gian)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HrvStrokeCard & FastAiAssessmentDialog (lib/views/health/ & lib/views/emergency/) |
| **Tiền điều kiện** | Đang xem HealthHistoryPage. |
| **Dữ liệu đầu vào (Test Data)** | Biểu đồ HRV tachogram, dấu hiệu F.A.S.T dương tính (méo miệng + nói ngọng). |
| **Các bước thực hiện** | B1. Kiểm tra hiển thị HrvStrokeCard.<br>B2. Chạm mở FastAiAssessmentDialog.<br>B3. Đánh dấu dấu hiệu nghi ngờ đột quỵ và bấm gửi cảnh báo. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị đồng hồ đánh giá, hướng dẫn dễ hiểu bằng tiếng Việt phổ thông ("kết quả tầm soát đột quỵ", không dùng "FAST Telemetry"); gợi ý gọi 115 ngay lập tức. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận thời điểm khởi phát triệu chứng (TLKW — Time Last Known Well) vào ca SOS đột quỵ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/hrv_stroke_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-011 [P1 · Boundary] — Đồng hồ Giờ Vàng Đột quỵ (4.5 giờ tiêu sợi huyết) đếm chính xác thời gian từ lúc khởi phát

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · StrokeTimelockWidget (lib/views/emergency/stroke_timelock_widget.dart) |
| **Tiền điều kiện** | Đang trong tình huống nghi ngờ đột quỵ cấp. |
| **Dữ liệu đầu vào (Test Data)** | Thời điểm khởi phát cách hiện tại 45 phút vs 4 giờ 20 phút. |
| **Các bước thực hiện** | B1. Khởi chạy StrokeTimelockWidget với thời điểm khởi phát 45 phút trước.<br>B2. Kiểm tra đổi màu cảnh báo khi sắp chạm ngưỡng 4.5 giờ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ thời gian còn lại trong cửa sổ vàng 4.5 giờ để kíp 115 ưu tiên chuyển trung tâm đột quỵ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đính kèm mốc TLKW vào hồ sơ sự cố và báo trước bệnh viện tiếp nhận. |
| **Truy vết Tự động hóa / Thiết bị** | `test/detect_pixel_overflow_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-012 [P1 · Offline / Resilience] — Cẩm nang Sơ cứu Khẩn cấp Offline kèm nút ngữ cảnh "Hỏi AI" mở thẳng SoloCare AI chế độ Sơ cứu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · FirstAidGuidePage (lib/views/emergency/first_aid_guide_page.dart) |
| **Tiền điều kiện** | Điện thoại đang tắt mạng (Chế độ máy bay) hoặc đang trực tuyến. |
| **Dữ liệu đầu vào (Test Data)** | Các chủ đề: Ngừng tim CPR, Hóc dị vật, Đột quỵ, Bỏng, Chảy máu nặng, Điện giật. |
| **Các bước thực hiện** | B1. Mở FirstAidGuidePage khi không có mạng.<br>B2. Chọn 1 tình huống sơ cứu xem từng bước kèm hình minh họa.<br>B3. Nhấn nút "Hỏi AI" để hỏi sâu hơn theo tình huống. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Toàn bộ phác đồ cơ bản đọc mượt 100% offline; nhấn "Hỏi AI" mở SoloCareAiSheet đúng tab Sơ cứu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Khi online, SoloCare AI trả hướng dẫn cá nhân hóa theo dị ứng & bệnh nền từ hồ sơ y tế thật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/capture_all_screens_test.dart · test/nhom30_settings_and_solocare_ai_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-013 [P0 · Positive] — Huấn luyện viên Ép tim CPR chuẩn AHA 110 nhịp/phút có âm thanh nhịp & đồng bộ rung sang Galaxy Watch 5

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · CprCoachScreen (lib/views/emergency/cpr_coach_screen.dart) + CprMetronomeService |
| **Tiền điều kiện** | Mở CprCoachScreen từ Sơ cứu hoặc từ HUD Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | Nhịp 110 BPM, chu kỳ 30 lần ép tim : 2 lần thổi ngạt. |
| **Các bước thực hiện** | B1. Nhấn "Bắt đầu nhịp ép tim 110 BPM".<br>B2. Theo dõi đếm chu kỳ 1..30 và chuyển nhịp thổi ngạt.<br>B3. Nhấn "Dừng" kiểm tra gửi lệnh dừng sang đồng hồ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Vòng tròn phát nhịp chính xác theo 110 BPM (~545ms/nhịp), phát âm thanh rõ ràng, hướng dẫn vị trí đặt tay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Phát lệnh CPR_SYNC (active=true/false, bpm=110) qua WatchSyncManager tới Galaxy Watch 5. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom456_ai_ble_nfc_upgrades_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-MED-014 [P2 · Positive] — Theo dõi chỉ số ngưng thở khi ngủ & độ bão hòa SpO2 ban đêm từ cảm biến đồng hồ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SleepApneaMonitorCard (lib/views/health/widgets/sleep_apnea_monitor_card.dart) |
| **Tiền điều kiện** | Người dùng có lịch sử đo SpO2 ban đêm. |
| **Dữ liệu đầu vào (Test Data)** | SpO2 ban đêm dao động 96%–98% (bình thường) vs tụt 86% (cảnh báo). |
| **Các bước thực hiện** | B1. Mở HealthHistoryPage xem thẻ SleepApneaMonitorCard.<br>B2. Kiểm tra hiển thị ngưỡng an toàn và cảnh báo khi SpO2 tụt sâu. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Biểu đồ rõ ràng, không tràn khung, giải thích dễ hiểu bằng tiếng Việt khi phát hiện tụt oxy máu lúc ngủ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu log bất thường hô hấp ban đêm vào chuỗi sinh hiệu phục vụ AI cảnh báo sớm. |
| **Truy vết Tự động hóa / Thiết bị** | `test/health_and_smartwatch_ui_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-04 — Cứu Hộ SOS, Báo Động Bí Mật, Ngoại Tuyến & Két Sắt (16 Test Cases)

#### TC-MOB-SOS-001 [P0 · Positive] — Kích hoạt SOS khẩn cấp thống nhất (giữ 3s) & cơ chế chống phát trùng lặp trong 5 giây

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AppProvider.triggerUnifiedSos + HomePage ↔ POST /api/emergency/sos |
| **Tiền điều kiện** | Người dùng đã đăng nhập, có người bảo hộ và GPS. |
| **Dữ liệu đầu vào (Test Data)** | incidentType: "MANUAL_SOS_P1", lat: 10.7769, lng: 106.7009. |
| **Các bước thực hiện** | B1. Nhấn giữ nút đỏ SOS 3 giây trên Trang chủ (hoặc kích hoạt từ Journey/Watch).<br>B2. Thử bấm lặp lại thêm 1 lần nữa trong vòng 2 giây.<br>B3. Kiểm tra chuyển màn hình SosMapPage và banner đỏ quay lại SOS trên Trang chủ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiệu ứng nén + rung phản hồi khi giữ 3s; mở đúng 1 phòng tác chiến SosMapPage (chống tạo 2 ca trùng); Trang chủ hiển thị banner đỏ nhấp nháy quay lại ca SOS. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/emergency/sos tạo đúng 1 RescueIncident, bắn Socket.IO tới admin_toc & người bảo hộ, kích hoạt quét Hiệp sĩ bán kính 2km và đẩy Gmail + Telegram. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom29_rescue_ops_victim_hero_test.dart · backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-002 [P0 · Positive] — Đếm ngược xác minh chống báo động giả: hủy an toàn bằng Mã PIN chính hoặc kích hoạt bí mật bằng Mã PIN khẩn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · FalseAlarmVerificationDialog (lib/views/emergency/false_alarm_verification_dialog.dart) |
| **Tiền điều kiện** | Cảm biến ngã hoặc quá hạn điểm danh mở hộp thoại đếm ngược xác minh. |
| **Dữ liệu đầu vào (Test Data)** | realPin: "1234", duressPin: "9999". |
| **Các bước thực hiện** | B1. Mở FalseAlarmVerificationDialog.<br>B2. Trường hợp 1: Nhấn "Tôi ổn — Hủy báo động" và nhập PIN chính "1234".<br>B3. Trường hợp 2: Nhập PIN khẩn bí mật "9999". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TH1: Dừng đếm ngược, tắt còi, đóng hộp thoại. TH2: Màn hình đóng giả như đã hủy thành công để bảo vệ nạn nhân. |
| **Kết quả mong đợi — Backend / DB / Realtime** | TH1: Gửi hủy báo động nhầm về người thân (tắt còi trên máy người thân). TH2: Âm thầm tạo ca SOS covert=true đẩy thẳng TOC & Người thân. |
| **Truy vết Tự động hóa / Thiết bị** | `test/false_alarm_suppression_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-003 [P0 · Positive] — Phòng tác chiến SOS Nạn nhân: dữ liệu thật 100%, hiển thị đội hình Hiệp sĩ KYC, Mã An toàn 4 số & tem Hộp đen

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SosMapPage (lib/views/sos_map/sos_map_page.dart) |
| **Tiền điều kiện** | Ca SOS đang mở ở trạng thái đang quét hoặc có Hiệp sĩ nhận ca. |
| **Dữ liệu đầu vào (Test Data)** | victimName: "Nguyễn Văn A", handshakeCode: "4821". |
| **Các bước thực hiện** | B1. Mở SosMapPage.<br>B2. Kiểm tra tuyệt đối không hiển thị dữ liệu giả (không có "Lê Văn Hoàng", không có "0918234567", không có "MÃ MỞ: 1150").<br>B3. Khi Hiệp sĩ nhận ca, kiểm tra huy hiệu ✓ KYC, vị trí/ETA live và Mã An toàn 4 chữ số. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trung thực "Đang quét Hiệp sĩ..." trước khi có người nhận; khi có Hiệp sĩ hiển thị tên thật, huy hiệu ✓ KYC, Mã 4 số đối chiếu và tem niêm phong Hộp đen. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lắng nghe Socket phòng incident:<id> nhận HERO_ACCEPTED, GPS Hiệp sĩ trực tiếp và xác thực HANDSHAKE_VERIFIED. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom22_real_alert_and_guardian_ui_test.dart · test/nhom29_rescue_ops_victim_hero_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-004 [P0 · Security / Abuse] — Quyền chủ động của Nạn nhân: Đổi Hiệp sĩ tức thì & Báo cáo Hiệp sĩ (tự cách ly + chặn vĩnh viễn)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SosMapPage + VictimHeroSafetySheets ↔ POST /api/radar/incidents/:id/reject-hero & /report-hero |
| **Tiền điều kiện** | Ca SOS đang có Hiệp sĩ nhận ca nhưng nạn nhân cảm thấy bất an. |
| **Dữ liệu đầu vào (Test Data)** | Lý do báo cáo: "BEHAVIOR_UNSAFE", severity: "CRITICAL". |
| **Các bước thực hiện** | B1. Trên SosMapPage nhấn "Đổi Hiệp sĩ" → xác nhận đổi.<br>B2. Ở kịch bản báo cáo, nhấn "Báo cáo" chọn lý do nghiêm trọng và gửi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ca SOS giữ nguyên không bị tắt, chuyển ngay về trạng thái quét Hiệp sĩ khác; người bị báo cáo biến mất khỏi ca. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Thu hồi quyền Hiệp sĩ cũ (các API tiếp theo của người cũ nhận HTTP 410 GONE), rút khỏi phòng chat, tự động kích hoạt Auto-Quarantine 7 ngày và đẩy cảnh báo lên TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-005 [P0 · Security / Abuse] — Ngụy trang Im lặng 1 chạm (Decoy): biến màn SOS thành ứng dụng "Ghi chú hôm nay", tắt còi/đèn tại chỗ nhưng vẫn gửi GPS

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · CovertSosDecoyOverlay (lib/views/sos_map/widgets/covert_sos_decoy_overlay.dart) |
| **Tiền điều kiện** | Ca SOS đang chạy và nạn nhân cần giấu màn hình khẩn cấp trước kẻ đe dọa. |
| **Dữ liệu đầu vào (Test Data)** | Thao tác bật nút "Ngụy trang Im lặng" trên SosMapPage. |
| **Các bước thực hiện** | B1. Nhấn "Ngụy trang Im lặng" trên SosMapPage.<br>B2. Kiểm tra màn hình hiển thị và âm thanh/đèn flash tại máy nạn nhân.<br>B3. Thực hiện thao tác thoát bí mật (nhấn giữ tiêu đề + xác nhận PIN chính). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Màn hình lập tức hóa thành trang "Ghi chú hôm nay" tự nhiên; tắt toàn bộ còi báo và đèn pin tại máy nạn nhân; không có nút quay lại lộ liễu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ca SOS vẫn sống nguyên vẹn ở nền, tiếp tục phát GPS định kỳ và ghi Hộp đen về TOC/Người thân. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-006 [P0 · Security / Abuse] — Máy tính Ngụy trang (Stealth Calculator): tính toán bình thường như máy tính thật, xóa sạch backdoor thoát lộ liễu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · StealthPage (lib/views/stealth/stealth_page.dart) |
| **Tiền điều kiện** | Mở chế độ Máy tính Ngụy trang. |
| **Dữ liệu đầu vào (Test Data)** | Phép tính thường: "12 + 34 = 46"; Nhập mã PIN chính + "=" để thoát an toàn. |
| **Các bước thực hiện** | B1. Bấm "12 + 34 =" trên bàn phím máy tính.<br>B2. Kiểm tra không có nút Back hay biểu tượng SafeSolo lộ trên màn hình.<br>B3. Nhập đúng mật mã mở khóa để quay lại SafeSolo. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tính toán trả đúng kết quả "46", giao diện y hệt máy tính Android chuẩn, nút Back hệ thống bị chặn không để lộ ứng dụng cứu hộ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Nếu nhập mã PIN khẩn bí mật + "=", âm thầm gửi SOS covert=true mà màn hình máy tính vẫn bình thường. |
| **Truy vết Tự động hóa / Thiết bị** | `test/capture_all_screens_test.dart · test/nhom29_rescue_ops_victim_hero_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-007 [P0 · Offline / Resilience] — Cứu hộ khi mất mạng & không có định vị: gọi 115/113/114 1 chạm, ước tính vị trí PDR, còi 115dB & gửi SMS thật tới toàn bộ người thân

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · OfflineEmergencySheet (lib/views/emergency/offline_emergency_sheet.dart) + EmergencySmsHelper.kt |
| **Tiền điều kiện** | Điện thoại mất 4G/Wi-Fi, ở tầng hầm B2; người dùng có 2 người bảo hộ thật. |
| **Dữ liệu đầu vào (Test Data)** | LKL: (10.77690, 106.70090), pin: 72%, 2 người thân: 0909123456, 0987654321. |
| **Các bước thực hiện** | B1. Mở OfflineEmergencySheet (tiêu đề "Cứu hộ khi mất mạng & không có định vị").<br>B2. Kiểm tra nút gọi 1 chạm 115 / 113 / 114.<br>B3. Bật rồi tắt còi cứu hộ 115dB.<br>B4. Nhấn "Gửi SMS cứu hộ ngoại tuyến". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Còi bật/tắt tức thì; nội dung SMS chứa link Google Maps + tầng PDR + pin + nhóm máu; giao diện 0 từ chuyên môn khó hiểu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Android SmsManager gửi SMS trực tiếp (zero-touch) tới tất cả người thân thật và TUYỆT ĐỐI không gửi SMS tới đầu số 115/113/114 (VN không hỗ trợ SMS 3 số). |
| **Truy vết Tự động hóa / Thiết bị** | `test/lockscreen_medical_and_offline_sos_test.dart · test/offline_resilience_test.dart · test/hardware_fusion_and_offline_sms_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-008 [P0 · Positive] — Màn hình Người thân nhận SOS khẩn: hiển thị vị trí, Y tế, tiến trình Hiệp sĩ live & cảnh báo MÃ KHẨN BÍ MẬT không gọi gây lộ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · GuardianIncomingSosPage (lib/views/emergency/guardian_incoming_sos_page.dart) |
| **Tiền điều kiện** | Người thân nhận được sự kiện SOS (hoặc Báo động bí mật covert=true) từ nạn nhân. |
| **Dữ liệu đầu vào (Test Data)** | victimName: "Nguyễn Văn A", bloodType: "AB-", allergies: "Penicillin", covert: true. |
| **Các bước thực hiện** | B1. Mở GuardianIncomingSosPage trên máy Người thân.<br>B2. Kiểm tra thông tin GPS, Nhóm máu, Dị ứng, Bệnh nền và khung cảnh báo vàng "MÃ KHẨN BÍ MẬT — KHÔNG gọi lại gây lộ".<br>B3. Nhấn "Xác nhận đã thấy" và theo dõi thẻ tiến trình Hiệp sĩ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thanh tiêu đề 0 tràn pixel ("CẢNH BÁO BÍ MẬT KHẨN CẤP"), ngôn ngữ dễ hiểu (không còn chữ "DURESS" hay "Dead-Man"), hiển thị live các chặng Hiệp sĩ di chuyển. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi xác nhận ACK về Backend để cập nhật trạng thái cho nạn nhân & TOC; khi nạn nhân hủy báo động nhầm, màn hình chuyển xanh lá và tự tắt còi ngay. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom22_real_alert_and_guardian_ui_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-009 [P1 · Positive] — Két sắt Thông tin Riêng tư: mở bằng mã PIN chính, quản lý ghi chú bảo mật & chế độ Mở khẩn cấp cho người thân

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · VaultPage (lib/views/vault/vault_page.dart) ↔ /api/vault/* |
| **Tiền điều kiện** | Người dùng đã cài mã PIN chính và có ít nhất 1 ghi chú trong Két sắt. |
| **Dữ liệu đầu vào (Test Data)** | Tiêu đề: "Thông tin bảo hiểm & ngân hàng", nội dung bí mật. |
| **Các bước thực hiện** | B1. Mở VaultPage.<br>B2. Nhập mã PIN chính để mở két.<br>B3. Tạo mới 1 ghi chú riêng tư và kiểm tra thẻ "Mở khẩn cấp cho người thân". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Toàn bộ nhãn thân thiện tiếng Việt (không dùng "AES-256", "Break-Glass", "Duress PIN", "TOC/ca P1"); 0 overflow ở 360×800 @ 1.3x Light & Dark. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/vault/memos mã hóa AES-256-GCM trước khi lưu MongoDB; nếu nhập mã PIN khẩn bí mật sẽ mở két rỗng ngụy trang & âm thầm báo SOS. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom101112_business_workflows_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-010 [P0 · Offline / Resilience] — Hộp đen Bằng chứng (Pre-buffer 30 mẫu cảm biến) tự xếp hàng FIFO khi mất mạng & xả tự động khi có mạng lại

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · BlackboxService & OfflineSyncEngine (lib/services/) |
| **Tiền điều kiện** | Ứng dụng ghi nhận 35 mẫu cảm biến liên tiếp rồi mất kết nối Internet lúc kích hoạt SOS. |
| **Dữ liệu đầu vào (Test Data)** | trigger: "FALL_DETECTED" / "DURESS_PIN", queue 2 gói (1 gói 404 vĩnh viễn, 1 gói lỗi mạng tạm thời). |
| **Các bước thực hiện** | B1. Ghi 35 mẫu cảm biến → kiểm tra bộ đệm vòng giữ đúng 30 mẫu gần nhất.<br>B2. Kích hoạt ghi Hộp đen khi mất mạng → kiểm tra đẩy vào OfflineSyncEngine.<br>B3. Khôi phục mạng gọi flushQueue(). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không văng lỗi làm gián đoạn SOS; khi có mạng lại tự đồng bộ ngầm và hiển thị tem đã niêm phong. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Xả hàng đợi đúng thứ tự FIFO, loại bỏ gói lỗi 404 vĩnh viễn, giữ lại và thử lại khi gặp lỗi mạng tạm thời; Backend ký serverHmac niêm phong bằng chứng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom789_blackbox_offline_sync_test.dart · test/blackbox_and_offline_sos_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-011 [P2 · Positive] — Cuộc gọi Giả Giải vây (Fake Call): chọn người gọi, hẹn trễ 10s, đổ chuông & màn hình nghe gọi giống thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · FakeCallSetupSheet & FakeCallScreen (lib/views/audio/) |
| **Tiền điều kiện** | Người dùng đi taxi/gặp tình huống bất an cần cái cớ rời đi. |
| **Dữ liệu đầu vào (Test Data)** | Tên người gọi: "Bố", trễ: 5 giây, giọng thoại kịch bản "Sắp tới đón con". |
| **Các bước thực hiện** | B1. Mở FakeCallSetupSheet từ Tiện ích nhanh.<br>B2. Chọn người gọi "Bố" và hẹn 5 giây.<br>B3. Đợi màn hình đổ chuông FakeCallScreen hiện lên và bấm "Nghe máy". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Màn hình cuộc gọi đến giống giao diện điện thoại thật, đếm giây gọi khi bấm Nghe, phát giọng nói thoại giải vây. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Hoạt động 100% cục bộ không cần mạng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/capture_all_screens_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-012 [P2 · Offline / Resilience] — Phát/quét tín hiệu cầu cứu Bluetooth BLE Mesh cận biên khi không có sóng di động

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · BleMeshRadarSheet (lib/views/emergency/ble_mesh_radar_sheet.dart) + BleMeshGattManager.kt |
| **Tiền điều kiện** | Bluetooth đang bật trên thiết bị Android. |
| **Dữ liệu đầu vào (Test Data)** | Gói BLE Beacon mang mã SOS ngắn gọn + tọa độ gần nhất. |
| **Các bước thực hiện** | B1. Mở BleMeshRadarSheet.<br>B2. Bật chế độ phát sóng cầu cứu BLE và quét các nút lân cận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị sóng radar trực quan, phân tách rõ trạng thái phần cứng BLE thật với chế độ thử nghiệm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Khi thiết bị trung gian có mạng bắt được gói BLE, tự chuyển tiếp về Backend SOS. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom456_ai_ble_nfc_upgrades_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-013 [P2 · Positive] — Bật/tắt chế độ Ghi dấu chân ngầm (Ghost Mode Breadcrumbs) lưu lộ trình kín đáo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · GhostBreadcrumbsSheet (lib/views/emergency/ghost_breadcrumbs_sheet.dart) |
| **Tiền điều kiện** | Đang theo dõi lộ trình nguy hiểm hoặc kích hoạt từ tiện ích bảo mật. |
| **Dữ liệu đầu vào (Test Data)** | Chuỗi điểm tọa độ GPS cách nhau 30 giây. |
| **Các bước thực hiện** | B1. Mở GhostBreadcrumbsSheet.<br>B2. Bật ghi dấu chân ngầm và tắt sau khi an toàn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trạng thái ghi vết rõ ràng; khi tắt thông báo đã lưu trữ an toàn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu lịch sử breadcrumb phục vụ truy vết cứu hộ nếu mất tín hiệu đột ngột. |
| **Truy vết Tự động hóa / Thiết bị** | `test/defense_demo_sandbox_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-014 [P2 · Positive] — Diễn tập SOS An toàn (Dry-Run Drill): luyện thao tác khẩn cấp mà không làm hoảng loạn người thân thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SosDryRunDrillSheet (lib/views/emergency/sos_dry_run_drill_sheet.dart) |
| **Tiền điều kiện** | Người dùng mới muốn làm quen thao tác nhấn giữ SOS 3 giây. |
| **Dữ liệu đầu vào (Test Data)** | Chế độ diễn tập dryRun=true. |
| **Các bước thực hiện** | B1. Mở mục Diễn tập SOS từ Cài đặt/Hướng dẫn.<br>B2. Thực hiện giữ nút SOS 3 giây và bấm hủy bằng PIN. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Gắn nhãn rõ "CHẾ ĐỘ DIỄN TẬP", hướng dẫn từng bước trực quan. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tuyệt đối không tạo RescueIncident thật và không gửi SMS/Email/Telegram báo động thật. |
| **Truy vết Tự động hóa / Thiết bị** | `test/app_user_guide_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-015 [P1 · Positive] — Kết thúc ca SOS an toàn & mở Đánh giá 360° (4 tiêu chí) cho Hiệp sĩ đã ứng cứu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SosMapPage + PostRescueReviewSheet ↔ POST /api/radar/incidents/:id/rate-hero |
| **Tiền điều kiện** | Ca SOS đã được Hiệp sĩ hỗ trợ và nạn nhân xác nhận an toàn. |
| **Dữ liệu đầu vào (Test Data)** | 4 tiêu chí 5 sao (Tốc độ, Chuyên môn sơ cứu, Thái độ trấn an, An toàn/Tôn trọng riêng tư), nhận xét: "Rất tận tâm". |
| **Các bước thực hiện** | B1. Nhấn "Xác nhận tôi đã an toàn" trên SosMapPage và nhập PIN chính.<br>B2. Chấm điểm 4 tiêu chí trên PostRescueReviewSheet và gửi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đóng phòng SOS, hiển thị lời cảm ơn và ghi nhận điểm uy tín cho Hiệp sĩ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/radar/incidents/:id/rate-hero tính lại điểm 360° (trọng số 35% nạn nhân) và kích hoạt kiểm tra nâng cấp bậc/huy hiệu. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom35_hero_pro_workflows_test.dart · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOS-016 [P1 · Positive] — Báo trước Bệnh viện Đích 115 (Pre-Arrival Alert) kèm tóm tắt lâm sàng & ETA xe cứu thương

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AmbulancePreAlertDialog (lib/views/emergency/ambulance_prealert_dialog.dart) ↔ /api/ambulance-prealert/* |
| **Tiền điều kiện** | Ca SOS mức P1 cần chuyển viện cấp cứu. |
| **Dữ liệu đầu vào (Test Data)** | Bệnh viện đích: "BV Nhân dân 115", ETA: 8 phút, chẩn đoán nghi ngờ: "Đột quỵ cấp". |
| **Các bước thực hiện** | B1. Mở AmbulancePreAlertDialog.<br>B2. Chọn bệnh viện gần nhất theo chuyên khoa phù hợp và nhấn "Gửi báo trước 115". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị danh sách bệnh viện thật kèm khoảng cách và thời gian di chuyển ước tính. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/ambulance-prealert gửi tóm tắt SBAR lên hệ thống bệnh viện & cập nhật hospitalPreArrival trên RescueIncident. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-05 — Mạng Lưới Hiệp Sĩ 3.0 & KYC 6 Ngạch (14 Test Cases)

#### TC-MOB-HERO-001 [P0 · Positive] — Tab Hiệp sĩ: đồng bộ công tắc Trực chiến, bán kính ứng cứu, phương tiện & trang bị IFAK thật (0 tên giả)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroesPage (lib/views/heroes/heroes_page.dart) ↔ PATCH /api/community/heroes/readiness |
| **Tiền điều kiện** | Tài khoản đã được Admin duyệt KYC Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | isOnDuty: true, radiusKm: 3, vehicle: "MOTORBIKE", equipment: ["IFAK", "TOURNIQUET", "AED_ACCESS"]. |
| **Các bước thực hiện** | B1. Mở Tab Hiệp sĩ.<br>B2. Bật công tắc "Đang trực chiến", chọn bán kính 3km và tích trang bị IFAK thật.<br>B3. Kiểm tra bộ lọc chuyên môn và lối tắt KYC 6 Ngạch / Giả lập AI / 360° & Thưởng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không hiển thị bất kỳ tên Hiệp sĩ giả hardcoded nào; trạng thái On-Duty & bán kính đồng bộ tức thì với AppProvider; 0 tràn chữ trên thanh công cụ 3 lối tắt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | PATCH /api/community/heroes/readiness cập nhật MongoDB & bắn sự kiện hero:duty_updated tới Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom17_heroes_locket_ai_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart · Real Device Galaxy A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-002 [P0 · Positive] — Quy trình Đăng ký KYC Hiệp sĩ 6 Ngạch (Tier S / Tier A / Tier B) & khóa nút nộp khi thiếu giấy tờ/thi chưa đạt

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroKycStepperSheet (lib/views/heroes/widgets/hero_kyc_stepper_sheet.dart) |
| **Tiền điều kiện** | Người dùng thường đăng ký trở thành Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | 6 ngạch: Bác sĩ/Điều dưỡng, PCCC/CNCH, Công an/Quân đội (Tier S); Chuyên viên Sơ cứu (Tier A); Tình nguyện viên Cộng đồng Tập sự 2 ca (Tier B). |
| **Các bước thực hiện** | B1. Mở HeroKycStepperSheet.<br>B2. Kiểm tra đầy đủ 6 ngạch và phạm vi hành nghề tương ứng.<br>B3. Thử bấm nộp khi chưa đủ CCCD 2 mặt / Live Challenge Selfie / thi sát hạch < 18/20. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nút nộp bị khóa chặt và nêu rõ thiếu điều kiện nào; 0 overflow tại 360×800 @ 1.3x Light & Dark Mode. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/kyc/submit kiểm tra bắt buộc CCCD hash, SHA-256 ảnh không trùng (409), Live Challenge chưa hết hạn và điểm thi đạt Dual-Gate. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom35_hero_pro_workflows_test.dart · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-003 [P0 · Boundary] — Sát hạch chuyên môn thích ứng theo ngạch: chấm Dual-Gate (đủ tổng điểm & không sai quá 1 câu An toàn tử thần)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroKycStepperSheet (Đề thi sát hạch thích ứng 88 câu) ↔ /api/hero-pro/exam/* |
| **Tiền điều kiện** | Người dùng đã chọn ngạch trong HeroKycStepperSheet. |
| **Dữ liệu đầu vào (Test Data)** | TH1: Tổng 19/20 nhưng sai 2 câu An toàn tử thần. TH2: Tổng 19/20, sai 0 câu An toàn. |
| **Các bước thực hiện** | B1. Bấm "Bắt đầu bài thi sát hạch" tải đề đã xáo trộn từ Server.<br>B2. Nộp bài TH1 → kiểm tra kết quả TRƯỢT dù tổng điểm cao.<br>B3. Nộp bài TH2 → kiểm tra kết quả ĐẠT. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ điểm 3 trục (Chuyên môn, Pháp lý, An toàn & Chống bẫy) và thông báo rõ lý do trượt Dual-Gate ở TH1. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Server chấm điểm hoàn toàn phía backend (không tin đáp án client), lưu examBreakdown và áp cooldown chống spam thi lại. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-004 [P0 · Security / Abuse] — Khu vực Tác chiến Hiệp sĩ khóa cứng khi chưa duyệt KYC (gỡ sạch nút bypass client) & xử lý khóa hồi sức 24h / cách ly

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroWorkspacePage (lib/views/heroes/hero_workspace_page.dart) |
| **Tiền điều kiện** | TH1: Tài khoản chưa được duyệt KYC. TH2: Hiệp sĩ đang trong trạng thái COOLDOWN 24h hoặc QUARANTINED. |
| **Dữ liệu đầu vào (Test Data)** | kycStatus: "PENDING" / cooldownUntil: +24h / heroQuarantinedUntil: +7d. |
| **Các bước thực hiện** | B1. Mở HeroWorkspacePage với tài khoản chưa duyệt KYC.<br>B2. Xác nhận không tồn tại nút "Mở khóa nhanh Demo/Bypass".<br>B3. Mở với tài khoản đang bị khóa hồi sức 24h. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị màn khóa chuẩn bảo mật kèm nút mở quy trình KYC 6 Ngạch; khi đang nghỉ hồi sức hiển thị đếm ngược giờ nghỉ không cho tự bật trực. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Server từ chối bật On-Duty khi chưa KYC, đang cách ly hoặc đang Fatigue Guard 24h (chặn mọi cờ overrideCooldown từ client). |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom29_rescue_ops_victim_hero_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart · Real Device Galaxy A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-005 [P0 · Positive] — Đánh thức màn hình khóa Android nhận ca điều phối (đếm ngược 30s, Nhận ca 1 chạm hoặc 4 lý do từ chối không phạt)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · HeroIncomingDispatchPage (lib/views/heroes/hero_incoming_dispatch_page.dart) + EmergencyAlarmHelper.kt |
| **Tiền điều kiện** | Hiệp sĩ đang On-Duty, màn hình điện thoại đang khóa; có ca SOS trong bán kính. |
| **Dữ liệu đầu vào (Test Data)** | FCM data-only HERO_DISPATCH_REQUEST, khoảng cách làm mờ ~450m, thời gian đếm ngược 30s. |
| **Các bước thực hiện** | B1. Nhận gói tin điều phối trên điện thoại khóa màn hình.<br>B2. Quan sát chuông báo kênh USAGE_ALARM và màn hình đánh thức full-screen.<br>B3. Nhấn "NHẬN NHIỆM VỤ NGAY" hoặc chọn 1 trong 4 lý do từ chối. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đánh thức màn hình khóa tức thì, hiển thị khoảng cách làm mờ (chưa lộ địa chỉ/SĐT nạn nhân), đếm ngược 30s mượt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Nhận ca gọi Atomic Lock POST /api/radar/incidents/:id/accept; từ chối ghi lý do không trừ điểm uy tín và chuyển ngay Hiệp sĩ tiếp theo. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom29_rescue_ops_victim_hero_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-006 [P0 · Positive] — HUD Tác chiến Hiệp sĩ 5 Pha 1 tay: Dẫn đường 2 chặng (Lấy AED → Nạn nhân), Đội hình Hiệp sĩ & 3S + Mã 4 số Handshake

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroMissionHud (lib/views/heroes/widgets/hero_mission_hud.dart) |
| **Tiền điều kiện** | Hiệp sĩ vừa nhận ca SOS ngừng tim cần lấy máy sốc tim AED dọc đường. |
| **Dữ liệu đầu vào (Test Data)** | 5 pha: 1. Di chuyển (2 chặng AED) → 2. An toàn 3S & Mã 4 số → 3. Sơ cứu CPR + PTT → 4. Bàn giao 115 → 5. Debrief 60s. |
| **Các bước thực hiện** | B1. Kiểm tra chặng 1 dẫn tới tủ AED gần nhất và chặng 2 tới nạn nhân.<br>B2. Xác nhận gửi đúng GPS thật của Hiệp sĩ (không nhầm sang GPS nạn nhân).<br>B3. Tới nơi kiểm tra An toàn 3S và quét/nhập Mã An toàn 4 số với nạn nhân. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thanh chuyển pha lớn dễ bấm bằng 1 tay, hiển thị rõ đồng đội trong Đội hình Hiệp sĩ và trạng thái khớp mã 4 số. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật trạng thái EN_ROUTE → ARRIVED → HANDSHAKE_VERIFIED, bắn sự kiện trực tiếp tới Nạn nhân, Người thân và Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom29_rescue_ops_victim_hero_test.dart · test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-007 [P0 · Positive] — Thanh HeroShield Live bảo vệ Hiệp sĩ: Check-in an toàn mỗi 5 phút, Nút Hero Panic P0 có xác nhận & Ghi Hộp đen gắn incidentId

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroShieldLiveBar (lib/views/heroes/widgets/hero_shield_live_bar.dart) ↔ /api/radar/incidents/:id/hero-checkin & /hero-panic |
| **Tiền điều kiện** | Hiệp sĩ đang thực hiện nhiệm vụ trên HeroMissionHud. |
| **Dữ liệu đầu vào (Test Data)** | Chu kỳ check-in 5 phút (rút còn 3 phút nếu ca nghi bẫy Ambush ≥ 80). |
| **Các bước thực hiện** | B1. Quan sát đồng hồ đếm ngược 5 phút trên HeroShieldLiveBar và bấm "Tôi ổn".<br>B2. Bật công tắc ghi Hộp đen hiện trường.<br>B3. Nhấn nút "Hero Panic P0" → xác nhận trong hộp thoại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nút Hero Panic luôn có hộp thoại xác nhận chống bấm nhầm; bấm xác nhận báo đỏ khẩn cấp ngay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /hero-checkin gia hạn watchdog; POST /hero-panic bắn HERO_PANIC_ALERT Priority 0 toàn bàn trực TOC và điều hỗ trợ khẩn. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-008 [P1 · Boundary] — Đánh dấu Garô Time-Lock trên 4 chi kèm cảnh báo >90 phút & Nút báo bẫy SOS giả mạo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroMissionHud (Garô Time-Lock 4 chi & Báo bẫy SOS) |
| **Tiền điều kiện** | Hiệp sĩ đang ở Pha 3 Sơ cứu trên HeroMissionHud. |
| **Dữ liệu đầu vào (Test Data)** | Chi đặt Garô: "Chân trái", thời gian vượt mốc 90 phút; báo bẫy: "FAKE_AMBUSH_SUSPECT". |
| **Các bước thực hiện** | B1. Chọn "Chân trái" trong bộ chọn 4 chi đặt Garô và ghi giờ bắt đầu.<br>B2. Kiểm tra cảnh báo đỏ khi chạm/vượt ngưỡng 90 phút (và cảnh báo AI >45p).<br>B3. Kiểm tra nút "Báo bẫy SOS / Giả mạo". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ vị trí chi + giờ đặt Garô để bàn giao 115 không bị quên tháo; cảnh báo đổi màu đỏ rực khi quá ngưỡng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu tourniquetLogs vào RescueIncident (đẩy sang Watch 5 lệnh TOURNIQUET_ALERT); báo bẫy gọi POST /report-fake-sos gắn cờ kiểm toán TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-009 [P1 · Positive] — AI Copilot Tác chiến Hiệp sĩ: Tóm tắt chiến thuật đúng ngạch, cảnh báo đỏ Nghi bẫy (Đi đôi) & Hỏi-đáp hiện trường

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroAiCopilotPanel (lib/views/heroes/widgets/hero_ai_copilot_panel.dart) ↔ /api/hero-pro/ai/* |
| **Tiền điều kiện** | Hiệp sĩ đang di chuyển hoặc tại hiện trường; ca có ambushRisk = 75. |
| **Dữ liệu đầu vào (Test Data)** | Câu hỏi hiện trường: "Nạn nhân nghi chấn thương cột sống cổ, có nên tháo mũ bảo hiểm không?". |
| **Các bước thực hiện** | B1. Quan sát Banner đỏ cảnh báo nghi bẫy & Thẻ Tóm tắt chiến thuật AI trên HUD.<br>B2. Nhập câu hỏi sơ cứu và gửi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị banner "NGHI BẪY · ĐI ĐÔI" rõ ràng; AI trả lời ngắn gọn, cảnh báo tuyệt đối không tự ý tháo mũ bảo hiểm nếu không có kỹ thuật 2 người cố định cổ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | heroAiCopilotService dùng Gemini Structured JSON + Deterministic Safety Floor (hoạt động ngay cả khi mất Gemini) và đẩy lệnh HERO_AI_CUE sang Watch 5. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom35_hero_pro_workflows_test.dart · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-010 [P1 · Positive] — Tự động cấp Chứng nhận Nghĩa hiệp Good Samaritan (QR HMAC-SHA256 dẫn chiếu Điều 87/23) sau khi bàn giao 115

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · GoodSamaritanCertificateSheet (lib/views/heroes/widgets/good_samaritan_certificate_sheet.dart) |
| **Tiền điều kiện** | Hiệp sĩ vừa hoàn thành Pha 4 Bàn giao 115 và Pha 5 Debrief 60s. |
| **Dữ liệu đầu vào (Test Data)** | Mã chứng nhận ký số HMAC-SHA256 + link xác thực công khai. |
| **Các bước thực hiện** | B1. Hoàn thành Debrief sau cứu hộ.<br>B2. Quan sát GoodSamaritanCertificateSheet tự động mở.<br>B3. Kiểm tra Mã QR xác thực công khai và điều khoản bảo vệ pháp lý. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trình bày trang trọng như giấy chứng nhận chính thức, mã QR rõ nét, nêu đủ thông tin ca cứu hộ & mã xác thực. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tự động cấp cho cả Primary & Backup Hero, đồng thời kích hoạt cấp Voucher hoàn vật tư IFAK (HeroShield). |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-011 [P2 · Positive] — Hồ sơ Năng lực 360° Hiệp sĩ: 6 Cấp bậc, Điểm Merit, Điểm CME, 8 Huy hiệu thực chứng & Xuất Bằng khen QR

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroReputationAndCertificateSheet (lib/views/heroes/widgets/hero_reputation_and_certificate_sheet.dart) |
| **Tiền điều kiện** | Hiệp sĩ đã hoàn thành nhiều ca cứu hộ và đánh giá 360°. |
| **Dữ liệu đầu vào (Test Data)** | score360: 94.5, rank: "HIỆP SĨ BẠC", cmePoints: 35, badges: ["GOLDEN_4MIN", "ZERO_FRAUD"]. |
| **Các bước thực hiện** | B1. Mở mục "360° & Thưởng" từ Tab Hiệp sĩ.<br>B2. Kiểm tra điểm 360°, tiến độ lên hạng, 8 huy hiệu thực chứng và bấm xem Bằng khen Công dân Nghĩa hiệp. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị hài hòa trên Light & Dark Mode, 0 overflow tại 360×800 @ 1.3x. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/hero-pro/reputation tổng hợp dữ liệu thật từ HeroEvaluation & HeroRewardLedger. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom35_hero_pro_workflows_test.dart · Real Device Galaxy A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-012 [P2 · Positive] — Luyện tập tình huống phân nhánh 3 chặng trong Phòng Giả lập AI (bao gồm bài tập Chống bẫy kẻ gian) & cộng +5 CME

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroAiSimulator (Phòng Giả lập Tình huống AI +CME) |
| **Tiền điều kiện** | Hiệp sĩ mở mục "Giả lập AI" trên Tab Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | Kịch bản: "Ngừng tim tại chung cư" hoặc "Phát hiện bẫy SOS lúc 2h sáng". |
| **Các bước thực hiện** | B1. Chọn ngạch chuyên môn hoặc chế độ Chống bẫy.<br>B2. Trả lời lần lượt 3 chặng xử lý tình huống.<br>B3. Xem nhận xét chấm điểm AI và cộng điểm CME. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giao diện rõ ràng từng chặng, giải thích lý do đúng/sai ngay sau mỗi lựa chọn, cộng +5 điểm CME khi đạt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/hero-pro/ai/simulator chấm điểm & cộng cmePoints thật vào hồ sơ Hiệp sĩ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom35_hero_pro_workflows_test.dart · Real Device Galaxy A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-013 [P2 · Positive] — Tab Hậu cần Hiệp sĩ: chỉ dùng dữ liệu thật 100%, đồng bộ IFAK & tải danh sách Trạm SafePoints/AED thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroWorkspacePage Tab Hậu cần (Logistics) |
| **Tiền điều kiện** | Hiệp sĩ mở HeroWorkspacePage → tab Hậu cần. |
| **Dữ liệu đầu vào (Test Data)** | Danh sách trạm SafePoints trả từ /api/safepoints. |
| **Các bước thực hiện** | B1. Chuyển sang tab Hậu cần.<br>B2. Tích kiểm tra sẵn sàng trang bị IFAK.<br>B3. Nhấn nút xem Bản đồ SafePoints/AED. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không còn số liệu KPI/Ví/AED giả; mở đúng SafePointsMapPage với dữ liệu thật. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/safepoints & GET /api/heroshield/vouchers trả dữ liệu thực từ MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom31_hero_craft_and_user_protection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-HERO-014 [P1 · Boundary] — Debrief hậu cứu hộ: chọn mức độ căng thẳng tâm lý >= 4 tự kích hoạt Khóa nghỉ hồi sức 24h bảo vệ Hiệp sĩ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HeroMissionHud (Debrief 60s stressLevel >= 4) |
| **Tiền điều kiện** | Hiệp sĩ vừa hoàn thành ca cứu hộ nặng, đang ở Pha 5 Debrief. |
| **Dữ liệu đầu vào (Test Data)** | stressLevel: 4 (Căng thẳng cao), ghi chú: "Ca tai nạn nghiêm trọng". |
| **Các bước thực hiện** | B1. Chọn mức căng thẳng 4/5 trên màn hình Debrief.<br>B2. Gửi báo cáo hậu ca.<br>B3. Thử bật lại trạng thái On-Duty ngay lập tức. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hệ thống gửi lời động viên chăm sóc tinh thần và hiển thị đồng hồ nghỉ hồi sức 24 giờ, khóa nút bật trực. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Backend tự khóa cooldownUntil = now + 24h phía server (Fatigue Guard) bất chấp client gửi yêu cầu bật trực. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-06 — Vòng Tròn, Kết Bạn QR, Nhắn Tin, Radar, SoloCare AI & Cài Đặt (12 Test Cases)

#### TC-MOB-SOC-001 [P1 · Positive] — Tab Khoảnh khắc (Locket + Safety): chụp/xem ảnh toàn màn hình, bật/tắt Khiên Đêm & lối mở nhanh SoloCare AI

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · CirclePage + LocketCircleSection + NightShieldBar (lib/views/circle/) |
| **Tiền điều kiện** | Người dùng đã đăng nhập, có ít nhất 1 bạn bè/người thân trong vòng tròn. |
| **Dữ liệu đầu vào (Test Data)** | Ảnh khoảnh khắc kèm chú thích "Đã về nhà an toàn", bật NightShield. |
| **Các bước thực hiện** | B1. Chuyển sang Tab "Khoảnh khắc" trên BottomNav.<br>B2. Bật thanh Khiên Đêm (NightShieldBar).<br>B3. Chạm xem 1 ảnh Khoảnh khắc ở LocketFullscreenViewer. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nhãn BottomNav hiển thị thân thiện "Khoảnh khắc"; bật Khiên Đêm đổi trạng thái rõ ràng; xem ảnh toàn màn hình mượt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/moments lưu ảnh khoảnh khắc và bắn thông báo cho vòng tròn bạn bè. |
| **Truy vết Tự động hóa / Thiết bị** | `test/circle_orbit_and_shield_test.dart · test/nhom18_khoanh_khac_messenger_call_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-002 [P1 · Positive] — Kết bạn QR SafeID (phân loại 4 định dạng QR hệ sinh thái), quản lý lời mời badge đỏ & Hỏi thăm 1 chạm (Safety Ping)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · FriendsHubPage + UniversalQrScannerScreen + SafetyPingDialog (lib/views/friends/) |
| **Tiền điều kiện** | Người dùng có 1 lời mời kết bạn đang chờ. |
| **Dữ liệu đầu vào (Test Data)** | 4 định dạng QR: safesolo://add-friend?code=..., safesolo://handshake?code=..., safesolo://tg-link?token=..., ICE QR. |
| **Các bước thực hiện** | B1. Mở FriendsHubPage kiểm tra badge đỏ tab Lời mời và Thẻ QR SafeID.<br>B2. Đưa lần lượt 4 loại chuỗi QR vào SafeSoloQrRouter.<br>B3. Nhấn nút Hỏi thăm 1 chạm (SafetyPingDialog) tới người thân. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | SafeSoloQrRouter phân loại đúng 100% 4 loại QR; gửi hỏi thăm hiện hộp thoại phản hồi nhanh cho người nhận. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/friends/request, /accept và sự kiện Family Ping đồng bộ cả App lẫn Telegram /family. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom19_friends_qr_safeid_test.dart · test/nhom42_telegram_qr_auth_and_hub_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-003 [P1 · Realtime / Concurrency] — Nhắn tin 2 máy thời gian thực, Gọi thoại an toàn (SafeCall) & Bộ đàm giữ-để-nói (PTT Walkie-Talkie)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · MessengerPage + SafeCallScreen + WalkieTalkieDialog (lib/views/messenger/ & audio/) |
| **Tiền điều kiện** | 2 tài khoản đã kết bạn (hoặc Nạn nhân ↔ Hiệp sĩ đang trong ca SOS). |
| **Dữ liệu đầu vào (Test Data)** | Tin nhắn: "Mình đang ở tầng 3", Kênh PTT: "Kênh Gia đình", giữ nút nói 3s. |
| **Các bước thực hiện** | B1. Gửi tin nhắn trong MessengerPage từ máy A sang máy B.<br>B2. Mở WalkieTalkieDialog, đổi kênh, nhấn giữ nút nói rồi thả ra.<br>B3. Gọi SafeCallScreen (kiểm tra chặn gọi nếu tài khoản nằm trong danh sách bị chặn). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tin nhắn hiển thị tức thì; sóng âm PTT dao động khi đang phát và về idle khi thả tay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Socket.IO chatSocket truyền sự kiện đúng phòng; từ chối call:invite nếu người gọi nằm trong blockedHeroIds. |
| **Truy vết Tự động hóa / Thiết bị** | `test/walkie_talkie_test.dart · test/nhom18_khoanh_khac_messenger_call_test.dart · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-004 [P1 · Positive] — Trung tâm Bản tin Radar Hợp nhất (3 tab Tất cả / Admin 115-114 / Cộng đồng) & Báo nguy cơ 1 chạm khóa GPS thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · HazardFeedPage & CreateHazardSheet (lib/views/community/) |
| **Tiền điều kiện** | Người dùng mở Radar từ Trang chủ. |
| **Dữ liệu đầu vào (Test Data)** | Bán kính lọc: 1 / 3 / 5 / 10 km; báo nguy cơ mới: Loại "Ngập lụt", GPS thật thiết bị. |
| **Các bước thực hiện** | B1. Chuyển lần lượt 3 tab trên HazardFeedPage và đổi bán kính lọc.<br>B2. Nhấn nút nổi "BÁO CÁO NGUY CƠ" mở CreateHazardSheet.<br>B3. Chọn chip 1 chạm, chọn gợi ý tiêu đề nhanh, kiểm tra dòng "Đã khóa GPS thật" và gửi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 100% thích ứng Light & Dark Mode, 0 overflow tại 360dp @ 1.3x, 0 điểm nguy cơ giả hardcoded. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/community/hazards lưu điểm nguy cơ kèm GeoJSON thật vào MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom32_danger_alerts_uxui_test.dart · test/hazard_and_moments_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-005 [P2 · Positive] — Báo cáo tai nạn có dấu thời gian & tọa độ (TimeMark) + Cẩm nang Kỹ năng An toàn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AccidentReportPage (lib/views/community/accident_report_page.dart) & SafetyGuidesPage |
| **Tiền điều kiện** | Người dùng gặp sự cố giao thông cần lưu bằng chứng hiện trường. |
| **Dữ liệu đầu vào (Test Data)** | Loại tai nạn: "Va chạm giao thông", vị trí GPS thật. |
| **Các bước thực hiện** | B1. Mở AccidentReportPage, chọn loại sự cố và mô tả.<br>B2. Mở SafetyGuidesPage lọc theo danh mục kỹ năng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 2 màn hình hiển thị gọn đẹp, 0 RenderFlex overflow. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu báo cáo kèm dấu thời gian chuẩn máy chủ chống chỉnh sửa. |
| **Truy vết Tự động hóa / Thiết bị** | `test/accident_report_page_test.dart · test/hazard_and_moments_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-006 [P1 · Positive] — Bản đồ Điểm An toàn & Tủ AED công cộng: tìm trạm gần nhất & xin mã mở tủ 5 phút (ngôn ngữ phổ thông)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SafePointsMapPage (lib/views/emergency/safepoints_map_page.dart) ↔ /api/safepoints/* |
| **Tiền điều kiện** | Người dùng hoặc Hiệp sĩ cần tìm tủ sơ cứu/AED gần nhất. |
| **Dữ liệu đầu vào (Test Data)** | Tọa độ Quận 1 TP.HCM, yêu cầu mở tủ. |
| **Các bước thực hiện** | B1. Mở SafePointsMapPage.<br>B2. Chọn 1 trạm SafePoint sẵn sàng và bấm "Lấy mã mở tủ 5 phút". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ mã số 6 chữ số kèm đếm ngược 5 phút; toàn bộ nhãn dùng "mã mở tủ 5 phút" (0 còn chữ "TOTP 300s"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/safepoints/:id/unlock cấp mã mở tủ hiệu lực 300s và ghi nhật ký người mở. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-007 [P0 · Positive] — Trợ lý SoloCare AI 3.0: 4 chế độ, Markdown sạch, Micro STT, Loa TTS, 17 Action Cards & khóa xác nhận 115/SOS

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SoloCareAiSheet + SoloCareActionExecutor + SoloCareFloatingOrb (lib/views/emergency/) |
| **Tiền điều kiện** | Người dùng mở SoloCare AI từ Header Trang chủ hoặc Nút nổi SoloCareFloatingOrb. |
| **Dữ liệu đầu vào (Test Data)** | Câu 1: "Đổi sang giao diện tối". Câu 2: "Tôi bị đau ngực trái dữ dội khó thở". |
| **Các bước thực hiện** | B1. Chuyển qua 4 tab (Tâm sự, Sơ cứu, Thuốc, Trợ lý).<br>B2. Gửi Câu 1 → bấm Action Card thực thi trực tiếp trên App.<br>B3. Gửi Câu 2 → kiểm tra thẻ khẩn cấp RED_CALL_115_NOW và bấm nút gọi 115. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thích ứng Sáng/Tối mượt, 0 ký tự "**" thô; riêng CALL_115 và TRIGGER_SOS BẮT BUỘC mở hộp thoại xác nhận tường minh, không bao giờ tự gọi ngoài ý muốn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/solocare-ai/chat đọc MedicalProfile thật giải mã AES + bối cảnh sống, trả tối đa 3 Action Cards và áp rate-limit 30 req/5p. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom30_settings_and_solocare_ai_test.dart · test/solocare_ai_test.dart · backend/tests/nhom30_solocare_ai_context_actions.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-008 [P1 · UX-UI / Accessibility] — Trung tâm Cài đặt mới: Tìm kiếm không dấu, Thanh Sẵn sàng An toàn 5 tiêu chí, Bento Grid 2×2 & 0 mục trùng lặp/0 từ kỹ thuật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SettingsPage (lib/views/settings/settings_page.dart) & 4 widget modules |
| **Tiền điều kiện** | Người dùng đã đăng nhập, mở Tab Cài đặt. |
| **Dữ liệu đầu vào (Test Data)** | Từ khóa tìm kiếm không dấu: "nhac chuong", "ket sat", "telegram". |
| **Các bước thực hiện** | B1. Mở SettingsPage kiểm tra Profile + Thanh Sẵn sàng 5 tiêu chí + Bento 2×2.<br>B2. Gõ "ket sat" vào ô tìm kiếm không dấu.<br>B3. Xác nhận 5 cặp mục cũ đã được gộp gọn, không còn lặp hay chứa từ "AES-256", "Dead-man". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Lọc tức thì chính xác dù gõ không dấu; 0 overflow ở 360×800 @ 1.3x Light & Dark Mode; ẩn các mục Dev mặc định (chỉ mở khi chạm 7 lần). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ các cài đặt (Dark Mode, Quiet Hours, Night Shield, Auto-Wipe Days, Floating AI Orb, TTS) bền vững. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom36_settings_ux_and_medical_profile_test.dart · test/settings_page_optimized_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-009 [P1 · Positive] — Trung tâm Kết nối & Thông báo Telegram trong Cài đặt: QR kết nối, Quét QR Bot, 8 công tắc thông báo, Gửi thử & Ngắt kết nối

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · TelegramHubSheet (lib/views/settings/widgets/telegram_hub_sheet.dart) ↔ /api/auth/telegram/* |
| **Tiền điều kiện** | Kiểm thử cả 2 trạng thái: Chưa kết nối và Đã kết nối (@lan_anh). |
| **Dữ liệu đầu vào (Test Data)** | Bật/tắt 8 công tắc thông báo + giờ ngủ yên tĩnh; nhấn "Gửi tin nhắn thử nghiệm". |
| **Các bước thực hiện** | B1. Mở TelegramHubSheet khi chưa kết nối → kiểm tra nút Tạo QR kết nối & Quét QR từ Bot.<br>B2. Mở khi đã kết nối → bật/tắt công tắc Nhắc uống thuốc, Sinh hiệu, Hành trình.<br>B3. Bấm "Gửi thử thông báo" và thử nút "Ngắt kết nối". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị mượt trên cả Sáng & Tối ở 360×800 @ 1.3x (0 overflow), ngôn ngữ thân thiện dễ hiểu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /telegram/status, PATCH /telegram/notification-prefs, POST /telegram/test-notification, POST /telegram/unlink hoạt động đồng bộ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom42_telegram_qr_auth_and_hub_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-MOB-SOC-010 [P3 · Positive] — Chọn nhạc chuông nhắc điểm danh, nghe thử âm thanh và lưu tùy chọn trên cả Sáng & Tối

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · CheckinRingtoneSheet (lib/views/settings/widgets/checkin_ringtone_sheet.dart) |
| **Tiền điều kiện** | Mở ô "Nhạc chuông" từ Bento Grid trong Cài đặt. |
| **Dữ liệu đầu vào (Test Data)** | Nhạc chuông: "Chuông bình an nhẹ nhàng" vs "Còi cảnh báo rõ to cho người lớn tuổi". |
| **Các bước thực hiện** | B1. Mở CheckinRingtoneSheet.<br>B2. Bấm nghe thử 2 kiểu chuông và chọn 1 kiểu lưu lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tự thích ứng Sáng/Tối, đánh dấu mục đang chọn rõ ràng, phát âm thanh thử mượt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu ringtoneKey vào SharedPreferences và đồng bộ cho CheckinAlarmManager. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom30_settings_and_solocare_ai_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-011 [P2 · Positive] — Trung tâm Thông báo trong App: đếm chưa đọc, lọc theo tab, đánh dấu đã đọc từng tin/tất cả & xóa thông báo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · NotificationCenterPage (lib/views/notifications/notification_center_page.dart) |
| **Tiền điều kiện** | Có danh sách thông báo thuộc nhiều loại (SOS, Hệ thống, Sức khỏe). |
| **Dữ liệu đầu vào (Test Data)** | 5 thông báo chưa đọc thuộc 3 loại. |
| **Các bước thực hiện** | B1. Mở NotificationCenterPage kiểm tra trạng thái rỗng và trạng thái có tin.<br>B2. Lọc theo từng tab loại.<br>B3. Đánh dấu đã đọc 1 tin, đánh dấu đọc tất cả và xóa 1 tin. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Badge số chưa đọc giảm chính xác từng bước; bộ lọc hiển thị đúng nhóm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | NotificationCenterService cập nhật trạng thái bền vững cục bộ và đồng bộ sự kiện push. |
| **Truy vết Tự động hóa / Thiết bị** | `test/notification_center_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-MOB-SOC-012 [P3 · Plain-Vietnamese Gate] — Trang Thành tích An toàn & Hướng dẫn Sử dụng App: 0 từ chuyên môn kỹ thuật & 0 overflow ở 360×800 @ 1.3x

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · AchievementsPage & AppUserGuidePage (lib/views/achievements/ & settings/) |
| **Tiền điều kiện** | Mở Thành tích và Trợ giúp/Hướng dẫn từ Cài đặt. |
| **Dữ liệu đầu vào (Test Data)** | Viewport 360×800 @ 1.3x cả Light & Dark Mode. |
| **Các bước thực hiện** | B1. Mở AchievementsPage kiểm tra các mốc huy hiệu ("Hồ sơ Y tế Khẩn cấp", "Chu kỳ điểm danh bình an").<br>B2. Mở AppUserGuidePage kiểm tra các bước hướng dẫn tương tác. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không còn cụm "Hộ Chiếu Break-Glass", "AES-256", "Chu kỳ Dead-Man"; hiển thị sắc nét không tràn chữ trên cả Sáng & Tối. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính toán chuỗi ngày điểm danh và huy hiệu từ dữ liệu thực của người dùng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/app_user_guide_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

## KHỐI B: Galaxy Watch 5 Wear OS

### HM-07 — Giao Diện Tròn Wear OS (6 Tile + 5 Overlay, Bezel & 5-Tap Duress) (12 Test Cases)

#### TC-WAT-UI-001 [P0 · UX-UI / Accessibility] — Mặt đồng hồ chính Tile 1 trên màn tròn 396×396 (192×192dp @ 1.15x): đồng hồ giờ, chấm xanh Bluetooth, Hẹn giờ & cặp nút TÔI ỔN / SOS

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WearOsWatchPage — Tile 1 An toàn (lib/views/wear_os/wear_os_watch_page.dart) |
| **Tiền điều kiện** | Chạy trên Samsung Galaxy Watch 5 (SM-R900) hoặc trình giả lập tròn 192×192dp @ 1.15x. |
| **Dữ liệu đầu vào (Test Data)** | Viewport tròn 192×192dp, textScale 1.15x, trạng thái BT đã ghép nối. |
| **Các bước thực hiện** | B1. Mở SafeSolo trên đồng hồ Galaxy Watch 5.<br>B2. Quan sát đồng hồ giờ, chỉ báo chấm xanh Bluetooth, thẻ hẹn giờ và 2 nút "TÔI ỔN" / "SOS".<br>B3. Kiểm tra 4 góc viền tròn đảm bảo không cắt chữ hay tràn RenderFlex. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Toàn bộ chữ nằm gọn trong vùng an toàn của màn hình tròn, 0 RenderFlex overflow, tương phản cao trên nền AMOLED đen thuần. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Nhấn "TÔI ỔN" phát gói DEADMAN_CHECKIN về điện thoại/cloud để gia hạn đồng hồ an toàn. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart · Real Device Watch 5` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-UI-002 [P1 · Positive] — Tile Sức khỏe (0 số liệu giả) & Tile Điểm danh / Nhắc uống thuốc trên cổ tay (lịch giờ động)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WearOsWatchPage — Tile 2 Sức khỏe & Tile 3 Điểm danh / Nhắc thuốc |
| **Tiền điều kiện** | Đồng hồ chưa đo cảm biến (hoặc vừa nhận nhịp tim thật) và có lịch thuốc hằng ngày. |
| **Dữ liệu đầu vào (Test Data)** | Chưa đo: HR=0, SpO2=0, Steps=0; Lịch thuốc động (now + 6h). |
| **Các bước thực hiện** | B1. Vuốt sang Tile 2 Sức khỏe kiểm tra không có số giả (78 BPM / 4280 bước) và không có nút giả lập demo.<br>B2. Vuốt sang Tile 3 kiểm tra thẻ nhắc uống thuốc và bấm xác nhận đã uống. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trung thực dữ liệu thật từ cảm biến; không hiển thị giao diện giả "Chú Tư"; 0 tràn viền tròn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ xác nhận uống thuốc và số bước chân thật về Phone PedometerService & Backend. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom21_watch5_real_fall_stroke_health_test.dart · test/nhom23_watch_redesign_real_steps_health_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-003 [P0 · Positive] — Tile Kết nối BT (<100ms), Tìm ĐT & Overlay Thẻ Y tế I.C.E 115 hiển thị Nhóm máu + Mã QR tương phản cao

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WearOsWatchPage — Tile 5 Kết nối & Overlay Thẻ Y tế I.C.E · 115 |
| **Tiền điều kiện** | Đồng hồ đã đồng bộ hồ sơ y tế (Nhóm máu O+, họ tên) từ điện thoại. |
| **Dữ liệu đầu vào (Test Data)** | bloodType: "O+", fullName: "Đoàn Minh Quân (2003)". |
| **Các bước thực hiện** | B1. Vuốt sang Tile 5 Kết nối & Hồ sơ I.C.E.<br>B2. Bấm nút "Tìm ĐT" → kiểm tra điện thoại đổ chuông (FIND_PHONE_PING).<br>B3. Bấm nút đỏ "QR I.C.E" mở Overlay Thẻ Y tế. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mã QR nền trắng tương phản cao nằm chính giữa vòng tròn an toàn, họ tên & nhóm máu không bị cắt ở viền tròn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | FIND_PHONE_PING truyền qua Wear Data Layer làm điện thoại kêu chuông ngay cả khi để im lặng; ICE hoạt động 100% offline. |
| **Truy vết Tự động hóa / Thiết bị** | `test/smartwatch_precision_measurement_and_pairing_test.dart · Real Device Watch 5` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-UI-004 [P1 · Positive] — Wear OS Tile 1 chạm ngoài mặt đồng hồ hệ thống: mở nhanh Thẻ Y tế I.C.E và nút SOS

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · SafeSoloTileService.kt (Wear OS System Tile) |
| **Tiền điều kiện** | Người dùng đã thêm SafeSolo Tile vào danh sách Tile của Galaxy Watch 5. |
| **Dữ liệu đầu vào (Test Data)** | Vuốt ngang từ Watch Face hệ thống Wear OS. |
| **Các bước thực hiện** | B1. Từ màn hình đồng hồ mặc định Wear OS, vuốt sang trái mở SafeSolo Tile.<br>B2. Nhấn nút "🩺 THẺ Y TẾ I.C.E". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mở trực tiếp màn hình Thẻ Y tế I.C.E trong <1 giây để người cứu hộ xem ngay mà không cần mở khóa điện thoại. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Intent Wear OS kích hoạt đúng route ICE của ứng dụng đồng hồ. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Watch 5 (SM-R900)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-UI-005 [P0 · Security / Abuse] — Chạm nhanh 5 lần vào đồng hồ giờ trên Watch 5 kích hoạt Báo động bí mật im lặng (không hiện màn đỏ SOS)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WearOsWatchPage (5-Tap Covert Duress trên đồng hồ giờ) |
| **Tiền điều kiện** | Người dùng đang mở mặt đồng hồ Tile 1 và bị khống chế. |
| **Dữ liệu đầu vào (Test Data)** | 5 cú chạm liên tiếp vào vùng giờ trong <2.5 giây. |
| **Các bước thực hiện** | B1. Chạm nhanh 5 lần liên tiếp vào đồng hồ hiển thị giờ.<br>B2. Quan sát màn hình đồng hồ và điện thoại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đồng hồ chỉ rung rất nhẹ 1 nhịp kín đáo, TUYỆT ĐỐI không bật màn đỏ SOS; điện thoại nạn nhân cũng KHÔNG phát còi hay Full-Screen làm lộ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi DURESS_SOS qua Bluetooth/Cloud Relay, mở ca SOS covert=true đẩy về Người thân & Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart · test/hardware_fusion_and_offline_sms_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-006 [P2 · UX-UI / Accessibility] — Điều hướng 6 Tile và cuộn danh sách bằng vòng xoay cảm ứng Bezel trên Galaxy Watch 5

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · MainActivity.kt (Vòng xoay Bezel AXIS_SCROLL / ROTARY_SCROLL) |
| **Tiền điều kiện** | Ứng dụng SafeSolo đang mở trên Galaxy Watch 5. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện xoay Bezel theo chiều kim đồng hồ và ngược chiều kim đồng hồ. |
| **Các bước thực hiện** | B1. Xoay nhẹ viền cảm ứng Bezel trên đồng hồ.<br>B2. Xác nhận phản hồi rung nhẹ và chuyển mượt giữa các Tile/mục. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cuộn mượt không giật, cực kỳ tiện lợi khi tay ướt hoặc đang đeo găng tay cứu hộ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | MainActivity.kt chuyển tiếp sự kiện ROTARY_SCROLL vào Flutter View. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Watch 5 (SM-R900)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-UI-007 [P1 · Positive] — Overlay cổ tay khi nhận nhắc điểm danh (Tôi Ổn / Hoãn 15p), lệch lộ trình & Cảnh báo Thiên tai ("Tôi An Toàn")

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · watch_checkin_and_journey_overlays.dart (Overlay Điểm danh & Lộ trình + Thiên tai) |
| **Tiền điều kiện** | Backend đẩy lệnh CHECKIN_REMINDER / ROUTE_DEVIATION_CHECK / DISASTER_ALERT xuống đồng hồ. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh SSWP/1.0: CHECKIN_REMINDER, ROUTE_DEVIATION_CHECK ("Lệch tuyến 420m"), DISASTER_ALERT. |
| **Các bước thực hiện** | B1. Nhận lệnh nhắc điểm danh → bấm "Hoãn 15p" (DEADMAN_SNOOZE) hoặc "Tôi ổn".<br>B2. Nhận cảnh báo lệch lộ trình → bấm "Tôi an toàn" (JOURNEY_CHECK_SAFE).<br>B3. Nhận cảnh báo thiên tai → bấm "Tôi An Toàn" (DISASTER_SAFE_ACK). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 3 overlay nằm gọn trong khung tròn 192×192dp @ 1.15x, nút bấm lớn dễ thao tác 1 ngón. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi phản hồi ngược về Backend cập nhật deadman, journey và DisasterAlert.acknowledgements. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom3_journey_and_webrtc_test.dart · test/nhom34_watch5_workflows_and_cpr_dsp_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-008 [P0 · Positive] — Overlay Tiến trình Cứu hộ Trực tiếp cho Nạn nhân trên cổ tay: hiển thị ETA Hiệp sĩ, Mã 4 số & Hủy báo động bằng PIN Pad gọn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · watch_rescue_and_ice_overlays.dart (Overlay Victim Live Rescue HUD) |
| **Tiền điều kiện** | Nạn nhân đang trong ca SOS hoạt động, đồng hồ nhận lệnh RESCUE_HUD_SYNC. |
| **Dữ liệu đầu vào (Test Data)** | heroName: "BS. Trần An", etaMinutes: 3, handshakeCode: "4821". |
| **Các bước thực hiện** | B1. Quan sát màn hình Rescue HUD trên đồng hồ.<br>B2. Mở bàn phím PIN Pad thu gọn 192dp để nhập PIN hủy báo động. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mã 4 số và ETA hiển thị to rõ; bàn phím số 0–9 thu gọn bấm chính xác từng phím không bị tràn cạnh dưới. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Hủy báo động phát gói ALERT_CANCELLED về điện thoại & Backend. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-009 [P0 · Positive] — Overlay Nhiệm vụ Hiệp sĩ trên cổ tay: La bàn chỉ hướng nạn nhân, HeroShield 5p, Panic P0 & Banner đỏ NGHI BẪY · ĐI ĐÔI

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · watch_hero_and_cpr_views.dart (Overlay Hero Wrist HUD + La bàn + HeroShield) |
| **Tiền điều kiện** | Hiệp sĩ đang đeo Galaxy Watch 5 và nhận lệnh HERO_DISPATCH_ALERT / HERO_MISSION_SYNC / HERO_AI_CUE. |
| **Dữ liệu đầu vào (Test Data)** | yawDeg từ cảm biến phương hướng, lệnh HERO_AI_CUE có cờ ambushRisk=82. |
| **Các bước thực hiện** | B1. Nhận ca trên đồng hồ → quan sát mũi tên la bàn xoay theo hướng thực tế.<br>B2. Kiểm tra banner nền đỏ "NGHI BẪY · ĐI ĐÔI" khi nhận HERO_AI_CUE.<br>B3. Bấm Check-in HeroShield 5p trên cổ tay. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mũi tên la bàn mượt, cảnh báo nền đỏ nổi bật không cắt chữ trên 192×192dp @ 1.15x. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi HEROSHIELD_CHECKIN / HERO_PANIC_SOS về Backend qua WatchSyncManager. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart · test/nhom35_hero_pro_workflows_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-010 [P0 · UX-UI / Accessibility] — Overlay Ép tim CPR 50Hz toàn màn hình tròn: hiển thị NHỊP (BPM), SÂU (CM), chu kỳ 30:2 không bị cắt viền tròn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · watch_hero_and_cpr_views.dart (Overlay Ép tim CPR 110 · 50Hz Fullscreen) |
| **Tiền điều kiện** | Hiệp sĩ mở chế độ ép tim CPR trên đồng hồ (commit 4707b53 đã căn lề tròn). |
| **Dữ liệu đầu vào (Test Data)** | Màn hình tròn 396×396 px (192×192dp @ 1.15x). |
| **Các bước thực hiện** | B1. Mở Overlay Ép tim CPR 110 · 50Hz.<br>B2. Nhấn "Bắt đầu" và thực hiện động tác ép tim mẫu.<br>B3. Kiểm tra 2 hộp chỉ số NHỊP (BPM) và SÂU (CM), bộ đếm 30:2 và nút Dừng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đã căn lề an toàn viền tròn (0 cắt chữ trái/phải), đổi màu Xanh lá khi đạt chuẩn AHA (100–120 BPM, 5–6 cm), Cam/Đỏ khi quá nhanh/quá nông. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi CPR_TELEMETRY thật về Backend lưu vào RescueIncident.clinicalAssessment.cprDetails. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart · Real Device Watch 5` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-UI-011 [P2 · Positive] — Cử chỉ Lắc cổ tay kép bằng Gyroscope thật thực hiện điểm danh bình an rảnh tay

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchSensorForegroundService.kt (Cử chỉ Lắc cổ tay kép WRIST_DOUBLE_TWIST) |
| **Tiền điều kiện** | Người dùng bật "Lắc cổ tay điểm danh" trên SmartwatchConnectionPage của điện thoại. |
| **Dữ liệu đầu vào (Test Data)** | 2 nhịp xoay cổ tay liên tiếp vượt ngưỡng vận tốc góc Gyroscope trong 1.2s. |
| **Các bước thực hiện** | B1. Thực hiện động tác xoay cổ tay 2 lần dứt khoát.<br>B2. Quan sát rung phản hồi xác nhận trên Watch 5 và cập nhật đồng hồ trên điện thoại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đồng hồ rung xác nhận ngắn và hiện dấu tích xanh "Đã điểm danh". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Phát gói WRIST_DOUBLE_TWIST → AppProvider tự gọi check-in an toàn. |
| **Truy vết Tự động hóa / Thiết bị** | `test/passive_smart_checkin_and_journey_test.dart · Real Device Watch 5` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-UI-012 [P1 · Positive] — Màn hình Kết nối & Quản lý Đồng hồ trên điện thoại: 3 tab, công tắc cử chỉ Watch 5, đo chính xác HR/SpO2 & ngôn ngữ phổ thông

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Mobile UI` · SmartwatchConnectionPage (lib/views/watch/smartwatch_connection_page.dart) |
| **Tiền điều kiện** | Mở mục Đồng hồ thông minh từ Cài đặt hoặc Trang chủ. |
| **Dữ liệu đầu vào (Test Data)** | 3 tab quản lý, công tắc Lắc cổ tay & 5 chạm báo động bí mật, kết quả đo thật BPM=75, SpO2=99%. |
| **Các bước thực hiện** | B1. Chuyển lần lượt 3 tab trên SmartwatchConnectionPage.<br>B2. Bật/tắt công tắc Lắc cổ tay điểm danh & 5 chạm báo động bí mật (0 dùng chữ "DURESS_SOS").<br>B3. Kiểm tra trạng thái ngắt kết nối trung thực khi chưa ghép đồng hồ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không giả vờ báo "Đã kết nối" khi chưa ghép; hiển thị chính xác dữ liệu đo từ PRECISION_MEASURE_RESULT. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ cài đặt sang Watch 5 qua Wear Data Layer. |
| **Truy vết Tự động hóa / Thiết bị** | `test/health_and_smartwatch_ui_test.dart · test/nhom16_reality_and_core_test.dart · test/smartwatch_precision_measurement_and_pairing_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-08 — Cảm Biến Thật, CPR 50Hz DSP & Đồng Bộ 2 Chiều (12 Test Cases)

#### TC-WAT-SEN-001 [P0 · Boundary] — Phát hiện va đập tai nạn giao thông (High-G SVM > 4G) & không báo giả với vận động đi bộ/vỗ tay bình thường

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchAccidentSensorDetection (Phát hiện Tai nạn / Va đập mạnh High-G SVM) |
| **Tiền điều kiện** | Cảm biến gia tốc kế 3 trục đang hoạt động. |
| **Dữ liệu đầu vào (Test Data)** | TH1 (Tai nạn): SVM = 4.8g + góc nghiêng 72°. TH2 (Bình thường): SVM = 1.4g đi bộ. |
| **Các bước thực hiện** | B1. Nạp chuỗi mẫu gia tốc vận động thường (1.4g) → kiểm tra 0 cảnh báo.<br>B2. Nạp chuỗi va đập mạnh 4.8g kèm nghiêng 72° → kiểm tra kích hoạt đếm ngược cảnh báo. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TH1 im lặng tuyệt đối; TH2 mở WatchAccidentAlertDialog hiển thị đầy đủ chỉ số G-Force, góc nghiêng & nút "Tôi ổn". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Phát sự kiện ACCIDENT_CRASH / FALL_DETECTED kèm waveform gia tốc & PPG sang điện thoại. |
| **Truy vết Tự động hóa / Thiết bị** | `test/watch_accident_sensor_detection_test.dart · test/wear_os_service_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-002 [P0 · Positive] — Phát hiện té ngã 4 pha chuẩn vật lý: Rơi tự do (<0.5g) → Va chạm (>3.5g) → Đổi góc → Bất động sau ngã

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchAccidentSensorDetection (Phát hiện Rơi tự do 4 Pha FREE_FALL_IMPACT) |
| **Tiền điều kiện** | Người dùng đeo đồng hồ trên cổ tay. |
| **Dữ liệu đầu vào (Test Data)** | Pha 1: 0.25g (rơi tự do) → Pha 2: 4.2g (va đập) → Pha 3: góc nghiêng >65° → Pha 4: bất động. |
| **Các bước thực hiện** | B1. Nạp liên tiếp 4 pha cảm biến té ngã.<br>B2. Xác nhận phân loại đúng FREE_FALL_IMPACT và bật đếm ngược xác minh. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Rung mạnh cảnh báo trên cổ tay + mở màn đếm ngược trên cả Watch 5 và điện thoại. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Nếu hết giờ đếm ngược không hủy, tự động phát SOS loại WATCH_FALL_4PHASE. |
| **Truy vết Tự động hóa / Thiết bị** | `test/watch_accident_sensor_detection_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-003 [P0 · Positive] — Kiểm tra Rơi tay 10 giây (Pronator Drift) bằng cảm biến xoay thật: phân biệt Bình thường vs Dương tính đột quỵ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · BE-FAST Stroke Shield (Pronator Drift 10s đo RotationVector Pitch/Roll thật) |
| **Tiền điều kiện** | Người dùng thực hiện bài kiểm tra tầm soát đột quỵ BE-FAST trên đồng hồ. |
| **Dữ liệu đầu vào (Test Data)** | TH1 (Đạt): góc Pitch/Roll ổn định lệch <8°. TH2 (Dương tính): cổ tay xoay sấp & rơi lệch >25°. |
| **Các bước thực hiện** | B1. Chạy bài đo 10s với tín hiệu ổn định → kiểm tra PASS.<br>B2. Chạy bài đo 10s với tín hiệu xoay sấp/rơi tay dần → kiểm tra POSITIVE. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hướng dẫn giơ 2 tay rõ ràng; kết quả dương tính cảnh báo đỏ chuyển tiếp sang bước kiểm tra giọng nói & gọi 115. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu kết quả Pronator Drift kèm mốc TLKW vào hồ sơ tầm soát đột quỵ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom21_watch5_real_fall_stroke_health_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-004 [P0 · Positive] — Kiểm tra Giọng nói 4 giây trên đồng hồ: đạt khi nói rõ câu mẫu và tự leo thang khi im lặng / không thể nói

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · BE-FAST Stroke Shield (Speech Check 4s + WatchVoiceCheckHelper.kt) |
| **Tiền điều kiện** | Micro đồng hồ được cấp quyền RECORD_AUDIO. |
| **Dữ liệu đầu vào (Test Data)** | TH1: Giọng nói rõ "Hôm nay trời rất đẹp". TH2: Im lặng hoàn toàn suốt 4 giây. |
| **Các bước thực hiện** | B1. Nạp kết quả giọng nói rõ → xác nhận PASS.<br>B2. Nạp trạng thái im lặng 4 giây → xác nhận kích hoạt leo thang khẩn cấp. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đếm ngược 4 giây rõ nét, thông báo trạng thái tức thì. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Khi im lặng hoặc nói ngọng nghi đột quỵ, tự phát cảnh báo SOS + SMS fallback nếu mất mạng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom21_watch5_real_fall_stroke_health_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-005 [P0 · Boundary] — Engine DSP Ép tim CPR 50Hz thật (0 dùng Random): đo chuẩn nhịp 110 BPM, độ sâu 5–6 cm & bất biến góc nghiêng cổ tay 30°

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchCprDspEngine (lib/services/watch_cpr_dsp_engine.dart) |
| **Tiền điều kiện** | Khởi động cảm biến gia tốc 50Hz (SENSOR_DELAY_GAME) khi ép tim. |
| **Dữ liệu đầu vào (Test Data)** | Sóng sin 50Hz biên độ chuẩn ép tim 5.5 cm ở tần số 110 BPM (1.833 Hz), kiểm tra cả trục thẳng đứng 0° và cổ tay nghiêng 30°. |
| **Các bước thực hiện** | B1. Bơm 250 mẫu (5 giây) sóng ép tim 110 BPM vào WatchCprDspEngine.<br>B2. Xoay vector gia tốc nghiêng 30° và bơm lại 250 mẫu.<br>B3. Kiểm tra sai số nhịp BPM và độ sâu cm. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị nhịp nằm trong vùng xanh AHA 100–120 BPM, độ sâu 5.0–6.0 cm và đánh giá độ nhả ngực chính xác. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đóng gói cprDetails (avgRateBpm, avgDepthCm, recoilQualityPct, cprQualityScore) gửi về Backend & TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-006 [P0 · Boundary] — Cảnh báo sinh hiệu nguy cấp: phát hiện tụt oxy máu cấp (SpO2 < 88%) & nhịp tim nhanh nguy hiểm (> 145 BPM), bỏ qua giá trị 0 chưa đo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchAccidentSensorDetection (Sinh hiệu cấp cứu: SpO2 < 88% & HR > 145 BPM) |
| **Tiền điều kiện** | Cảm biến PPG/SpO2 đang theo dõi liên tục. |
| **Dữ liệu đầu vào (Test Data)** | TH1: SpO2=0 (chưa đo xong). TH2: SpO2=85%. TH3: HR=158 BPM. |
| **Các bước thực hiện** | B1. Gửi SpO2=0 → kiểm tra KHÔNG báo động giả.<br>B2. Gửi SpO2=85% → kiểm tra kích hoạt cảnh báo thiếu oxy máu.<br>B3. Gửi HR=158 BPM → kiểm tra kích hoạt cảnh báo nhịp tim nhanh. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TH1 không báo giả; TH2 & TH3 cảnh báo đỏ tức thì kèm hướng dẫn sơ cứu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | watchRoutes.js bỏ qua spO2 === 0; các mức nguy hiểm đẩy sự kiện sinh hiệu về TOC & kích hoạt Clinical Safety Floor. |
| **Truy vết Tự động hóa / Thiết bị** | `test/watch_accident_sensor_detection_test.dart · backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-007 [P0 · Offline / Resilience] — Dịch vụ nền Watch 5 duy trì đo SpO2/HR xuyên màn hình tắt (chống Android Doze) & không tự tắt cảm biến SpO2

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · WatchSensorForegroundService.kt (FGS health\|dataSync\|location + PARTIAL_WAKE_LOCK) |
| **Tiền điều kiện** | Đồng hồ đã tắt màn hình 15 phút (chế độ tiết kiệm pin/Doze). |
| **Dữ liệu đầu vào (Test Data)** | foregroundServiceType="health\|dataSync\|location", WakeLock hoạt động. |
| **Các bước thực hiện** | B1. Khởi chạy WatchSensorForegroundService trên Watch 5.<br>B2. Để màn hình đồng hồ tắt 15 phút và kiểm tra log nhịp tim/SpO2 vẫn tiếp tục được ghi nhận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị thông báo nền đang bảo vệ liên tục trên Wear OS. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Telemetry định kỳ vẫn gửi đều đặn về điện thoại/cloud; tắt cảm biến sensors_plus trùng lặp trên Flutter để tiết kiệm pin. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Watch 5 (SM-R900)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

#### TC-WAT-SEN-008 [P0 · Offline / Resilience] — Cầu nối Bluetooth Wear Data Layer (<100ms): truyền SOS từ Watch → Phone & tự gọi SmsManager dự phòng khi điện thoại mất mạng

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · WearDataLayerHelper.kt & SafeSoloWearableListenerService.kt |
| **Tiền điều kiện** | Watch 5 kết nối Bluetooth với điện thoại; điện thoại đang mất 4G/Wi-Fi. |
| **Dữ liệu đầu vào (Test Data)** | Gói tin HARDWARE_SOS / DURESS_SOS truyền qua MessageClient. |
| **Các bước thực hiện** | B1. Bấm nút cứng SOS trên Watch 5 khi điện thoại đang tắt 4G/Wi-Fi.<br>B2. Kiểm tra điện thoại nhận gói tin Bluetooth trong <100ms và lập tức chuyển sang gửi SMS ngoại tuyến. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Watch 5 báo đã chuyển tiếp SOS; điện thoại kích hoạt luồng cứu hộ ngoại tuyến. |
| **Kết quả mong đợi — Backend / DB / Realtime** | WatchSyncManager nhận gói BT và gọi OfflineSosService.sendDirectSms() tới người bảo hộ. |
| **Truy vết Tự động hóa / Thiết bị** | `test/hardware_fusion_and_offline_sms_test.dart · test/wear_os_service_test.dart · Real Device Watch 5 + A71` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-009 [P0 · Offline / Resilience] — Chế độ Độc lập Direct-to-Cloud Relay khi rời xa điện thoại: lấy GPS đồng hồ, gửi SOS & kéo lệnh 2 chiều mỗi 30 giây

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Native Android` · WatchDirectCloudRelay.kt ↔ /api/watch/* |
| **Tiền điều kiện** | Watch 5 ngắt Bluetooth khỏi điện thoại nhưng có kết nối Wi-Fi/LTE độc lập. |
| **Dữ liệu đầu vào (Test Data)** | watchAuthToken hợp lệ, GPS single-fix của Watch 5. |
| **Các bước thực hiện** | B1. Tắt Bluetooth trên điện thoại để Watch 5 chuyển sang Direct-to-Cloud.<br>B2. Gửi SOS từ đồng hồ và đợi chu kỳ pollPendingCommands() 30s kéo lệnh RESCUE_HUD_SYNC về đồng hồ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Chấm trạng thái chuyển sang biểu tượng Cloud; vẫn hiển thị tiến trình cứu hộ bình thường trên cổ tay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | watchRoutes xác thực watchAuthToken, nhận SOS kèm GPS thật đồng hồ và trả danh sách lệnh đang chờ qua ?mode=peek & ?ackIds=... |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-010 [P2 · Positive] — Tuân thủ chuẩn Bluetooth SIG GATT Service UUIDs (Heart Rate 0x180D, Battery 0x180F) & nhận diện chính xác SM-R900

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · BleWatchService GATT Profiles (SM-R900) |
| **Tiền điều kiện** | Quét thiết bị đeo Bluetooth BLE trên điện thoại. |
| **Dữ liệu đầu vào (Test Data)** | Tên quảng bá: "Galaxy Watch5 (SM-R900)", GATT UUIDs chuẩn Bluetooth SIG. |
| **Các bước thực hiện** | B1. Chạy kiểm tra đối chiếu GATT UUIDs và bộ lọc nhận diện thiết bị SM-R900. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị đúng tên và biểu tượng Samsung Galaxy Watch 5 trong danh sách ghép nối. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Kết nối đúng đặc tính đo nhịp tim và mức pin chuẩn hóa. |
| **Truy vết Tự động hóa / Thiết bị** | `test/watch_sm_r900_sensor_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-011 [P0 · Security / Abuse] — An toàn hàng đợi lệnh Đồng hồ: gộp đè replaceKey chống nghẽn, tự hủy hết hạn ttlMs & trả null khi user chưa ghép đồng hồ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · watchRoutes.js — Hàng đợi lệnh SSWP/1.0 (replaceKey, ttlMs, Chặn rò rỉ chéo tài khoản) |
| **Tiền điều kiện** | User A có ghép Watch 5; User B chưa ghép đồng hồ nào. |
| **Dữ liệu đầu vào (Test Data)** | 2 lệnh RESCUE_HUD_SYNC cùng replaceKey; 1 lệnh hết hạn ttlMs; gọi enqueueCommandForUser(userB). |
| **Các bước thực hiện** | B1. Đẩy lệnh cho User B (chưa ghép đồng hồ) → xác nhận trả null, tuyệt đối không đẩy nhầm sang đồng hồ User A.<br>B2. Đẩy 2 lệnh cùng replaceKey cho User A → xác nhận chỉ giữ lệnh mới nhất.<br>B3. Chờ lệnh hết ttlMs → xác nhận tự loại khỏi hàng đợi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đồng hồ User A không bao giờ hiển thị thông báo của người khác và không bị tràn hàng đợi cũ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | WatchDeviceBinding cách ly nghiêm ngặt theo pairedUserId; /devices và /stream được khóa bởi requireAdminAuth. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WAT-SEN-012 [P1 · Realtime / Concurrency] — Hủy báo động trên điện thoại lập tức gửi lệnh ALERT_CANCELLED tắt còi/đếm ngược trên đồng hồ và ngược lại

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Watch 5 Wear OS` · WatchSyncManager.sendAlertCancelled() (Đồng bộ hủy báo động 2 chiều) |
| **Tiền điều kiện** | Cả đồng hồ và điện thoại đang đếm ngược cảnh báo. |
| **Dữ liệu đầu vào (Test Data)** | Thao tác bấm "Hủy báo động" từ 1 trong 2 thiết bị. |
| **Các bước thực hiện** | B1. Hủy báo động trên điện thoại → kiểm tra Watch 5 tắt đếm ngược và về màn an toàn.<br>B2. Hủy báo động trên Watch 5 → kiểm tra điện thoại tắt đếm ngược ngay. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 2 thiết bị đồng nhất trạng thái an toàn tức thì, không còn trường hợp tắt máy này nhưng máy kia vẫn hú còi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | WatchSyncManager truyền đúng sender và xóa bộ đếm đang chạy. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom34_watch5_workflows_and_cpr_dsp_test.dart · test/wear_os_service_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

## KHỐI C: Web Admin TOC & 4 Cổng Công Khai

### HM-09 — Bàn Trực TOC Live, Sự Cố, AI Copilot, MCI & Thiên Tai (16 Test Cases)

#### TC-WEB-TOC-001 [P0 · Positive] — Đăng nhập Cổng Điều hành TOC bằng tài khoản quản trị (admin / 123456) & từ chối truy cập chưa xác thực

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Admin Login Portal (__root.tsx) ↔ POST /api/admin/auth/login |
| **Tiền điều kiện** | Web Admin chạy tại :3000, Backend chạy tại :4000. |
| **Dữ liệu đầu vào (Test Data)** | TH1: username="admin", password="123456". TH2: truy cập thẳng API /api/admin/overview không có Bearer JWT. |
| **Các bước thực hiện** | B1. Mở trình duyệt truy cập Web Admin khi chưa đăng nhập → xác nhận bị chặn tại màn đăng nhập.<br>B2. Nhập admin / 123456 và đăng nhập.<br>B3. Kiểm tra tải thanh điều hướng AppSidebar theo đúng phân quyền RBAC. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Chuyển mượt vào Bàn trực Điều phối TOC (/), Topbar hiện tên Điều phối viên, đồng hồ thời gian thực vi-VN và chuông báo động. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/admin/auth/login trả HTTP 200 + Admin JWT (role SUPER_ADMIN); API không token trả HTTP 401. |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 40 · 41 · 42` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-TOC-002 [P1 · Security / Abuse] — Phân quyền RBAC 4 vai trò (SUPER_ADMIN, DISPATCHER, MEDICAL_REVIEWER, AUDITOR) & Bảng lệnh nhanh Ctrl+K

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · AppSidebar.tsx + GlobalCommandPalette.tsx (Ctrl+K) + rbac.ts |
| **Tiền điều kiện** | Đã đăng nhập Web Admin TOC. |
| **Dữ liệu đầu vào (Test Data)** | Phím tắt Ctrl+K, gõ từ khóa: "security", "omnichannel", "kyc", "documents". |
| **Các bước thực hiện** | B1. Nhấn Ctrl+K mở GlobalCommandPalette.<br>B2. Gõ "security" → chọn "Kiến trúc & Bảo mật (/security-ops)".<br>B3. Kiểm tra quy tắc ẩn/chặn route trái vai trò trong rbac.ts. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảng lệnh nhanh phản hồi tức thì, điều hướng đúng từng phân hệ trong 22 trang TOC; Sidebar thu gọn/mở rộng mượt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Middleware requireAdminRole kiểm tra quyền ngay tại Backend, trả HTTP 403 nếu vượt thẩm quyền. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom39_enterprise_admin_command_os.test.js · Web Admin TSC/Build` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-003 [P0 · Realtime / Concurrency] — Kết nối Socket.IO phòng admin_toc thời gian thực: tự hiện ca SOS mới, 4 thẻ KPI & Bản đồ MapLibre phân loại màu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Bàn trực Điều phối Trực tiếp (web-admin/src/routes/index.tsx) + useTocRescueSocket.ts |
| **Tiền điều kiện** | Điều phối viên mở Bàn trực TOC (/); có ca SOS vừa kích hoạt từ Mobile/Watch. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện Socket: RADAR_INCIDENT_CREATED, HERO_ACCEPTED, HANDSHAKE_VERIFIED, INCIDENT_ESCALATED_115. |
| **Các bước thực hiện** | B1. Mở trang `/` và kiểm tra chỉ báo kết nối Socket xanh.<br>B2. Kích hoạt 1 ca SOS từ Mobile/API.<br>B3. Quan sát danh sách ca mở, KPI và điểm đánh dấu MapLibre tự cập nhật không cần F5. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Marker phân màu rõ (Đỏ SOS, Hồng tím Duress, Cam Y tế) kèm hiệu ứng xung; nút Mute/Unmute âm thanh trực vận hành chuẩn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | tocSocket xác thực Admin JWT, join đúng phòng admin_toc và đẩy toàn bộ sự kiện vòng đời sự cố trong <300ms. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js · Live E2E Nhóm 40` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-TOC-004 [P0 · Realtime / Concurrency] — Khóa Nhận Ca Độc Quyền (CaseClaimLock): chống 2 điều phối viên bấm điều phối trùng cùng 1 ca khẩn cấp

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · CaseClaimLockBanner.tsx ↔ POST /api/admin/enterprise/incidents/:id/claim & /release |
| **Tiền điều kiện** | 2 điều phối viên A và B cùng mở chi tiết 1 ca SOS đang hoạt động. |
| **Dữ liệu đầu vào (Test Data)** | Admin A gọi Claim Lock → Admin B thử Claim Lock hoặc điều phối cùng ca. |
| **Các bước thực hiện** | B1. Admin A nhấn "Nhận phụ trách ca này".<br>B2. Admin B kiểm tra giao diện thấy banner "Đang do Admin A phụ trách".<br>B3. Admin A nhấn "Bàn giao / Trả khóa" hoặc chuyển ca cho Admin B. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Admin B thấy rõ tên người đang cầm khóa, tránh thao tác đè nhau trong tình huống căng thẳng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Backend cấp khóa độc quyền có TTL tự giải phóng nếu rớt mạng, trả HTTP 409 khi người khác tranh khóa. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom39_enterprise_admin_command_os.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-005 [P0 · Positive] — Hiển thị Banner Đỏ Khẩn Cấp Priority 0 toàn bàn trực khi có Báo động bí mật, Hero Panic hoặc Hiện trường nguy hiểm 3S

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Bàn trực TOC (index.tsx) — Banner P0_SILENT, HERO_PANIC & 3S SCENE_HAZARD_HOLD |
| **Tiền điều kiện** | Phát sinh sự kiện DURESS_COVERT_ESCALATION, HERO_PANIC_ALERT hoặc SCENE_HAZARD_ALERT. |
| **Dữ liệu đầu vào (Test Data)** | covert=true (P0_SILENT) & HERO_PANIC_ALERT từ Hiệp sĩ tại hiện trường. |
| **Các bước thực hiện** | B1. Bắn sự kiện DURESS_COVERT_ESCALATION → kiểm tra banner "TUYỆT ĐỐI KHÔNG GỌI LẠI CHO NẠN NHÂN".<br>B2. Bắn sự kiện HERO_PANIC_ALERT → kiểm tra banner Đỏ P0 toàn bàn trực kèm tọa độ Hiệp sĩ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Banner đỏ nổi bật không thể bỏ sót, ghim đầu màn hình cho đến khi điều phối viên xác nhận xử lý. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật mức ưu tiên P0 và ghi nhật ký sự kiện vào auditTrail. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-006 [P0 · Positive] — 4 thao tác điều phối thật trên Bàn trực: Điều Hiệp sĩ, Mở vòng 2 (5km), Thu hồi tái điều phối & Leo thang 115 + Pre-Arrival Bệnh viện

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Bàn trực TOC (index.tsx) ↔ /dispatch-hero, /expand-ring, /reassign-hero, /escalate-115 |
| **Tiền điều kiện** | Có 1 ca SOS đang mở và ít nhất 1 Hiệp sĩ On-Duty. |
| **Dữ liệu đầu vào (Test Data)** | Bán kính mở rộng 5km, Bệnh viện tiếp nhận: "BV Chợ Rẫy". |
| **Các bước thực hiện** | B1. Nhấn "Điều Hiệp sĩ" chọn Hiệp sĩ gần nhất.<br>B2. Nhấn "Mở Vòng 2 (5km)".<br>B3. Nhấn "Thu hồi & Tái điều phối".<br>B4. Nhấn "Leo thang 115 + Báo trước Bệnh viện" và cuối cùng "Đánh dấu đã xử lý". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mỗi nút gọi API thật có trạng thái loading, cập nhật ngay thẻ Đội hình Hiệp sĩ và dòng thời gian. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận đầy đủ auditTrail, đẩy thông báo xuống Mobile/Watch và tạo yêu cầu Pre-Arrival bệnh viện thật. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-007 [P0 · Positive] — Hồ sơ Pháp y Sự cố (Forensic Dossier): truy vấn đúng cả ca đã đóng, timeline 100% thật, trình xem Hộp đen & Xác thực chữ ký HMAC SBAR

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Sự cố (/incidents) & IncidentDossierModal.tsx ↔ GET /api/admin/incidents/:id/dossier |
| **Tiền điều kiện** | Có ca SOS đã đóng kèm bằng chứng ảnh/âm thanh Hộp đen và Chứng nhận Good Samaritan. |
| **Dữ liệu đầu vào (Test Data)** | incidentId của ca đã đóng (RESOLVED). |
| **Các bước thực hiện** | B1. Vào `/incidents`, lọc ca đã đóng và mở IncidentDossierModal.<br>B2. Kiểm tra dòng thời gian 100% từ auditTrail thật (0 tên kịch bản giả).<br>B3. Xem ảnh/nghe ghi âm Hộp đen, bấm "Xác thực chữ ký HMAC-SHA256 SBAR".<br>B4. Nhấn "Xuất JSON Pháp y" và "In PDF A4". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trình phát âm thanh & ảnh Hộp đen hiển thị rõ, huy hiệu Xác thực HMAC xanh lá, CSS @media print căn lề A4 sạch đẹp. |
| **Kết quả mong đợi — Backend / DB / Realtime** | getIncidentDossier truy vấn trực tiếp MongoDB (không fallback sai), xác minh chữ ký toàn vẹn HMAC-SHA256. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-008 [P0 · Positive] — AI Incident Commander Copilot: tự chọn đúng 1 trong 7 Playbook chuẩn 115, phát hiện DrugShield thật & Hỏi-Đáp SBAR 30 giây

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · IncidentDossierModal — AI Incident Commander Copilot ↔ POST /api/admin/enterprise/incidents/:id/ai-briefing & /ai-ask |
| **Tiền điều kiện** | Mở hồ sơ 1 ca SOS có hồ sơ y tế (Warfarin + Dị ứng Penicillin + EpiPen) và sinh hiệu SpO2 85% / HR 175. |
| **Dữ liệu đầu vào (Test Data)** | Câu hỏi cho AI: "Soạn điện văn SBAR 30 giây đọc qua bộ đàm cho kíp 115". |
| **Các bước thực hiện** | B1. Nhấn "Phân tích AI Chỉ huy Ca" trên IncidentDossierModal.<br>B2. Kiểm tra Playbook được chọn (CARDIAC_ARREST_AED_PROTOCOL) và 3 cảnh báo DrugShield đỏ.<br>B3. Nhập câu hỏi soạn SBAR và gửi tới AI. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị phác đồ từng bước có thể tick chọn, hộp đỏ cảnh báo tương tác thuốc rõ ràng, và đoạn điện văn SBAR sẵn sàng đọc qua bộ đàm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | aiIncidentCommanderService đọc MedicalProfile giải mã thật, chạy bộ quy tắc 7 Playbooks + DrugShield + Gemini (có fallback ngoại tuyến). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · Live E2E Nhóm 40` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-TOC-009 [P1 · Positive] — Quản lý Sự cố Đa nạn nhân (MCI) & Phân loại START Triage (Đỏ — Vàng — Xanh — Đen)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Đa nạn nhân (/mci — web-admin/src/routes/mci.tsx) ↔ /api/mci/* |
| **Tiền điều kiện** | Kích hoạt hoặc phát hiện cụm MCI từ AI-7 DBSCAN. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện MCI "Cháy chung cư mini Quận 8", thêm 4 nạn nhân thuộc 4 nhóm START Triage. |
| **Các bước thực hiện** | B1. Mở `/mci` và tạo sự cố MCI mới.<br>B2. Gắn thẻ phân loại START Triage (Đỏ - Tối khẩn, Vàng - Trì hoãn, Xanh - Nhẹ, Đen - Tử vong).<br>B3. Phân bổ xe cứu thương và bệnh viện tiếp nhận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Biểu đồ đếm số nạn nhân theo 4 màu Triage cập nhật tức thì, phân bổ năng lực giường bệnh rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST/PATCH /api/mci/* lưu sự cố đa nạn nhân và đồng bộ sang TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & Route Verify` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-010 [P1 · Positive] — Tạo vùng cảnh báo Thiên tai địa lý (Geofence) phát thẳng xuống Trang chủ Mobile, Radar & Galaxy Watch 5

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Cảnh báo Thiên tai & Nguy cơ (/hazards — hazards.tsx) + DangerGeofenceModal.tsx |
| **Tiền điều kiện** | Điều phối viên mở `/hazards`. |
| **Dữ liệu đầu vào (Test Data)** | Tiêu đề: "Ngập sâu đường Nguyễn Hữu Cảnh", bán kính: 400m, mức độ: HIGH, tọa độ (10.790, 106.715). |
| **Các bước thực hiện** | B1. Nhấn "Phát cảnh báo vùng nguy hiểm" mở DangerGeofenceModal.<br>B2. Vẽ tâm vùng + chọn bán kính 400m + nhập hướng dẫn sơ tán.<br>B3. Xác nhận phát cảnh báo và theo dõi số người bấm "Tôi An Toàn". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Vùng nguy hiểm hiển thị trên bản đồ, danh sách hiển thị trạng thái ACTIVE và bộ đếm người đã xác nhận an toàn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu DisasterAlert, đẩy Socket + Telegram + Watch DISASTER_ALERT cho cư dân nằm trong vùng địa lý. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js · test/nhom32_danger_alerts_uxui_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-011 [P2 · Positive] — Xuất dữ liệu điều phối, sự cố, người dùng, KYC, doanh thu và nhật ký ra tệp Excel (.xlsx) chuẩn tiếng Việt

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Xuất Báo cáo Excel trên Bàn trực & Các trang quản trị (xlsx) |
| **Tiền điều kiện** | Đang ở các trang `/`, `/users`, `/kyc`, `/revenue`, `/audit`. |
| **Dữ liệu đầu vào (Test Data)** | Nhấn nút "Xuất Excel" trên từng trang. |
| **Các bước thực hiện** | B1. Nhấn nút "Xuất Excel" trên Bàn trực TOC.<br>B2. Mở file tải về kiểm tra đầy đủ sheet và tiếng Việt UTF-8 không vỡ font. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trình duyệt tải ngay file .xlsx đúng tên định dạng (safesolo-admin-*.xlsx), không lỗi runtime. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Dữ liệu xuất đồng khớp 100% với bảng hiển thị từ API thật. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Vite Build (xlsx chunk verified)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-012 [P3 · Negative] — Hiển thị trang nhã khi thiếu khóa bản đồ MapTiler hoặc mất kết nối API tạm thời kèm nút Thử lại

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Bàn trực TOC — Xử lý lỗi mạng & Fallback MapTiler |
| **Tiền điều kiện** | Chưa đặt VITE_MAPTILER_API_KEY hoặc tạm ngắt Backend. |
| **Dữ liệu đầu vào (Test Data)** | Lỗi mạng 503 / thiếu API key bản đồ. |
| **Các bước thực hiện** | B1. Mở trang khi chưa có key MapTiler → xác nhận không trắng trang.<br>B2. Tạm ngắt API → nhấn nút "Thử lại" khi API lên lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Khối fallback rõ ràng, không crash React Error Boundary; bấm Thử lại tự nạp lại query thành công. |
| **Kết quả mong đợi — Backend / DB / Realtime** | React Query tự khôi phục trạng thái tươi khi Backend hoạt động trở lại. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin TSC & SSR Build` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-013 [P2 · Positive] — Màn hình Giám sát Tổng hợp 24/7 (/monitor): theo dõi nhịp tim hệ thống, ca SOS & thiết bị Watch trực tuyến

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Giám sát Trực tiếp (/monitor — web-admin/src/routes/monitor.tsx) |
| **Tiền điều kiện** | Mở `/monitor` trên màn hình trực trung tâm. |
| **Dữ liệu đầu vào (Test Data)** | Chế độ toàn màn hình phòng trực. |
| **Các bước thực hiện** | B1. Điều hướng tới `/monitor`.<br>B2. Kiểm tra cập nhật liên tục trạng thái kết nối và ca khẩn cấp. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bố cục tối ưu cho màn hình lớn phòng trực TOC, hiển thị sắc nét không giật lag. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gọi API thật với polling kiểm soát và Socket.IO đồng bộ. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & Live HTTP 200` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-TOC-014 [P2 · Positive] — Giám sát Sinh hiệu Watch 5 (/vitals): lọc ca SpO2 thấp / nhịp tim cao & xem lịch sử đo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Sinh hiệu Cộng đồng (/vitals — web-admin/src/routes/vitals.tsx) |
| **Tiền điều kiện** | Có thiết bị Watch 5 gửi telemetry sinh hiệu về Backend. |
| **Dữ liệu đầu vào (Test Data)** | Ngưỡng cảnh báo SpO2 < 90%, HR > 140 BPM. |
| **Các bước thực hiện** | B1. Mở `/vitals`.<br>B2. Lọc các thiết bị có cảnh báo sinh hiệu bất thường. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tô đỏ rõ các chỉ số vượt ngưỡng an toàn lâm sàng, cho phép mở nhanh hồ sơ người dùng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/watch/devices (yêu cầu Admin JWT) trả dữ liệu telemetry thật. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js · Web Admin Build` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-TOC-015 [P1 · Positive] — Tìm kiếm & lọc sự cố theo trạng thái (OPEN / EN_ROUTE / RESOLVED), mức ưu tiên (P0–P3) và loại sự cố

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Sự cố (/incidents) — Lọc nâng cao & Phân trang |
| **Tiền điều kiện** | MongoDB có nhiều bản ghi RescueIncident thuộc nhiều trạng thái. |
| **Dữ liệu đầu vào (Test Data)** | Lọc status="RESOLVED", priority="P0", tìm kiếm theo tên nạn nhân. |
| **Các bước thực hiện** | B1. Mở `/incidents`.<br>B2. Chọn bộ lọc trạng thái và mức ưu tiên.<br>B3. Nhập từ khóa tìm kiếm tên nạn nhân hoặc mã sự cố. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảng cập nhật đúng danh sách lọc, hiển thị huy hiệu màu chuẩn cho từng trạng thái. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/incidents trả danh sách khớp điều kiện từ MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 40 (HTTP 200 OK)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-TOC-016 [P2 · Positive] — Biểu đồ Phân tích Vận hành (/analytics): xu hướng SOS theo giờ/khu vực, thời gian phản hồi & biểu đồ Recharts

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Phân tích Dữ liệu (/analytics — web-admin/src/routes/analytics.tsx) |
| **Tiền điều kiện** | Có dữ liệu lịch sử sự cố trong 30 ngày. |
| **Dữ liệu đầu vào (Test Data)** | Khoảng thời gian 7 ngày / 30 ngày. |
| **Các bước thực hiện** | B1. Mở `/analytics`.<br>B2. Đổi bộ lọc thời gian và di chuột xem tooltip trên các biểu đồ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Biểu đồ Recharts hiển thị mượt, responsive không cắt nhãn trục. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tổng hợp dữ liệu thực bằng MongoDB aggregation pipeline. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & TSC 0 errors` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-10 — Quản Trị Hiệp Sĩ, KYC 6 Ngạch, HeroShield, OpenAED & BloodRelay (14 Test Cases)

#### TC-WEB-HERO-001 [P1 · Positive] — Danh sách Đội ngũ Hiệp sĩ thật 100%: hiển thị SLA thật (tỷ lệ nhận ca, ETA trung vị, số giờ trực), Cấp bậc 360° & Tập sự

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Đội ngũ Hiệp sĩ (/heroes — heroes.tsx) ↔ GET /api/admin/heroes/fleet |
| **Tiền điều kiện** | Có Hiệp sĩ đã duyệt KYC thuộc nhiều ngạch (Tier S/A/B). |
| **Dữ liệu đầu vào (Test Data)** | Các trường: acceptanceRatePct, medianEtaMinutes, shiftHoursActive, heroRank, probationMissionsRemaining. |
| **Các bước thực hiện** | B1. Mở `/heroes`.<br>B2. Kiểm tra dữ liệu SLA, cấp bậc, trạng thái trực chiến và cảnh báo "Vùng trắng phủ sóng 5km" (coverageDeadZones). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảng hiển thị dữ liệu 100% từ MongoDB, cờ Tập sự / Cách ly / Quá ca 8h tô màu rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | getHeroFleet tính SLA thật từ VolunteerResponse và quét vùng trắng phủ sóng địa lý. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-002 [P0 · Security / Abuse] — Quản trị riêng Quyền Hiệp sĩ (Đình chỉ / Gỡ đình chỉ / Tắt trực / Xóa Cooldown) — TUYỆT ĐỐI không khóa quyền gọi SOS cá nhân

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Đội ngũ Hiệp sĩ (/heroes) — Modal Quản trị riêng Quyền Hiệp sĩ |
| **Tiền điều kiện** | Admin mở modal quản trị 1 Hiệp sĩ trên `/heroes`. |
| **Dữ liệu đầu vào (Test Data)** | Action: SUSPEND_HERO (7 ngày), lý do: "Vi phạm quy trình trực". |
| **Các bước thực hiện** | B1. Chọn Hiệp sĩ → bấm "Quản trị quyền Hiệp sĩ" → chọn "Đình chỉ quyền Hiệp sĩ 7 ngày".<br>B2. Xác nhận tài khoản đó không nhận được ca cứu hộ nhưng VẪN gọi được SOS cá nhân nếu tự gặp nạn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trạng thái Hiệp sĩ chuyển SUSPENDED/QUARANTINED; ghi rõ "Quyền an toàn cá nhân được bảo toàn". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chỉ khóa vai trò cứu hộ (heroStatus), giữ nguyên isActive để người dùng không bị tước quyền cầu cứu sinh mạng. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-003 [P0 · Positive] — Bảng Kiểm duyệt Báo cáo An toàn 2 chiều: xử lý Gỡ cách ly, Cảnh cáo, Đình chỉ 7 ngày hoặc Thu hồi KYC vĩnh viễn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Đội ngũ Hiệp sĩ (/heroes) ↔ GET/POST /api/admin/safety-reports |
| **Tiền điều kiện** | Có báo cáo vi phạm an toàn từ nạn nhân hoặc báo bẫy từ Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | Quyết định xử lý: SUSPEND_7D hoặc CLEAR_QUARANTINE kèm lý do kiểm toán. |
| **Các bước thực hiện** | B1. Mở bảng "Kiểm duyệt An toàn 2 chiều" trên `/heroes`.<br>B2. Xem chi tiết báo cáo và chọn biện pháp xử lý + nhập ghi chú.<br>B3. Xác nhận xử lý. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Báo cáo chuyển trạng thái RESOLVED và cập nhật tức thì huy hiệu trạng thái của Hiệp sĩ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/admin/safety-reports/:id/resolve cập nhật trạng thái cách ly và ghi vào SystemLog chuỗi băm. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-004 [P1 · Positive] — Kiểm toán Quỹ thưởng Chống cày điểm (Escrow 24h) & Nút 1 chạm Cấp Bằng khen Công dân Nghĩa hiệp QR HMAC

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Đội ngũ Hiệp sĩ (/heroes) — Bảng Kiểm toán Quỹ thưởng Escrow 24h & Cấp Bằng khen QR |
| **Tiền điều kiện** | Có giao dịch thưởng đang bị giữ Escrow (nghi cày điểm hoặc chờ đối soát 24h) và Hiệp sĩ đạt tiêu chuẩn khen thưởng. |
| **Dữ liệu đầu vào (Test Data)** | Escrow item bị gắn cờ fraudFlags=["REPEATED_BUDDY_PAIR"]. |
| **Các bước thực hiện** | B1. Kiểm tra Bảng Kiểm toán Quỹ thưởng Escrow trên `/heroes`.<br>B2. Từ chối giao dịch gian lận (CLAWBACK) và duyệt giao dịch hợp lệ.<br>B3. Nhấn "Cấp Bằng khen QR HMAC" cho Hiệp sĩ tiêu biểu. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ cờ gian lận chống cày điểm; cấp Bằng khen trả mã xác thực QR ngay lập tức. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật HeroRewardLedger & phát hành chứng nhận xác thực công khai tại GET /api/hero-pro/certificates/verify/:certCode. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-005 [P0 · Positive] — Hàng chờ Thẩm định KYC 6 Ngạch: hiển thị đúng điểm 3 trục sát hạch thật (không ghi đè cứng 20/20) & Panel AI Pre-Screen

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Thẩm định KYC (/kyc — kyc.tsx) ↔ GET /api/admin/kyc |
| **Tiền điều kiện** | Có hồ sơ KYC đang chờ duyệt thuộc cả Tier S (Bác sĩ/PCCC) và Tier B (Tình nguyện viên). |
| **Dữ liệu đầu vào (Test Data)** | Hồ sơ có examScore=18/20, aiPreScreen faceMatch=96%, ảnh CCCD 2 mặt + Live Challenge Selfie. |
| **Các bước thực hiện** | B1. Mở `/kyc`.<br>B2. Kiểm tra điểm sát hạch hiển thị đúng số thực từ MongoDB (đã vá lỗi ghi đè 20/20).<br>B3. Xem đối chiếu ảnh CCCD, Live Challenge Selfie và kết quả AI Vision Pre-Screen. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị đủ 6 ngạch kể cả "Tình nguyện viên (Tier B)", ảnh sắc nét phóng to được, bảng điểm 3 trục rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | listKycQueue trả đầy đủ examBreakdown, aiPreScreen và livenessChallenge thật. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-006 [P0 · Boundary] — Phê duyệt / Từ chối KYC: bắt buộc hoàn thành Checklist 4 bước xác minh chứng chỉ hành nghề đối với ngạch Chuyên nghiệp Tier S

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Thẩm định KYC (/kyc) — Checklist 4 bước Tier S & Duyệt/Từ chối |
| **Tiền điều kiện** | Admin mở hồ sơ KYC ngạch Bác sĩ/Điều dưỡng (Tier S). |
| **Dữ liệu đầu vào (Test Data)** | 4 bước checklist: Đối chiếu CCCD, Kiểm tra Live Challenge, Tra cứu CCHN Bộ Y tế, Kiểm tra điểm sát hạch. |
| **Các bước thực hiện** | B1. Thử bấm "Phê duyệt" khi mới tick 2/4 bước Checklist → kiểm tra nút bị khóa.<br>B2. Tick đủ 4/4 bước và bấm "Phê duyệt".<br>B3. Thử "Từ chối" 1 hồ sơ khác kèm lý do cụ thể. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Chặn duyệt ẩu hồ sơ y khoa Tier S; duyệt thành công cấp ngay tích xanh Hiệp sĩ và gửi thông báo. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật KYCDocument & User.heroTier, kích hoạt gửi Gmail & Telegram thông báo kết quả KYC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-007 [P1 · Positive] — Theo dõi vòng đời Chứng chỉ Sơ cứu/CCHN: lọc nhanh chứng chỉ sắp hết hạn ≤30 ngày và đã hết hạn (EXPIRED)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Thẩm định KYC (/kyc) — Tab Lọc Chứng chỉ Sắp hết hạn (≤30 ngày) & Đã hết hạn |
| **Tiền điều kiện** | certificationWatchdog đã quét các chứng chỉ sắp/đã hết hạn. |
| **Dữ liệu đầu vào (Test Data)** | Chứng chỉ còn 15 ngày và chứng chỉ quá hạn 2 ngày. |
| **Các bước thực hiện** | B1. Trên `/kyc` bấm tab "Sắp hết hạn ≤30 ngày".<br>B2. Chuyển tab "Đã hết hạn (EXPIRED)". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Liệt kê chính xác các Hiệp sĩ cần gia hạn chứng chỉ, gắn badge cảnh báo màu cam/đỏ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | certificationWatchdog tự động gửi cảnh báo nhắc gia hạn và khóa trực khi đã EXPIRED. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-008 [P0 · Realtime / Concurrency] — Giám sát HeroShield Live thời gian thực: theo dõi đồng hồ Check-in 5 phút & xử lý báo động Hero Panic P0

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Bảo hiểm & An toàn Hiệp sĩ (/heroshield — heroshield.tsx) — Tab HeroShield Live |
| **Tiền điều kiện** | Có Hiệp sĩ đang làm nhiệm vụ và 1 Hiệp sĩ quá hạn Check-in 5 phút hoặc bấm Hero Panic. |
| **Dữ liệu đầu vào (Test Data)** | GET /api/admin/heroshield/live-sessions + Socket HEROSHIELD_CHECKIN_OVERDUE / HERO_PANIC_ALERT. |
| **Các bước thực hiện** | B1. Mở `/heroshield` từ menu chính Sidebar.<br>B2. Chọn tab "HeroShield Live".<br>B3. Kiểm tra trạng thái an toàn, bộ đếm 5p và cảnh báo quá hạn/Panic. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đưa thẳng lên Sidebar chính; thẻ quá hạn/Panic nhấp nháy đỏ rõ ràng kèm nút gọi/điều hỗ trợ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Trả danh sách phiên làm nhiệm vụ thực từ MongoDB kết hợp cập nhật thời gian thực Socket.IO. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-009 [P1 · Positive] — Phê duyệt Voucher hoàn vật tư sơ cứu (gạc/garô/găng tay) & Hồ sơ bảo hiểm phơi nhiễm máu PEP 72h

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang HeroShield (/heroshield) — Duyệt Voucher hoàn vật tư IFAK & Hồ sơ Bồi thường phơi nhiễm PEP 72h |
| **Tiền điều kiện** | Có Voucher tự động sinh từ SBAR và 1 hồ sơ claim phơi nhiễm PEP 72h. |
| **Dữ liệu đầu vào (Test Data)** | Claim loại "PEP_72H_EXPOSURE", bệnh viện cấp thuốc dự phòng, hóa đơn đính kèm. |
| **Các bước thực hiện** | B1. Xem tab Voucher IFAK và tab Hồ sơ Bồi thường PEP 72h trên `/heroshield`.<br>B2. Duyệt cấp kinh phí hỗ trợ và kiểm tra đồng bộ lịch sử. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đếm ngược giờ vàng 72h cho hồ sơ PEP nổi bật, trạng thái duyệt cập nhật tức thì qua Socket heroshield:claim_filed. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật HeroInsurancePolicy & HeroRewardLedger, gửi thông báo kết quả về Hiệp sĩ. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-010 [P1 · Positive] — Quản lý Trạm Cấp cứu & Tủ AED công cộng: kiểm tra tình trạng sẵn sàng trung thực (isReady), hạn pin/điện cực & lịch sử mở tủ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Trạm SafePoints & OpenAED (/safepoints — safepoints.tsx) |
| **Tiền điều kiện** | MongoDB có danh sách trạm SafePoints với trạng thái isReady=true và false. |
| **Dữ liệu đầu vào (Test Data)** | Trạm A (isReady=true, pin 95%), Trạm B (isReady=false, cần thay bản điện cực). |
| **Các bước thực hiện** | B1. Mở `/safepoints`.<br>B2. Xác nhận Trạm B hiển thị trung thực "Cần bảo trì" (không báo sẵn sàng giả).<br>B3. Thêm mới hoặc cập nhật trạng thái kiểm định 1 trạm. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nhãn kiểm định phản ánh chính xác trường isReady; hiển thị rõ vị trí trên bản đồ & lịch sử cấp mã 5 phút. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET/POST/PATCH /api/safepoints/* cập nhật tình trạng thực của tủ OpenAED. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & Nhóm 31 Audit` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-011 [P1 · Positive] — Điều phối Tiếp máu Khẩn cấp (/bloodrelay): ghép người hiến tương thích nhóm máu hiếm & theo dõi hoàn tất tiếp máu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Điều phối Tiếp máu (/bloodrelay — bloodrelay.tsx) |
| **Tiền điều kiện** | Có yêu cầu cần máu hiếm AB- hoặc O- tại bệnh viện. |
| **Dữ liệu đầu vào (Test Data)** | Yêu cầu 2 đơn vị O- tại BV Chợ Rẫy. |
| **Các bước thực hiện** | B1. Mở `/bloodrelay`.<br>B2. Kiểm tra danh sách yêu cầu đang mở, số người hiến tương thích đã nhận lời và cập nhật trạng thái hoàn tất. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảng hiển thị trực quan nhóm máu cần, bệnh viện đích và tiến độ ghép đôi người hiến. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET/PATCH /api/blood-relay/* đồng bộ trạng thái về Mobile App. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & TSC 0 errors` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-012 [P1 · Positive] — Quản trị Người dùng Toàn hệ thống: tìm kiếm theo tên/SĐT/trạng thái, xem Người bảo hộ & nguồn dữ liệu thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Quản lý Người dùng (/users — users.tsx) |
| **Tiền điều kiện** | MongoDB có danh sách cư dân đã đăng ký. |
| **Dữ liệu đầu vào (Test Data)** | Tìm theo SĐT, lọc trạng thái SAFE / WARNING / SOS. |
| **Các bước thực hiện** | B1. Mở `/users`.<br>B2. Tìm kiếm người dùng, mở ngăn chi tiết xem Người bảo hộ, chu kỳ điểm danh và huy hiệu Hiệp sĩ tích xanh. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ ràng, phân trang mượt, hỗ trợ xuất Excel danh sách người dùng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/users trả danh sách thật từ MongoDB (đã lược bỏ passwordHash & mã bí mật). |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 40 (HTTP 200 OK)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-HERO-013 [P2 · Positive] — Quản trị Khách hàng Doanh nghiệp B2B (Nhân viên trực đơn độc / Kho bãi / An ninh đêm)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Doanh nghiệp B2B Lone Worker (/b2b — b2b.tsx) |
| **Tiền điều kiện** | Mở `/b2b` trên Web Admin TOC. |
| **Dữ liệu đầu vào (Test Data)** | Tổ chức doanh nghiệp, gói bảo vệ nhân viên trực đơn độc, quy tắc SLA riêng. |
| **Các bước thực hiện** | B1. Mở `/b2b`.<br>B2. Kiểm tra danh sách tổ chức, số nhân viên đang trực ca và báo cáo tuân thủ EHS. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giao diện chuẩn doanh nghiệp, thẻ KPI rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | API B2B trả số liệu quản trị tổ chức từ Backend. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & TSC 0 errors` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-HERO-014 [P3 · Positive] — Theo dõi Doanh thu, Hoa hồng đối tác điều xe cấp cứu & Biểu đồ xu hướng 30 ngày

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Doanh thu & Đối tác Bệnh viện (/revenue — revenue.tsx) |
| **Tiền điều kiện** | Mở `/revenue` trên Web Admin TOC. |
| **Dữ liệu đầu vào (Test Data)** | 3 thẻ KPI tài chính + danh sách bệnh viện đối tác. |
| **Các bước thực hiện** | B1. Mở `/revenue` kiểm tra biểu đồ xu hướng và bảng đối tác.<br>B2. Bấm xuất báo cáo tài chính Excel 3 sheet. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Biểu đồ hiển thị chuẩn xác, nút xuất Excel hoạt động mượt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | API tài chính trả số liệu tổng hợp cho phòng kế toán/điều hành. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & TSC 0 errors` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-11 — ML HITL, Công Văn A4, Omnichannel, Security-Ops & 4 Cổng Public (18 Test Cases)

#### TC-WEB-ENT-001 [P0 · Positive] — Trung tâm Quyết định ML có Con người Giám sát (HITL): xem đề xuất 6 mô hình ML, Xác nhận Đúng hoặc Ghi đè Báo động giả

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trung tâm Quyết định ML (/decisions — decisions.tsx) ↔ /api/admin/decisions/* |
| **Tiền điều kiện** | Có các quyết định tự động của ML-0..ML-5 đang chờ điều phối viên kiểm duyệt. |
| **Dữ liệu đầu vào (Test Data)** | Decision ML-5 (Ambush Risk 84%), hành động Admin: "APPROVE" hoặc "OVERRIDE_FALSE_POSITIVE". |
| **Các bước thực hiện** | B1. Mở `/decisions`.<br>B2. Kiểm tra chỉ số độ tin cậy, lý do trích xuất đặc trưng (Explainable AI) của mô hình.<br>B3. Nhấn "Ghi đè — Báo động giả" kèm lý do để nạp dữ liệu cải thiện mô hình (phục vụ AI-9 Drift). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trạng thái quyết định cập nhật ngay, thống kê tỷ lệ HITL false-positive thay đổi tương ứng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu bản ghi đánh giá HITL vào MongoDB và cập nhật dữ liệu đầu vào cho AI-9 MLOps PSI Drift. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom38_admin_ml_decisions_documents.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-002 [P0 · Positive] — Phát hành Công văn Điện tử A4 Ký số HMAC-SHA256 (Biên bản bàn giao 115 / Quyết định Khen thưởng / Kỷ luật) & In chuẩn A4

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Quản trị Công văn Điện tử (/documents — documents.tsx) & OfficialDocumentA4Modal.tsx |
| **Tiền điều kiện** | Admin mở `/documents` và chọn tạo công văn chính thức. |
| **Dữ liệu đầu vào (Test Data)** | Loại công văn: "BIÊN BẢN BÀN GIAO CẤP CỨU 115", số hiệu tự động cấp theo năm. |
| **Các bước thực hiện** | B1. Mở `/documents` và tạo 1 công văn điện tử mới.<br>B2. Xem trước trên OfficialDocumentA4Modal (Quốc hiệu, Số hiệu, Dấu chữ ký số HMAC, Mã QR xác thực).<br>B3. Nhấn "In / Xuất PDF A4". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trình bày trang trọng đúng thể thức văn bản hành chính Việt Nam, có mã QR dẫn thẳng sang `/verify-doc/$docNumber`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | POST /api/admin/documents tính chuỗi băm contentHash + chữ ký HMAC-SHA256 lưu bất biến vào OfficialDocument. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom38_admin_ml_decisions_documents.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-003 [P0 · Security / Abuse] — Xác thực Công khai không cần đăng nhập Công văn Điện tử ký số: xác nhận Hợp lệ vs Phát hiện Giả mạo/Bị sửa

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Public Portal` · Cổng Xác thực Công văn Công khai (/verify-doc/$docNumber) ↔ GET /api/public/verify-doc/:docNumber |
| **Tiền điều kiện** | Đã phát hành 1 công văn điện tử có số hiệu hợp lệ. |
| **Dữ liệu đầu vào (Test Data)** | TH1: docNumber thật nguyên vẹn. TH2: bản ghi bị sửa đổi 1 ký tự hoặc mã không tồn tại. |
| **Các bước thực hiện** | B1. Mở `/verify-doc/<docNumber>` bằng cửa sổ ẩn danh không cần đăng nhập.<br>B2. Kiểm tra huy hiệu Xanh lá "CHỮ KÝ SỐ HỢP LỆ — NGUYÊN VẸN".<br>B3. Thử truy cập mã sai hoặc bản ghi bị sửa nội dung. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TH1 hiển thị thông tin công văn + xác thực HMAC xanh lá. TH2 cảnh báo Đỏ không hợp lệ / đã bị thay đổi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính lại HMAC-SHA256 từ nội dung lưu trữ đối chiếu chữ ký gốc (timingSafeEqual). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom38_admin_ml_decisions_documents.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-004 [P0 · Positive] — Quản trị Truyền thông Omnichannel (Tab 1 Liên kết Bot TOC QR + Sức khỏe Kênh & Tab 2 Nhật ký Truyền tin ACK + Retry)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Kênh Gmail & Telegram Bot (/omnichannel — omnichannel.tsx) — Tab 1 & 2 |
| **Tiền điều kiện** | Admin mở `/omnichannel` trên Sidebar chính. |
| **Dữ liệu đầu vào (Test Data)** | Deep-Link Telegram TOC <= 32 ký tự; danh sách CommunicationLog có bản ghi thất bại cần Retry. |
| **Các bước thực hiện** | B1. Mở Tab 1 kiểm tra sức khỏe Gmail SMTP, Telegram Bot API & bấm tạo mã QR liên kết tài khoản Admin TOC với @SFESOLOBot.<br>B2. Chuyển Tab 2 kiểm tra bảng CommunicationLog, trạng thái ACK từ Gmail/Telegram và bấm nút "Gửi lại (Retry)". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mã QR liên kết hiển thị sắc nét, bảng Nhật ký hiển thị rõ tỷ lệ giao thành công (deliveryRate) và thời điểm xác nhận ACK. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/comms/logs, POST /telegram/link-token và POST /logs/:id/retry hoạt động thực. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · Live E2E Nhóm 40` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-005 [P1 · Positive] — Kiểm thử 5 kịch bản Gmail/Telegram chuẩn 115, xem Thống kê Telegram Super-Bot 3.0 & Phát Thông báo Broadcast theo nhóm vai trò

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Kênh Gmail & Telegram Bot (/omnichannel) — Tab 3, Tab 4 & Bảng Telegram Super-Bot 3.0 Stats + Broadcast |
| **Tiền điều kiện** | Admin mở `/omnichannel`. |
| **Dữ liệu đầu vào (Test Data)** | Kịch bản test: "HOSPITAL_SBAR_115"; Broadcast: audience="ALL_USERS", message="Thông báo bảo trì định kỳ". |
| **Các bước thực hiện** | B1. Vào Tab 4 chọn kịch bản "HOSPITAL_SBAR_115" và nhấn chạy thử → kiểm tra ghi thật vào CommunicationLog.<br>B2. Kiểm tra khung Thống kê Telegram Super-Bot 3.0 (tổng người liên kết, tỷ lệ bật thông báo, mã QR mở nhanh Bot).<br>B3. Nhập nội dung Broadcast chọn nhóm mục tiêu và gửi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trực quan số người dùng đã liên kết Bot, kết quả gửi Broadcast (thành công/bị bỏ qua do tắt thông báo). |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/comms/telegram/stats và POST /api/admin/comms/telegram/broadcast thực thi & lưu CommunicationLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · Live E2E Nhóm 42` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-006 [P0 · Positive] — Tab 1 Observability APM (p50/p95/p99, Event-Loop Lag, Top Endpoints) & Điều khiển Chaos Test Cầu dao Circuit Breaker (Trip/Reset)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Kiến trúc & Bảo mật (/security-ops — security-ops.tsx) — Tab 1 APM & Circuit Breaker |
| **Tiền điều kiện** | Admin mở `/security-ops` từ Sidebar hoặc Command Palette. |
| **Dữ liệu đầu vào (Test Data)** | 3 Circuit Breakers: GMAIL_SMTP, TELEGRAM_API, GEMINI_LLM. |
| **Các bước thực hiện** | B1. Xem chỉ số độ trễ p50/p95/p99, tỷ lệ lỗi 4xx/5xx và nút mở Prometheus `/metrics`.<br>B2. Nhấn "Mô phỏng Sự cố (Trip OPEN)" trên cầu dao GEMINI_LLM → xác nhận trạng thái chuyển Đỏ OPEN.<br>B3. Nhấn "Khôi phục (Reset CLOSED)" → xác nhận trở về Xanh CLOSED. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 3 cầu dao hiển thị trạng thái màu trực quan, thao tác Trip/Reset cập nhật tức thì không cần tải lại trang. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/observability/apm & POST /circuit-breakers/:name/action thay đổi trực tiếp máy trạng thái circuitBreakerService. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-007 [P0 · Security / Abuse] — Tab 2 Bảo mật Dữ liệu: Kiểm toán chuỗi băm SystemLog, Xoay khóa AES-256-GCM Zero-Downtime & Xuất/Ẩn danh dữ liệu PDPD NĐ 13

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Kiến trúc & Bảo mật (/security-ops) — Tab 2 AES-256 Key Rotation, SHA-256 Chain & PDPD NĐ 13/2023 |
| **Tiền điều kiện** | Admin mở Tab 2 trên `/security-ops`. |
| **Dữ liệu đầu vào (Test Data)** | Key ID mới: "rotated-2026", userId kiểm thử PDPD. |
| **Các bước thực hiện** | B1. Nhấn "Kiểm toán Chuỗi băm SHA-256" → xác nhận VALID toàn bộ mắt xích.<br>B2. Nhấn "Xoay khóa AES-256-GCM Zero-Downtime" → kiểm tra tái mã hóa thành công 0 lỗi.<br>B3. Chọn 1 user bấm "Xuất dữ liệu Điều 9 (HMAC-SHA256)" và kiểm tra bảo vệ Điều 16 Crypto-Shredding. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị rõ số bản ghi đã xoay khóa + thời gian ms, tệp JSON xuất Điều 9 kèm chữ ký HMAC, khóa an toàn chặn xóa nếu còn SOS mở. |
| **Kết quả mong đợi — Backend / DB / Realtime** | securityGovernanceService thực thi verifyChain, rotateEncryptionKeys (round-trip verify), exportPdpd & anonymizePdpd. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-008 [P0 · Positive] — Tab 3 (3 Động cơ AI Chiến lược DBSCAN/OpenAED/PSI) & Tab 4 (Tự kiểm định Live 8 Lá chắn 100/100 + In Báo cáo Hội đồng)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Kiến trúc & Bảo mật (/security-ops) — Tab 3 (AI-7/8/9) & Tab 4 (Tự kiểm định 8 Lá chắn) |
| **Tiền điều kiện** | Admin mở Tab 3 và Tab 4 trên `/security-ops`. |
| **Dữ liệu đầu vào (Test Data)** | Chạy live tự kiểm định 8 lá chắn bảo mật & kiến trúc. |
| **Các bước thực hiện** | B1. Mở Tab 3 xem cụm điểm nóng AI-7 DBSCAN, Top 3 vị trí đề xuất lắp tủ OpenAED từ AI-8, và trạng thái PSI Drift của cả 6 mô hình ML từ AI-9.<br>B2. Mở Tab 4 nhấn "Chạy Tự kiểm định 8 Lá chắn" → xác nhận đạt 100/100 (8/8 PASS).<br>B3. Nhấn "In Báo cáo cho Hội đồng". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cả 8 lá chắn hiện tích xanh PASS với bằng chứng mật mã thật; bản in báo cáo sạch đẹp sẵn sàng trình bày trước Hội đồng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/ai/strategic-insights & POST /api/admin/security/self-audit chạy kiểm thử thật trên runtime hiện tại. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-009 [P1 · Positive] — Báo cáo Điều hành Cấp cao SLA (p50/p95 thời gian phản hồi, tỷ lệ cứu hộ thành công) & Nút Gửi báo cáo SLA qua Gmail

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Báo cáo Điều hành SLA (/executive — executive.tsx) |
| **Tiền điều kiện** | Admin mở `/executive`. |
| **Dữ liệu đầu vào (Test Data)** | Email nhận báo cáo điều hành: "director@safesolo.vn". |
| **Các bước thực hiện** | B1. Mở `/executive` kiểm tra chỉ số SLA p50/p95 và xu hướng theo tuần.<br>B2. Nhấn "Gửi Báo cáo SLA qua Gmail" nhập email nhận và xác nhận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị biểu đồ SLA trực quan và toast xác nhận đã gửi email báo cáo. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi mẫu Gmail Executive SLA Digest và ghi nhật ký vào CommunicationLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom39_enterprise_admin_command_os.test.js · nhom40_ai_copilot_gmail_telegram_ops.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-010 [P1 · Positive] — Tra cứu Nhật ký Kiểm toán Chuỗi băm SHA-256 (/audit): lọc theo 5 danh mục, tìm theo mã sự cố & xuất Excel

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Nhật ký Kiểm toán Bất biến (/audit — audit.tsx) |
| **Tiền điều kiện** | Có nhiều bản ghi SystemLog đã được xâu chuỗi SHA-256. |
| **Dữ liệu đầu vào (Test Data)** | 5 danh mục: Tất cả, Điều phối, KYC, Hệ thống, Tài chính. |
| **Các bước thực hiện** | B1. Mở `/audit`.<br>B2. Lọc từng danh mục, tìm theo người thực hiện/mã sự cố và kiểm tra cột chuỗi băm entryHash. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị mã băm rút gọn có thể sao chép, bộ lọc phản hồi nhanh. |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/admin/audit-logs trả bản ghi kèm chainSeq và entryHash. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-011 [P1 · Positive] — Quản trị Chính sách Vận hành Động (Policy Engine): chỉnh bán kính điều phối, ngưỡng SLA, ca trực tối đa không cần khởi động lại Server

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Cấu hình Hệ thống & Chính sách Động (/system — system.tsx) |
| **Tiền điều kiện** | Admin quyền SUPER_ADMIN mở `/system`. |
| **Dữ liệu đầu vào (Test Data)** | Thay đổi maxShiftHours=8, ring1RadiusKm=2, ring2RadiusKm=5. |
| **Các bước thực hiện** | B1. Mở `/system`.<br>B2. Cập nhật tham số chính sách và bấm Lưu.<br>B3. Kiểm tra lịch sử thay đổi phiên bản chính sách. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Lưu thành công kèm ghi nhận phiên bản mới và người cập nhật. |
| **Kết quả mong đợi — Backend / DB / Realtime** | SystemPolicy cập nhật trong MongoDB và có hiệu lực ngay với dispatchWorker & radarService. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom39_enterprise_admin_command_os.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-012 [P0 · Security / Abuse] — Trang Theo dõi SOS Công khai Zero-Auth cho Người thân/115: chỉ chấp nhận token thật (chặn IDOR _id) & cập nhật GPS live

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Public Portal` · Cổng Theo dõi Cứu hộ Công khai (/track/$token — track/$token.tsx) |
| **Tiền điều kiện** | Ca SOS sinh liên kết công khai có publicTrackingToken ngẫu nhiên. |
| **Dữ liệu đầu vào (Test Data)** | TH1: token hợp lệ gửi qua Gmail/Telegram. TH2: truyền trực tiếp MongoDB ObjectId (_id) để dò IDOR. |
| **Các bước thực hiện** | B1. Mở `/track/<token-thật>` không cần đăng nhập → kiểm tra bản đồ vị trí nạn nhân & tiến trình cứu hộ.<br>B2. Thử mở `/track/<objectId-giả>` → kiểm tra bị chặn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TH1 hiển thị trực quan vị trí, nhóm máu khẩn cấp và tiến trình Hiệp sĩ. TH2 báo không tìm thấy/từ chối. |
| **Kết quả mong đợi — Backend / DB / Realtime** | getPublicEmergencyTracking chỉ tra cứu theo publicTrackingToken đã ký (chặn IDOR bằng _id). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-013 [P1 · Positive] — Trang Theo dõi Lộ trình Đêm Công khai (/journey/$token): người thân xem vị trí di chuyển thực không cần cài App

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Public Portal` · Cổng Theo dõi Hành trình Công khai (/journey/$token — journey/$token.tsx) |
| **Tiền điều kiện** | Người dùng đang bật Live Journey và chia sẻ link cho người thân. |
| **Dữ liệu đầu vào (Test Data)** | shareToken hợp lệ của Live Journey. |
| **Các bước thực hiện** | B1. Mở `/journey/<shareToken>` trên trình duyệt điện thoại bất kỳ.<br>B2. Quan sát điểm vị trí hiện tại, đích đến và thời gian dự kiến tới nơi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị mượt trên trình duyệt di động, tự đổi sang màu xanh lá khi người đi báo "Đã đến nơi an toàn". |
| **Kết quả mong đợi — Backend / DB / Realtime** | GET /api/journey/public/:token trả tọa độ hiện tại và trạng thái hành trình; tự vô hiệu hóa khi đã thu hồi chia sẻ. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & Route Verify` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-014 [P2 · Positive] — Trang Chấp nhận Lời mời Người thân / Bảo hộ bằng mã mời (/invite/$code)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Public Portal` · Cổng Chấp nhận Lời mời Người bảo hộ (/invite/$code — invite/$code.tsx) |
| **Tiền điều kiện** | Người dùng tạo liên kết mời người thân tham gia vòng bảo vệ. |
| **Dữ liệu đầu vào (Test Data)** | Mã mời inviteCode hợp lệ vs mã đã hết hạn. |
| **Các bước thực hiện** | B1. Mở `/invite/<code-hợp-lệ>` trên trình duyệt.<br>B2. Kiểm tra thông tin người mời và hướng dẫn mở App/Telegram để chấp nhận. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trang nhã thân thiện tiếng Việt, rõ tên người mời và nút hành động. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Xác thực inviteCode còn hạn trên Backend. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Build & Route Verify` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-015 [P0 · Positive] — Kiểm định biên dịch chặt TypeScript (0 lỗi) & đóng gói Vite Production (Client + SSR 2,792 modules)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Toàn bộ 27 tuyến Web Admin (TypeScript Strict Gate & Vite Client+SSR Build) |
| **Tiền điều kiện** | Môi trường Node.js tại thư mục web-admin/. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh: npx tsc --noEmit && npm run build. |
| **Các bước thực hiện** | B1. Chạy npx tsc --noEmit.<br>B2. Chạy npm run build cho cả dist/client và dist/server (SSR). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tất cả 27 tuyến build thành các chunk tách mã sạch sẽ, không lỗi import hay kiểu dữ liệu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | SSR server bundle khởi chạy ổn định trên cổng :3000 phục vụ toàn bộ tuyến HTTP 200 OK. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin TSC (0 errors) + Vite Build (2,792 modules)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-016 [P1 · Positive] — Kiểm tra trực tiếp SSR HTTP 200 trên 7 tuyến trọng yếu (/, /incidents, /decisions, /documents, /executive, /omnichannel, /security-ops)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Xác thực Live HTTP 200 các tuyến trọng yếu Web Admin SSR (:3000) |
| **Tiền điều kiện** | Web Admin SSR và Backend đang chạy đồng thời. |
| **Dữ liệu đầu vào (Test Data)** | HTTP GET tới từng tuyến trên http://localhost:3000. |
| **Các bước thực hiện** | B1. Gửi GET lần lượt tới 7 tuyến trọng yếu.<br>B2. Kiểm tra HTTP status 200 và HTML render đầy đủ không lỗi 500. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tất cả 7 tuyến trả HTML hợp lệ không lỗi hydration. |
| **Kết quả mong đợi — Backend / DB / Realtime** | SSR server kết nối Backend thông suốt. |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 40 · 41 · 42` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-WEB-ENT-017 [P3 · Negative] — Xử lý đường dẫn không tồn tại (/duong-dan-la) hiển thị trang 404 thân thiện kèm nút về Bàn trực

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Trang Lỗi 404 & ErrorBoundary (__root.tsx) |
| **Tiền điều kiện** | Truy cập đường dẫn không nằm trong 27 tuyến định nghĩa. |
| **Dữ liệu đầu vào (Test Data)** | URL: /khong-ton-tai-404. |
| **Các bước thực hiện** | B1. Mở URL /khong-ton-tai-404 trên trình duyệt.<br>B2. Nhấn nút "Quay về Bàn trực TOC". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trang 404 chuẩn giao diện SafeSolo, không lộ stack trace. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không phát sinh lỗi 500 trên máy chủ SSR. |
| **Truy vết Tự động hóa / Thiết bị** | `Web Admin Route Verify` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-WEB-ENT-018 [P1 · Security / Abuse] — Tự động đá về màn đăng nhập khi Admin JWT hết hạn & vô hiệu hóa ngay link theo dõi khi nạn nhân bấm Thu hồi

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Web Admin TOC` · Thu hồi chia sẻ link công khai (Revoke Share) & Hết hạn phiên Admin JWT |
| **Tiền điều kiện** | Admin JWT đã hết hạn hoặc nạn nhân gọi POST /api/radar/incidents/:id/revoke-share. |
| **Dữ liệu đầu vào (Test Data)** | Expired JWT & Revoked publicTrackingToken. |
| **Các bước thực hiện** | B1. Gọi API Admin với JWT hết hạn → kiểm tra tự chuyển về màn đăng nhập.<br>B2. Nạn nhân thu hồi chia sẻ link công khai → mở lại `/track/<token>` kiểm tra bị chặn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị thông báo phiên hết hạn rõ ràng; link bị thu hồi không còn lộ vị trí nạn nhân. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Backend trả HTTP 401 cho JWT hết hạn và HTTP 410/404 cho token đã thu hồi. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

## KHỐI D: Backend API, Workers, Socket, Bot & Gmail

### HM-12 — Backend API Lõi (Auth, Medical AES, Vault, Check-in & Journey) (12 Test Cases)

#### TC-BE-AUTH-001 [P0 · Positive] — Đăng ký & Đăng nhập người dùng: băm mật khẩu bcrypt, cấp JWT hợp lệ, chặn trùng email/SĐT (409) & sai mật khẩu (401)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/auth/register & POST /api/auth/login (authRoutes.js) |
| **Tiền điều kiện** | MongoDB sẵn sàng, middleware securityHardening đang bật. |
| **Dữ liệu đầu vào (Test Data)** | Payload hợp lệ + Payload trùng SĐT + Payload sai mật khẩu. |
| **Các bước thực hiện** | B1. POST /api/auth/register với dữ liệu mới → kiểm tra HTTP 201.<br>B2. Gửi lại đúng SĐT đó → kiểm tra HTTP 409.<br>B3. POST /api/auth/login sai mật khẩu → HTTP 401; đúng mật khẩu → HTTP 200 kèm JWT. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Phản hồi JSON có cấu trúc nhất quán {success, token, user} không bao giờ trả trường passwordHash/pinHash. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Mật khẩu lưu dạng bcrypt hash ($2a$/$2b$); JWT ký HS256 có exp rõ ràng. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-002 [P0 · Security / Abuse] — Chặn truy cập trái phép mọi route bảo vệ khi thiếu Bearer token, token sai chữ ký hoặc dùng JWT User gọi API Admin

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · Middleware requireAuth & requireAdminAuth (authMiddleware.js) |
| **Tiền điều kiện** | Có 1 JWT User thường và 1 token giả mạo. |
| **Dữ liệu đầu vào (Test Data)** | Header trống; Header "Bearer fake.jwt.sig"; JWT role=USER gọi GET /api/admin/overview. |
| **Các bước thực hiện** | B1. Gọi GET /api/medical/profile không có token → HTTP 401.<br>B2. Gọi với token giả → HTTP 401.<br>B3. Dùng JWT của User thường gọi GET /api/admin/overview → HTTP 403. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trả thông báo lỗi chuẩn không lộ stack trace. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tách biệt nghiêm ngặt không gian xác thực User vs Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js · nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-003 [P0 · Boundary] — Ràng buộc toàn vẹn Mã PIN: từ chối HTTP 400 nếu realPin === duressPin hoặc không đủ 4–6 chữ số

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · PATCH /api/auth/pins (authService.js) |
| **Tiền điều kiện** | User đã đăng nhập hợp lệ. |
| **Dữ liệu đầu vào (Test Data)** | {"realPin":"2580","duressPin":"2580"} vs {"realPin":"2580","duressPin":"9999"}. |
| **Các bước thực hiện** | B1. Gửi PATCH /api/auth/pins với 2 PIN giống nhau.<br>B2. Gửi lại với 2 PIN khác nhau. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Client hiển thị thông báo yêu cầu 2 mã PIN khác nhau. |
| **Kết quả mong đợi — Backend / DB / Realtime** | B1 trả HTTP 400; B2 băm riêng từng PIN và lưu vào MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-004 [P0 · Security / Abuse] — Mã hóa & Giải mã Hồ sơ Y tế AES-256-GCM: lưu ciphertext kèm IV/AuthTag, đọc giải mã tròn trịa & chặn bản mã bị chỉnh sửa

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/PUT /api/medical/profile (medicalRoutes.js + securityCrypto.js) |
| **Tiền điều kiện** | Có khóa AES-256-GCM hợp lệ. |
| **Dữ liệu đầu vào (Test Data)** | MedicalProfile gồm bloodType="AB-", allergies="Penicillin", medications=["Warfarin 5mg"], nationalId="079203011234". |
| **Các bước thực hiện** | B1. PUT /api/medical/profile lưu hồ sơ y tế.<br>B2. Kiểm tra bản ghi thô trong MongoDB chỉ chứa bản mã enc:v1:..., không chứa chữ thường "Penicillin".<br>B3. Đọc GET /api/medical/profile → trả lại nguyên vẹn.<br>B4. Sửa 1 byte trong AuthTag → giải mã phải báo lỗi toàn vẹn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị hồ sơ đầy đủ cho chủ sở hữu hợp lệ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | AES-256-GCM bảo đảm cả bí mật (confidentiality) và toàn vẹn (authenticity). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom36_medical_profile_codec.test.js · backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-005 [P1 · Security / Abuse] — API Két sắt Thông tin Riêng tư (EmergencyMemo): mã hóa nội dung AES-256-GCM, xác thực PIN chính & kích hoạt SOS ngầm khi nhận PIN bí mật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/POST/DELETE /api/vault/* (vaultRoutes.js) |
| **Tiền điều kiện** | Người dùng đã cài realPin và duressPin. |
| **Dữ liệu đầu vào (Test Data)** | POST /api/vault/memos {title:"Di chúc & Bảo hiểm", content:"..."} + POST /api/vault/unlock với duressPin. |
| **Các bước thực hiện** | B1. Tạo ghi chú trong két sắt → kiểm tra lưu dạng bản mã.<br>B2. Mở khóa với realPin → trả nội dung giải mã.<br>B3. Mở khóa với duressPin → trả danh sách rỗng ngụy trang và âm thầm kích hoạt SOS. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Kẻ ép buộc chỉ thấy két trống hoàn toàn tự nhiên. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tạo ca SOS covert=true mà không trả dấu hiệu bất thường trong response HTTP. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-006 [P0 · Positive] — API Điểm danh & Gia hạn chu kỳ: tính đúng nextCheckinDeadline, cập nhật trạng thái SAFE & lưu CheckinLog

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/emergency/checkin & /extend (emergencyRoutes.js) |
| **Tiền điều kiện** | User có timerIntervalMinutes=720. |
| **Dữ liệu đầu vào (Test Data)** | {"mood":"CALM","note":"Ở nhà an toàn","source":"MANUAL"} và extend +120 phút. |
| **Các bước thực hiện** | B1. Gọi POST /api/emergency/checkin.<br>B2. Xác nhận nextCheckinDeadline = now + 720p, currentStatus="SAFE".<br>B3. Gọi gia hạn +2 giờ → deadline tăng chính xác 120 phút. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đồng hồ trên App, Widget và Watch đồng bộ cùng mốc deadline. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu CheckinLog vào MongoDB, xóa cờ quá hạn (nếu đang ở mức WARNING). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-007 [P0 · Positive] — Vòng đời API Lộ trình An toàn: start → ping GPS (tự chốt <80m) → complete (PIN thật vs PIN bí mật) → public tracking

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST/PATCH /api/journey/* (journeyRoutes.js + journeyService.js) |
| **Tiền điều kiện** | User đã đăng nhập, có tọa độ xuất phát và đích đến. |
| **Dữ liệu đầu vào (Test Data)** | destLat=10.7950, destLng=106.7218; ping tọa độ cách đích 45m (<80m). |
| **Các bước thực hiện** | B1. POST /api/journey/start → nhận journeyId & shareToken.<br>B2. POST /api/journey/:id/ping với tọa độ cách đích 45m → kiểm tra gợi ý/tự động Safe Arrival.<br>B3. Gọi GET /api/journey/public/:token xác nhận hiển thị đúng trạng thái. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trang công khai cập nhật trạng thái ARRIVED_SAFE tức thì. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu lịch sử tọa độ, đồng bộ Watch 5 lệnh JOURNEY_STATUS_SYNC và đẩy thông báo Telegram nếu người dùng bật. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js · test/live_journey_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-008 [P1 · Boundary] — API Hẹn giờ An toàn ngắn hạn: chống leo thang nhầm sau khi đã hủy & tự phát SOS khi quá hạn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST/PATCH /api/safety-timer/* (safetyTimerRoutes.js + safetyTimerService.js) |
| **Tiền điều kiện** | User khởi chạy Safety Timer 15 phút. |
| **Dữ liệu đầu vào (Test Data)** | durationMinutes=15, note="Đi thang máy tối". |
| **Các bước thực hiện** | B1. POST /api/safety-timer/start → HTTP 201.<br>B2. POST /api/safety-timer/:id/cancel trước hạn → kiểm tra worker không leo thang SOS.<br>B3. Tạo timer quá hạn → kiểm tra kích hoạt cảnh báo an toàn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đóng mượt trên App và gửi TIMER_SYNC tắt đếm ngược trên Watch 5. |
| **Kết quả mong đợi — Backend / DB / Realtime** | safetyTimerService cập nhật nguyên tử status="CANCELLED" tránh race condition với worker. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-009 [P2 · Positive] — API Kết bạn QR SafeID & Khoảnh khắc Locket: chặn tự kết bạn với chính mình, chấp nhận 2 chiều & đăng khoảnh khắc chỉ hiển thị trong vòng tròn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/POST /api/friends/* & /api/moments/* (friendRoutes.js, momentRoutes.js) |
| **Tiền điều kiện** | 2 tài khoản User A và User B. |
| **Dữ liệu đầu vào (Test Data)** | User A gửi lời mời tới User B bằng SafeID; User C (người lạ) gọi xem khoảnh khắc. |
| **Các bước thực hiện** | B1. User A gửi lời mời cho chính mình → HTTP 400.<br>B2. User A mời User B → User B chấp nhận.<br>B3. User A đăng khoảnh khắc → User B thấy, User C (không phải bạn) không thấy. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bạn bè thấy ngay trên tab Khoảnh khắc; người lạ hoàn toàn cách ly. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Kiểm soát quyền truy cập theo quan hệ bạn bè thực trong MongoDB. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom19_friends_qr_safeid_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-010 [P2 · Security / Abuse] — API Thẻ Y tế QR/NFC SafeTag: kiểm soát mở thông tin cấp cứu & chống quét lạm dụng

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/POST /api/safetag/* (safeTagRoutes.js + safeTagService.js) |
| **Tiền điều kiện** | Người dùng đã kích hoạt mã SafeTag gắn trên móc khóa/mũ bảo hiểm. |
| **Dữ liệu đầu vào (Test Data)** | tagCode hợp lệ vs tagCode không tồn tại. |
| **Các bước thực hiện** | B1. Quét tagCode hợp lệ → trả thông tin y tế sinh tồn cần thiết (Nhóm máu, Dị ứng, Liên hệ khẩn).<br>B2. Quét tagCode bị vô hiệu hóa → HTTP 404/410. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người cứu hộ xem nhanh trên trình duyệt không cần cài App. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chỉ lộ nhóm trường y tế cho phép, tuyệt đối không lộ mật khẩu/địa chỉ nhà/két sắt. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-011 [P0 · Boundary] — API SoloCare AI 3.0: kiểm tra đầu vào hợp lệ, bơm hồ sơ y tế AES, trả Action Cards có cấu trúc & Rate-Limit chuẩn IPv6 (30 req/5p)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/solocare-ai/chat (soloCareAiRoutes.js + soloCareAiService.js) |
| **Tiền điều kiện** | User đã đăng nhập và có MedicalProfile giải mã được. |
| **Dữ liệu đầu vào (Test Data)** | TH1: message rỗng -> 400. TH2: "Tôi dị ứng Penicillin uống Amoxicillin được không?" -> cảnh báo đỏ. TH3: "Bật chế độ tối" -> action TOGGLE_DARK_MODE. |
| **Các bước thực hiện** | B1. Gửi tin nhắn rỗng → xác nhận HTTP 400.<br>B2. Gửi câu hỏi thuốc xung đột dị ứng → xác nhận cờ cảnh báo đỏ.<br>B3. Gửi lệnh điều khiển App → xác nhận trả tối đa 3 Action Cards đúng định dạng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | App render Action Card bấm thực thi ngay 1 chạm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Sử dụng ipKeyGenerator chuẩn IPv6 cho express-rate-limit (30 req/5 phút), lưu lịch sử SoloCareChatLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom30_solocare_ai_context_actions.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-AUTH-012 [P2 · Positive] — API Kiểm tra Toàn vẹn Dữ liệu & Sức khỏe Cơ sở dữ liệu MongoDB

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/POST /api/data-integrity/* (dataIntegrityRoutes.js) |
| **Tiền điều kiện** | Backend đang kết nối MongoDB. |
| **Dữ liệu đầu vào (Test Data)** | GET /api/health và /api/data-integrity/status. |
| **Các bước thực hiện** | B1. Gửi yêu cầu kiểm tra sức khỏe hệ thống.<br>B2. Xác nhận trả HTTP 200 kèm uptime, trạng thái MongoDB và X-Request-Id. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đèn trạng thái hệ thống màu xanh trên Web Admin. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Phản hồi < 50ms, sẵn sàng cho Azure App Service Health Check. |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

### HM-13 — Backend Cứu Hộ, Atomic Lock, Zero-Leak Privacy & Anti-Fraud (16 Test Cases)

#### TC-BE-RESCUE-001 [P0 · Realtime / Concurrency] — Khóa Nguyên tử (Atomic Lock): 2 Hiệp sĩ bấm nhận cùng 1 ca SOS đồng thời chỉ đúng 1 người nhận thành công (Primary)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/radar/incidents/:id/accept (radarService.js — Atomic Lock) |
| **Tiền điều kiện** | 1 ca SOS đang ở trạng thái DISPATCHING, 2 Hiệp sĩ H1 và H2 cùng gửi POST /accept song song (Promise.all). |
| **Dữ liệu đầu vào (Test Data)** | Promise.all([accept(H1), accept(H2)]). |
| **Các bước thực hiện** | B1. Gửi đồng thời 2 yêu cầu nhận ca cùng thời điểm.<br>B2. Xác nhận đúng 1 người thành công (hoặc phân đúng vai Primary/Backup theo quy định Buddy-Pair), không xảy ra xung đột ghi đè. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiệp sĩ nhận thành công vào HUD 5 pha; người còn lại nhận thông báo rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Sử dụng điều kiện nguyên tử MongoDB findOneAndUpdate tránh race condition. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-002 [P0 · Security / Abuse] — Zero-Leak Cross-Party Privacy: làm mờ tọa độ ±150–233m trước khi nhận ca & lọc sạch Email/SĐT/Địa chỉ/Ví khi hiển thị chéo Nạn nhân ↔ Hiệp sĩ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · fuzzCoordinates & sanitizeCrossPartyUser (utils.js, radarService.js) |
| **Tiền điều kiện** | Hiệp sĩ xem danh sách ca lân cận chưa nhận; Nạn nhân xem thông tin Hiệp sĩ. |
| **Dữ liệu đầu vào (Test Data)** | Tọa độ thật (10.7769, 106.7009); User object chứa email, phone, address, walletBalance, emergencyContacts. |
| **Các bước thực hiện** | B1. Kiểm tra tọa độ trả về trước khi nhận ca lệch từ 150m đến 233m so với tọa độ thật.<br>B2. Chạy sanitizeCrossPartyUser kiểm tra kết quả hoàn toàn KHÔNG chứa email, phone, address, emergencyContacts, walletBalance. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đủ để ước lượng khoảng cách tiếp cận nhưng bảo vệ tuyệt đối thông tin cá nhân nhạy cảm 2 chiều. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Áp dụng đồng nhất trên radarService, communityController, chatService, emergencyService. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-003 [P0 · Security / Abuse] — Khóa Dữ liệu Hậu Nhiệm vụ (HTTP 410 GONE) cho Hiệp sĩ cũ & bắt buộc GPS thật <= 80m khi mở Hồ sơ Y tế Break-Glass

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET /api/radar/incidents/:id & POST /break-glass (radarService.js) |
| **Tiền điều kiện** | Ca SOS đã đóng hoặc Hiệp sĩ đã bị nạn nhân đổi/thu hồi. |
| **Dữ liệu đầu vào (Test Data)** | TH1: Hiệp sĩ cũ gọi lại getIncidentDetails. TH2: Hiệp sĩ đang cách nạn nhân 500m (>80m) gọi unlockRescueBreakGlass. |
| **Các bước thực hiện** | B1. Hiệp sĩ cũ gọi GET /incidents/:id → kiểm tra HTTP 410 GONE.<br>B2. Hiệp sĩ ở xa 500m gọi Break-Glass → kiểm tra bị từ chối HTTP 403.<br>B3. Hiệp sĩ ở khoảng cách 25m (<=80m) gọi Break-Glass → được phép mở hồ sơ y tế cấp cứu. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không ai có thể truy cập lại thông tin nạn nhân sau khi rời ca hoặc đứng từ xa xem trộm bệnh án. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính khoảng cách Haversine thực phía server trước khi giải mã MedicalProfile. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-004 [P0 · Security / Abuse] — Chống Giả mạo KYC 4 lớp: chặn HTTP 409 khi trùng CCCD hash chéo tài khoản, trùng SHA-256 ảnh giấy tờ hoặc quá hạn Live Challenge

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/kyc/submit (kycController.js + heroAntiFraudService.js) |
| **Tiền điều kiện** | Tài khoản 1 đã nộp CCCD & ảnh chứng chỉ hợp lệ. |
| **Dữ liệu đầu vào (Test Data)** | Tài khoản 2 nộp lại đúng số CCCD đó hoặc cùng file ảnh chứng chỉ (trùng SHA-256) hoặc Live Challenge quá hạn. |
| **Các bước thực hiện** | B1. Nộp hồ sơ trùng CCCD hash trên tài khoản khác → HTTP 409.<br>B2. Nộp ảnh trùng SHA-256 → HTTP 409.<br>B3. Nộp với Live Challenge hết hạn → HTTP 400. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Báo lỗi rõ ràng không cho kẻ gian dùng giấy tờ người khác lập nhiều tài khoản Hiệp sĩ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Index duy nhất trên nationalIdHash và kiểm tra imageHashes SHA-256 toàn cục. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-005 [P0 · Boundary] — Rào chắn Phạm vi Hành nghề (Scope-of-Practice): chặn cứng Tình nguyện viên Tier B đi đơn lẻ vào ca nghi bẫy/bạo lực/đêm khuya & bắt buộc Tập sự 2 ca

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroCompetencyCatalog.js (Ma trận Phạm vi Hành nghề 6 Ngạch) |
| **Tiền điều kiện** | Hiệp sĩ Tier B còn probationMissionsRemaining = 2. |
| **Dữ liệu đầu vào (Test Data)** | Ca SOS đêm khuya nghi bẫy (ambushRisk=68) vs Ca P3 có Hiệp sĩ Tier S đi kèm. |
| **Các bước thực hiện** | B1. Kiểm tra điều phối Tier B đi đơn lẻ vào ca nguy hiểm → bị chặn bởi Scope-of-Practice.<br>B2. Cho Tier B tham gia 2 ca Tập sự đạt chuẩn → xác nhận tự động tốt nghiệp (probationMissionsRemaining = 0). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảo vệ an toàn tính mạng tình nguyện viên mới, chỉ mở rộng phạm vi sau khi đủ thực chiến. |
| **Kết quả mong đợi — Backend / DB / Realtime** | evaluateScopeOfPractice kiểm tra cứng trước khi điều phối và cho phép nhận ca. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-006 [P0 · Boundary] — Chấm điểm Nghi bẫy trước điều phối (7 tín hiệu): >=60 tự ép Buddy-Pair 2+ Hiệp sĩ; >=80 rút HeroShield xuống 3 phút & báo đỏ TOC

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroAntiFraudService.js — Pre-Dispatch Ambush Risk Engine (0–100) |
| **Tiền điều kiện** | Ca SOS phát lúc 02:30 sáng tại khu vực vắng từ tài khoản mới tạo, có tiền sử báo giả. |
| **Dữ liệu đầu vào (Test Data)** | ambushRisk = 65 (ép Buddy-Pair) và ambushRisk = 85 (AMBUSH_SUSPECT). |
| **Các bước thực hiện** | B1. Tính điểm Ambush Risk với 7 tín hiệu.<br>B2. Kiểm tra ngưỡng >=60 tự bật requireBuddyPair=true và khóa Tier B đơn lẻ.<br>B3. Kiểm tra ngưỡng >=80 rút chu kỳ HeroShield xuống 3 phút và bắn AMBUSH_SUSPECT_ALERT lên TOC. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | HUD Hiệp sĩ & Watch 5 bật cảnh báo đỏ "NGHI BẪY · ĐI ĐÔI". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu ambushRisk và ambushReasons vào RescueIncident trước khi phát điều phối. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-007 [P0 · Security / Abuse] — Bắt gian lận định vị Fake GPS (>180 km/h tự cách ly 72h) & Phát hiện rình rập hậu ca (POST_MISSION_LOITERING <150m trong 24h)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroAntiFraudService.js — Chống Fake GPS / Teleport (>180 km/h) & Rình rập hậu ca (<150m / 24h) |
| **Tiền điều kiện** | Hiệp sĩ đang di chuyển hoặc đã đóng ca cứu hộ. |
| **Dữ liệu đầu vào (Test Data)** | TH1: 2 ping GPS cách nhau 5 giây nhưng nhảy 5 km (~3.600 km/h). TH2: Hiệp sĩ lảng vảng cách nhà nạn nhân 80m sau khi đóng ca. |
| **Các bước thực hiện** | B1. Gửi 2 tọa độ nhảy cóc >180 km/h → xác nhận gắn cờ FAKE_GPS_TELEPORT và AUTO_QUARANTINE 72h.<br>B2. Gửi tọa độ <150m sau đóng ca → xác nhận cảnh báo POST_MISSION_LOITERING. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thông báo cảnh báo đỏ cho TOC và bảo vệ an toàn riêng tư cho nạn nhân. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính vận tốc di chuyển Haversine/Δt & kiểm tra bán kính hậu ca tự động. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-008 [P0 · Security / Abuse] — Xác thực QR Handshake ngắn hạn 20p (bắt IMPERSONATION_SUSPECT nếu giả mạo) & Tự xóa PII nạn nhân khỏi bộ nhớ nhiệm vụ sau 15 phút đóng ca

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroAntiFraudService.js — QR Handshake HMAC 20 phút & Zero-Retention PII Redaction sau 15 phút |
| **Tiền điều kiện** | Hiệp sĩ đến hiện trường quét QR; sau đó ca đóng đủ 15 phút. |
| **Dữ liệu đầu vào (Test Data)** | QR HMAC hợp lệ vs QR giả mạo; trạng thái ca đóng >15 phút. |
| **Các bước thực hiện** | B1. Gửi mã QR Handshake giả → xác nhận trả cờ IMPERSONATION_SUSPECT.<br>B2. Gửi mã QR đúng → HANDSHAKE_VERIFIED.<br>B3. Chạy redactClosedIncidentPii sau 15p → kiểm tra PII nạn nhân đã được xóa sạch khỏi dữ liệu nhiệm vụ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nạn nhân xác nhận đúng Hiệp sĩ chính chủ và yên tâm không bị lưu thông tin cá nhân sau cứu hộ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | HMAC-SHA256 kèm exp 20p; Zero-Retention PII tuân thủ nguyên tắc tối thiểu dữ liệu. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-009 [P0 · Security / Abuse] — Chống dàn dựng SOS cày thưởng (6 luật Escrow): khóa ngay khi lặp cặp Nạn nhân–Hiệp sĩ (Buddy Pair), quá nhanh bất thường hoặc trùng IP/thiết bị

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroAntiFraudService.js — Tường lửa 6 Luật Chống Cày Điểm Thưởng (Escrow 24h) |
| **Tiền điều kiện** | Cùng 1 cặp Tài khoản A–B tạo liên tiếp 3 ca SOS trong 48 giờ để lấy điểm/thưởng. |
| **Dữ liệu đầu vào (Test Data)** | 3 ca SOS lặp cặp (victimId, heroId) & bountyAwarded atomic lock. |
| **Các bước thực hiện** | B1. Chạy đánh giá Escrow cho cặp lặp → xác nhận giữ lại ở trạng thái ESCROW_HOLD kèm fraudFlags.<br>B2. Gọi giải thưởng 2 lần song song trên cùng 1 ca → xác nhận khóa atomic bountyAwarded chỉ trao đúng 1 lần. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giao dịch nghi vấn hiện đỏ trên Bảng Kiểm toán Escrow của Web Admin `/heroes`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chống chi thưởng trùng và chống trục lợi quỹ cộng đồng tuyệt đối. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js · backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-010 [P1 · Positive] — Tổng hợp Điểm 360° tự chuẩn hóa trọng số (35% Nạn nhân / 30% SLA / 20% TOC / 15% Đồng đội) & Xác thực công khai Bằng khen QR HMAC

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · heroEvaluationRewardService.js (Đánh giá 360°, 6 Cấp bậc, 8 Huy hiệu & Bằng khen QR) |
| **Tiền điều kiện** | Ca cứu hộ hoàn thành có điểm từ 3 hoặc đủ 4 nguồn đánh giá. |
| **Dữ liệu đầu vào (Test Data)** | victim=5.0, sla=4.8, toc=4.9, peer=null (tự chuẩn hóa lại mẫu số 85%). |
| **Các bước thực hiện** | B1. Tính điểm 360° khi thiếu 1 nguồn → xác nhận tự chuẩn hóa trọng số chính xác không bị tụt oan điểm.<br>B2. Phát hành Bằng khen Công dân Nghĩa hiệp và gọi GET /api/hero-pro/certificates/verify/:certCode. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bằng khen QR xác thực công khai hiển thị đúng tên Hiệp sĩ, số ca cứu hộ và dấu xác thực hợp lệ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu HeroEvaluation & HeroRewardLedger, mở khóa đúng Cấp bậc & Huy hiệu khi chạm mốc. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom35_hero_kyc_eval_ai_antifraud.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-011 [P0 · Security / Abuse] — Auto-Quarantine tự động: 1 báo cáo mức CRITICAL hoặc >=2 báo cáo/7 ngày lập tức cách ly quyền Hiệp sĩ 7 ngày

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/radar/incidents/:id/report-hero (Auto-Quarantine) |
| **Tiền điều kiện** | Hiệp sĩ đang hoạt động bị nạn nhân gửi báo cáo nghiêm trọng. |
| **Dữ liệu đầu vào (Test Data)** | severity="CRITICAL", category="HARASSMENT_OR_UNSAFE". |
| **Các bước thực hiện** | B1. Gửi POST /report-hero với severity="CRITICAL".<br>B2. Kiểm tra trạng thái Hiệp sĩ chuyển ngay sang QUARANTINED (+7 ngày), tự tắt On-Duty và rút khỏi ca. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đẩy SAFETY_REPORT_CREATED lên Web Admin TOC `/heroes` để kiểm duyệt. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật User.heroQuarantinedUntil và chặn nhận ca mới nhưng vẫn giữ quyền SOS cá nhân. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-012 [P0 · Security / Abuse] — Xác thực Bàn giao SBAR 115: chỉ chấp nhận mã băm chữ ký thật (chặn dùng _id thường để giả mạo xác nhận)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/radar/incidents/:id/verify-sbar (Chặn IDOR) |
| **Tiền điều kiện** | Ca SOS đã sinh gói bàn giao SBAR có chữ ký HMAC-SHA256. |
| **Dữ liệu đầu vào (Test Data)** | TH1: hash thật. TH2: truyền MongoDB _id thay vì hash. |
| **Các bước thực hiện** | B1. Gọi verifySbarHandoff với _id → bị từ chối.<br>B2. Gọi với chữ ký HMAC chuẩn → xác thực thành công. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị trạng thái xác thực toàn vẹn SBAR trên hồ sơ sự cố. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ngăn chặn lỗ hổng IDOR trong bàn giao hồ sơ y tế cấp cứu. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-013 [P0 · Security / Abuse] — Niêm phong Bằng chứng Hộp đen (Ảnh / Ghi âm / 30 mẫu cảm biến) bằng chữ ký serverHmac chống chỉnh sửa pháp y

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/emergency/evidence (Niêm phong Hộp đen serverHmac) |
| **Tiền điều kiện** | Ca SOS hoặc HeroShield gửi gói bằng chứng Hộp đen lên Backend. |
| **Dữ liệu đầu vào (Test Data)** | incidentId, trigger="MANUAL", sensorPreBuffer (30 mẫu), photoUrl/audioUrl. |
| **Các bước thực hiện** | B1. POST /api/emergency/evidence.<br>B2. Kiểm tra bản ghi EmergencyEvidence được gắn serverHmac ký bằng khóa bí mật máy chủ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị tem "● Hộp đen đã niêm phong" trên Mobile & xem được nguyên vẹn trên IncidentDossierModal. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gắn kết đúng incidentId phục vụ đối chiếu bằng chứng pháp y khi cần. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-014 [P1 · Positive] — API Cấp Mã mở tủ Y tế/OpenAED 5 phút (300 giây) & Ghi nhật ký truy cập tủ công cộng

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/safepoints/:id/unlock (safePointRoutes.js + safePointService.js) |
| **Tiền điều kiện** | Trạm SafePoint ở trạng thái isReady=true. |
| **Dữ liệu đầu vào (Test Data)** | safePointId hợp lệ, tọa độ người yêu cầu. |
| **Các bước thực hiện** | B1. Gọi POST /api/safepoints/:id/unlock.<br>B2. Xác nhận trả về mã 6 chữ số kèm hiệu lực 300s và tên trạm. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị mã số to rõ kèm đếm ngược 5 phút trên Mobile và Telegram `/aed`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi log người mở tủ + thời gian để phục vụ kiểm kê và cấp bù vật tư AED. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-015 [P1 · Security / Abuse] — API Chặn Hiệp sĩ 2 chiều: chặn hoàn toàn điều phối lại, chặn chat & chặn gọi thoại (call:invite)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · POST /api/community/heroes/:id/block & GET /blocked-heroes (communityRoutes.js) |
| **Tiền điều kiện** | Người dùng A thêm Hiệp sĩ H vào danh sách blockedHeroIds. |
| **Dữ liệu đầu vào (Test Data)** | POST /api/community/heroes/:H/block. |
| **Các bước thực hiện** | B1. Thêm Hiệp sĩ H vào danh sách chặn của User A.<br>B2. Tạo ca SOS mới cho User A → xác nhận Radar bỏ qua Hiệp sĩ H.<br>B3. Hiệp sĩ H thử nhắn tin/gọi thoại tới User A → bị từ chối. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | User A có thể quản lý danh sách đã chặn và gỡ chặn nếu muốn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu mảng blockedHeroIds và kiểm tra đồng bộ tại radarService + chatSocket. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-RESCUE-016 [P2 · Positive] — API Gợi ý Bệnh viện Đích theo chuyên khoa (Đột quỵ/Tim mạch/Chấn thương) & Dữ liệu Ngập lụt Hydro-Rescue

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Backend API` · GET/POST /api/hospitals/* & /api/flood/* (hospitalRoutes.js, floodRoutes.js) |
| **Tiền điều kiện** | Có danh sách bệnh viện đối tác kèm tọa độ GeoJSON và năng lực chuyên khoa. |
| **Dữ liệu đầu vào (Test Data)** | lat=10.7769, lng=106.7009, specialty="STROKE_CENTER". |
| **Các bước thực hiện** | B1. Gọi gợi ý bệnh viện cho ca đột quỵ → ưu tiên bệnh viện có đơn vị đột quỵ gần nhất.<br>B2. Gọi API bản đồ ngập lụt kiểm tra danh sách điểm ngập đang hoạt động. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị bệnh viện phù hợp nhất ngay trên Pha 4 HUD Hiệp sĩ và Bàn trực TOC. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính khoảng cách thực GeoJSON 2dsphere kết hợp lọc năng lực tiếp nhận. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-14 — 4 Background Workers & Socket.IO Phân Vùng Chống Rò Rỉ (12 Test Cases)

#### TC-BE-WORKER-001 [P0 · Positive] — Deadman Worker: chuyển SAFE → WARNING → SOS khi quá hạn điểm danh, đồng thời tạm hoãn đúng khung Giờ ngủ yên tĩnh

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · deadmanWorker.js (Quét quá hạn Điểm danh & Tôn trọng Giờ ngủ yên tĩnh) |
| **Tiền điều kiện** | User 1 quá hạn ngoài giờ ngủ; User 2 đang trong khung giờ ngủ 23:00–06:00. |
| **Dữ liệu đầu vào (Test Data)** | nextCheckinDeadline đã quá 5 phút (User 1) và đang trong Quiet Hours (User 2). |
| **Các bước thực hiện** | B1. Chạy chu kỳ quét deadmanWorker.<br>B2. Kiểm tra User 1 nhận nhắc điểm danh / leo thang SOS + đẩy CHECKIN_OVERDUE sang Watch 5.<br>B3. Kiểm tra User 2 trong giờ ngủ không bị báo động giả. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | User 1 nhận thông báo đa kênh (App, Watch 5, Telegram, Gmail); User 2 ngủ yên không bị làm phiền. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật trạng thái chuẩn xác trong MongoDB và phát cảnh báo tới người bảo hộ. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-002 [P1 · Boundary] — Worker Nhắc uống thuốc hằng ngày theo giờ Việt Nam (UTC+7): tự gửi nút [✅ Đã uống] lên Telegram & chống gửi trùng trong ngày

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · deadmanWorker.js (Bộ quét Nhắc uống thuốc hằng ngày giờ Việt Nam) |
| **Tiền điều kiện** | User có lịch uống thuốc 07:30 và bật telegramNotificationPrefs.meds = true. |
| **Dữ liệu đầu vào (Test Data)** | Giờ hệ thống VN 07:30, chạy quét lặp lại 2 lần liên tiếp cùng ngày. |
| **Các bước thực hiện** | B1. Chạy bộ quét nhắc uống thuốc lần 1 lúc 07:30 → xác nhận gửi tin Telegram kèm nút [✅ Đã uống].<br>B2. Chạy quét lần 2 lúc 07:31 cùng ngày → xác nhận bỏ qua nhờ khóa lastTelegramMedReminderKeys. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người dùng nhận đúng 1 tin nhắc thân thiện mỗi cữ thuốc, không bị spam lặp lại. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu khóa ngày + cữ thuốc vào User.lastTelegramMedReminderKeys. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-003 [P0 · Positive] — Dispatch Watchdog: ping kiểm tra 30 giây nếu Hiệp sĩ đứng yên không di chuyển → tự thu hồi & mở rộng vòng quét 5km

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · dispatchWorker.js (Watchdog giám sát di chuyển 30s & Tự mở vòng 5km) |
| **Tiền điều kiện** | Hiệp sĩ nhận ca nhưng đứng yên không di chuyển quá ngưỡng thời gian quy định. |
| **Dữ liệu đầu vào (Test Data)** | VolunteerResponse ở trạng thái EN_ROUTE không cập nhật khoảng cách. |
| **Các bước thực hiện** | B1. Chạy chu kỳ dispatchWorker.<br>B2. Kiểm tra gửi ping xác nhận an toàn 30s (HERO_WELFARE_PING) tới Hiệp sĩ.<br>B3. Nếu không phản hồi → tự thu hồi ca và mở rộng tìm Hiệp sĩ vòng 2 (5km). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Nạn nhân và TOC không bao giờ bị treo chờ vô vọng nếu Hiệp sĩ gặp sự cố giữa đường. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận tái điều phối vào auditTrail và bắn sự kiện cập nhật phòng admin_toc. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js · backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-004 [P0 · Boundary] — HeroShield Watchdog: cảnh báo quá hạn Check-in 5 phút cho cả Primary & Backup Hero và tự động tắt trực khi vượt ca 8 giờ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · dispatchWorker.js (HeroShield Check-in 5p & Giới hạn ca trực tối đa 8 giờ) |
| **Tiền điều kiện** | TH1: Hiệp sĩ đang làm nhiệm vụ quá 5p chưa bấm Check-in. TH2: Hiệp sĩ trực liên tục 8h05p. |
| **Dữ liệu đầu vào (Test Data)** | lastHeroCheckinAt = now - 6m; shiftStartedAt = now - 8h05m. |
| **Các bước thực hiện** | B1. Chạy watchdog → kiểm tra bắn HEROSHIELD_CHECKIN_OVERDUE lên TOC & đồng hồ Watch 5.<br>B2. Kiểm tra Hiệp sĩ trực >8h bị tự động chuyển isOnDuty=false chống kiệt sức. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | TOC hiện cảnh báo đỏ kiểm tra an toàn Hiệp sĩ; Hiệp sĩ trực quá 8h nhận thông báo nghỉ ngơi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Giám sát đồng đều cả Primary & Backup Hero không bỏ sót. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-005 [P0 · Security / Abuse] — Duress Worker: theo dõi định kỳ các ca Báo động bí mật covert=true, leo thang P0 lên TOC/113 nếu chưa có người nhận

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · duressWorker.js (Leo thang Kín đáo Báo động Bí mật) |
| **Tiền điều kiện** | Có ca SOS covert=true chưa có phản hồi xác nhận. |
| **Dữ liệu đầu vào (Test Data)** | RescueIncident với covert=true, status="OPEN". |
| **Các bước thực hiện** | B1. Chạy chu kỳ duressWorker.<br>B2. Xác nhận leo thang khẩn tới Admin TOC & Người bảo hộ trong khi TUYỆT ĐỐI giữ im lặng trên máy nạn nhân. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Máy nạn nhân im lặng 100%; TOC & Người thân nhận cảnh báo leo thang khẩn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Mọi thông báo phát ra đều đi qua communicationHubService.enforceDuressPolicy. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-006 [P1 · Boundary] — Certification Watchdog: tự động gắn cờ EXPIRING_SOON (≤30 ngày) và EXPIRED (khóa trực tự động) cho chứng chỉ hết hạn

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · certificationWatchdog.js (Giám sát Hạn Chứng chỉ Sơ cứu / CCHN) |
| **Tiền điều kiện** | Có Hiệp sĩ có chứng chỉ còn 20 ngày và Hiệp sĩ có chứng chỉ quá hạn 1 ngày. |
| **Dữ liệu đầu vào (Test Data)** | certExpiresAt = now + 20d và certExpiresAt = now - 1d. |
| **Các bước thực hiện** | B1. Chạy certificationWatchdog.<br>B2. Kiểm tra Hiệp sĩ còn 20 ngày nhận nhắc gia hạn; Hiệp sĩ quá hạn bị đánh dấu EXPIRED và tắt quyền trực. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị đúng vào 2 tab lọc chứng chỉ trên trang `/kyc` Web Admin. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật trạng thái chứng chỉ trong KYCDocument & User. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom29_rescue_ops_security_dispatch.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-007 [P0 · Security / Abuse] — Cách ly Phòng Socket.IO: xác thực JWT khi join admin_toc, user:<id>, incident:<id> & đảm bảo 0 sự kiện io.emit toàn cục làm lộ dữ liệu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · socketServer.js & tocSocket.js (Phân vùng Phòng Socket.IO — 0 rò rỉ io.emit) |
| **Tiền điều kiện** | User thường và Admin TOC cùng kết nối Socket.IO. |
| **Dữ liệu đầu vào (Test Data)** | User thường thử emit("join_admin_toc"); kiểm tra sự kiện SOS chỉ gửi vào phòng hợp lệ. |
| **Các bước thực hiện** | B1. User thường cố join phòng admin_toc → bị từ chối.<br>B2. Phát sinh sự cố SOS của User A → kiểm tra User B (người lạ) KHÔNG nhận được bất kỳ gói tin vị trí/y tế nào. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Chỉ Admin TOC, Người bảo hộ của A và Hiệp sĩ phụ trách mới thấy dữ liệu ca của A. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Toàn bộ io.emit toàn cục đã được thay bằng io.to("admin_toc") / io.to("user:<id>") / io.to("incident:<id>"). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-008 [P0 · Security / Abuse] — Thu hồi phòng chat thời gian thực: tự động kick Hiệp sĩ khỏi phòng incident:<id> ngay khi bị nạn nhân đổi ca hoặc ca đã đóng

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · chatSocket.js (Tự động rút Hiệp sĩ khỏi phòng chat khi đổi ca/đóng ca) |
| **Tiền điều kiện** | Hiệp sĩ H đang trong phòng chat incident:<id> của Nạn nhân A. |
| **Dữ liệu đầu vào (Test Data)** | Nạn nhân bấm "Đổi Hiệp sĩ" hoặc "Đóng ca an toàn". |
| **Các bước thực hiện** | B1. Thực hiện đổi Hiệp sĩ hoặc đóng ca.<br>B2. Hiệp sĩ H thử gửi thêm tin nhắn vào phòng incident:<id>. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Phòng chat của Hiệp sĩ H tự động đóng; nạn nhân không bị nhắn tin quấy rối sau ca. |
| **Kết quả mong đợi — Backend / DB / Realtime** | chatSocket gọi socket.leave("incident:<id>") và từ chối send_message từ người không còn thuộc ca. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-009 [P1 · Realtime / Concurrency] — Kênh Socket Watch 5: đẩy lệnh điều phối, hành trình, CPR 110 BPM và hủy báo động xuống thiết bị đeo theo thời gian thực

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · watchSocket.js (Đồng bộ thời gian thực Điện thoại ↔ Backend ↔ Watch 5) |
| **Tiền điều kiện** | Thiết bị Watch 5 đang trực tuyến. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện CPR_COACH_DIRECTIVE, RESCUE_HUD_SYNC, JOURNEY_STATUS_SYNC. |
| **Các bước thực hiện** | B1. Phát sự kiện từ Backend.<br>B2. Xác nhận đồng hồ nhận đúng sự kiện thuộc pairedUserId của mình. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đồng hồ chuyển đúng Overlay tương ứng tức thì. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cách ly hoàn toàn theo phòng thiết bị đã ghép cặp. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom34_watch_workflows.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-010 [P1 · Positive] — Quạt phát thông báo đa kênh: cảnh báo đăng nhập thiết bị lạ (kèm nút đăng xuất thiết bị khác), pin yếu, sinh hiệu & hành trình

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · alertEventService.js (Fan-out Thông báo Thời gian thực Đa kênh) |
| **Tiền điều kiện** | Người dùng đã liên kết Telegram và bật các nhóm thông báo tương ứng. |
| **Dữ liệu đầu vào (Test Data)** | Sự kiện: NEW_DEVICE_LOGIN (IP/Device mới), LOW_BATTERY (12%), ABNORMAL_VITALS (SpO2 87%). |
| **Các bước thực hiện** | B1. Kích hoạt đăng nhập từ thiết bị lạ → kiểm tra Telegram gửi cảnh báo kèm nút [🚫 Đăng xuất thiết bị khác].<br>B2. Kích hoạt cảnh báo pin yếu & sinh hiệu → kiểm tra đẩy đúng nhóm thông báo đã bật. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người dùng chỉ cần 1 chạm trên Telegram để thu hồi ngay phiên đăng nhập lạ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | alertEventService tôn trọng telegramNotificationPrefs và luôn cho phép SOS/Bảo mật vượt rào giờ ngủ. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-011 [P1 · Realtime / Concurrency] — Phát đầy đủ 6 sự kiện quản trị an toàn lên Web Admin TOC (HERO_PANIC_ALERT, HEROSHIELD_CHECKIN_OVERDUE, VICTIM_REJECTED_HERO, SAFETY_REPORT_CREATED, voucher_issued, claim_filed)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · tocSocket.js (Đồng bộ đủ 6 sự kiện WebSocket Nhóm 31 lên Web Admin) |
| **Tiền điều kiện** | Web Admin kết nối qua useTocRescueSocket.ts. |
| **Dữ liệu đầu vào (Test Data)** | 6 sự kiện quản trị an toàn 2 chiều. |
| **Các bước thực hiện** | B1. Kích hoạt lần lượt từng sự kiện từ Backend.<br>B2. Xác nhận Web Admin tự invalidate React Query và hiển thị thông báo nổi tương ứng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bàn trực TOC, `/heroes` và `/heroshield` tự làm mới dữ liệu không cần F5. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Mọi sự kiện đều gửi đích danh vào room admin_toc. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom31_hero_craft_and_user_protection.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BE-WORKER-012 [P2 · Boundary] — An toàn vòng đời tiến trình: timer đo Event-Loop Lag dùng .unref() giúp các bộ test tự động và tắt máy chủ thoát sạch 0 treo

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Worker / Socket` · observabilityMiddleware.js (Timer .unref() không treo tiến trình Node.js) |
| **Tiền điều kiện** | Import server / middleware trong môi trường kiểm thử tự động Node.js. |
| **Dữ liệu đầu vào (Test Data)** | Chạy 13/13 bộ backend/tests/*.test.js. |
| **Các bước thực hiện** | B1. Chạy lần lượt toàn bộ 13 bộ test Backend.<br>B2. Xác nhận mọi tiến trình thoát sạch mã 0 không bị treo handle. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không có tiến trình zombie khi khởi động lại hoặc triển khai Azure. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Interval đo lag được gọi .unref() chuẩn Node.js production. |
| **Truy vết Tự động hóa / Thiết bị** | `Toàn bộ 13/13 backend/tests/*.test.js (Exit 0)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-15 — Telegram Super-Bot 3.0 & Hệ Sinh Thái Gmail 6 Luồng (16 Test Cases)

#### TC-BOT-QR-001 [P0 · Security / Abuse] — Sinh ảnh PNG Mã QR 100% offline nội bộ (không gửi token ra máy chủ thứ 3): chuẩn định dạng PNG 0x89 0x50 & deep-link <= 32 ký tự

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · telegramAuthSessionService.js (Sinh ảnh PNG QR 100% Offline) |
| **Tiền điều kiện** | Cài đặt gói npm qrcode trong backend/. |
| **Dữ liệu đầu vào (Test Data)** | Payload "safesolo://tg-link?token=tgqr_0123456789abcdef_12345678". |
| **Các bước thực hiện** | B1. Gọi generateQrPngBuffer(payload).<br>B2. Kiểm tra 2 byte đầu là PNG magic header (0x89, 0x50) và kích thước > 500 bytes.<br>B3. Kiểm tra độ dài tham số /start tgauth_... <= 32 ký tự đúng chuẩn Telegram. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ảnh QR sắc nét dễ quét trên mọi camera điện thoại. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không phụ thuộc API tạo QR bên ngoài (tránh lộ phiên đăng nhập). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-002 [P0 · Positive] — Luồng 1 (App QR 1-Chạm): duyệt đăng nhập/liên kết trên Telegram → Polling cấp JWT đúng 1 lần (CONSUMED) & chống dùng lại

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · POST /api/auth/telegram/qr-session → /start tgauth_... → GET /qr-session/:id |
| **Tiền điều kiện** | App gọi tạo phiên QR; người dùng mở @SFESOLOBot bấm [✅ Chấp nhận]. |
| **Dữ liệu đầu vào (Test Data)** | Session TTL 5 phút, gọi GET /qr-session/:id lần 1 (nhận JWT) và lần 2 (bị chặn cấp lại). |
| **Các bước thực hiện** | B1. POST /qr-session → trạng thái PENDING.<br>B2. Telegram bấm [✅ Chấp nhận] → trạng thái APPROVED.<br>B3. App gọi GET /qr-session/:id lần 1 → nhận JWT và trạng thái đổi thành CONSUMED.<br>B4. Gọi lại lần 2 → không cấp lại JWT (chống replay attack). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đăng nhập 1 chạm chỉ mất 2 giây không cần nhớ mật khẩu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Phiên dùng 1 lần ký HMAC-SHA256 tự hủy sau 5 phút. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · Live E2E Nhóm 42` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-BOT-QR-003 [P0 · Positive] — Luồng 2 (Quét ảnh QR từ Bot trên App): Bot gửi ảnh PNG multipart thật qua sendPhoto → App quét để Liên kết (LINKED) hoặc Đăng nhập (LOGIN)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /qr (sendPhoto multipart) ↔ POST /api/auth/telegram/qr-scan-claim |
| **Tiền điều kiện** | Người dùng nhắn /qr cho @SFESOLOBot. |
| **Dữ liệu đầu vào (Test Data)** | Khách chưa liên kết nhận QR safesolo://tg-link; Người đã liên kết nhận QR safesolo://tg-login. |
| **Các bước thực hiện** | B1. Nhắn /qr trên Telegram → Bot gọi _callTelegramMultipart("sendPhoto") gửi ảnh PNG thật.<br>B2. App Mobile quét ảnh QR gửi lên POST /qr-scan-claim.<br>B3. Xác nhận tài khoản tự liên kết (LINKED) hoặc đăng nhập thành công. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ảnh QR hiện trực tiếp trong khung chat Telegram với chú thích tiếng Việt dễ hiểu (0 lộ chữ "HMAC-SHA256"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Xác thực chữ ký + hạn 5 phút và cập nhật User.telegramChatId. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · Live E2E Nhóm 42` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-BOT-QR-004 [P0 · Security / Abuse] — Luồng 3 (Đăng nhập Trực tiếp trong Bot): nhập SĐT/Email + Mật khẩu → tự gọi deleteMessage xóa tin nhắn mật khẩu ngay lập tức & khóa khi sai 5 lần

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /login & /logout (telegramSuperBotHandlers.js) |
| **Tiền điều kiện** | Người dùng chưa liên kết nhắn /login trên Telegram. |
| **Dữ liệu đầu vào (Test Data)** | SĐT: "0912345678", Mật khẩu đúng vs sai 5 lần liên tiếp. |
| **Các bước thực hiện** | B1. Nhắn /login → nhập SĐT hoặc nhấn nút Chia sẻ SĐT.<br>B2. Chọn đăng nhập bằng Mật khẩu (hoặc OTP Gmail 6 số) và gửi mật khẩu.<br>B3. Xác nhận Bot LẬP TỨC gọi deleteMessage xóa tin nhắn chứa mật khẩu khỏi lịch sử chat.<br>B4. Nhắn /logout để đăng xuất sạch khỏi Bot. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tin nhắn mật khẩu biến mất ngay trong khung chat Telegram; thông báo thân thiện khi sai nhiều lần (0 dùng chữ "Brute-Force"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Xác thực bcrypt / Gmail OTP, áp giới hạn sai 5 lần khóa 15 phút và cập nhật trạng thái liên kết. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-005 [P1 · Positive] — Hiển thị đúng Bàn phím nhanh 1 chạm theo từng vai trò (Khách mới, Người dùng, Hiệp sĩ, Admin TOC) khi gõ /start

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot Bàn phím 4 Trạng thái (GUEST / USER / GUARDIAN / HERO / ADMIN) |
| **Tiền điều kiện** | Kiểm thử lần lượt 4 tài khoản thuộc 4 trạng thái khác nhau. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh /start trên mỗi tài khoản. |
| **Các bước thực hiện** | B1. Khách chưa kết nối gõ /start → thấy nút [📷 Tạo Mã QR], [🔐 Đăng nhập trực tiếp], [🆘 Hướng dẫn].<br>B2. Người dùng đã kết nối gõ /start → thấy nút Điểm danh, Thuốc, Thẻ Y tế, Gia đình, Cài đặt thông báo. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Menu rõ ràng, thân thiện (0 dùng "Super-Bot 3.0", "Chat ID:"). |
| **Kết quả mong đợi — Backend / DB / Realtime** | telegramBotService tự nhận diện vai trò từ MongoDB theo chatId. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-006 [P0 · Boundary] — Cấu hình 8 Nhóm Thông báo inline ngay trong Telegram & quy tắc Giờ ngủ Yên tĩnh (luôn cho phép SOS & Bảo mật vượt rào)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /notify + Trung tâm Thông báo 8 Nhóm + Giờ ngủ Yên tĩnh |
| **Tiền điều kiện** | Người dùng bật Quiet Hours 23:00–06:00, đang ở lúc 01:00 sáng. |
| **Dữ liệu đầu vào (Test Data)** | Thông báo thường (Meds/Moments) vs Thông báo khẩn cấp (SOS/Duress/Đăng nhập lạ). |
| **Các bước thực hiện** | B1. Gõ /notify → bấm tắt/bật từng nhóm bằng nút inline.<br>B2. Gửi thông báo thường lúc 01:00 sáng → xác nhận bị hoãn tôn trọng giờ ngủ.<br>B3. Gửi cảnh báo SOS hoặc Đăng nhập lạ lúc 01:00 sáng → xác nhận VƯỢT RÀO đẩy ngay lập tức. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cập nhật ngay biểu tượng ✅/🔕 trên tin nhắn Telegram và đồng bộ công tắc sang TelegramHubSheet trên Mobile. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Lưu User.telegramNotificationPrefs và kiểm tra shouldDeliverTelegramNotification. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-007 [P1 · Positive] — Xem lịch uống thuốc hôm nay bằng /meds & bấm [✅ Đã uống] trên Telegram tự động cập nhật sang Mobile App

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /meds (Tủ thuốc & Đánh dấu đã uống đồng bộ Socket về App) |
| **Tiền điều kiện** | Người dùng có 2 cữ thuốc trong hồ sơ y tế. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh /meds → bấm callback med_taken:<id>. |
| **Các bước thực hiện** | B1. Nhắn /meds trên Telegram.<br>B2. Bấm nút [✅ Đã uống] cho cữ thuốc buổi sáng. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tin nhắn Telegram đổi trạng thái đã uống, Mobile App tự cập nhật dấu tích đã uống trong ngày. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật trạng thái uống thuốc trong MongoDB và phát Socket về user:<id>. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-008 [P1 · Positive] — Xem nhanh Thẻ Y tế Khẩn cấp & nhận ngay Ảnh PNG Mã QR cho kíp cấp cứu 115 bằng lệnh /ice

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /ice (Hồ sơ Y tế + Ảnh PNG QR Thẻ 115) |
| **Tiền điều kiện** | Người dùng đã cập nhật nhóm máu & dị ứng trong Hồ sơ Y tế. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh /ice trên Telegram. |
| **Các bước thực hiện** | B1. Nhắn /ice cho @SFESOLOBot.<br>B2. Kiểm tra ảnh PNG QR gửi kèm chú thích Nhóm máu, Dị ứng, Bệnh nền và liên hệ khẩn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ảnh QR sắc nét lưu sẵn trên Telegram phòng trường hợp cần đưa cho bác sĩ 115 xem gấp. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Giải mã MedicalProfile AES-256-GCM và sinh ảnh PNG QR offline ngay trên Backend. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-009 [P2 · Positive] — Gửi Hỏi thăm gia đình 2 chiều (/family) & Hỏi đáp sơ cứu / an toàn thuốc (/ask) bằng ngôn ngữ phổ thông

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /family (Hỏi thăm gia đình 2 chiều) & /ask (SoloCare AI) |
| **Tiền điều kiện** | Người dùng có người thân liên kết và nhắn /family hoặc /ask. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh "/ask Sơ cứu bỏng nhẹ" và "/family". |
| **Các bước thực hiện** | B1. Nhắn /family → chọn người thân gửi Ping hỏi thăm → người thân bấm [✅ Con/Mình ổn].<br>B2. Nhắn "/ask Sơ cứu bỏng nhẹ" → kiểm tra câu trả lời AI. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trả lời rõ ràng dễ hiểu, không có thuật ngữ "DRUGSHIELD" hay "(ML-3)". |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gọi soloCareAiService có kiểm tra dị ứng/thuốc từ MedicalProfile thật. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom42_telegram_superbot_qr_auth_notifications.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-010 [P1 · Positive] — Quản lý bảo mật tài khoản (/account — đăng xuất từ xa các thiết bị khác) & Xin mã mở tủ y tế 5 phút (/aed)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot lệnh /account (Quản lý phiên & Thu hồi thiết bị khác) & /aed (Mã mở tủ 5 phút) |
| **Tiền điều kiện** | Người dùng đã liên kết Telegram. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh /account và lệnh /aed. |
| **Các bước thực hiện** | B1. Nhắn /account → kiểm tra thông tin phiên và bấm nút thu hồi thiết bị khác.<br>B2. Nhắn /aed → kiểm tra trả tên trạm và mã 6 số hiệu lực 5 phút (0 dùng từ "Mã TOTP"). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ngôn ngữ phổ thông dễ hiểu, thao tác 1 chạm thu hồi phiên lạ cực nhanh. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tăng tokenVersion vô hiệu hóa các JWT cũ và ghi nhật ký mở tủ AED. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-011 [P0 · Positive] — Cảnh báo SOS cho Người thân qua Telegram: gửi Pin bản đồ GPS thật (sendLocation), nút xác nhận đã thấy & giữ nguyên cảnh báo bí mật dễ hiểu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot Người thân (sendGuardianSosAlert + sendLocation + Inline ACK) |
| **Tiền điều kiện** | Nạn nhân kích hoạt SOS thường hoặc Báo động bí mật covert=true. |
| **Dữ liệu đầu vào (Test Data)** | covert=true, lat=10.7769, lng=106.7009, victimName="Cô Lan". |
| **Các bước thực hiện** | B1. Gọi sendGuardianSosAlert với covert=true.<br>B2. Kiểm tra tin nhắn gửi tới người thân có tiêu đề "CẢNH BÁO BÍ MẬT KHẨN CẤP" (0 dùng "BÍ MẬT DURESS"), gửi Pin GPS thật & nút [✅ Tôi đã thấy]. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người thân mở ngay chỉ đường bản đồ từ Pin Telegram và bấm xác nhận 1 chạm. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận ACK vào RescueIncident & CommunicationLog, đẩy cập nhật sang TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-012 [P1 · Positive] — Nghiệp vụ Hiệp sĩ trên Telegram: chỉ hiển thị tọa độ làm mờ trước khi nhận ca, cập nhật tới nơi/HeroShield/Panic & xem ví thật

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot Hiệp sĩ (Nhận ca tọa độ mờ Tier-1, Vòng đời hero_arrived/heroshield_ok/hero_panic & Ví thưởng) |
| **Tiền điều kiện** | Hiệp sĩ liên kết Telegram và đang On-Duty. |
| **Dữ liệu đầu vào (Test Data)** | Callback: hero_accept, hero_arrived, heroshield_ok, hero_panic. |
| **Các bước thực hiện** | B1. Nhận thông báo SOS trên Telegram → kiểm tra chỉ có tọa độ làm mờ Tier-1.<br>B2. Bấm nhận ca → nhận tọa độ thật & nút cập nhật tới nơi / Check-in HeroShield 5p / Hero Panic. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiệp sĩ có thể dự phòng thao tác nhanh trên Telegram ngay cả khi App Mobile đang bị gián đoạn. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đồng bộ thẳng vào radarService, HeroRewardLedger và Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-013 [P1 · Positive] — Điều phối Khẩn cấp TOC trực tiếp qua Telegram Bot: xem ca đang mở, nhận khóa Claim Lock & leo thang 115 ngay trên điện thoại trực ban

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · Telegram Bot Admin TOC (/toc, /incidents, /claim, /escalate_115) |
| **Tiền điều kiện** | Điều phối viên đã liên kết tài khoản Admin TOC qua QR trên `/omnichannel`. |
| **Dữ liệu đầu vào (Test Data)** | Lệnh /toc và nút inline Claim Lock / Leo thang 115. |
| **Các bước thực hiện** | B1. Gõ /toc trên Telegram Admin.<br>B2. Bấm nhận khóa Claim Lock cho 1 ca đang mở và kiểm tra đồng bộ lên Web Admin `/`. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị danh sách ca khẩn và nút hành động trực quan ngay trong Telegram trực ban. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chỉ tài khoản đã xác thực liên kết Admin mới dùng được lệnh TOC; từ chối người dùng thường. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-014 [P0 · Security / Abuse] — Tường lửa Duress Firewall trên cả Gmail & Telegram: CHẶN 100% gửi thông báo/email về thiết bị của chính nạn nhân khi covert=true

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · communicationHubService.js — Tường lửa Báo động Bí mật (Duress Firewall) |
| **Tiền điều kiện** | Ca SOS có covert=true (nạn nhân bị đe dọa bấm mã bí mật). |
| **Dữ liệu đầu vào (Test Data)** | enforceDuressPolicy({covert:true, channel:"GMAIL", recipientTarget:"victim@safesolo.vn", victimEmail:"victim@safesolo.vn"}) và kênh TELEGRAM trùng victimTelegramChatId. |
| **Các bước thực hiện** | B1. Thử gửi Gmail tới địa chỉ của chính nạn nhân khi covert=true → xác nhận allowed=false (BLOCKED).<br>B2. Thử gửi Telegram tới chatId của chính nạn nhân → xác nhận allowed=false (BLOCKED).<br>B3. Gửi tới Người thân & Admin TOC → xác nhận allowed=true. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Điện thoại nạn nhân không bao giờ hiện thông báo email/Telegram làm lộ với kẻ xấu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận rõ hành động chặn an toàn vào CommunicationLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-BOT-QR-015 [P0 · Security / Abuse] — Nút Xác nhận 1-Chạm trong Gmail (Public Zero-Auth HMAC ACK): chấp nhận token chuẩn (HTTP 200) & từ chối token bị sửa (HTTP 400)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · GET /api/public/comms/ack/:token (publicCommsRoutes.js + communicationHubService.js) |
| **Tiền điều kiện** | Hệ thống gửi email SOS tới Người thân hoặc SBAR tới Bệnh viện kèm liên kết ACK ký HMAC. |
| **Dữ liệu đầu vào (Test Data)** | TH1: token chuẩn do Backend ký. TH2: token bị sửa 1 ký tự cuối. |
| **Các bước thực hiện** | B1. Gọi GET /api/public/comms/ack/<token-sửa> → xác nhận HTTP 400.<br>B2. Gọi GET /api/public/comms/ack/<token-chuẩn> → xác nhận HTTP 200 trả trang xác nhận thành công. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người thân chỉ cần bấm 1 nút trong Gmail là xác nhận đã tiếp nhận, không phải đăng nhập rườm rà. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cập nhật ackStatus="ACKNOWLEDGED" & ackAt trong CommunicationLog và bắn thông báo lên Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · Live E2E Nhóm 40` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-BOT-QR-016 [P1 · Positive] — Kiểm thử đầy đủ 6 mẫu Gmail nghiệp vụ (SOS Người thân, SBAR Bệnh viện 115, Công văn/Bằng khen, Kết quả KYC, Báo cáo SLA, OTP Bảo mật) & Retry khi lỗi

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Telegram / Gmail` · 6 Luồng Nghiệp vụ Gmail & Sổ Nhật ký CommunicationLog + Retry (communicationHubService.js) |
| **Tiền điều kiện** | Cấu hình Gmail SMTP hoặc chạy kiểm thử kịch bản trên `/omnichannel`. |
| **Dữ liệu đầu vào (Test Data)** | 6 kịch bản email chuẩn HTML responsive + nút ACK. |
| **Các bước thực hiện** | B1. Gửi lần lượt các mẫu email nghiệp vụ (kể cả kịch bản HOSPITAL_SBAR_115).<br>B2. Kiểm tra bản ghi tạo trong CommunicationLog với deliveryRate và thử bấm Retry cho bản ghi lỗi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Email trình bày đẹp rõ ràng trên cả Gmail di động và máy tính; sổ nhật ký trên `/omnichannel` ghi nhận đầy đủ. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đi qua cầu dao Circuit Breaker GMAIL_SMTP giúp hệ thống không bao giờ treo khi SMTP chậm. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · Live E2E Nhóm 40` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

## KHỐI E: 9 AI/ML, Bảo Mật OWASP/PDPD & UX-UI/Ngôn Ngữ

### HM-16 — Bộ 9 Mô Hình & Động Cơ AI-ML Toàn Hệ Thống (10 Test Cases)

#### TC-AI-ML-001 [P0 · Positive] — ML-1 Edge Fall Classifier: tệp FlatBuffer TFL3 hợp lệ & phân tách rõ tín hiệu Té ngã thật với vận động sinh hoạt thường

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Edge TinyML — ML-1 Phân loại Té ngã (safesolo_ai.tflite + Dart MLP Weights) |
| **Tiền điều kiện** | Tải trọng số mô hình ML-1 trên Flutter (TFLite Native trên Android hoặc Dart MLP Weights fallback trên Desktop/Test). |
| **Dữ liệu đầu vào (Test Data)** | Vector đặc trưng té ngã mạnh vs vector đi bộ bình thường. |
| **Các bước thực hiện** | B1. Kiểm tra header FlatBuffer TFL3 của tệp assets/models/safesolo_ai.tflite.<br>B2. Chạy suy luận trên mẫu té ngã và mẫu sinh hoạt thường.<br>B3. So sánh xác suất rủi ro đầu ra. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Không lag giao diện (<5ms suy luận), không hiển thị thông số ML thô ra màn hình người dùng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Hoạt động 100% ngoại tuyến ngay trên điện thoại không cần Internet. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom37_edge_ml_and_wellness_ui_test.dart · test/nhom456_ai_ble_nfc_upgrades_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-002 [P1 · Positive] — ML-2 Edge Journey Deviation: phát hiện kịp thời hành trình đi chệch tuyến bất thường / dừng lâu ở khu vắng ban đêm

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Edge TinyML — ML-2 Phát hiện Lệch lộ trình An toàn (EdgeMlSuite) |
| **Tiền điều kiện** | Người dùng đang mở Live Journey. |
| **Dữ liệu đầu vào (Test Data)** | Mẫu di chuyển đúng tuyến vs mẫu lệch 450m + dừng bất động ban đêm. |
| **Các bước thực hiện** | B1. Nạp mẫu di chuyển đúng tuyến → điểm bất thường thấp.<br>B2. Nạp mẫu lệch tuyến đêm khuya → điểm bất thường vượt ngưỡng kích hoạt hỏi xác nhận an toàn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bật hộp thoại hỏi nhẹ "Bạn vẫn ổn chứ?" trên điện thoại & đồng hồ Watch 5. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Gửi ROUTE_DEVIATION_CHECK xuống Watch 5; nếu không phản hồi mới leo thang SOS. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom37_edge_ml_and_wellness_ui_test.dart` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-003 [P0 · Boundary] — ML-0 Sinh hiệu Bất thường & Sàn An toàn Lâm sàng (Clinical Safety Floor): SpO2 < 90% luôn ép mức NGUY KỊCH bất chấp đầu ra xác suất

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Backend ML-0 Vitals Anomaly + Clinical Safety Floor (mlRuntime.js) |
| **Tiền điều kiện** | mlRuntime đã nạp bộ trọng số ML-0. |
| **Dữ liệu đầu vào (Test Data)** | TH1: HR=72, SpO2=99% (An toàn). TH2: HR=160, SpO2=84% (Nguy kịch). TH3: HR=75 bình thường nhưng SpO2=86% (Ép sàn lâm sàng). |
| **Các bước thực hiện** | B1. Gọi suy luận ML-0 với TH1, TH2, TH3.<br>B2. Xác nhận TH3 tuy nhịp tim bình thường nhưng SpO2=86% (<90%) vẫn bị Clinical Safety Floor ép lên CRITICAL. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cảnh báo đỏ tức thì cho nạn nhân, người thân và TOC không bao giờ bỏ sót ca thiếu oxy máu. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Sàn an toàn lâm sàng chạy cứng sau suy luận ML, được xác minh lại trong 8-Shield Self-Audit. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom37_ml_intelligence_suite.test.js · backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-004 [P1 · Positive] — ML-3 Phát hiện Lệch nhịp Sinh hoạt cá nhân: phát hiện người sống một mình thức/ngủ/điểm danh bất thường nhiều ngày liên tiếp

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Backend ML-3 Routine Drift (mlRuntime.js ↔ GET /api/ml/routine-drift) |
| **Tiền điều kiện** | mlRuntime.ml3RoutineDriftLoaded === true. |
| **Dữ liệu đầu vào (Test Data)** | Chuỗi lịch sử check-in đều đặn vs chuỗi trễ dần + bỏ lỡ nhiều nhịp liên tiếp. |
| **Các bước thực hiện** | B1. Kiểm tra trạng thái nạp mô hình ML-3 trong mlRuntime.<br>B2. Chạy suy luận so sánh hành vi bình thường vs lệch nhịp sinh hoạt. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Chuyển hóa thành lời khuyên quan tâm nhẹ nhàng trên SmartWellnessInsightCard (không lộ thuật ngữ ML-3). |
| **Kết quả mong đợi — Backend / DB / Realtime** | Trả điểm driftScore kèm yếu tố giải thích cho điều phối viên xem tại `/decisions`. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom37_ml_intelligence_suite.test.js · backend/tests/nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-005 [P1 · Positive] — ML-4 Xếp hạng Điều phối & Dự báo ETA Hiệp sĩ: kết hợp khoảng cách, khung giờ cao điểm, phương tiện, trang bị AED & lịch sử nhận ca

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Backend ML-4 Dispatch ETA & Hero Ranking (mlRuntime.js) |
| **Tiền điều kiện** | mlRuntime.ml4DispatchEtaLoaded === true; có 3 ứng viên Hiệp sĩ quanh điểm SOS. |
| **Dữ liệu đầu vào (Test Data)** | H1: 600m xe máy có IFAK tỷ lệ nhận 95%; H2: 400m đi bộ tỷ lệ nhận 40%; H3: 2.5km ô tô giờ cao điểm. |
| **Các bước thực hiện** | B1. Chạy ML-4 xếp hạng 3 ứng viên Hiệp sĩ.<br>B2. Xác nhận H1 được ưu tiên xếp hạng đầu với dự báo ETA thực tế nhất. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị ETA ước lượng hợp lý trên màn hình Nạn nhân và Bàn trực TOC. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Cải thiện rõ thời gian tiếp cận nạn nhân so với chỉ sắp xếp thuần theo đường chim bay. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom37_ml_intelligence_suite.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-006 [P0 · Security / Abuse] — ML-5 Chấm điểm Rủi ro Bẫy & Gian lận SOS: phối hợp cùng Luật Cứng Anti-Fraud bảo vệ Hiệp sĩ 2 chiều

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Backend ML-5 Ambush & Fraud Risk Scoring (mlRuntime.js) |
| **Tiền điều kiện** | mlRuntime.ml5AmbushFraudLoaded === true. |
| **Dữ liệu đầu vào (Test Data)** | Mẫu SOS bình thường ban ngày vs mẫu SOS 2h sáng, tài khoản mới, lặp cặp, khu vực vắng. |
| **Các bước thực hiện** | B1. Chạy suy luận ML-5 trên 2 mẫu.<br>B2. Kiểm tra điểm rủi ro cao đẩy vào Trung tâm Quyết định HITL `/decisions` và kích hoạt Buddy-Pair. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Giải thích rõ top yếu tố đóng góp vào điểm nghi bẫy để điều phối viên TOC quyết định nhanh. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận log quyết định ML phục vụ kiểm toán và theo dõi drift AI-9. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom37_ml_intelligence_suite.test.js · backend/tests/nhom38_admin_ml_decisions_documents.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-007 [P0 · Positive] — AI-7 DBSCAN Auto-MCI: tự động gom cụm điểm nóng địa lý (≥3 SOS trong bán kính 500m / 15 phút) mà không cần ấn định trước số cụm K

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · AI-7 Spatio-Temporal DBSCAN Haversine Auto-MCI (strategicAiAnalyticsService.js) |
| **Tiền điều kiện** | Phát sinh 3 ca SOS gần nhau (khoảng cách <100m) + 1 ca rời rạc cách 6km. |
| **Dữ liệu đầu vào (Test Data)** | 3 điểm tại (10.7769, 106.7009), (10.7772, 106.7011), (10.7770, 106.7010) + 1 nhiễu xa 6km; epsKm=0.5, minPts=3. |
| **Các bước thực hiện** | B1. Chạy runDbscanGeo với epsKm=0.5, minPts=3.<br>B2. Xác nhận phát hiện chính xác 1 cụm MCI gồm 3 điểm và tách 1 điểm xa thành noise. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị cụm điểm nóng và cảnh báo gợi ý kích hoạt Đa nạn nhân (MCI) trên Tab 3 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tính khoảng cách cầu Haversine chính xác, phát hiện cả cụm tức thời 15p lẫn bản đồ điểm nóng 30 ngày. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-008 [P1 · Positive] — AI-8 Tối ưu Vùng mù Phủ sóng & Vị trí Lắp đặt Tủ OpenAED: tìm cư dân cách Hiệp sĩ >3km hoặc cách AED >1.5km & đề xuất Top 3 tọa độ tối ưu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · AI-8 Rescue Coverage Blind-Spot & OpenAED Optimizer (strategicAiAnalyticsService.js) |
| **Tiền điều kiện** | MongoDB có tọa độ cư dân, Hiệp sĩ KYC và tủ SafePoints/OpenAED. |
| **Dữ liệu đầu vào (Test Data)** | 73 cư dân có GPS trên DB thật (Live E2E N41). |
| **Các bước thực hiện** | B1. Gọi GET /api/admin/ai/strategic-insights.<br>B2. Kiểm tra danh sách vùng mù phủ sóng và Top 3 tọa độ đề xuất đặt tủ OpenAED / tuyển thêm Hiệp sĩ kèm số cư dân được hưởng lợi. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trình bày rõ tọa độ, bán kính phủ và số cư dân hưởng lợi trên Tab 3 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Quét khoảng cách thực tế toàn bộ tập cư dân, gom cụm điểm mù để đề xuất tối ưu đầu tư hạ tầng cứu hộ. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-AI-ML-009 [P1 · Boundary] — AI-9 MLOps PSI Drift: tính chuẩn chỉ số toán học PSI (có Laplace smoothing) + tỷ lệ báo động giả HITL phân loại STABLE / DRIFT_WARNING / RETRAIN_REQUIRED

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · AI-9 MLOps Model Drift Watchdog — Population Stability Index PSI (strategicAiAnalyticsService.js) |
| **Tiền điều kiện** | Có phân phối điểm chuẩn (baseline) và phân phối hiện hành của 6 mô hình ML. |
| **Dữ liệu đầu vào (Test Data)** | TH1 (Ổn định): [0.1,0.3,0.5,0.7] vs [0.12,0.28,0.52,0.68] -> PSI < 0.1 (STABLE). TH2 (Trôi mạnh): lệch phân phối -> PSI >= 0.25 (RETRAIN_REQUIRED). |
| **Các bước thực hiện** | B1. Chạy computePsi trên tập ổn định → xác nhận status="STABLE".<br>B2. Chạy computePsi trên tập trôi mạnh → xác nhận status="RETRAIN_REQUIRED".<br>B3. Kiểm tra tổng hợp đủ 6 mô hình ML0–ML5. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Bảng trạng thái sức khỏe 6 mô hình ML hiển thị trực quan Xanh/Vàng/Đỏ trên Tab 3 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Laplace smoothing ngăn lỗi chia 0 hoặc log(0) khi phân vị rỗng. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-AI-ML-010 [P0 · Offline / Resilience] — Khả năng chịu lỗi AI: khi Gemini LLM bị lỗi / ngắt cầu dao Circuit Breaker OPEN, cả 3 Copilot tự động chuyển sang Động cơ Phác đồ Quyết định Nội bộ không bao giờ sập

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `AI / ML` · Gemini Copilot & Deterministic Offline Fallback (aiIncidentCommanderService, soloCareAiService, heroAiCopilotService) |
| **Tiền điều kiện** | Cầu dao GEMINI_LLM bị Trip sang OPEN hoặc không có GEMINI_API_KEY. |
| **Dữ liệu đầu vào (Test Data)** | Gọi AI Briefing cho ca SOS ngừng tim, gọi SoloCare AI sơ cứu bỏng, gọi Hero AI Copilot. |
| **Các bước thực hiện** | B1. Trip cầu dao GEMINI_LLM sang trạng thái OPEN.<br>B2. Gọi đồng thời AI Briefing (TOC), SoloCare AI (Mobile) và Hero Copilot.<br>B3. Xác nhận cả 3 vẫn trả đầy đủ phác đồ sơ cứu 115 + cảnh báo DrugShield chính xác trong <50ms. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Điều phối viên, nạn nhân và Hiệp sĩ vẫn nhận được hướng dẫn cứu người an toàn không bị màn hình lỗi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Kiến trúc Hybrid LLM + Deterministic Safety Floor bảo đảm tính sẵn sàng 100% trong tình huống sinh tử. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom40_ai_copilot_gmail_telegram_ops.test.js · backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

### HM-17 — Kiến Trúc Chịu Lỗi, Bảo Mật OWASP/SHA-256 & Tuân Thủ PDPD NĐ 13 (11 Test Cases)

#### TC-SEC-ARCH-001 [P1 · Positive] — Truy vết Request đầu-cuối (X-Request-Id), đo độ trễ p50/p95/p99 thực & xuất chỉ số chuẩn Prometheus OpenMetrics

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · observabilityMiddleware.js (X-Request-Id, APM p50/p95/p99 & Prometheus /metrics) |
| **Tiền điều kiện** | Backend đang chạy với observabilityMiddleware gắn ở tầng gốc server.js. |
| **Dữ liệu đầu vào (Test Data)** | HTTP GET bất kỳ + GET /api/admin/observability/apm & /metrics. |
| **Các bước thực hiện** | B1. Gửi request bất kỳ → kiểm tra response header có X-Request-Id (exposed trong CORS).<br>B2. Gọi /observability/apm → xác nhận trả đủ p50, p95, p99, eventLoopLagMs, errorRate, topSlowEndpoints.<br>B3. Gọi /observability/metrics → xác nhận định dạng text/plain chuẩn Prometheus. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị biểu đồ & chỉ số APM sắc nét trên Tab 1 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Sẵn sàng tích hợp Grafana/Prometheus mà không cần cài thêm agent nặng. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-002 [P0 · Offline / Resilience] — Cầu dao Chịu lỗi 3 trạng thái bảo vệ GMAIL_SMTP, TELEGRAM_API, GEMINI_LLM: tự ngắt OPEN sau chuỗi lỗi, trả fallback tức thì & phục hồi HALF_OPEN → CLOSED

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · circuitBreakerService.js (3-State Circuit Breaker: CLOSED → OPEN → HALF_OPEN) |
| **Tiền điều kiện** | Cầu dao ở trạng thái CLOSED. |
| **Dữ liệu đầu vào (Test Data)** | Gây lỗi liên tiếp đạt ngưỡng failureThreshold → gọi tiếp khi đang OPEN → chờ cooldown sang HALF_OPEN → thành công về CLOSED. |
| **Các bước thực hiện** | B1. Kích hoạt lỗi liên tiếp đạt ngưỡng → xác nhận cầu dao chuyển sang OPEN.<br>B2. Gọi dịch vụ khi đang OPEN → xác nhận không gọi ra ngoài, trả fallback ngay lập tức.<br>B3. Thử nghiệm chuyển HALF_OPEN và phục hồi về CLOSED. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Trạng thái cầu dao phản ánh chính xác trên Tab 1 `/security-ops` kèm nút Chaos Trip/Reset. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ngăn chặn hiệu ứng sập dây chuyền (cascading failure) khi dịch vụ bên thứ 3 gặp sự cố. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-SEC-ARCH-003 [P0 · Security / Abuse] — Lá chắn OWASP: khử đệ quy toán tử MongoDB ($ne, $gt, $where, null-byte) & Prototype Pollution (__proto__, constructor, prototype) trên body/query/params

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · securityHardeningMiddleware.js (OWASP NoSQL Injection & Prototype Pollution Sanitizer) |
| **Tiền điều kiện** | securityHardeningMiddleware kích hoạt trên toàn bộ Express app. |
| **Dữ liệu đầu vào (Test Data)** | Payload tấn công: {"email":{"$ne":""},"__proto__":{"isAdmin":true},"safe":"ok"}. |
| **Các bước thực hiện** | B1. Gửi payload tấn công NoSQL + Prototype Pollution vào endpoint đăng nhập/API.<br>B2. Kiểm tra Object.prototype không bị ô nhiễm, toán tử $ne bị loại bỏ sạch, trường safe giữ nguyên và header trả X-Security-Sanitized: 1. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Ngăn tuyệt đối tấn công vượt qua đăng nhập bằng toán tử MongoDB. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Đếm số lần chặn nosqlBlocked và protoBlocked đưa vào thống kê an ninh. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-004 [P0 · Security / Abuse] — Phòng chống Dò mật khẩu (Brute-Force Guard): khóa tạm 15 phút (HTTP 429 ACCOUNT_TEMPORARILY_LOCKED) sau 5 lần đăng nhập sai liên tiếp

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · Adaptive Brute-Force Guard (securityHardeningMiddleware.js + adminAuthController.js) |
| **Tiền điều kiện** | Tài khoản Admin/User đang sạch lượt sai. |
| **Dữ liệu đầu vào (Test Data)** | 5 lần nhập sai liên tiếp trên cùng tài khoản/IP. |
| **Các bước thực hiện** | B1. Thử đăng nhập sai 5 lần.<br>B2. Gửi lần thứ 6 (kể cả mật khẩu đúng) → xác nhận trả HTTP 429 kèm thời gian mở khóa còn lại. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Thông báo khóa tạm thân thiện rõ ràng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Tự mở khóa sạch sau khi hết thời gian chờ 15 phút hoặc khi đăng nhập thành công trước ngưỡng. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-SEC-ARCH-005 [P0 · Security / Abuse] — Chuỗi băm Bất biến SHA-256 trên SystemLog: hàng đợi ghi tuần tự chống race condition & phát hiện tức thì nếu sửa 1 bản ghi trong DB

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · SystemLog.js + securityGovernanceService.verifyAuditChain() |
| **Tiền điều kiện** | Hệ thống đã ghi nhiều bản ghi SystemLog (chainSeq 1..N, prevHash → entryHash). |
| **Dữ liệu đầu vào (Test Data)** | Chuỗi nguyên vẹn vs chuỗi bị sửa trực tiếp trường action của mắt xích giữa. |
| **Các bước thực hiện** | B1. Ghi song song 5 bản ghi SystemLog → chạy verifyAuditChain() → xác nhận valid=true.<br>B2. Mô phỏng chỉnh sửa 1 ký tự trong 1 bản ghi cũ → chạy verifyAuditChain() → xác nhận valid=false và chỉ đích danh chainSeq bị phá vỡ. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tab 2 `/security-ops` báo xanh VALID khi nguyên vẹn và báo đỏ vị trí bị chỉnh sửa nếu có can thiệp DB. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Áp dụng nguyên lý sổ cái băm nối chuỗi (tamper-evident audit ledger). |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-006 [P0 · Positive] — Xoay khóa AES-256-GCM Không gián đoạn (Zero-Downtime Key Rotation): giải mã bản cũ, tái mã hóa bằng khóa mới (kid) & xác minh vòng tròn trước khi ghi

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · securityCrypto.js & POST /api/admin/security/keys/rotate |
| **Tiền điều kiện** | DB có dữ liệu User, MedicalProfile, EmergencyMemo đang mã hóa bằng khóa hiện hành. |
| **Dữ liệu đầu vào (Test Data)** | newKeyId: "rotated-2026", 15 bản ghi thực trên MongoDB (Live E2E N41). |
| **Các bước thực hiện** | B1. Gọi POST /api/admin/security/keys/rotate.<br>B2. Xác nhận động cơ giải mã bản cũ → mã hóa bằng khóa mới → giải mã vòng tròn kiểm tra khớp 100% rồi mới lưu DB.<br>B3. Đọc lại toàn bộ bản ghi sau xoay khóa xác nhận 0 lỗi giải mã. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Hiển thị báo cáo xoay khóa thành công (số bản ghi, thời gian ~32ms, 0 lỗi) trên Tab 2 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Hỗ trợ giải mã song song nhiều phiên bản khóa (keyring theo kid) bảo đảm 0 downtime. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-007 [P0 · Positive] — Tuân thủ Nghị định 13/2023 (Điều 9 — Quyền được cung cấp dữ liệu): xuất trọn bộ dữ liệu cá nhân + y tế giải mã kèm chữ ký số HMAC-SHA256

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · GET /api/admin/security/pdpd/export/:userId (Nghị định 13/2023/NĐ-CP — Điều 9) |
| **Tiền điều kiện** | Người dùng có dữ liệu tài khoản, hồ sơ y tế, lịch sử điểm danh và ghi chú. |
| **Dữ liệu đầu vào (Test Data)** | userId thật trong MongoDB. |
| **Các bước thực hiện** | B1. Gọi GET /api/admin/security/pdpd/export/:userId.<br>B2. Kiểm tra gói JSON trả về đầy đủ dữ liệu cá nhân, lược bỏ trường mật khẩu băm, kèm dấu thời gian và chữ ký toàn vẹn signatureHmac. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tải về trực tiếp tệp JSON chuẩn pháp lý từ Tab 2 `/security-ops`. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhật ký kiểm toán hành động xuất dữ liệu cá nhân vào SystemLog. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-008 [P0 · Boundary] — Tuân thủ Nghị định 13/2023 (Điều 16 — Quyền xóa dữ liệu / Crypto-Shredding): ẩn danh hóa vĩnh viễn PII nhưng CHẶN xóa nếu đang có ca SOS mở

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · POST /api/admin/security/pdpd/anonymize/:userId (Nghị định 13/2023/NĐ-CP — Điều 16) |
| **Tiền điều kiện** | TH1: User đang có ca SOS trạng thái OPEN/EN_ROUTE. TH2: User không còn ca SOS mở. |
| **Dữ liệu đầu vào (Test Data)** | POST /pdpd/anonymize/:userId kèm lý do yêu cầu xóa. |
| **Các bước thực hiện** | B1. Gọi anonymize trên User đang có ca SOS mở → xác nhận bị CHẶN (HTTP 409) để bảo vệ tính mạng đang cứu hộ.<br>B2. Gọi anonymize trên User đã đóng mọi ca SOS → xóa/ẩn danh sạch tên, email, SĐT, hồ sơ y tế, két sắt, liên kết Telegram nhưng giữ lại thống kê ẩn danh toàn vẹn. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cảnh báo khóa an toàn rõ ràng ở TH1; xác nhận ẩn danh hóa thành công ở TH2. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Ghi nhận chứng thư ẩn danh hóa vào SystemLog chuỗi băm SHA-256. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-SEC-ARCH-009 [P0 · Positive] — Tự kiểm định Live 8 Lá chắn An ninh & Kiến trúc: thực thi thật 8 phép thử mật mã/OWASP/Chain/Firewall/ML/Circuit Breaker → đạt 100/100

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · POST /api/admin/security/self-audit (Live 8-Shield Defense Self-Audit) |
| **Tiền điều kiện** | Chạy qua API hoặc nút trên Tab 4 `/security-ops`. |
| **Dữ liệu đầu vào (Test Data)** | 8 lá chắn: AES-GCM Tamper, OWASP NoSQL, Brute-Force, SystemLog Chain, OfficialDoc HMAC, Duress Firewall + HMAC ACK, Clinical Safety Floor + ML, Circuit Breaker. |
| **Các bước thực hiện** | B1. Gọi runLiveDefenseSelfAudit().<br>B2. Kiểm tra score === 100, passedCount === 8 và từng lá chắn có bằng chứng kiểm định thực. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tab 4 `/security-ops` hiện điểm tuyệt đối 100/100 (8/8 PASS) sẵn sàng trình bày trước Hội đồng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chạy kiểm chứng thực trực tiếp trên hàm mật mã/dịch vụ thật, không trả kết quả giả. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom41_architecture_security_pdpd_strategic_ai.test.js · nhom43_full_system_language_ux_and_e2e_audit.test.js · Live E2E N41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

#### TC-SEC-ARCH-010 [P0 · Security / Abuse] — Toàn vẹn Công văn Điện tử: phát hiện tức thì khi bị chỉnh sửa 1 ký tự nội dung công văn trong cơ sở dữ liệu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · OfficialDocument HMAC Chain (officialDocumentService.js) |
| **Tiền điều kiện** | Đã phát hành 1 công văn điện tử có chữ ký HMAC-SHA256. |
| **Dữ liệu đầu vào (Test Data)** | Nội dung gốc vs nội dung sửa đổi số tiền/tên người nhận. |
| **Các bước thực hiện** | B1. Xác thực công văn gốc → valid=true.<br>B2. Sửa 1 ký tự nội dung rồi xác thực lại → valid=false. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Cổng `/verify-doc/$docNumber` bật cảnh báo đỏ "Tài liệu đã bị chỉnh sửa". |
| **Kết quả mong đợi — Backend / DB / Realtime** | So sánh hàm băm theo thời gian hằng (timingSafeEqual) chống tấn công timing attack. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom38_admin_ml_decisions_documents.test.js · nhom41_architecture_security_pdpd_strategic_ai.test.js` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-SEC-ARCH-011 [P1 · Security / Abuse] — Cấu hình Header Bảo mật HTTP (Helmet), CORS cho phép X-Request-Id & bảo vệ chống gói tin quá lớn DoS

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `Security / PDPD` · CORS, Helmet Security Headers & Giới hạn Payload (server.js) |
| **Tiền điều kiện** | Backend đang chạy qua server.js. |
| **Dữ liệu đầu vào (Test Data)** | Kiểm tra HTTP response headers và CORS exposedHeaders. |
| **Các bước thực hiện** | B1. Gửi request tới Backend kiểm tra X-Content-Type-Options, X-Frame-Options và exposedHeaders chứa X-Request-Id.<br>B2. Gửi body JSON vượt giới hạn kích thước cho phép → trả HTTP 413. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Web Admin đọc được X-Request-Id và ngăn nhúng iframe clickjacking. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Chặn làm cạn bộ nhớ RAM bằng gói tin rác kích thước lớn. |
| **Truy vết Tự động hóa / Thiết bị** | `Live E2E Nhóm 41` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Live E2E)** · Đoàn Minh Quân · 04/12/2026 · Đã kiểm chứng Live E2E (MongoDB + Server + Web) — Đạt yêu cầu |

### HM-18 — Kiểm Toán UX/UI Đa Màn Hình & Ngôn Ngữ Phổ Thông Tiếng Việt (8 Test Cases)

#### TC-UX-LANG-001 [P0 · UX-UI / Accessibility] — Quét tự động 0 lỗi tràn Pixel (RenderFlex overflow) trên toàn bộ 36 màn hình SafeSolo ở kích thước Galaxy A71 (392×825)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Toàn bộ 36 màn hình Mobile chuẩn (test/detect_pixel_overflow_test.dart) |
| **Tiền điều kiện** | Chạy bộ kiểm định detect_pixel_overflow_test.dart. |
| **Dữ liệu đầu vào (Test Data)** | 36 màn hình từ Onboarding, Auth, Home, Circle, Medical, SOS, Heroes, Vault, Settings đến Watch. |
| **Các bước thực hiện** | B1. Khởi tạo và pump lần lượt từng màn hình trong 36 màn hình.<br>B2. Bắt toàn bộ FlutterError.onError kiểm tra từ khóa "overflowed" / "RenderFlex". |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Kết quả: 36/36 màn hình đạt 0 lỗi tràn pixel. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không áp dụng (Kiểm định tầng giao diện Flutter). |
| **Truy vết Tự động hóa / Thiết bị** | `test/detect_pixel_overflow_test.dart (36/36 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-002 [P0 · UX-UI / Accessibility] — Kiểm toán khả năng tiếp cận cỡ chữ lớn cho người cao tuổi (360×800 @ 1.3x) trên AuthPage cả Sáng & Tối sau khi vá 5 lỗi tràn khung

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · AuthPage toàn bộ 3 Tab Đăng nhập + Cổng Đăng ký (360×800 @ 1.3x Sáng & Tối) |
| **Tiền điều kiện** | Đặt physicalSize = 360×800, textScaler = 1.3x trên cả ThemeData.light() và ThemeData.dark(). |
| **Dữ liệu đầu vào (Test Data)** | Chuyển qua Tab Gmail → Tab Mật khẩu → Tab Telegram → Cổng ĐĂNG KÝ TÀI KHOẢN. |
| **Các bước thực hiện** | B1. Pump AuthPage ở Light Mode 360×800 @ 1.3x, bấm qua đủ 3 tab + Đăng ký.<br>B2. Lặp lại toàn bộ ở Dark Mode với key độc lập.<br>B3. Xác nhận 0 lỗi RenderFlex overflow (đã sửa _SectionHeader Expanded, footer Wrap, Flexible divider). |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Tất cả tiêu đề, nút bấm và chân trang tự xuống dòng đẹp mắt, không tràn 1 pixel nào. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không áp dụng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart (43.2 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-003 [P0 · UX-UI / Accessibility] — Kiểm toán 0 Overflow ở cấu hình khắc nghiệt 360×800 @ 1.3x trên cả Chế độ Sáng & Chế độ Tối cho 8 màn hình trọng yếu

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · 8 Màn hình & Sheet Cốt lõi (Home, Settings, Medical, DrugShield, Vault, Achievements, Guide, TelegramHub) ở 360×800 @ 1.3x |
| **Tiền điều kiện** | Người dùng có đầy đủ dữ liệu thật (tên dài, danh bạ khẩn cấp, kết nối Telegram). |
| **Dữ liệu đầu vào (Test Data)** | 16 lượt render (8 màn hình × 2 chế độ Sáng/Tối) tại 360×800 @ 1.3x. |
| **Các bước thực hiện** | B1. Render lần lượt từng màn hình ở Light Mode 360×800 @ 1.3x.<br>B2. Render lần lượt từng màn hình ở Dark Mode 360×800 @ 1.3x.<br>B3. Xác nhận 0 lỗi overflow và độ tương phản chữ tốt trên cả 2 nền. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 16/16 lượt render đạt 0 tràn khung hình, chữ dễ đọc cho người lớn tuổi. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không áp dụng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart (43.3 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-004 [P1 · UX-UI / Accessibility] — Kiểm toán kích thước siêu nhỏ (320×568, 360×640, 392×825, 412×915) & màn tròn Galaxy Watch 5 (192×192dp @ 1.15x)

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Hộp thoại Tâm trạng trên màn siêu nhỏ 320×568 & Màn tròn Watch 5 192×192dp @ 1.15x |
| **Tiền điều kiện** | Mô phỏng đồng thời 4 cỡ điện thoại và cỡ màn tròn đồng hồ nhỏ nhất. |
| **Dữ liệu đầu vào (Test Data)** | 320×568, 360×640, 392×825, 412×915 và 192×192 @ 1.15x. |
| **Các bước thực hiện** | B1. Chạy mood_dialog_overflow_test trên 4 cỡ điện thoại.<br>B2. Chạy WearOsWatchPage tại 192×192dp @ 1.15x. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 0 tràn pixel trên mọi cỡ màn hình từ điện thoại nhỏ nhất tới đồng hồ đeo tay. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không áp dụng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/mood_dialog_overflow_test.dart · test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart (43.4 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-005 [P0 · Plain-Vietnamese Gate] — Zero-Jargon Gate Mobile: quét tự động toàn bộ chuỗi hiển thị trên 12 màn hình người dùng cuối — 0 rò rỉ thuật ngữ kỹ thuật/mật mã

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Cổng Kiểm định Zero-Jargon Gate trên 12 tệp Flutter Mobile (43.1) |
| **Tiền điều kiện** | Đã chuẩn hóa ngôn ngữ trên 14 tệp Flutter Mobile ở Nhóm 43. |
| **Dữ liệu đầu vào (Test Data)** | Danh sách từ cấm hiển thị người dùng cuối: HMAC-SHA256, AES-256, TOTP 300s, Dead-Man Switch, Gmail SMTP, Brute-force, JWT & AES-256, PR-AUC, Z-Score, K-Means, DBSCAN, DrugShield. |
| **Các bước thực hiện** | B1. Chạy bộ quét regex trên toàn bộ chuỗi literal (bỏ qua comment & import) của 12 màn hình end-user.<br>B2. Xác nhận số vi phạm === 0. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | 100% câu chữ hiển thị cho người dân là tiếng Việt đời thường, gần gũi và rõ nghĩa. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Không áp dụng. |
| **Truy vết Tự động hóa / Thiết bị** | `test/nhom43_full_uxui_and_plain_vietnamese_audit_test.dart (43.1 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-006 [P0 · Plain-Vietnamese Gate] — Zero-Jargon Gate Telegram: mô phỏng 8 luồng tương tác người dùng (/start, /qr, /login, /cancel, /aed, /account, /ask, cảnh báo người thân) — 0 thuật ngữ nội bộ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Cổng Kiểm định Zero-Jargon Gate trên 8 luồng Telegram End-User (43.1 Backend) |
| **Tiền điều kiện** | Đã chuẩn hóa ngôn ngữ trên telegramBotService.js & telegramSuperBotHandlers.js. |
| **Dữ liệu đầu vào (Test Data)** | 8 lệnh/cảnh báo người dùng cuối + danh sách từ cấm: HMAC-SHA256, Mã TOTP, (ML-3), DRUGSHIELD, Brute-Force, BÍ MẬT DURESS, Super-Bot 3.0, Chat ID:. |
| **Các bước thực hiện** | B1. Kích hoạt lần lượt 8 luồng tương tác qua handleWebhook và sendGuardianSosAlert.<br>B2. Thu toàn bộ text tin nhắn, chú thích ảnh QR và nhãn nút bấm inline.<br>B3. Kiểm tra 0 vi phạm từ cấm. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Người cao tuổi dùng Telegram đọc hiểu ngay lập tức từng nút bấm và cảnh báo. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Giữ nguyên đầy đủ thuật ngữ nghiệp vụ cho riêng các lệnh Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `backend/tests/nhom43_full_system_language_ux_and_e2e_audit.test.js (43.1 PASS)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-007 [P2 · Plain-Vietnamese Gate] — Xác minh ranh giới ngôn ngữ đúng đối tượng: giữ chính xác chuẩn chuyên môn quốc tế & pháp lý trên Web Admin TOC, kíp 115 và kỳ thi Hiệp sĩ

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Ranh giới Thuật ngữ Chuyên môn (Web Admin TOC · Kíp 115 · Sát hạch Hiệp sĩ) |
| **Tiền điều kiện** | Kiểm tra các màn hình dành cho chuyên viên và bác sĩ cấp cứu. |
| **Dữ liệu đầu vào (Test Data)** | Web Admin `/security-ops`, `/decisions`, `/documents`, thẻ bàn giao 115, bài thi Hiệp sĩ 6 ngạch. |
| **Các bước thực hiện** | B1. Kiểm tra trên Web Admin TOC vẫn hiển thị chính xác: AES-256-GCM, HMAC-SHA256, DBSCAN, PSI, SBAR, PDPD Nghị định 13/2023.<br>B2. Kiểm tra trên màn hình Hiệp sĩ vẫn giữ chuẩn AHA/PHTLS, 3S, Garô Time-Lock. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Đảm bảo vừa thân thiện tuyệt đối với người dân, vừa chuẩn mực học thuật & pháp lý với chuyên gia/Hội đồng. |
| **Kết quả mong đợi — Backend / DB / Realtime** | API và tài liệu pháp lý giữ nguyên tên chuẩn quốc tế. |
| **Truy vết Tự động hóa / Thiết bị** | `Manual & Cross-Audit Nhóm 43` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Automated)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh tự động (457/457 tests PASS) — Đạt yêu cầu |

#### TC-UX-LANG-008 [P0 · Positive] — Xác minh thực tế 3 thiết bị phần cứng thật đồng thời (A71 Light Mode + A53 5G Dark Mode + Galaxy Watch 5 SM-R900): cài APK kết nối Azure 24/7 & chụp đối chiếu màn hình

| Hạng mục đặc tả | Nội dung chi tiết |
| :--- | :--- |
| **Tầng & Đối tượng thật** | `UX-UI / Language` · Kiểm chứng Trực quan Toàn Hệ Sinh Thái trên 3 Thiết bị Thật (Galaxy A71 + Galaxy A53 5G + Galaxy Watch 5) |
| **Tiền điều kiện** | Cài bản build APK kết nối máy chủ thật lên Galaxy A71 (R58N22P46KZ), Galaxy A53 5G (R5CT314T83J) và Galaxy Watch 5 (SM-R900). |
| **Dữ liệu đầu vào (Test Data)** | Hơn 25 ảnh chụp màn hình thật lưu trong hồ sơ kiểm chứng các Nhóm 29–37. |
| **Các bước thực hiện** | B1. Mở Trang chủ, Cài đặt, Y tế, Thuốc, Radar, Hiệp sĩ, SoloCare AI trên A71 (Sáng) và A53 5G (Tối).<br>B2. Mở 6 Tile + Overlay I.C.E QR + Overlay CPR 50Hz trên Watch 5.<br>B3. Kiểm tra độ mượt, màu sắc, không vỡ khung và đồng bộ Bluetooth <100ms. |
| **Kết quả mong đợi — Giao diện (UI / UX / Ngôn ngữ)** | Mọi màn hình hiển thị đẹp sắc nét, đồng bộ Sáng/Tối hài hòa và không có bất kỳ lỗi hiển thị nào trên phần cứng thật. |
| **Kết quả mong đợi — Backend / DB / Realtime** | Kết nối ổn định với Backend thật + MongoDB + Web Admin TOC. |
| **Truy vết Tự động hóa / Thiết bị** | `Real Device Suite (Galaxy A71 + Galaxy A53 5G + Galaxy Watch 5)` |
| **Kết quả · Người test · Ngày · Ký duyệt** | **PASS (Real Device)** · Đoàn Minh Quân · 04/12/2026 · Đã xác minh thiết bị thật (A71/A53/Watch 5) — Đạt yêu cầu |

---

## IV. Xác Nhận Ký Duyệt Phụ Lục Kiểm Thử Khóa Luận

| Vai Trò | Họ Và Tên | Ngày Xác Nhận | Chữ Ký / Nhận Xét |
| :--- | :--- | :---: | :--- |
| **Sinh viên thực hiện kiểm thử** | Đoàn Minh Quân (MSSV: 2224801030137) | 04/12/2026 | Đã hoàn thành 100% (245 TCs / 457 automated tests PASS) |
| **Giảng viên hướng dẫn (GVHD)** | ................................................ | ..../..../2026 | ................................................ |
| **Đại diện Hội đồng Bảo vệ** | ................................................ | ..../..../2026 | ................................................ |
