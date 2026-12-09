# 🛡️ SAFESOLO — HỆ THỐNG CẢNH BÁO KHẨN CẤP TỰ ĐỘNG & ĐIỀU PHỐI CỨU HỘ THỜI GIAN THỰC

> **Autonomous Emergency Alert & Real-Time Rescue Dispatch Ecosystem**  
> *Hệ sinh thái Cứu hộ Đa nền tảng: Flutter Mobile (Android/iOS) • Samsung Galaxy Watch 5 (Wear OS 4.0) • Web Admin Dispatch TOC (React 19 / MapLibre GL) • Cloud Backend (Node.js 20 / MongoDB 7 / Redis BullMQ) • Edge TinyML (TFLite) & SoloCare AI*

<p align="center">
  <a href="https://safesolo-102342.eastasia.cloudapp.azure.com"><img src="https://img.shields.io/badge/☁️_Azure_Web_Admin_TOC-LIVE_24%2F7-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Azure Live 24/7" /></a>
  <a href="https://safesolo-102342.eastasia.cloudapp.azure.com/api/health"><img src="https://img.shields.io/badge/⚡_Backend_API_Health-HTTP_200_OK-10B981?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Azure API Health" /></a>
  <a href="https://github.com/Awac8989/Safe_Solo/raw/main/releases/SafeSolo-v1.0.0-Azure-arm64-v8a.apk"><img src="https://img.shields.io/badge/📱_Tải_APK_Android_(Azure)-42.27_MiB-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Download Android APK" /></a>
  <img src="https://img.shields.io/badge/🧪_Automated_Tests-606%2F606_PASS_(100%25)-10B981?style=for-the-badge&logo=checkmarx&logoColor=white" alt="606/606 Tests Pass" />
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter_3-Dart_3.9-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter 3" />
  <img src="https://img.shields.io/badge/Wear_OS-4.0_Watch_5-4285F4?style=for-the-badge&logo=wear-os&logoColor=white" alt="Wear OS 4" />
  <img src="https://img.shields.io/badge/Node.js-20_LTS_%2B_Express_4.22-339933?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Node.js 20" />
  <img src="https://img.shields.io/badge/MongoDB_7-2dsphere_%2B_Redis_BullMQ-47A248?style=for-the-badge&logo=mongodb&logoColor=white" alt="MongoDB 7" />
  <img src="https://img.shields.io/badge/React_19-TanStack_%2B_MapLibre_GL-61DAFB?style=for-the-badge&logo=react&logoColor=black" alt="React 19" />
  <img src="https://img.shields.io/badge/Edge_TinyML-TFLite_%2B_6_ML_Models-FF6F00?style=for-the-badge&logo=tensorflow&logoColor=white" alt="6 ML Models" />
  <img src="https://img.shields.io/badge/Security-8_Shields_%2B_AES--256--GCM-8B5CF6?style=for-the-badge&logo=shield&logoColor=white" alt="8 Security Shields" />
</p>

---

## 📱 TẢI ỨNG DỤNG ANDROID (APK KẾT NỐI SẴN AZURE 24/7)

Các gói cài đặt **Release APK** dưới đây đã được biên dịch tối ưu hóa theo kiến trúc CPU và **tích hợp sẵn địa chỉ máy chủ Microsoft Azure 24/7** (`https://safesolo-102342.eastasia.cloudapp.azure.com/api`). Quý Thầy/Cô Hội đồng chỉ cần tải về cài trực tiếp lên điện thoại Android hoặc đồng hồ Wear OS và đăng nhập bằng tài khoản kiểm thử bên dưới mà không cần cấu hình lại máy chủ.

| Gói cài đặt (`releases/`) | Thiết bị tương thích | Dung lượng | Tải trực tiếp | Mã kiểm tra `SHA-256` (16 ký tự đầu) |
| :--- | :--- | :---: | :---: | :--- |
| [**`SafeSolo-v1.0.0-Azure-arm64-v8a.apk`**](releases/SafeSolo-v1.0.0-Azure-arm64-v8a.apk) *(Khuyến nghị)* | **Hầu hết điện thoại Android hiện đại (64-bit)** *(Samsung Galaxy A71/A53/S/A, Xiaomi, Oppo, Vivo, Pixel...)* | **42,27 MiB** | 👉 [Tải ngay (.apk)](https://github.com/Awac8989/Safe_Solo/raw/main/releases/SafeSolo-v1.0.0-Azure-arm64-v8a.apk) | `A4C2AE9A72252703` |
| [**`SafeSolo-v1.0.0-Azure-armeabi-v7a.apk`**](releases/SafeSolo-v1.0.0-Azure-armeabi-v7a.apk) | **Đồng hồ Wear OS (Samsung Galaxy Watch 5)** & điện thoại Android 32-bit đời cũ | **36,36 MiB** | 👉 [Tải ngay (.apk)](https://github.com/Awac8989/Safe_Solo/raw/main/releases/SafeSolo-v1.0.0-Azure-armeabi-v7a.apk) | `630721B21B37B87E` |

> [!TIP]
> **Hướng dẫn cài đặt nhanh trên điện thoại Android (3 bước):**
> 1. Nhấn **Tải ngay (.apk)** ở dòng `arm64-v8a` phía trên.
> 2. Mở tệp `.apk` vừa tải → chọn **Cho phép cài đặt từ nguồn này** (nếu Android yêu cầu) → nhấn **Cài đặt**.
> 3. Mở ứng dụng **SafeSolo**, đăng nhập bằng các số điện thoại kiểm thử bên dưới (mặc định đã trỏ sẵn về cụm máy chủ Azure 24/7).

---

## ☁️ HỆ THỐNG LIVE 24/7 TRÊN MICROSOFT AZURE & TÀI KHOẢN KIỂM THỬ HỘI ĐỒNG

Toàn bộ cụm hệ thống **SafeSolo** (Backend Node.js 20 + Socket.IO 4.8 + 4 Background Workers + Telegram Super-Bot 3.0 `@SFESOLOBot` + Cổng Quản trị Web Admin TOC + MongoDB 7 + Caddy HTTPS tự động) đang vận hành **24/7 qua HTTPS trên Microsoft Azure** để Quý Thầy/Cô Hội đồng truy cập kiểm thử trực tiếp:

| Thành phần triển khai | Đường dẫn truy cập trực tuyến (HTTPS) | Mô tả chức năng |
| :--- | :--- | :--- |
| **Cổng Điều hành Web Admin TOC (Azure 24/7)** | 👉 [https://safesolo-102342.eastasia.cloudapp.azure.com](https://safesolo-102342.eastasia.cloudapp.azure.com) | Bản đồ GIS MapLibre GL, Hàng đợi SOS P0–P3, Điều phối 115 HITL, KYC 6 Ngạch, AI Copilot, Công văn A4 ký số HMAC, 8 Lá chắn bảo mật |
| **Kiểm tra Trạng thái Máy chủ API (Health Check)** | 👉 [https://safesolo-102342.eastasia.cloudapp.azure.com/api/health](https://safesolo-102342.eastasia.cloudapp.azure.com/api/health) | Trả về JSON xác nhận trạng thái hoạt động, thời gian uptime và kết nối cơ sở dữ liệu MongoDB |
| **Địa chỉ Backend API cho Mobile / Watch 5** | `https://safesolo-102342.eastasia.cloudapp.azure.com/api` | Đã tích hợp sẵn trong APK; cũng có thể thay đổi linh hoạt trong mục *Cài đặt → Máy chủ Backend* |
| **Telegram Super-Bot 3.0 (Cảnh báo & Liên kết QR)** | 👉 [https://t.me/SFESOLOBot](https://t.me/SFESOLOBot) (`@SFESOLOBot`) | Nhận thông báo khẩn cấp SOS kèm tọa độ Google Maps, sinh hiệu Watch 5 và liên kết QR 2 chiều cho Người bảo hộ |

### 🔐 Tài khoản Đăng nhập Cổng Quản trị Web Admin TOC (Phân quyền 3 vai trò RBAC)

> Truy cập [https://safesolo-102342.eastasia.cloudapp.azure.com](https://safesolo-102342.eastasia.cloudapp.azure.com) và đăng nhập bằng một trong 03 tài khoản phân quyền đã kiểm thử hoạt động thực tế trên Azure:

| Vai trò (RBAC) | Email đăng nhập | Mật khẩu | Phạm vi quyền hạn chính |
| :--- | :--- | :--- | :--- |
| **Tổng Chỉ Huy (`Super Admin`)** | `admin@safesolo.vn` | `admin123` | Toàn quyền bản đồ TOC, điều phối 115, Công văn A4 ký số HMAC, 8 Lá chắn bảo mật, xoay khóa AES-256-GCM, quản trị PDPD & chính sách động |
| **Trưởng Ca Điều Phối (`Dispatcher`)** | `dispatch@safesolo.vn` | `dispatch123` | Tiếp nhận sự cố SOS P0–P3, điều động Hiệp sĩ 6 Ngạch, theo dõi sinh hiệu Watch 5, chế độ thảm họa MCI & Trợ lý AI Copilot |
| **Kiểm Duyệt Viên (`Moderator`)** | `moderator@safesolo.vn` | `mod123` | Thẩm định hồ sơ KYC 6 Ngạch Hiệp sĩ tình nguyện (CCCD + chứng chỉ sơ cứu), rà soát hồ sơ y tế & báo cáo hiểm họa cộng đồng |

### 📱 Tài khoản Kiểm thử Ứng dụng Di động (APK) & Telegram Bot

| Vai trò sử dụng | Số điện thoại | Tên hiển thị | Kịch bản kiểm thử tiêu biểu |
| :--- | :--- | :--- | :--- |
| **Người dùng / Nạn nhân** | `0908889999` | Nguyễn Văn An | Điểm danh 7 cơ chế, Quả cầu sinh tồn, Máy tính ngụy trang & Mã PIN cưỡng ép (`Duress PIN` demo: `9999`), Hộ tống hành trình, SoloCare AI & CPR |
| **Hiệp sĩ Cứu hộ (Đã duyệt KYC)** | `0913843958` | Đoàn Minh Quân | Bật trạng thái trực chiến Radar 2dsphere, nhận ca cứu hộ (Atomic Lock), dẫn đường hiện trường, bàn giao lâm sàng SBAR (QR) |
| **Người bảo hộ (Gia đình)** | `0901112222` | Người bảo hộ | Theo dõi Quỹ đạo Alive Circle, nhận cảnh báo đa kênh và ghép nối Telegram Bot `@SFESOLOBot` qua mã QR |

---

## 📚 HỒ SƠ KHÓA LUẬN TỐT NGHIỆP CHÍNH THỨC (`docs/`)

* **Đơn vị đào tạo:** Trường Đại học Thủ Dầu Một (TDMU) — **Viện Công nghệ số**
* **Tên đề tài:** Thiết kế và xây dựng hệ thống cảnh báo khẩn cấp tự động và điều phối cứu hộ thời gian thực – SafeSolo
* **Sinh viên thực hiện:** **Đoàn Minh Quân** — **MSSV:** `2224801030137` — **Lớp:** `D22KTPM03`
* **Ngành đào tạo:** Kỹ thuật phần mềm (Khóa `2022 – 2026`)
* **Giảng viên hướng dẫn:** **Cao Thanh Xuân**

| Tài liệu nộp chính thức (`docs/`) | Định dạng & Quy mô | Mở / Tải về |
| :--- | :--- | :---: |
| **Báo cáo Khóa luận Tốt nghiệp Toàn văn** — [`02_Đoàn Minh Quân_D22KTPM03.docx`](docs/02_%C4%90o%C3%A0n%20Minh%20Qu%C3%A2n_D22KTPM03.docx) | Word `.docx` • **199 trang** • **18,83 MB** • Chuẩn mẫu TDMU (`BM09`, `BM03`, `BM04`, `BM06`), 274/274 siêu liên kết mục lục/bảng/hình, 36 tài liệu tham khảo APA | 👉 [Tải file Word (.docx)](https://github.com/Awac8989/Safe_Solo/raw/main/docs/02_%C4%90o%C3%A0n%20Minh%20Qu%C3%A2n_D22KTPM03.docx) |
| **Slide Thuyết trình Bảo vệ trước Hội đồng** — [`02_Đoàn Minh Quân_D22KTPM03_Slide.pptx`](docs/02_%C4%90o%C3%A0n%20Minh%20Qu%C3%A2n_D22KTPM03_Slide.pptx) | PowerPoint `.pptx` • **15 trang** • **6,35 MB** • Tông xanh biển Đại học Thủ Dầu Một, đầy đủ biểu đồ ML/k6, kiến trúc & ghi chú thuyết trình (Speaker Notes) | 👉 [Tải file Slide (.pptx)](https://github.com/Awac8989/Safe_Solo/raw/main/docs/02_%C4%90o%C3%A0n%20Minh%20Qu%C3%A2n_D22KTPM03_Slide.pptx) |

---

## 🏗️ KIẾN TRÚC TỔNG THỂ HỆ THỐNG (EDGE-FIRST + CLOUD REAL-TIME)

SafeSolo áp dụng kiến trúc phân tầng **Edge-First Autonomous Detection + Cloud Real-Time Omnichannel Dispatch** nhằm bảo đảm khả năng phát hiện nguy hiểm ngay trên thiết bị biên kể cả khi mất mạng và điều phối cứu hộ đa kênh ở độ trễ mili-giây khi có kết nối:

```text
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                          TẦNG THIẾT BỊ BIÊN (EDGE DEVICES TIER)                        │
├───────────────────────────────────────────┬────────────────────────────────────────────┤
│ 📱 FLUTTER MOBILE APP (Android / iOS)      │ ⌚ SAMSUNG GALAXY WATCH 5 (Wear OS 4.0)    │
│ • Quả cầu sinh tồn & Điểm danh 7 cơ chế   │ • Cảm biến PPG BioActive (Nhịp tim, SpO2)  │
│ • Alive Circle (Quỹ đạo) & Night Shield   │ • Cảm biến 3-Axis IMU (Gia tốc & Con quay) │
│ • Hộ tống hành trình & Hộp đen TimeMark   │ • Phát hiện té ngã biên (SVM + Tilt + TFL) │
│ • Ngụy trang Máy tính & Duress PIN câm    │ • 7 màn hình One UI Watch độc lập          │
│ • 03 mô hình Edge TinyML (.tflite)        │ • Giao thức SafeSolo SSWP v1.0 (< 200 ms)  │
│ • SoloCare AI & Metronome CPR 100–120 BPM │ • Hardware SOS & Điểm danh ngay trên tay   │
│ • Bộ đàm PTT, Gọi thoát hiểm, SMS GSM 115 │ • Cảnh báo rung Haptic & Tìm thiết bị 2 chiều│
└─────────────────────┬─────────────────────┴──────────────────────┬─────────────────────┘
                      │ HTTPS REST API / Socket.IO 4.8 Duplex      │ BLE / Wi-Fi SSWP
                      ▼                                            ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│           TẦNG MÁY CHỦ ĐÁM MÂY (Node.js 20 • Express 4.22 • MongoDB 7 • Redis)         │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ • 33 phân hệ REST API (508 endpoints) & 49 lược đồ MongoDB (chỉ mục 2dsphere & TTL)    │
│ • 04 Background Workers: deadmanWorker, dispatchWorker, duressWorker, certWatchdog     │
│ • 03 mô hình Cloud ML (ML-3 Triage P0–P3, ML-4 Hero Ranking, ML-5 Health Risk)         │
│ • 08 Lá chắn bảo mật: AES-256-GCM PII/CCCD, HMAC-SHA256, Audit Trail chuỗi băm, PDPD   │
│ • Atomic Lock chống nhận trùng ca Hiệp sĩ & Haversine Radar bán kính 1–5 km            │
└─────────────────────┬────────────────────────────────────────────┬─────────────────────┘
                      │ Omnichannel Dispatch                       │ Socket.IO Live Stream
                      ▼                                            ▼
┌───────────────────────────────────────────┐ ┌──────────────────────────────────────────┐
│    ĐIỀU PHỐI ĐA KÊNH (OMNICHANNEL HUB)    │ │  CỔNG ĐIỀU HÀNH WEB ADMIN TOC (React 19) │
├───────────────────────────────────────────┤ ├──────────────────────────────────────────┤
│ 🤖 1. Telegram Super-Bot 3.0 (@SFESOLOBot)│ │ 🗺️ Bản đồ GIS MapLibre GL thời gian thực │
│ 💬 2. Zalo ZNS Official Notification      │ │ 🚨 Điều phối bán tự động HITL (30s Grace)│
│ 📱 3. Twilio SMS / Native Android GSM SMS │ │ 🪪 Thẩm định KYC 6 Ngạch Hiệp sĩ & SBAR  │
│ 📞 4. Voice Auto-Call & Gọi khẩn cấp 115  │ │ 📄 Công văn A4 ký số HMAC & AI Copilot   │
└───────────────────────────────────────────┘ └──────────────────────────────────────────┘
```

### 🌟 08 Điểm nổi bật về Kỹ thuật & Pháp lý Thực tiễn
1. **Phát hiện Tự động tại Thiết bị Biên (Edge TinyML + DSP + Bộ lọc 5 tầng `PhoneMotionGuard`):** Giám sát liên tục PPG và 3-Axis IMU từ Galaxy Watch 5 / điện thoại; tách biệt hoàn toàn đường cảm biến Watch vs Điện thoại, chống báo té ngã giả khi lắc nhẹ (bộ lọc dao động nhịp điệu + rơi tự do + đổi góc ≥ 45° + bất động ≥ 80% + hiệu chuẩn lắc 1–5 + ML-1 tự hủy), nhận diện nhịp tim nguy kịch (`BPM < 45` hoặc `> 130`), tụt oxy máu (`SpO₂ < 90%`) và HRV/AFib sớm.
2. **Điểm danh Sinh tồn 7 Cơ chế, SafeVitality Pro & Đấu trường Chạy (`SafeRun Arena`), SafeCall HD 2.0, SafeMessenger 3.0 & `SafeFeed 2.0`:** Gọi video siêu nét **WebRTC phần cứng H.264 (`HD 720p / Full HD 1080p @ 30fps`)**; **SafeVitality Pro (Samsung Health × Xiaomi Mi Fitness style)** với **Điểm Năng lượng 0–100**, **3 Vòng Hoạt động Cầu vồng**, biểu đồ bước chân 24h, **Smart Check-in Pro 2.0** (bản đồ nhiệt 7 ngày, tâm trạng & năng lượng 1–5), **Bento Sức khỏe** (Uống nước `+250ml`, BioActive Watch 5 đo 30s, Giấc ngủ, Tủ thuốc), **Buồng lái Tập luyện Trực tiếp** (Chạy/Đi bộ/Đạp xe + SOS an toàn) & **Đấu trường Thi đấu Chạy** (Bảng xếp hạng tuần Top 1–3, tạo cuộc đua Bước/Km/Hợp lực gia đình, chống gian lận cadence/speed, cổ vũ realtime); **SafeMessenger 3.0 Next-Gen** (Chuỗi ngày `🔥 Chat Streak` + `🛡️ Freeze`, Kho Lưu trữ 4 tab, Chia sẻ Video đa ứng dụng `ACTION_SEND`, Ghi chú 24h, 5 chủ đề); và **SafeFeed 2.0** (Mạng xã hội chia sẻ *Hoạt động thể thao*, *Nhật ký Điểm danh*, *Tin tức & Sự kiện An toàn* kèm **Poll bình chọn**, **RSVP Tham gia** và **Đăng lại Repost**).
3. **Kích hoạt Khẩn cấp Đa phương thức, Máy tính Ẩn 2.0 (Tự đặt PIN + Khôi phục OTP Gmail/Vân tay) & Chống Cưỡng ép:** SOS 1 chạm, lắc máy (*Shake-to-SOS*), khẩu lệnh (*Keyword Spotting*), máy tính bỏ túi ngụy trang (*Stealth Calculator 2.0*) bắt buộc người dùng tự đặt mã PIN riêng 4–8 chữ số (băm `bcrypt`, xóa hoàn toàn mã mặc định `1909`), hỗ trợ khôi phục khi quên qua **Mã OTP 6 chữ số Gmail** (kênh chính) & **Vân tay / Khóa màn hình máy** (dự phòng ngoại tuyến), cùng **Duress PIN** phát báo động câm không để lại dấu vết trên màn hình nạn nhân.
4. **Mạng lưới Hiệp sĩ 6 Ngạch KYC & Giao tiếp SBAR:** Định vị 2dsphere Haversine trong bán kính 1–5 km, khóa phiên nguyên tử (*Atomic Lock*) ngăn xung đột nhận ca, dẫn đường Waze/Google Maps và bàn giao hồ sơ lâm sàng chuẩn **SBAR** qua mã QR cho đội 115.
5. **Trung tâm Điều hành Web Admin TOC Bán Tự Động (HITL):** Đếm ngược an toàn 30 giây (*Grace Period*), bộ lọc cảnh báo giả, chế độ sự cố hàng loạt (*MCI*), Trợ lý AI Copilot (Gemini RAG) và xuất Công văn chuyển giao pháp lý A4 ký số HMAC-SHA256.
6. **Trợ lý SoloCare AI 4.0 Huấn luyện Chuyên sâu Toàn App & Giọng đọc Vui vẻ / Y khoa (7 Hồ sơ TTS + Micro-Prosody):** Thông thạo **100% tính năng SafeSolo** qua kho tri thức RAG + Few-Shot và trí nhớ hội thoại PDPD (3 phong cách *Vui vẻ · Ấm áp · Chuyên gia*, **28 hành động tương tác 1 chạm**), **giọng đọc Vui vẻ · Tươi sáng (`CHEERFUL_COMPANION`)** nhấn nhá nhịp câu (`!`/`?`) trên Android Kotlin, kết hợp **Khóa An toàn Ngữ điệu** tự tắt hài hước chuyển sang sơ cứu chuẩn Bộ Y tế/AHA (12 miền lâm sàng kèm chống chỉ định), đối chiếu thuốc DrugShield, thở 4-7-8, **CPR Metronome (100–120 BPM)** và gọi nhanh 115.
7. **08 Lá chắn Bảo mật, Chống Làm phiền Kết bạn 2 chiều & Tuân thủ Pháp luật Việt Nam:** Bắt buộc kết bạn 2 chiều (`ACCEPTED`) mới được nhắn tin & nghe gọi SafeCall (giữ nguyên đường dây SOS/115 khẩn cấp), mã hóa trường nhạy cảm CCCD/Y tế bằng **AES-256-GCM**, Nhật ký kiểm toán chuỗi băm bất biến **SHA-256 Audit Trail**, phân quyền **RBAC 3 vai trò**, tuân thủ **Luật Khám bệnh, chữa bệnh 2023** (nguyên tắc *"Good Samaritan"*) và **Nghị định 13/2023/NĐ-CP (PDPD)** về bảo vệ dữ liệu cá nhân.
8. **Vận hành Bền bỉ 24/7 trên Microsoft Azure:** Đóng gói Docker Compose + Caddy TLS tự động gia hạn chứng chỉ HTTPS, Android Foreground Service vượt Android Doze mode và fallback SMS GSM khi mất Internet.

---

## 🤖 06 MÔ HÌNH HỌC MÁY (EDGE TINYML & CLOUD ML) & THUẬT TOÁN DSP

Toàn bộ pipeline huấn luyện và tái lập thực nghiệm nằm tại [`scripts/ml/`](scripts/ml/) với 03 mô hình triển khai trực tiếp trên biên (`.tflite` trong [`assets/models/`](assets/models/)) và 03 mô hình chạy tại máy chủ ([`backend/src/ml/`](backend/src/ml/)):

| Mã | Mô hình Học máy | Nền tảng thực thi | Tệp triển khai | Vai trò kỹ thuật & Hiệu năng |
| :---: | :--- | :--- | :--- | :--- |
| **ML-0** | **Phát hiện Té ngã Nhị phân** | Edge TinyML (TFLite) | [`assets/models/safesolo_ai.tflite`](assets/models/safesolo_ai.tflite) | Phân biệt té ngã thật vs hoạt động thường ngày trên biên (`2,1 KB`, suy luận `< 2 ms`) |
| **ML-1** | **Phân loại 6 Lớp Té ngã / ADL** | Edge TinyML (TFLite) | [`assets/models/safesolo_fall_multiclass.tflite`](assets/models/safesolo_fall_multiclass.tflite) | Nhận diện 6 trạng thái té ngã & tư thế (`5,2 KB`, **F1 = 96,52%**) |
| **ML-2** | **Phát hiện Bất thường Lộ trình** | Edge TinyML (TFLite) | [`assets/models/safesolo_journey_anomaly.tflite`](assets/models/safesolo_journey_anomaly.tflite) | Phát hiện lệch tuyến, dừng đột ngột bất thường trong Hộ tống hành trình (`3,4 KB`) |
| **ML-3** | **Phân tầng Khẩn cấp Triage (P0–P3)** | Cloud Backend ML | [`backend/src/ml/mlRuntime.js`](backend/src/ml/mlRuntime.js) | Xếp hạng mức độ nguy kịch P0–P3 dựa trên sinh hiệu, cơ chế kích hoạt & tiền sử y tế |
| **ML-4** | **Xếp hạng & Điều phối Hiệp sĩ** | Cloud Backend ML | [`backend/src/ml/mlRuntime.js`](backend/src/ml/mlRuntime.js) | Chấm điểm đa tiêu chí (khoảng cách Haversine, ngạch KYC 1–6, điểm uy tín, ETA) |
| **ML-5** | **Chấm điểm Rủi ro Sinh tồn Đa biến** | Cloud Backend ML | [`backend/src/ml/mlRuntime.js`](backend/src/ml/mlRuntime.js) | Tổng hợp điểm rủi ro `0–100` từ BPM, `SpO₂`, HRV (RMSSD/SDNN), pin & bất động |

**Các thuật toán DSP & Toán học cốt lõi tích hợp cùng ML:**
* **Lọc PPG:** Bộ lọc thông dải Butterworth bậc 2 (`0,5–5,0 Hz`) kết hợp Moving Average (`N = 5`) và dò đỉnh thích nghi (`T_refractory = 320 ms`).
* **Ước lượng `SpO₂`:** Tỷ số quang học Beer-Lambert `SpO₂ = 110 - 25R`.
* **Động học té ngã:** Vector gia tốc tổng hợp `SVM = √(aₓ² + aᵧ² + a_z²) > 2.5g` kết hợp góc nghiêng cơ thể `θ = arccos(a_z / SVM) > 60°`.
* **Phân tích HRV / Đột quỵ sớm:** Chỉ số `RMSSD`, `SDNN`, `pNN50` theo chuỗi khoảng R-R.
* **Trắc địa cứu hộ:** Khoảng cách cầu **Haversine** kết hợp chỉ mục địa lý MongoDB `2dsphere`.

---

## 🧪 KẾT QUẢ KIỂM THỬ TỰ ĐỘNG & ĐO ĐẠC HIỆU NĂNG

| Hạng mục kiểm chứng | Phạm vi thực hiện | Kết quả đo đạc thực tế |
| :--- | :--- | :--- |
| **Kiểm thử Flutter Mobile & Wear OS** | `flutter test --no-pub` (83 tệp kiểm thử — Sáng/Tối & 360dp) | **453 / 453 PASS (100%)** |
| **Kiểm thử Backend API, Bảo mật & Workers** | `cd backend && npm test` (38 bộ `nhom29`–`nhom65`) | **91 / 91 PASS (100%)** |
| **Tổng hợp Kiểm thử Tự động Toàn hệ thống** | Flutter + Backend | **544 / 544 PASS (100%)** |
| **Build Production Cổng Web Admin TOC** | `cd web-admin && npm run build` | **2.796 modules — 0 lỗi TypeScript** |
| **Kiểm thử Chịu tải Máy chủ (Grafana k6)** | `backend/tests/k6/` (100 người dùng ảo đồng thời) | **p95 = 84,5 ms • Tỷ lệ lỗi = 0%** |
| **Độ trễ Đồng bộ E2E & Edge TinyML** | Galaxy Watch 5 → Mobile → Azure → Web Admin TOC | **~84 ms E2E • Edge ML F1 = 96,52%** |

---

## 🚀 HƯỚNG DẪN CÀI ĐẶT & CHẠY THỬ CỤC BỘ (DÀNH CHO LẬP TRÌNH VIÊN)

### 1. Yêu cầu Môi trường
* **Flutter SDK:** `>= 3.24.0` (kênh `stable`, Dart `3.9`)
* **Node.js:** `20 LTS`
* **MongoDB:** `7.x` (cục bộ cổng `27017` hoặc MongoDB Atlas) & **Redis** (tùy chọn cho BullMQ)
* **Android SDK:** API 34+ (hỗ trợ Android 8.0 – 15 và Wear OS 4.0)

### 2. Khởi chạy Nhanh bằng Docker Compose
```bash
# Windows (khởi chạy Backend + MongoDB + Redis):
run_docker_backend.bat

# Hoặc chạy trực tiếp bằng Docker Compose:
docker compose up -d --build
```

### 3. Khởi chạy Thủ công Từng Phân hệ

#### A. Backend Server (`Node.js 20 • Express 4.22 • Socket.IO 4.8`)
```bash
cd backend
npm install
copy .env.example .env      # Cập nhật MONGO_URI, JWT_SECRET, TELEGRAM_BOT_TOKEN (nếu có)
npm start                   # Lắng nghe tại http://localhost:4000
```

#### B. Cổng Quản trị Web Admin TOC (`React 19 • TanStack Start • Vite`)
```bash
cd web-admin
npm install
npm run dev                 # Truy cập cục bộ tại http://localhost:5173
```

#### C. Ứng dụng Di động Flutter & Đồng hồ Wear OS
```bash
flutter pub get

# Chạy trên điện thoại Android kết nối máy chủ cục bộ:
adb reverse tcp:4000 tcp:4000
flutter run -d android

# Biên dịch lại Release APK kết nối máy chủ Microsoft Azure 24/7:
copy flutter.env.azure.example.json flutter.env.azure.json
flutter build apk --release --split-per-abi --dart-define-from-file=flutter.env.azure.json

# Chạy trên đồng hồ Samsung Galaxy Watch 5 (Wear OS 4.0):
flutter run -d <wear-os-device-id> --route /wear-os
```

### 4. Chạy Toàn bộ Bộ Kiểm thử Tự động
```bash
# 1. Kiểm thử 423 ca Flutter Mobile & Wear OS:
flutter test

# 2. Kiểm thử 168 ca Backend (27 bộ Nhóm 29–54):
cd backend && npm test

# 3. Kiểm tra Build Production Web Admin:
cd web-admin && npm run build
```

---

## 📂 CẤU TRÚC THƯ MỤC DỰ ÁN

```text
SafeSolo/
├── .github/workflows/                      # CI/CD: backend_ci.yml (Node 20), flutter_ci_cd.yml, deploy_azure.yml
├── android/                                # Mã nguồn native Android Kotlin (Foreground Service, SMS GSM, Còi 115dB, BLE, NFC)
├── assets/models/                          # 03 mô hình Edge TinyML (.tflite) & metadata JSON (ML-0, ML-1, ML-2)
├── azure/                                  # Hạ tầng Azure 24/7 (Bicep IaC, Caddy HTTPS, Docker Compose, Backup script)
├── backend/                                # Máy chủ Cloud Node.js 20 / Express 4.22 / Socket.IO 4.8 / BullMQ
│   ├── src/models/                         # 53 Mongoose Schemas (chỉ mục 2dsphere, TTL 24h Notes, WorkoutSession & RunningChallenge)
│   ├── src/routes/                         # 35 phân hệ REST API (538+ endpoints, gồm SafeVitality Pro, SafeFeed 2.0 & SafeMessenger 3.0)
│   ├── src/services/                       # 58 dịch vụ nghiệp vụ (AES-256-GCM, 8 Lá chắn, Vitality/Anti-Cheat, Chat Streak, SoloCare AI 4.0)
│   ├── src/ml/                             # Bộ suy luận Cloud ML (ML-3, ML-4, ML-5)
│   ├── src/workers/                        # 04 Background Workers: deadmanWorker, dispatchWorker, duressWorker, certWatchdog
│   ├── scripts/                            # 06 script seed dữ liệu & di trú MongoDB / Azure Blob
│   └── tests/                              # 37 bộ kiểm thử tự động (nhom29..nhom64) + kịch bản chịu tải Grafana k6
├── docs/                                   # Hồ sơ nộp Khóa luận Tốt nghiệp chính thức
│   ├── 02_Đoàn Minh Quân_D22KTPM03.docx        # Báo cáo Khóa luận Tốt nghiệp (199 trang, chuẩn TDMU)
│   └── 02_Đoàn Minh Quân_D22KTPM03_Slide.pptx  # Slide Thuyết trình Bảo vệ (15 trang, tông xanh biển TDMU)
├── lib/                                    # Mã nguồn ứng dụng Flutter (Mobile App + Wear OS 4 Galaxy Watch 5)
├── releases/                               # Gói cài đặt Release APK kết nối sẵn máy chủ Azure 24/7
│   ├── SafeSolo-v1.0.0-Azure-arm64-v8a.apk     # Bản 64-bit cho điện thoại Android (42,27 MiB — Khuyến nghị)
│   └── SafeSolo-v1.0.0-Azure-armeabi-v7a.apk   # Bản 32-bit cho Wear OS Galaxy Watch 5 & thiết bị cũ (36,31 MiB)
├── scripts/                                # Pipeline huấn luyện 6 mô hình ML (scripts/ml/), sinh Test Cases & Demo orchestrator
├── test/                                   # 83 tệp kiểm thử tự động Flutter (453/453 PASS)
├── web-admin/                              # Cổng Điều hành Web Admin TOC (React 19, TanStack Start, MapLibre GL)
├── START_DEMO_KHOALUAN.bat                 # Khởi chạy nhanh toàn bộ sân khấu Demo 3 thiết bị + Web Admin TOC
├── CAI_DAT_VA_CHAY_DEMO.bat                # Build/cài APK & cấp quyền tự động cho thiết bị thật qua ADB
├── KET_NOI_TAT_CA_THIET_BI.bat             # Tự động kết nối ADB USB (A71, A53) & Wi-Fi (Galaxy Watch 5)
├── run_docker_backend.bat                  # Khởi chạy nhanh cụm Backend bằng Docker Compose
├── run_safesolo_android.bat                # Chạy nhanh ứng dụng Flutter trên thiết bị Android
├── docker-compose.yml                      # Cấu hình Docker Compose cục bộ
├── flutter.env.azure.example.json          # Mẫu cấu hình kết nối Azure 24/7 cho Flutter
└── README.md                               # Tài liệu giới thiệu dự án (tệp này)
```

---

## 👨‍💻 TÁC GIẢ & BẢN QUYỀN

* **Trường:** Trường Đại học Thủ Dầu Một (TDMU) — **Viện Công nghệ số**
* **Sinh viên thực hiện:** **Đoàn Minh Quân** — **MSSV:** `2224801030137` — **Lớp:** `D22KTPM03`
* **Ngành đào tạo:** Kỹ thuật phần mềm (Khóa `2022 – 2026`)
* **Giảng viên hướng dẫn:** **Cao Thanh Xuân**
* **Phiên bản phát hành:** **v1.0.0 — Final Graduation Thesis Release (12/2026)**
* **Giấy phép:** Mã nguồn mở phục vụ nghiên cứu học thuật (MIT License).
