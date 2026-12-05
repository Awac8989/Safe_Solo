# 🛡️ SAFESOLO - HỆ THỐNG CẢNH BÁO KHẨN CẤP TỰ ĐỘNG & ĐIỀU PHỐI CỨU HỘ THỜI GIAN THỰC
> **Autonomous Emergency Alert & Real-time Rescue Dispatch Ecosystem**  
> *Hệ sinh thái Cứu hộ Đa nền tảng: Flutter Mobile (Android/iOS) • Samsung Galaxy Watch 5 (Wear OS 4.0) • Web Admin Dispatch Portal • Cloud Backend Node.js / MongoDB • SoloCare AI & DSP Signal Processing*

<p align="center">
  <a href="https://safesolo-102342.eastasia.cloudapp.azure.com"><img src="https://img.shields.io/badge/☁️_Azure_Web_Admin_TOC-LIVE_24%2F7-0078D4?style=for-the-badge&logo=microsoftazure&logoColor=white" alt="Azure Live 24/7" /></a>
  <a href="https://safesolo-102342.eastasia.cloudapp.azure.com/api/health"><img src="https://img.shields.io/badge/⚡_Backend_API_Health-HTTP_200_OK-10B981?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Azure API Health" /></a>
  <a href="https://awac8989.github.io/Safe_Solo/"><img src="https://img.shields.io/badge/🌐_Showcase_Website-GitHub_Pages-EF4444?style=for-the-badge&logo=googlechrome&logoColor=white" alt="SafeSolo Showcase Website" /></a>
  <a href="https://awac8989.github.io/Safe_Solo/SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html"><img src="https://img.shields.io/badge/📽️_Slide_Bảo_Vệ_F11-Interactive_Deck-F59E0B?style=for-the-badge&logo=slideshare&logoColor=white" alt="Slide Bảo Vệ F11" /></a>
  <a href="https://awac8989.github.io/Safe_Solo/TEST_CASE_MATRIX_INTERACTIVE.html"><img src="https://img.shields.io/badge/🧪_Automated_Tests-457%2F457_PASS_(100%25)-10B981?style=for-the-badge&logo=checkmarx&logoColor=white" alt="Tests Passing" /></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter_3-Dart_3.9-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Wear_OS-4.0_Watch_5-4285F4?style=for-the-badge&logo=wear-os&logoColor=white" alt="Wear OS" />
  <img src="https://img.shields.io/badge/Node.js-20_LTS_%2B_Express_4.22-339933?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Node.js" />
  <img src="https://img.shields.io/badge/MongoDB_7-2dsphere_%2B_Redis_BullMQ-47A248?style=for-the-badge&logo=mongodb&logoColor=white" alt="MongoDB" />
  <img src="https://img.shields.io/badge/React_19-TanStack_%2B_MapLibre_GL-61DAFB?style=for-the-badge&logo=react&logoColor=black" alt="React 19" />
  <img src="https://img.shields.io/badge/Edge_TinyML-TFLite_%2B_6_ML_Models-FF6F00?style=for-the-badge&logo=tensorflow&logoColor=white" alt="TFLite ML" />
  <img src="https://img.shields.io/badge/Security-8_Shields_%2B_AES--256--GCM-8B5CF6?style=for-the-badge&logo=shield&logoColor=white" alt="Security" />
</p>

---

## ☁️ TRUY CẬP HỆ THỐNG LIVE 24/7 TRÊN MICROSOFT AZURE & TÀI KHOẢN KIỂM THỬ HỘI ĐỒNG

Hệ thống **SafeSolo** (Backend Node.js + Socket.IO + Workers + Telegram Bot `@SFESOLOBot` + Cổng Quản trị Web Admin TOC + MongoDB) đang được triển khai vận hành **24/7 qua HTTPS trên Microsoft Azure** để Quý Thầy/Cô Hội đồng có thể truy cập và kiểm thử trực tiếp:

| Thành phần triển khai | Đường dẫn truy cập trực tuyến (HTTPS) | Ghi chú |
| :--- | :--- | :--- |
| **Cổng Điều hành Web Admin TOC (Azure 24/7)** | 👉 [https://safesolo-102342.eastasia.cloudapp.azure.com](https://safesolo-102342.eastasia.cloudapp.azure.com) | Bản đồ GIS MapLibre GL, Hàng đợi SOS, KYC 6 Ngạch, AI Copilot, Công văn A4 HMAC, 8 Lá chắn bảo mật |
| **Kiểm tra Trạng thái Máy chủ API (Health Check)** | 👉 [https://safesolo-102342.eastasia.cloudapp.azure.com/api/health](https://safesolo-102342.eastasia.cloudapp.azure.com/api/health) | Trả về JSON thời gian hoạt động (uptime) & trạng thái kết nối MongoDB |
| **Địa chỉ API cho Mobile / Watch 5** | `https://safesolo-102342.eastasia.cloudapp.azure.com/api` | Nhập trực tiếp trong mục *Cài đặt → Máy chủ Backend* trên ứng dụng Flutter |
| **Trang Giới thiệu & Mô phỏng (GitHub Pages)** | 👉 [https://awac8989.github.io/Safe_Solo/](https://awac8989.github.io/Safe_Solo/) | Trình mô phỏng trực quan và thư viện ảnh thiết bị thật |
| **Slide Thuyết trình Bảo vệ (F11)** | 👉 [https://awac8989.github.io/Safe_Solo/SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html](https://awac8989.github.io/Safe_Solo/SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html) | Bộ slide tương tác thuyết trình trước Hội đồng |
| **Ma trận 245 Kịch bản Kiểm thử (HTML & Excel)** | 👉 [Ma trận HTML tương tác](https://awac8989.github.io/Safe_Solo/TEST_CASE_MATRIX_INTERACTIVE.html) · [Tải file Excel (.xlsx)](docs/KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.xlsx) | 245 kịch bản đặc tả siêu chi tiết ánh xạ 457/457 test tự động PASS |

### 🔐 Tài khoản Đăng nhập Cổng Quản trị Web Admin TOC (Azure Live)

> Truy cập [https://safesolo-102342.eastasia.cloudapp.azure.com](https://safesolo-102342.eastasia.cloudapp.azure.com) và đăng nhập bằng một trong 03 vai trò phân quyền RBAC sau:

| Vai trò (RBAC) | Email đăng nhập | Mật khẩu | Quyền hạn chính |
| :--- | :--- | :--- | :--- |
| **Tổng Chỉ Huy (`Super Admin`)** | `admin@safesolo.vn` | `admin123` | Toàn quyền bản đồ TOC, điều phối 115, Công văn A4 ký số, 8 Lá chắn bảo mật, xoay khóa AES-256, PDPD & chính sách động |
| **Trưởng Ca Điều Phối (`Dispatcher`)** | `dispatch@safesolo.vn` | `dispatch123` | Tiếp nhận sự cố SOS P0–P3, điều động Hiệp sĩ 6 Ngạch, theo dõi sinh hiệu Watch 5, thảm họa MCI & AI Copilot |
| **Kiểm Duyệt Viên (`Moderator`)** | `moderator@safesolo.vn` | `mod123` | Thẩm định hồ sơ KYC 6 Ngạch Hiệp sĩ tình nguyện, rà soát hồ sơ y tế & báo cáo sự cố cộng đồng |

### 📱 Tài khoản Kiểm thử Ứng dụng Di động & Telegram Bot (`@SFESOLOBot`)

| Vai trò sử dụng | Số điện thoại | Tên hiển thị | Ghi chú kiểm thử |
| :--- | :--- | :--- | :--- |
| **Người dùng / Nạn nhân** | `0908889999` | Nguyễn Văn An | Điểm danh 7 cơ chế, Quả cầu sinh tồn, Mã PIN chống cưỡng ép (`Duress PIN` demo: `9999`), Hộ tống hành trình |
| **Hiệp sĩ Cứu hộ (Đã duyệt KYC)** | `0913843958` | Đoàn Minh Quân | Trực chiến Radar 2dsphere, nhận ca Atomic Lock, dẫn đường, bàn giao lâm sàng SBAR (QR) |
| **Người bảo hộ (Gia đình)** | `0901112222` | Người bảo hộ | Nhận cảnh báo đa kênh, liên kết Telegram Bot `@SFESOLOBot` qua mã QR 2 chiều |

---

## 📌 THÔNG TIN BÁO CÁO TỐT NGHIỆP
* **Đơn vị đào tạo:** Trường Đại học Thủ Dầu Một (TDMU) – **Viện Công nghệ số**
* **Tên đề tài:** Thiết kế và xây dựng hệ thống cảnh báo khẩn cấp tự động và điều phối cứu hộ thời gian thực – SafeSolo
* **Sinh viên thực hiện:** **Đoàn Minh Quân** — **MSSV:** `2224801030137` — **Lớp:** `D22KTPM03` (`KTPM03`)
* **Ngành / Chương trình đào tạo:** Kỹ thuật phần mềm (Khóa `2022 – 2026`)
* **Giảng viên hướng dẫn:** **Cao Thanh Xuân**

### 📚 TÀI LIỆU KỸ THUẬT & BẢO VỆ CHÍNH THỨC (`docs/`)
* [Cẩm nang Bảo vệ Đồ án Tốt nghiệp Toàn diện](docs/CAM_NANG_BAO_VE_DO_AN_TOT_NGHIEP_DIEM_10.md) — Kiến trúc, pháp lý Việt Nam (Luật KCB 2023, NĐ 13/2023/NĐ-CP) & bộ câu hỏi vấn đáp Hội đồng.
* [Kịch bản Demo Thực tế 3 Thiết bị Thật](docs/KICH_BAN_DEMO_THUC_TE_3_THIET_BI_SAFESOLO.md) — Quy trình trình diễn Samsung Galaxy A71, Galaxy A53 5G, Galaxy Watch 5 & Web Admin TOC.
* [Hướng dẫn Triển khai 24/7 trên Microsoft Azure](docs/HUONG_DAN_TRIEN_KHAI_AZURE_24_7.md) — Docker Compose, Caddy HTTPS tự động, Azure Blob Storage & sao lưu định kỳ.
* [Báo cáo Thực nghiệm 06 Mô hình Học máy (ML-0 đến ML-5)](docs/ML_MODEL_BENCHMARK_SUMMARY.md) — Kết quả đối chiếu đa thuật toán từ pipeline tái lập `scripts/ml/train_all_safesolo_ml.py`.
* [Đặc tả 245 Kịch bản Kiểm thử Toàn hệ thống](docs/KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.md) — Kèm [File Excel (.xlsx)](docs/KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.xlsx) và [Ma trận HTML tương tác](docs/TEST_CASE_MATRIX_INTERACTIVE.html).

---

## 📑 MỤC LỤC
1. [Tổng quan Hệ thống & Giá trị Thực tiễn](#-tổng-quan-hệ-thống--giá-trị-thực-tiễn)
2. [Kiến trúc Tổng thể Hệ thống (System Architecture)](#-kiến-trúc-tổng-thể-hệ-thống-system-architecture)
3. [Chi tiết 5 Phân hệ Giao diện & Tính năng Ứng dụng Di động](#-chi-tiết-5-phân-hệ-giao-diện--tính-năng-ứng-dụng-di-động)
   - [3.1. Tab 1: Giao diện Điểm danh & Quả cầu An toàn (Safety Orb)](#31-tab-1-giao-diện-điểm-danh--quả-cầu-an-toàn-safety-orb)
   - [3.2. Tab 2: Quỹ đạo Thân yêu Alive Circle (The Orbit & Night Shield)](#32-tab-2-quỹ-đạo-thân-yêu-alive-circle-the-orbit--night-shield)
   - [3.3. Tab 3: Hộp thư Tin nhắn & Bộ đàm Cứu nguy (Messenger & PTT)](#33-tab-3-hộp-thư-tin-nhắn--bộ-đàm-cứu-nguy-messenger--ptt)
   - [3.4. Tab 4: Mạng lưới Hiệp sĩ Cứu hộ Cộng đồng (Heroes Network)](#34-tab-4-mạng-lưới-hiệp-sĩ-cứu-hộ-cộng-đồng-heroes-network)
   - [3.5. Tab 5: Cài đặt Hệ thống & Thiết bị Đeo Thông minh (Settings)](#35-tab-5-cài-đặt-hệ-thống--thiết-bị-đeo-thông-minh-settings)
4. [Các Phân hệ Nền tảng Mở rộng trong Hệ sinh thái](#-các-phân-hệ-nền-tảng-mở-rộng-trong-hệ-sinh-thái)
   - [4.1. Thiết bị Đeo Thông minh Wear OS (Samsung Galaxy Watch 5)](#41-thiết-bị-đeo-thông-minh-wear-os-samsung-galaxy-watch-5)
   - [4.2. Cloud Backend & Micro-Workers Engine (Node.js / Express / MongoDB)](#42-cloud-backend--micro-workers-engine-nodejs--express--mongodb)
   - [4.3. Trung tâm Điều phối Web Admin (React 18 / Vite / TanStack)](#43-trung-tâm-điều-phối-web-admin-react-18--vite--tanstack)
5. [Trợ lý Khẩn cấp SoloCare AI & Bộ Công cụ Liên lạc Tác chiến](#-trợ-lý-khẩn-cấp-solocare-ai--bộ-công-cụ-liên-lạc-tác-chiến)
   - [SoloCare AI First Aid Companion](#solocare-ai-first-aid-companion)
   - [Walkie-Talkie Push-to-Talk (PTT)](#walkie-talkie-push-to-talk-ptt)
   - [Cuộc gọi Thoát hiểm Giả lập (Fake Escape Call)](#cuộc-gọi-thoát-hiểm-giả-lập-fake-escape-call)
   - [Tổng đài Khẩn cấp 115 & SMS Tức thời](#tổng-đài-khẩn-cấp-115--sms-tức-thời)
6. [Giải pháp Vận hành 24/24 & Báo cáo 1 Tháng trên 5 Thiết bị Đa Mạng](#-giải-pháp-vận-hành-2424--báo-cáo-1-tháng-trên-5-thiết-bị-đa-mạng)
7. [13 Thuật toán AI, DSP & Toán học Cốt lõi](#-13-thuật-toán-ai-dsp--toán-học-cốt-lõi)
8. [Cơ chế Điều phối Cứu hộ Đa kênh (Omnichannel Dispatch)](#-cơ-chế-điều-phối-cứu-hộ-đa-kênh-omnichannel-dispatch)
9. [Cấu trúc Cơ sở Dữ liệu (MongoDB Collections)](#-cấu-trúc-cơ-sở-dữ-liệu-mongodb-collections)
10. [Bộ sưu tập Ảnh Chụp Thực tế Chức năng (Demo Screenshots Gallery)](#-bộ-sưu-tập-ảnh-chụp-thực-tế-chức-năng-demo-screenshots-gallery)
11. [Hướng dẫn Cài đặt & Vận hành Từng bước](#-hướng-dẫn-cài-đặt--vận-hành-từng-bước)
12. [Hệ thống Kiểm thử Tự động & Chất lượng Mã nguồn](#-hệ-thống-kiểm-thử-tự-động--chất-lượng-mã-nguồn)
13. [Cấu trúc Mã nguồn Dự án](#-cấu-trúc-mã-nguồn-dự-án)
14. [Tác giả & Bản quyền](#-tác-giả--bản-quyền)

---

## 🌟 TỔNG QUAN HỆ THỐNG & GIÁ TRỊ THỰC TIỄN

Trong kỷ nguyên đô thị hóa và xu hướng sống độc thân (solo living) gia tăng nhanh chóng, các rủi ro sức khỏe bất ngờ (đột quỵ, nhồi máu cơ tim, trượt ngã trong nhà tắm dẫn đến bất tỉnh) hoặc các tình huống khẩn cấp an ninh (bị khống chế, cướp giật, theo dõi ban đêm) thường dẫn tới những hậu quả thương tâm do nạn nhân **mất hoàn toàn khả năng với tay lấy điện thoại bấm gọi cứu hộ**.

**SafeSolo** ra đời nhằm giải quyết triệt để bài toán này thông qua triết lý kiến trúc:
> **"Edge-First Autonomous Detection + Cloud Real-time Omnichannel Dispatch + Community Hero Radar + Alive Family Circle"**  
*(Phát hiện tự động tại thiết bị biên ngay cả khi ngắt mạng • Điều phối cứu hộ đám mây đa kênh thời gian thực • Mạng lưới Hiệp sĩ cứu trợ cộng đồng • Quỹ đạo gắn kết an tâm gia đình)*

### Điểm nổi bật vượt trội của SafeSolo:
1. **Phát hiện Sinh tồn Bất thường Tự động:** Giám sát liên tục tín hiệu quang học PPG BioActive và cảm biến gia tốc kế 3 trục IMU từ đồng hồ Samsung Galaxy Watch 5. Tự động nhận diện nhịp tim bất thường ($BPM < 45$ hoặc $> 130$), thiếu oxy máu ($SpO_2 < 90\%$), và té ngã mạnh ($SVM > 2.5g$ kết hợp nghiêng cơ thể $\theta > 60^\circ$).
2. **Cơ chế Điểm danh Sinh tồn (Dead-man's Switch):** Thiết lập chu kỳ hẹn giờ an toàn (1h - 72h). Nếu người dùng trễ hạn điểm danh và không phản hồi chuông báo thức tỉnh, hệ thống tự động kích hoạt tiến trình cứu hộ khẩn cấp.
3. **Quỹ đạo Gia đình Alive Circle (The Orbit):** Trực quan hóa mối liên kết an tâm giữa các thành viên qua bản đồ vệ tinh chuyển động quanh người dùng, tích hợp Chế độ Khóa đêm và Buồng lái hộ tống ảo giám sát lộ trình di chuyển trực tiếp.
4. **Kích hoạt Khẩn cấp Đa phương thức:** Nhấn SOS 1-chạm, giật mạnh lắc máy liên tục khi bị khống chế (*Shake-to-SOS*), khẩu lệnh kêu cứu rảnh tay (*Keyword Spotting*), hoặc nhập mật mã cưỡng bức ngụy trang (*Duress PIN*) trong ứng dụng máy tính bỏ túi giả lập (*Fake Calculator*).
5. **Trợ lý Sơ cứu SoloCare AI Thuần Việt:** Ứng dụng mô hình trí tuệ nhân tạo tốc độ cao hỗ trợ tức thời (sơ cứu vết thương, bỏng, dị ứng thuốc, trấn an tâm lý, luyện thở 4-7-8, ép tim CPR với âm nhịp metronome chuẩn 100-120 BPM, và gọi nhanh 115).
6. **Mạng lưới Hiệp sĩ Cứu trợ (Community Hero Radar):** Quét định vị trắc địa Haversine tìm kiếm các tình nguyện viên đã xác thực danh tính trong bán kính $1 - 5\text{ km}$, tích hợp 1-chạm dẫn đường tức thì qua **Waze Navigation** và **Google Maps**.
7. **Điều phối Cứu hộ Đa kênh Đồng thời (Omnichannel Dispatch):** Bắn tin đồng thời qua 4 kênh: Telegram Bot Webhook, Zalo ZNS Template, Twilio SMS Gateway và Cuộc gọi tổng đài tự động đọc giọng nói (*Voice Auto-Call Level 4*).
8. **Vận hành Bền bỉ 24/24:** Cấu hình Android Foreground Service, vượt qua giới hạn tiết kiệm pin Android Doze mode (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`), hỗ trợ đổi Server URL linh hoạt để chạy kiểm thử liên tục suốt 1 tháng trên 5 thiết bị khác nhau qua mạng 4G/Wi-Fi.

---

## 🏗️ KIẾN TRÚC TỔNG THỂ HỆ THỐNG (SYSTEM ARCHITECTURE)

```
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                             THIẾT BỊ BIÊN (EDGE DEVICES TIER)                          │
├───────────────────────────────────────────┬────────────────────────────────────────────┤
│ 📱 FLUTTER MOBILE APP (Android 8.0 - 14+)  │ ⌚ SAMSUNG GALAXY WATCH 5 (Wear OS 4.0)    │
│ • Safety Orb & Dead-man's Check-in Loop   │ • PPG BioActive Optical Sensor             │
│ • Alive Circle: The Orbit & Night Shield  │ • 3-Axis IMU Sensor (Acc X/Y/Z, Gyro)      │
│ • Live Safety Cockpit & AI Safety Capsule │ • Thuật toán té ngã (SVM & Tilt Kinematics)│
│ • Stealth Mode (Fake Calculator / Duress) │ • 7 Màn hình One UI Watch độc lập          │
│ • Shake-to-SOS & Keyword Spotting         │ • SafeSolo Smartwatch Protocol (SSWP v1.0) │
│ • SoloCare AI & CPR Metronome (100 BPM)   │ • Rung cảnh báo Haptic Feedback            │
│ • Walkie-Talkie PTT & Fake Escape Call    │ • Hardware SOS & Two-way Find Device       │
│ • 24/7 Foreground Service & Battery Keep  │ • Trực tiếp điểm danh từ cổ tay            │
└─────────────────────┬─────────────────────┴──────────────────────┬─────────────────────┘
                      │                                            │
                      │ RESTful API (HTTPS) / Socket.IO Duplex     │ POST /api/users/device-signal
                      ▼                                            ▼
┌────────────────────────────────────────────────────────────────────────────────────────┐
│                   CLOUD BACKEND & WORKER ENGINE (Node.js • Express • MongoDB)          │
├────────────────────────────────────────────────────────────────────────────────────────┤
│ • Authentication Hub (Phone OTP, Google OAuth / Gmail OTP, Telegram Bot Pairing)       │
│ • Real-time Socket.IO Duplex Telemetry Streaming                                       │
│ • Deadman Background Worker: Tự động quét và phát hiện trễ hạn điểm danh               │
│ • Duress & Stealth Worker: Giải mã báo động câm và kích hoạt điều phối ngầm            │
│ • Geospatial Haversine Radar: Truy vấn bán kính Hiệp sĩ 1 - 5 km                       │
│ • Disaster Alert & Geofence Service: Quản lý và phát tin thiên tai khẩn cấp            │
│ • AES-256 GCM Cryptographic Engine: Mã hóa tuyệt đối dữ liệu y tế và CCCD             │
└─────────────────────┬────────────────────────────────────────────┬─────────────────────┘
                      │ Webhook / API Dispatch                     │ Socket.IO Events / GeoJSON
                      ▼                                            ▼
┌───────────────────────────────────────────┐ ┌──────────────────────────────────────────┐
│   ĐIỀU PHỐI ĐA KÊNH (OMNICHANNEL ENGINE)  │ │  TRUNG TÂM ĐIỀU PHỐI WEB ADMIN DISPATCH  │
├───────────────────────────────────────────┤ ├──────────────────────────────────────────┤
│ 🤖 1. Telegram Emergency Bot Webhook      │ │ 🗺️ Live SOS Map: Giám sát tọa độ cứu hộ  │
│ 💬 2. Zalo ZNS Official API Notification   │ │ 🪪 KYC Manager: Duyệt CCCD 2 mặt         │
│ 📱 3. Twilio SMS Gateway (GSM fallback)   │ │ 📡 Omnichannel Console: Giám sát phát tin│
│ 📞 4. Voice Auto-Call Level 4 (TTS Speech)│ │ 📢 Disaster Broadcast: Phát tin bão lũ   │
│                                           │ │ 📈 30-Day Health & Incident Analytics    │
└───────────────────────────────────────────┘ └──────────────────────────────────────────┘
```

---

## 📱 CHI TIẾT 5 PHÂN HỆ GIAO DIỆN & TÍNH NĂNG ỨNG DỤNG DI ĐỘNG

Ứng dụng di động SafeSolo được phát triển hoàn chỉnh trên nền tảng **Flutter**, thiết kế theo tiêu chuẩn công thái học cao cấp với ngôn ngữ hoàn toàn **Thuần Việt**, gần gũi và ấm áp:

### 3.1. Tab 1: Giao diện Điểm danh & Quả cầu An toàn (Safety Orb)
* **Quả cầu An toàn Tương tác (Safety Orb):** Vòng hào quang phát sáng đổi màu sinh động theo thời gian thực (Xanh ngọc: Đang an toàn; Vàng: Sắp tới hạn; Đỏ: Quá hạn điểm danh). Chạm vào Quả cầu mở hộp thoại điểm danh kèm 4 mức tâm trạng (*Vui vẻ, Bình an, Hơi mệt, Cần lưu ý*).
* **Đồng hồ Đếm ngược Sinh tồn (Dead-man's Countdown):** Đếm ngược định dạng `HH:mm:ss` tới hạn chót an toàn, hiển thị giờ điểm danh cuối cùng và biểu tượng cảm xúc.
* **Tác vụ Thói quen Nhanh (Routine Quick Actions):**
  - `⏰ Hoãn 30p`: Cho phép lùi thời gian điểm danh thêm 30 phút khi đang bận công việc hoặc nghỉ ngơi.
  - `📷 Khoảnh khắc`: Gửi nhanh thông điệp an tâm và ghi chú ngắn kèm trạng thái bình an.
  - `💊 Đã uống thuốc`: Ghi nhận thói quen dùng thuốc đúng giờ và cập nhật trạng thái an toàn.
* **Thẻ Người bảo hộ Trực tuyến:** Hiển thị trực quan người giám hộ đại diện gia đình (`Mẹ Lan - Người thân`), kèm phần trăm pin thiết bị và trạng thái kết nối mạng thời gian thực.
* **Bản tin Thiên tai Khẩn cấp Trực tiếp (Live Disaster Alert):** Tự động nhận diện vị trí và hiển thị bản tin cảnh báo thời gian thực từ Ban chỉ huy 115/114 (Ví dụ: Cảnh báo sạt lở đất đá & lũ quét Đèo Prenn KM 226), cung cấp lộ trình di chuyển an toàn và nút mở bản đồ sơ tán.
* **Thẻ Trợ lý SoloCare AI 24/7:** Truy cập nhanh trợ lý sơ cứu khẩn cấp với mô tả thuần Việt *"Sơ cứu · Dùng thuốc · Trấn an tức thì"*.

---

### 3.2. Tab 2: Quỹ đạo Thân yêu Alive Circle (The Orbit & Night Shield)
* **Nghi thức Bình an & Khóa đêm (Night Shield):** Thanh công cụ kích hoạt rào chắn bảo vệ ban đêm chỉ với 1 chạm trước khi đi ngủ, tự động chuyển điện thoại vào khung giờ yên tĩnh và kích hoạt cảm biến giám sát ngầm.
* **Bản đồ Quỹ đạo An tâm (The Orbit Visualizer):** Mô phỏng mối gắn kết gia đình dưới dạng hệ quỹ đạo vũ trụ sinh động: người dùng đứng ở trung tâm, các thành viên thân yêu xoay quanh theo từng quỹ đạo riêng biệt với trạng thái sinh tồn cụ thể (*Ở nhà, Đi đường, Đang ngủ, Chạm để đồng điệu*).
* **Buồng lái Hộ tống Ảo (Live Safety Cockpit):** Giám sát trực tiếp lộ trình của người thân đang di chuyển ngoài đường:
  - Hiển thị điểm đến (Ví dụ: *Phòng trọ Linh Cầu Giấy*), thời gian dự kiến đến và khoảng cách còn lại.
  - 3 chỉ số buồng lái thời gian thực: Độ ồn môi trường (`42 dB`), Mức pin an toàn (`38%`), Vận tốc phương tiện (`26 km/h`).
  - Phím gọi `Bộ đàm nhanh` và chế độ `Cùng ngắm nhìn` đồng hành từ xa.
* **Bưu thiếp Bình an 24h (AI Safety Capsule):** Bưu thiếp tóm tắt hành trình sống an toàn mỗi ngày, ghi nhận số bước chân, trạng thái sinh tồn và gửi năng lượng bình an cho người thân.

---

### 3.3. Tab 3: Hộp thư Tin nhắn & Bộ đàm Cứu nguy (Messenger & PTT)
* **Phím tắt Cứu nguy Đầu trang:**
  - `Bộ đàm PTT`: Kênh thoại tức thì kết nối trực tiếp hai chiều như máy bộ đàm chuyên dụng.
  - `Gọi thoát hiểm`: Kích hoạt cuộc gọi ngụy trang để thoát khỏi các tình huống khẩn cấp, bị đeo bám hoặc quấy rối.
* **Phân luồng Hộp thư Thông minh:**
  - `GIA ĐÌNH`: Luồng cập nhật thông báo điểm danh và trò chuyện an tâm thường nhật.
  - `HIỆP SĨ HỖ TRỢ`: Kênh liên lạc trực tiếp với tình nguyện viên cứu hộ, hiển thị mức pin và phím gọi 115.
  - `CỘNG ĐỒNG ALIVE CIRCLE`: Nơi tiếp nhận các lời chúc bình an và tin tức an toàn khu vực.

---

### 3.4. Tab 4: Mạng lưới Hiệp sĩ Cứu hộ Cộng đồng (Heroes Network)
* **Thẻ Hiệp sĩ Đã Xác thực Danh tính:** Xác nhận tài khoản đã được kiểm chứng thông tin định danh đầy đủ, mở quyền truy cập vào **BÀN TÁC CHIẾN**.
* **Chế độ Tác chiến Hiệp sĩ [SẴN SÀNG]:** Tích hợp Radar quét tọa độ SOS trong bán kính 3km, HUD cứu hộ dẫn đường hiện trường, Bộ đàm PTT và Thẻ định danh cứu hộ.
* **Thẻ Hiệp sĩ Tiêu biểu & Bảng vàng Vinh danh:** Xếp hạng các tình nguyện viên hỗ trợ tích cực nhất trong khu vực, hiển thị số lần cứu trợ, điểm đánh giá uy tín (4.9⭐) và khoảng cách địa lý. Cho phép nạn nhân gửi lời cảm ơn và đánh giá sau khi tiếp cứu thành công.

---

### 3.5. Tab 5: Cài đặt Hệ thống & Thiết bị Đeo Thông minh (Settings)
* **Hạn Điểm Danh An Toàn:** Thanh trượt trực quan cho phép tùy chỉnh chu kỳ đếm ngược từ 1 giờ đến 72 giờ (mặc định 12h/lần).
* **Khung giờ Yên tĩnh (Quiet Hours):** Cấu hình khung giờ ngủ (23:00 - 06:00) để không làm phiền ban đêm.
* **Chế độ Nghỉ phép (Vacation Mode):** Tạm dừng đếm ngược khi đi du lịch hoặc có người thân ở bên cạnh.
* **Cảm biến & Tự động hóa:** Tích hợp đếm bước chân, tính lượng calo tiêu hao, phát hiện té ngã và kết nối đồng hồ thông minh Wear OS.
* **Cấu hình Địa chỉ Máy chủ Linh hoạt:** Cho phép chuyển đổi URL máy chủ khi kiểm thử thực tế trên nhiều mạng khác nhau.

---

## ⌚ CÁC PHÂN HỆ NỀN TẢNG MỞ RỘNG TRONG HỆ SINH THÁI

### 4.1. Thiết bị Đeo Thông minh Wear OS (Samsung Galaxy Watch 5)
* **Giao thức Chuẩn hóa SafeSolo Smartwatch Protocol (SSWP v1.0):** Giao tiếp hai chiều với điện thoại qua Bluetooth LE / Wi-Fi Socket, độ trễ $< 200\text{ ms}$.
* **7 Màn hình Tròn One UI Watch Độc lập:**
  1. `WatchScreen.dashboard`: Màn hình chính hiển thị giờ, nhịp tim, SpO2, bước chân và trạng thái kết nối.
  2. `WatchScreen.checkin`: Chạm 1 chạm để điểm danh an toàn tức thì từ cổ tay.
  3. `WatchScreen.warning`: Cảnh báo tiền báo động rung phản hồi khi phát hiện chỉ số bất thường.
  4. `WatchScreen.sos`: Màn hình đếm ngược 30 giây hủy báo động trước khi tự động bắn tin cứu hộ.
  5. `WatchScreen.health`: Ma trận chỉ số PPG và IMU thời gian thực.
  6. `WatchScreen.medical`: Hiển thị nhóm máu và thông tin cấp cứu trực quan trên mặt đồng hồ.
  7. `WatchScreen.settings`: Điều chỉnh độ nhạy té ngã, ngưỡng nhịp tim và rung xúc giác.
* **Phím cứng Hardware SOS & Tìm thiết bị hai chiều:** Nhấn giữ phím vật lý trên đồng hồ để phát báo động khẩn cấp; hỗ trợ rung chuông tìm đồng hồ từ điện thoại và ngược lại.

---

### 4.2. Cloud Backend & Micro-Workers Engine (Node.js • Express • MongoDB)
* **Xác thực Đa phương thức:** Đăng nhập an toàn qua Số điện thoại OTP, Google OAuth / Gmail OTP, và liên kết tài khoản Telegram Bot cá nhân.
* **Động cơ Socket.IO Đa kênh:** Đồng bộ tức thời vị trí GPS, nhịp tim, sự kiện té ngã giữa Mobile App, Smartwatch và Web Admin Portal.
* **Deadman Background Worker:** Lập trình định kỳ quét kiểm tra hạn điểm danh của từng người dùng; tự động kích hoạt cảnh báo cấp độ 1 (nhắc nhở qua Push/SMS) và cấp độ 2 (phát tin cứu hộ) khi quá hạn.
* **Duress & Stealth Worker:** Phân tích mã PIN ngụy trang, kích hoạt quy trình cứu hộ âm thầm mà không hiển thị bất kỳ dấu hiệu nào trên màn hình nạn nhân.
* **Truy vấn Trắc địa Haversine:** Tìm kiếm và xếp hạng các Hiệp sĩ cứu hộ lân cận nạn nhân trong phạm vi $1 - 5\text{ km}$ theo thời gian thực.
* **Bảo mật AES-256 GCM:** Mã hóa toàn bộ dữ liệu thẻ Căn cước công dân và hồ sơ y tế nhạy cảm trước khi lưu vào MongoDB.

---

### 4.3. Trung tâm Điều phối Web Admin (React 18 / Vite / TanStack) & Động cơ Bán Tự Động HITL
* **Hệ thống Điều phối Bán Tự Động HITL (Human-in-the-Loop Semi-Autonomous Dispatch Engine):**
  - **Tự động hóa phản ứng mili-giây:** Phân loại nguy cơ khẩn cấp (P1 Critical, P2 Urgent, P3 Monitoring), quét 3 Hiệp sĩ SafeSolo lân cận trong bán kính $< 1\text{ km}$, và gợi ý bệnh viện cấp cứu gần nhất.
  - **Bộ đếm ngược an toàn (Grace Period 30s Countdown):** Khi có sự cố nguy kịch P1, màn hình chớp đỏ và đếm ngược 30 giây:
    + 🔴 `[HỦY / BÁO ĐỘNG GIẢ]`: Chặn phát lệnh tức thì, lưu lý do và mã băm SHA-256 để chống lãng phí nguồn lực công.
    + 🟢 `[DUYỆT ĐIỀU PHỐI NGAY]`: Bỏ qua thời gian chờ 30 giây, phát lệnh tức thì đến đội cứu hộ.
    + 🟡 `[TẠM DỪNG / TIẾP TỤC]`: Đóng băng bộ đếm ngược để xác minh thêm hoặc đổi đội cứu hộ.
    + ⚡ `[FAIL-SAFE AUTO-ESCALATION]`: Nếu hết 30 giây không phản hồi, hệ thống tự động kích hoạt cứu hộ Tier 2 gửi tin khẩn cấp.
* **Phát sóng Cảnh báo Thiên tai & Vùng nguy hiểm (Disaster Broadcast & Danger Geofence):** Cho phép ban chỉ huy vẽ vùng nguy hiểm và phát sóng cảnh báo lũ lụt, sạt lở trực tiếp đến toàn bộ cư dân trong khu vực.
* **Bản đồ Cứu hộ Thời gian thực (Live SOS Map):** Tương tác cao qua MapLibre GL, hiển thị tâm chấn vụ việc, lộ trình di chuyển của nạn nhân và vị trí các hiệp sĩ phản ứng nhanh.
* **Bảng điều khiển Giám sát Đa kênh (Omnichannel Live Console):** Theo dõi 4 luồng tin cứu hộ đồng thời: Telegram, Zalo ZNS, Twilio SMS và Voice Auto-Call.
* **Hộp đen Kiểm toán Bất biến (Cryptographic SHA-256 Audit Trail):** Lưu vết toàn bộ lịch sử thao tác của AI và Điều phối viên không thể tẩy xóa phục vụ đối soát pháp lý.

---

## 🤖 TRỢ LÝ KHẨN CẤP SOLOCARE AI & BỘ CÔNG CỤ LIÊN LẠC TÁC CHIẾN

### SoloCare AI First Aid Companion
* **Mô hình Trí tuệ Nhân tạo Siêu tốc:** Tích hợp mô hình ngôn ngữ lớn tốc độ cao trên nền tảng đám mây Groq Cloud với thời gian phản hồi cực nhanh ($< 1\text{ giây}$).
* **Giao diện Thuần Việt Thân thiện:** Đóng vai trò là *"Trợ lý 24/7"* chuyên trách sơ cứu, hỗ trợ vết thương, dị ứng thuốc và trấn an tâm lý khẩn cấp mà không lộ các thông số kỹ thuật khô cứng.
* **Kịch bản Sơ cứu Tức thời 1-Chạm:** Các thẻ gợi ý thông dụng cho người sống một mình:
  - 🩹 **Đứt tay chảy máu**: Quy trình cầm máu và băng bó chuẩn vô trùng.
  - 🔥 **Bỏng bô xe máy / Bỏng nhiệt**: Hạ nhiệt bằng nước mát, chống phồng rộp.
  - 💊 **Đau bụng / Sốt cao / Dị ứng thuốc**: Kiểm tra phản ứng phụ và liều dùng thông thường.
  - 🧘 **Trấn an hoảng loạn (Luyện thở 4-7-8)**: Hướng dẫn thở sâu điều hòa nhịp tim.
* **Metronome Ép tim CPR Chuẩn Y khoa:** Nhịp đếm âm thanh và rung haptic tần số $100 - 120\text{ BPM}$ theo tiêu chuẩn AHA, hướng dẫn duy trì tốc độ ép tim chuẩn xác khi sơ cứu ngừng tim.
* **Nút Quay số Khẩn cấp 115:** Tích hợp trực tiếp trên thanh tiêu đề của bảng trợ lý.

### Walkie-Talkie Push-to-Talk (PTT)
* **Bộ đàm Giọng nói Bán song công (Half-Duplex):** Nhấn giữ phím PTT để thu âm và phát tin nhắn giọng nói tức thì đến người bảo hộ; buông tay để tự động gửi đi.
* **Tối ưu Băng thông:** Nén âm thanh siêu nhẹ, hoạt động ổn định ngay cả trên mạng 3G/4G yếu hoặc chập chờn.

### Cuộc gọi Thoát hiểm Giả lập (Fake Escape Call)
* **Kịch bản Giải cứu Tinh vi:** Cho phép lên lịch cuộc gọi giả tới máy mình sau 0s (tức thì), 10s, 30s hoặc 1 phút để lịch sự rời khỏi cuộc họp khó chịu, buổi hẹn hò nguy hiểm hoặc tình huống bị đeo bám.
* **Giao diện & Âm thanh Chân thực:** Mô phỏng hoàn hảo cuộc gọi đến của Android/iOS, phát chuông rung haptic liên tục kèm kịch bản âm thanh đối thoại tự động (*Sếp gọi gấp, Bác sĩ gọi báo kết quả, Bạn trọ nhờ mở cửa*).

---

## ⚡ GIẢI PHÁP VẬN HÀNH 24/24 & BÁO CÁO 1 THÁNG TRÊN 5 THIẾT BỊ ĐA MẠNG

Để thực hiện kiểm thử và ghi nhận báo cáo thực nghiệm liên tục trong **30 ngày (1 tháng)** trên **5 thiết bị điện thoại thật** sử dụng **nhiều mạng khác nhau** (4G Viettel, 4G VinaPhone, 4G MobiFone, Wi-Fi gia đình, Wi-Fi cơ quan):

```
                      ┌────────────────────────────────────────┐
                      │    CLOUD BACKEND / PUBLIC HTTPS IP     │
                      │  (VPS Cloud / Cloudflare Tunnel / VPN) │
                      └───────────────────▲────────────────────┘
                                          │
       ┌──────────────────┬───────────────┴──────────────┬──────────────────┐
       │                  │                              │                  │
 📱 Máy 1: Viettel 4G  📱 Máy 2: VinaPhone 4G     📱 Máy 3: Wi-Fi Nhà   📱 Máy 4, 5: Công ty
 ├── Foreground Service 24/7 (Sticky Ongoing Notification)
 ├── Quyền Ignore Battery Optimizations (Bypass Android Doze)
 ├── Cấu hình Server URL linh hoạt qua UI Cài đặt
 └── Tự động lưu trữ ngoại tuyến và đồng bộ dữ liệu khi có sóng trở lại
```

1. **Dịch vụ Tiền cảnh Bất tử (Android Foreground Service):** Khởi chạy tiến trình chạy ngầm với thông báo ghim cố định, ngăn Android giải phóng bộ nhớ khi tắt màn hình.
2. **Vượt qua Chế độ Ngủ sâu (Bypass Android Doze Mode):** Tích hợp quyền `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, cấp quyền không giới hạn pin chỉ với 1 chạm.
3. **Cấu hình Máy chủ Linh hoạt (Multi-Network Server Config):** Trường cấu hình máy chủ trực tiếp trong màn hình Cài đặt cho phép trỏ ứng dụng về Domain HTTPS, Cloudflare Tunnel hoặc ngrok khi thử nghiệm ngoài đời thực.
4. **Cơ chế Xuất Báo cáo Thực nghiệm 1 Tháng (30-Day Export):** Dịch vụ `HealthReportExportService` trích xuất nhịp tim trung bình, nồng độ oxy $SpO_2$, số bước chân, số ca kích hoạt cảnh báo và tỷ lệ tuân thủ điểm danh ra định dạng **Excel (.xlsx)**, **PDF** và **CSV**.

---

## 🧮 13 THUẬT TOÁN AI, DSP & TOÁN HỌC CỐT LÕI

| STT | Thuật toán | Vị trí cài đặt mã nguồn | Mục đích & Ý nghĩa Kỹ thuật | Công thức Toán học & Ngưỡng Kích hoạt |
| :---: | :--- | :--- | :--- | :--- |
| **1** | **Bộ lọc thông dải Butterworth bậc 2** | `AiSignalProcessor.aiFilterPPG` | Khử trôi đường nền và triệt tiêu nhiễu điện lưới trên tín hiệu PPG | Dải thông $0.5 - 5.0\text{ Hz}$ ($30 - 300\text{ BPM}$):<br>$$H(s) = \frac{1}{1 + \sqrt{2}\left(\frac{s}{\omega_c}\right) + \left(\frac{s}{\omega_c}\right)^2}$$ |
| **2** | **Bộ lọc Trung bình Trượt (Moving Average)** | `AiSignalProcessor.smoothPPG` | Làm mượt dao động ngẫu nhiên tần số cao | Cửa sổ trượt $N = 5$ mẫu:<br>$$y[n] = \frac{1}{N} \sum_{k=0}^{N-1} x[n-k]$$ |
| **3** | **Dò đỉnh Thích nghi Động học (Adaptive Peak Detect)** | `AiSignalProcessor.detectHeartRate` | Tính nhịp tim BPM chính xác, chống đếm trùng sóng phản xạ | Ngưỡng động $V_{th} = \mu + 0.6\sigma$; Thời gian trơ sinh học $T_{refractory} = 320\text{ ms}$ |
| **4** | **Tỷ số Quang học Beer-Lambert (Ratio-of-Ratios)** | `AiSignalProcessor.calculateSpO2` | Đo nồng độ oxy bão hòa trong máu mao mạch không xâm lấn | $$R = \frac{AC_{red}/DC_{red}}{AC_{ir}/DC_{ir}},\quad SpO_2 = 110 - 25R$$ |
| **5** | **Vector Gia tốc Tổng hợp (Kinematic SVM)** | `AiSignalProcessor.calculateSVM` | Bất biến với góc xoay thiết bị, nhận diện va đập chấn thương | $$SVM = \sqrt{a_x^2 + a_y^2 + a_z^2} > 2.5g$$ |
| **6** | **Góc Nghiêng Cơ thể (Body Tilt Angle)** | `AiSignalProcessor.calculateTiltAngle` | Xác định tư thế nằm bất động trên mặt sàn sau cú ngã | $$\theta = \arccos\left(\frac{a_z}{SVM}\right) \times \frac{180^\circ}{\pi} > 60^\circ$$ |
| **7** | **Bộ phân loại SVM Tuyến tính (Linear SVM)** | `AiSignalProcessor.classifyFallSVM` | Phân biệt cú ngã thật với các hoạt động thường ngày | Hàm quyết định siêu phẳng:<br>$$f(\vec{x}) = \text{sign}(\mathbf{w}^T \vec{x} + b)$$ |
| **8** | **Chuỗi Thời gian Lắc máy Khẩn cấp (Shake-to-SOS)** | `AiSignalProcessor.detectShakeGesture` | Kích hoạt báo động ngầm khi bị cướp giật hoặc khống chế | Cửa sổ trượt $2.0\text{s}$, ghi nhận $\ge 4$ lần đảo chiều gia tốc biên độ $> 18\text{ m/s}^2$ |
| **9** | **Điểm Rủi ro Sinh tồn Đa biến (Survival Risk Score)** | `AiSignalProcessor.calculateSurvivalRiskScore` | Đánh giá mức độ nguy kịch để phân luồng xe cấp cứu | Thang điểm phi tuyến tính $0 - 100$ kết hợp BPM, $SpO_2$, mức pin và thời gian bất động |
| **10** | **Khoảng cách Trắc địa Haversine** | `backend/src/lib/utils.js` | Tìm kiếm Hiệp sĩ cứu hộ gần nhất trên bề mặt hình cầu Trái đất | $$d = 2R \arcsin\left(\sqrt{\sin^2\frac{\Delta\phi}{2} + \cos\phi_1\cos\phi_2\sin^2\frac{\Delta\lambda}{2}}\right)$$ |
| **11** | **Nhận diện Khẩu lệnh Kêu cứu (Keyword Spotting)** | `AiSignalProcessor.evaluateVoiceDistress` | Phát hiện tiếng kêu cứu rảnh tay (*"Cứu tôi với"*) khi kẹt tay | Trích xuất 13 dải phổ tần MFCC kết hợp mô hình phân loại Tiny-CNN on-device |
| **12** | **Bộ lọc Biến thiên Khí áp (Barometer Altitude)** | Sensor Fusion Engine | Phát hiện độ cao rơi tự do khi gặp tai nạn nhà cao tầng | Vận tốc thẳng đứng $v_z = \frac{dh}{dt} > 5\text{ m/s}$ kết hợp $SVM > 3.0g$ |
| **13** | **Biến thiên Nhịp tim (HRV) & Dự đoán Đột quỵ / AFib Sớm** | `AiSignalProcessor.calculateHrvMetrics` & `evaluateStrokeCardiacRisk` | Phân tích biến thiên R-R IBI, dự đoán sớm nguy cơ đột quỵ và rung nhĩ trước 15-30 phút | $$RMSSD = \sqrt{\frac{1}{N-1}\sum \Delta RR_i^2},\quad pNN50 > 30\% \land SDNN < 25\text{ ms}$$ |

---

## 📡 CƠ CHẾ ĐIỀU PHỐI CỨU HỘ ĐA KÊNH (OMNICHANNEL DISPATCH)

```
                               ┌───────────────────┐
                               │   SOS ACTIVATED   │
                               └─────────┬─────────┘
                                         │
        ┌──────────────────┬─────────────┴─────────────┬──────────────────┐
        ▼                  ▼                           ▼                  ▼
┌───────────────┐  ┌───────────────┐           ┌───────────────┐  ┌───────────────┐
│  TELEGRAM BOT │  │   ZALO ZNS    │           │  TWILIO SMS   │  │ VOICE CALL L4 │
├───────────────┤  ├───────────────┤           ├───────────────┤  ├───────────────┤
│ Gửi tin định  │  │ Gửi tin nhắn  │           │ Bắn SMS văn   │  │ Gọi điện trực │
│ dạng Markdown │  │ chăm sóc ZNS  │           │ bản tới danh  │  │ tiếp tới máy  │
│ kèm link Live │  │ chính thức có │           │ bạ bảo hộ     │  │ người thân và │
│ Google Maps & │  │ tích xanh qua │           │ qua cổng GSM  │  │ phát giọng đọc│
│ chỉ số y tế   │  │ số điện thoại │           │ quốc tế       │  │ vị trí tức thì│
└───────────────┘  └───────────────┘           └───────────────┘  └───────────────┘
```

1. **Telegram Emergency Bot Webhook:** Bắn bản tin cứu hộ kèm nút bấm mở trực tiếp Google Maps tọa độ nạn nhân vào Group Cứu hộ tác chiến.
2. **Zalo ZNS (Zalo Notification Service):** Gửi thông báo khẩn cấp có bản quyền qua số điện thoại Zalo của Người bảo hộ.
3. **Twilio SMS Gateway:** Phát tin nhắn SMS truyền thống đến toàn bộ số điện thoại trong danh bạ bảo hộ ngay cả khi người nhận không có Internet.
4. **Voice Auto-Call Level 4 (Tổng đài Gọi Tự động):** Tự động gọi điện thoại khẩn cấp tới Người bảo hộ Ưu tiên 1 và phát giọng đọc Text-to-Speech (TTS) thông báo vị trí và loại sự cố của nạn nhân.

---

## 🗄️ CẤU TRÚC CƠ SỞ DỮ LIỆU (MONGODB COLLECTIONS)

* **`users`:** Thông tin tài khoản, mật mã băm bcrypt, tọa độ địa lý mới nhất (GeoJSON Point), trạng thái KYC, danh sách Người bảo hộ phân cấp ưu tiên, cấu hình Khung giờ yên tĩnh (*quietHoursStart / quietHoursEnd*).
* **`emergencylogs`:** Nhật ký các ca SOS, mức độ nghiêm trọng, kinh độ/vĩ độ, trạng thái ca cứu hộ (*pending, assigned, resolved*), danh sách Hiệp sĩ đã tiếp nhận.
* **`devicesignals`:** Lưu trữ lịch sử chuỗi thời gian dữ liệu cảm biến từ Samsung Galaxy Watch 5 ($SpO_2$, $BPM$, $SVM$, gia tốc 3 trục X/Y/Z).
* **`alertevents`:** Sự kiện cảnh báo phát sinh (té ngã chấn thương, trễ hạn check-in, còi hú báo động, ngụy trang cưỡng bức Duress).
* **`checkins` / `checkinhistories`:** Lịch sử các lần điểm danh an toàn, chỉ số tâm trạng (*mood*), loại hình thói quen, tệp ghi âm giọng nói đính kèm.
* **`disasteralerts`:** Dữ liệu bản tin thiên tai, bão lũ, sạt lở đất đá được ban hành từ Ban chỉ huy cứu hộ khẩn cấp 115/114.
* **`hazardreports`:** Báo cáo hiểm họa, tai nạn giao thông và sự cố hạ tầng do cộng đồng người dùng gửi lên.
* **`chats` & `messages`:** Tin nhắn trao đổi, hình ảnh hiện trường, tệp âm thanh Walkie-Talkie giữa nạn nhân, người bảo hộ và hiệp sĩ cứu trợ.
* **`kycrequests`:** Dữ liệu duyệt thẻ Căn cước công dân (ảnh CCCD mặt trước, mặt sau, số định danh, ngày cấp, trạng thái duyệt).
* **`auditlogs`:** Dấu vết kiểm toán an toàn thông tin toàn hệ thống (ghi nhận nhật ký truy cập bất biến phục vụ đối soát).

---

## 📸 BỘ SƯU TẬP ẢNH CHỤP THỰC TẾ CHỨC NĂNG (DEMO SCREENSHOTS GALLERY)

> 💡 **Ma trận kiểm thử tương tác toàn bộ chức năng & màn hình:** Xem chi tiết tại [**`docs/TEST_CASE_MATRIX_INTERACTIVE.html`**](docs/TEST_CASE_MATRIX_INTERACTIVE.html) và [**`docs/KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.md`**](docs/KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.md).  
> Toàn bộ ảnh chụp thực tế đã được chuẩn hóa độ phân giải cao và lưu trữ trong thư mục [`docs/screenshots/`](docs/screenshots/).

### A. Giao diện Ứng dụng Di động SafeSolo (Flutter Mobile App - 29 Màn hình)

| 1. Bảng điều khiển & SOS | 2. Quỹ đạo Alive Circle | 3. Hộ tống Live Journey |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_05_home_dashboard.png" width="240px" alt="Home Dashboard" /> | <img src="docs/screenshots/app_06_circle_orbit.png" width="240px" alt="Circle Orbit" /> | <img src="docs/screenshots/app_07_live_journey.png" width="240px" alt="Live Journey" /> |

| 4. Trung tâm Sức khỏe Sinh trắc | 5. Ghép đôi Galaxy Watch 5 | 6. Băng thử nghiệm Cảm biến Ảo |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_08_health_vitals_hub.png" width="240px" alt="Health Hub" /> | <img src="docs/screenshots/app_09_smartwatch_companion.png" width="240px" alt="Smartwatch Companion" /> | <img src="docs/screenshots/app_10_watch_simulator.png" width="240px" alt="Watch Simulator" /> |

| 7. Thẻ Y tế Màn hình khóa 115 | 8. Trợ lý Sơ cứu & Máy đếm CPR | 9. Bản đồ Tác chiến Cứu hộ SOS |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_12_lockscreen_medical.png" width="240px" alt="Lockscreen Medical" /> | <img src="docs/screenshots/app_13_first_aid_guide.png" width="240px" alt="SoloCare First Aid" /> | <img src="docs/screenshots/app_14_sos_interactive_map.png" width="240px" alt="SOS Tactical Map" /> |

| 10. Radar Phòng hộ Cộng đồng | 11. Báo cáo Tai nạn Hiện trường | 12. Mạng lưới Hiệp sĩ Cứu nạn |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_15_community_radar.png" width="240px" alt="Community Radar" /> | <img src="docs/screenshots/app_17_accident_report.png" width="240px" alt="Accident Report" /> | <img src="docs/screenshots/app_19_heroes_network.png" width="240px" alt="Heroes Network" /> |

| 13. Ngụy trang Máy tính & Mã ngầm | 14. Cuộc gọi Giải vây Khẩn cấp | 15. Két An toàn Hộp đen TimeMark |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_21_stealth_calculator.png" width="240px" alt="Stealth Calculator" /> | <img src="docs/screenshots/app_22_fake_call_screen.png" width="240px" alt="Fake Incoming Call" /> | <img src="docs/screenshots/app_23_safety_vault.png" width="240px" alt="Safety Vault" /> |

| 16. Hộp thư & Bộ đàm PTT | 17. Sandbox Phòng thủ Luận văn | 18. Sổ tay Hướng dẫn Chi tiết |
| :---: | :---: | :---: |
| <img src="docs/screenshots/app_24_messenger_walkie_talkie.png" width="240px" alt="Messenger PTT" /> | <img src="docs/screenshots/app_28_defense_demo_sandbox.png" width="240px" alt="Defense Sandbox" /> | <img src="docs/screenshots/app_29_app_user_guide.png" width="240px" alt="User Guide" /> |

---

### B. Giao diện Đồng hồ Thông minh Samsung Galaxy Watch 5 (Wear OS Smartwatch - 7 Màn hình)

| 1. Mặt Đồng Hồ (Watch Face) | 2. Bảng Đếm Ngược (Dashboard) | 3. Điểm Danh Tâm Trạng (Check-in) |
| :---: | :---: | :---: |
| <img src="docs/screenshots/watch_01_face.png" width="200px" alt="Watch Face" /> | <img src="docs/screenshots/watch_02_dashboard.png" width="200px" alt="Watch Dashboard" /> | <img src="docs/screenshots/watch_03_checkin.png" width="200px" alt="Watch Checkin" /> |

| 4. Cảnh Báo Sắp Hạn (Warning) | 5. Báo Động Khẩn Cấp (Active SOS) | 6. Giám Sát Nhịp Tim (Health) | 7. Thẻ Y Tế Cổ Tay (Medical ID) |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/watch_04_warning.png" width="180px" alt="Watch Warning" /> | <img src="docs/screenshots/watch_05_sos.png" width="180px" alt="Watch Active SOS" /> | <img src="docs/screenshots/watch_06_health.png" width="180px" alt="Watch Health" /> | <img src="docs/screenshots/watch_07_medical.png" width="180px" alt="Watch Medical" /> |

---

### C. Giao diện Trung tâm Điều phối Web Admin (Web Admin Dispatch Portal - 9 Màn hình)

| 1. Bản đồ Cứu hộ Thời gian thực (Live Map SOS) | 2. Điều khiển Viễn thông Galaxy Watch 5 |
| :---: | :---: |
| <img src="docs/screenshots/01_live_map_dispatch.png" width="480px" alt="Live Map" /> | <img src="docs/screenshots/02_galaxy_watch_simulator.png" width="480px" alt="Watch Telemetry" /> |

| 3. Điều phối Cứu hộ Đa kênh (Omnichannel Console) | 4. Quản lý & Phê duyệt Danh tính KYC CCCD |
| :---: | :---: |
| <img src="docs/screenshots/03_omnichannel_dispatch.png" width="480px" alt="Omnichannel" /> | <img src="docs/screenshots/04_kyc_verification.png" width="480px" alt="KYC Verification" /> |

| 5. Quản trị Danh bạ & Mạng lưới Người giám hộ | 6. Thống kê & Phân tích Sự cố 30 Ngày (SLA) |
| :---: | :---: |
| <img src="docs/screenshots/05_users_guardians.png" width="480px" alt="Users and Guardians" /> | <img src="docs/screenshots/06_analytics_revenue.png" width="480px" alt="Analytics and SLA" /> |

---

## 🚀 HƯỚNG DẪN CÀI ĐẶT & VẬN HÀNH TỪNG BƯỚC

### 1. Chuẩn bị Môi trường
* **Flutter SDK:** Version $\ge 3.24.0$ (kênh stable)
* **Node.js:** Version $\ge 18.x$ hoặc $20.x$ (LTS khuyến nghị)
* **MongoDB:** Bản cài đặt cục bộ (cổng 27017) hoặc chuỗi kết nối MongoDB Atlas URI
* **Android Studio & SDK:** Android SDK Platform API 34+ (hỗ trợ Android 8.0 đến Android 14+)

---

### 2. Khởi chạy Nhanh qua Docker Compose
```bash
# Khởi chạy trọn gói Backend + MongoDB + Redis thông qua file script tiện ích:
run_docker_backend.bat

# Hoặc khởi chạy thủ công bằng Docker Compose:
cd backend
docker-compose up -d --build
```

---

### 3. Khởi chạy Thủ công Từng Phân hệ

#### A. Khởi chạy Backend Server (Node.js • Express • MongoDB)
```bash
# 1. Di chuyển vào thư mục backend
cd backend

# 2. Cài đặt các thư viện phụ thuộc
npm install

# 3. Tạo file cấu hình môi trường .env (sao chép từ .env.example)
copy .env.example .env

# 4. Khởi động máy chủ backend (lắng nghe trên cổng 4000)
npm start
# Hoặc chế độ dev tự reload:
npm run dev

# Máy chủ backend sẵn sàng tại: http://localhost:4000
```

> [!IMPORTANT]
> **Lưu ý quan trọng cho Máy ảo Android Emulator:**
> Để ứng dụng trên máy ảo Android kết nối trực tiếp đến backend máy tính mà không bị tường lửa chặn, bạn hãy mở một terminal và chạy lệnh:
> ```bash
> adb reverse tcp:4000 tcp:4000
> ```
> Ứng dụng đã được tích hợp sẵn quyền `android:usesCleartextTraffic="true"` và `<uses-permission android:name="android.permission.INTERNET" />` để liên lạc thông suốt.

#### B. Khởi chạy Trung tâm Điều phối Web Admin (React 19 • TanStack Start • Vite)
```bash
cd web-admin
npm install
npm run dev

# Cổng truy cập Web Admin cục bộ: http://localhost:5173
# Hoặc truy cập trực tiếp bản triển khai 24/7 trên Microsoft Azure:
# https://safesolo-102342.eastasia.cloudapp.azure.com
```

#### C. Khởi chạy Ứng dụng Di động SafeSolo (Flutter Mobile)
```bash
flutter pub get
flutter run -d android
# Hoặc chạy script tự động:
run_safesolo_android.bat
```

#### D. Khởi chạy Ứng dụng Đồng hồ Samsung Galaxy Watch 5 (Wear OS)
```bash
flutter run -d <wear-os-device-id> --route /wear-os
```

---

## 🧪 HỆ THỐNG KIỂM THỬ TỰ ĐỘNG & CHẤT LƯỢNG MÃ NGUỒN

Dự án được kiểm chứng toàn diện với **457/457 ca kiểm thử tự động PASS (100%)** và **245 kịch bản kiểm thử đặc tả chi tiết**:

### 1. Kiểm thử Tự động Ứng dụng Di động & Đồng hồ (`flutter test` — 372/372 PASS trên 65 tệp)
```bash
flutter test
```
### 2. Kiểm thử Tự động Máy chủ Backend (`npm test` — 13 bộ Nhóm 29–43 / 85/85 PASS)
```bash
cd backend && npm test
```
### 3. Kiểm thử Chịu tải Máy chủ (Grafana k6) & Build Production Web Admin
```bash
cd web-admin && npm run build   # 2.792 modules, 0 lỗi TypeScript
# Bộ kịch bản chịu tải Grafana k6 nằm tại: backend/tests/k6/ (p95 = 84,5 ms @ 100 VUs)
```

---

## 📂 CẤU TRÚC MÃ NGUỒN DỰ ÁN

```
SafeSolo/
├── .github/workflows/               # CI/CD: Flutter, Backend Node 20, Deploy Azure 24/7, GitHub Pages
├── android/                         # Mã nguồn gốc Android Kotlin (Foreground Service, SMS GSM, Còi 115dB, BLE, NFC)
├── assets/models/                   # 03 mô hình Edge TinyML (.tflite) & metadata JSON (ML-0, ML-1, ML-2)
├── azure/                           # Hạ tầng Azure 24/7 (Bicep IaC, Caddy HTTPS, Docker Compose, Backup script)
├── backend/                         # Máy chủ Node.js v20 / Express 4.22 / Socket.IO 4.8 / BullMQ
│   ├── src/models/                  # 49 Mongoose Schemas (chỉ mục 2dsphere & TTL)
│   ├── src/routes/                  # 32 phân hệ REST API (508 endpoints)
│   ├── src/services/                # 55 dịch vụ nghiệp vụ, AES-256-GCM, 8 Lá chắn, Telegram 3.0, Gemini RAG
│   ├── src/ml/                      # Bộ suy luận ML-3, ML-4, ML-5 (mlRuntime.js & models/*.json)
│   ├── src/workers/                 # 04 Workers: deadmanWorker, dispatchWorker, duressWorker, certWatchdog
│   ├── scripts/                     # 06 script seed dữ liệu & di trú MongoDB / Azure Blob
│   └── tests/                       # 13 bộ kiểm thử tự động (nhom29..43) + bộ chịu tải Grafana k6
├── docs/                            # Tài liệu bảo vệ cuối cùng, Slide F11, 245 Test Cases, GitHub Pages
│   ├── index.html                   # Trang Showcase trực tuyến
│   ├── SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html
│   ├── CAM_NANG_BAO_VE_DO_AN_TOT_NGHIEP_DIEM_10.md
│   ├── KICH_BAN_DEMO_THUC_TE_3_THIET_BI_SAFESOLO.md
│   ├── HUONG_DAN_TRIEN_KHAI_AZURE_24_7.md
│   ├── ML_MODEL_BENCHMARK_SUMMARY.md
│   ├── KICH_BAN_TEST_CASE_TOAN_HE_THONG_SAFESOLO_CHI_TIET.{md,xlsx,csv}
│   ├── TEST_CASE_MATRIX_INTERACTIVE.html
│   └── screenshots/                 # 46 ảnh chụp màn hình thiết bị thật & Web TOC
├── lib/                             # Mã nguồn ứng dụng Flutter (Mobile + Wear OS 4 Galaxy Watch 5)
├── scripts/                         # Pipeline huấn luyện 6 mô hình ML (scripts/ml/), sinh 245 Test Cases & Demo orchestrator
├── test/                            # 65 tệp kiểm thử tự động Flutter (372/372 PASS)
├── web-admin/                       # Cổng Điều hành Web Admin TOC (React 19, TanStack Start, MapLibre GL)
├── START_DEMO_KHOALUAN.bat          # Khởi chạy nhanh toàn bộ sân khấu Demo 3 thiết bị + Web TOC
├── CAI_DAT_VA_CHAY_DEMO.bat         # Build/cài APK mới nhất & cấp quyền tự động cho thiết bị thật
├── KET_NOI_TAT_CA_THIET_BI.bat      # Tự động kết nối ADB USB (A71, A53) & Wi-Fi (Galaxy Watch 5)
├── run_docker_backend.bat           # Khởi chạy cụm Backend Docker Compose
└── README.md                        # Tài liệu tổng quan dự án (tệp này)
```

---

## 👨‍💻 TÁC GIẢ & BẢN QUYỀN

* **Trường:** Trường Đại học Thủ Dầu Một (TDMU) – **Viện Công nghệ số**
* **Sinh viên thực hiện:** **Đoàn Minh Quân** — **MSSV:** `2224801030137` — **Lớp:** `D22KTPM03` (`KTPM03`)
* **Ngành / Chương trình đào tạo:** Kỹ thuật phần mềm (Khóa `2022 – 2026`)
* **Giảng viên hướng dẫn:** **Cao Thanh Xuân**
* **Phiên bản:** **1.0.0 (Final Graduation Thesis Release — 12/2026)**
* **Giấy phép:** Bản quyền mã nguồn mở phục vụ nghiên cứu học thuật (MIT License).
