# 🎬 KỊCH BẢN LIVE DEMO HỘI ĐỒNG 6 PHÚT — HỆ SINH THÁI SAFESOLO ĐA THIẾT BỊ
## Phiên Bản Đầy Đủ Nhóm 1–9 (Phần Cứng Thật + Blackbox + QR `/track/:token` + MCI + SHA-256)

> **Tác giả:** Đoàn Minh Quân — **MSSV:** 2224801030137 — KTPM03, Đại học Thủ Dầu Một (TDMU)  
> **Đội hình 4 Thiết Bị + Tương Tác Trực Tiếp Hội Đồng:**  
> 1. 📱 **Samsung Galaxy A71** (`SM-A715F` · Tài khoản `0908889999` — *Nguyễn Văn An*) — Thiết bị Nạn nhân / Người sống độc lập  
> 2. 📱 **Samsung Galaxy A53 5G** (`SM-A536E` · Tài khoản `0913843958` — *Đoàn Minh Quân*) — Thiết bị Hiệp sĩ cứu hộ KYC & PHTLS  
> 3. ⌚ **Samsung Galaxy Watch 5** (`SM-R900`) — Thiết bị đeo sinh tồn Wear OS (BioActive PPG/SpO2 + IMU Fusion + Direct Cloud Fallback)  
> 4. 💻 **Web Admin TOC (`http://localhost:5173/`)** — Trung tâm Chỉ huy, bản đồ GIS, WebRTC 115, `/mci`, `/audit`, và nút **🎬 Demo Hội Đồng**  
> 5. 📲 **Điện thoại của Thầy/Cô Hội đồng** — Quét trực tiếp mã QR công khai `/track/:shareToken` ngay trên màn chiếu (không cần cài app, không cần đăng nhập)

---

## ⚡ BƯỚC 0: CHUẨN BỊ SÂN KHẤU 1-CLICK (30 GIÂY TRƯỚC KHI LÊN BỤC)

1. Cắm cáp USB cho **Galaxy A71** & **Galaxy A53** (và bật *Wireless Debugging* trên Watch 5 nếu cùng Wi-Fi).
2. Nhấp đúp file **[START_DEMO_KHOALUAN.bat](file:///c:/Users/Admin/SafeSolo/START_DEMO_KHOALUAN.bat)**:
   - Tự khởi chạy MongoDB + Backend `:4000` + Web Admin `:5173`.
   - Tự `adb reverse tcp:4000 tcp:4000`, tự cấp sẵn mọi quyền `CAMERA`, `RECORD_AUDIO`, `SEND_SMS`, `BODY_SENSORS`, `BLUETOOTH_*` (không hiện popup xin quyền giữa buổi báo cáo) và giữ sáng màn hình.
   - Tự làm sạch các ca test rác, đảm bảo 3 tài khoản mẫu (`0908889999` / `0913843958` / `0901112222`, OTP `888888`) và tạo sẵn 1 ca mẫu sạch có mã `shareToken`.
   - Mở sẵn 2 tab Chrome: **Web Admin TOC (`http://localhost:5173/`)** (đăng nhập `admin@safesolo.vn` / `admin123`) và **Slide thuyết trình** (bấm `F11`).
3. Trên Web Admin Topbar, kiểm tra nút **🎬 Demo Hội Đồng** và **IP LAN** đã hiển thị đúng địa chỉ Wi-Fi hội trường.

---

## ⏱️ PHÂN CẢNH 1 (00:00 – 01:15) | HỆ SINH THÁI 3 THIẾT BỊ, EDGE AI `.tflite` & VNeID NFC
* **Trọng tâm:** Chứng minh chạy thật 100% trên thiết bị vật lý, không phải mô phỏng.
* **Thao tác:**
  1. Giơ **A71 + A53 + Watch 5** trước bàn Hội đồng; chỉ vào Topbar Web Admin → nút **IP LAN** (cho thấy khả năng đổi mạng phòng thi không cần build lại APK).
  2. Trên **A71**, mở **Hồ sơ Y tế I.C.E → Quét CCCD NFC VNeID** (chế độ phần cứng `HARDWARE_NFC` tách biệt rõ với `SANDBOX_DEMO`) & nhấn **Khóa thuốc Drug Shield** kiểm tra dị ứng `Penicillin`.
  3. Trên **Watch 5**, thao tác lắc cổ tay 2 nhịp (*Double Wrist-Twist*) hoặc bấm **Check-in** trên Wear OS Tile để gia hạn Dead-Man Switch theo thời gian thực.
* **Lời thoại chốt:** *"Toàn bộ mô hình phát hiện bất thường TinyML `.tflite` (2,176 bytes, MLP 6→16→8→1) chạy trực tiếp tại biên trên Android Native, không phụ thuộc cloud."*

---

## ⏱️ PHÂN CẢNH 2 (01:15 – 02:45) | ĐIỂM SÁNG ẤN TƯỢNG: DURESS PIN `9999`, BLACKBOX THẬT & HỘI ĐỒNG QUÉT QR `/track/:token`
* **Trọng tâm:** Hiệu ứng thị giác mạnh nhất trên cả điện thoại thật lẫn điện thoại của Thầy/Cô Hội đồng.
* **Thao tác:**
  1. Trên **A71**, nhập **Duress PIN `9999`** (hoặc vào **Cài đặt → Defense Sandbox → 🎥 THU BLACKBOX THẬT (CAMERA2 + MIC + RINGBUF)**).
     - Màn hình A71 báo tích xanh an toàn giả để đánh lừa kẻ xấu, nhưng ngầm kích hoạt **Camera2 im lặng + Micro `AudioRecorder` + Bộ đệm vòng 30 mẫu cảm biến** đẩy về Backend và khóa vào chuỗi băm **SHA-256**.
  2. Chuyển sang **Web Admin TOC (`/`)** → Mở ca vừa bật trên **Dispatch Drawer** (hoặc bấm nút **🎬 Demo Hội Đồng** trên Topbar).
  3. Bấm nút **QR Quét** để phóng to mã QR Offline `/track/:shareToken` ngay trên màn chiếu.
  4. **Mời 1 Thầy/Cô Hội đồng giơ camera điện thoại quét QR** (hoặc mở tab phụ trên máy chiếu):
     - Trang công khai `/track/:token` mở tức thì **không cần đăng nhập**, hiển thị vị trí nạn nhân, nhịp tim Watch 5 và 3 nút **1-Tap Guardian ACK**.
     - Thầy/Cô bấm **"Tôi đang tới hiện trường (`ACK_EN_ROUTE`)"** → Trạng thái trên Dispatch Drawer Web TOC lập tức đổi xanh `ACK_EN_ROUTE`!
  5. Nếu cần chứng minh leo thang tự động khi người nhà không phản hồi sau 60s, bấm **"Leo Thang Người Thân Sau 60s"** trong modal **🎬 Demo Hội Đồng** để xem bước leo thang `B1 → B2` nhảy real-time.

---

## ⏱️ PHÂN CẢNH 3 (02:45 – 04:30) | KHÁNG ĐỨT MẠNG (`OfflineSyncEngine` + WATCH CLOUD FALLBACK) & TÁC CHIẾN 115
* **Trọng tâm:** Chứng minh độ bền kỹ thuật thực địa khi rớt mạng & cứu hộ 4 Phút Vàng.
* **Thao tác:**
  1. **Chứng minh OfflineSyncEngine trên A71:** Trong Defense Sandbox → bấm **"Xếp Hàng Offline"** (badge `Queue: 1` nổi cam ngay lập tức) → bấm **"Flush Đồng Bộ"** (hoặc bật lại Wi-Fi để `connectivity_plus` tự xả hàng đợi về `Queue: 0`).
  2. **Chứng minh Watch 5 Direct Cloud Fallback:** Trong modal **🎬 Demo Hội Đồng** → bấm **"Watch 5 Direct Cloud Fallback (FIFO)"** → Mở trang `/vitals` để Hội đồng thấy nhịp tim `146 BPM`, `SpO2 88%`, sóng `IMU 4.12G` + `PPG` và trạng thái Fusion 3 pha (`CONFIRMED_EMERGENCY`) cập nhật tức thì qua SSE.
  3. **Tác chiến Hiệp sĩ trên A53 & WebRTC 115:**
     - Trên **A53**, Hiệp sĩ *Đoàn Minh Quân* bấm **Tiếp nhận ca** (Atomic Lock chống trùng ca) → nhận dẫn đường tới tủ **AED SafePoint (PIN `1150`)** → bật camera trực tiếp WebRTC về Web Admin để Bác sĩ 115 gửi lệnh **CPR 110 BPM** rung đồng bộ xuống Watch 5.
  4. **Đóng ca & Bảo vệ Quyền riêng tư:** Trên Web Admin bấm **Hoàn tất / Đóng ca** → tải lại trang `/track/:token` trên điện thoại Hội đồng để chứng minh **GPS tự động bị khóa ẩn hoàn toàn** ngay khi sự cố kết thúc!

---

## ⏱️ PHÂN CẢNH 4 (04:30 – 06:00) | TAI NẠN ĐA NẠN NHÂN `/mci` & PHÁP Y BÀN GIAO CA SHA-256
* **Trọng tâm:** Nâng tầm quản trị cấp hệ thống (y tế thảm họa & trách nhiệm giải trình pháp lý).
* **Thao tác:**
  1. Trong modal **🎬 Demo Hội Đồng**, bấm **"Thảm Họa Đa Nạn Nhân MCI START Triage"** → mở trang **`/mci`**:
     - Trình bày 4 nạn nhân phân loại tự động chuẩn quốc tế START (**ĐỎ / VÀNG / XANH / ĐEN**) và thuật toán điều phối chuyển viện cân bằng tải không làm quá tải 1 bệnh viện.
     - Trên **A53** (màn hình Hiệp sĩ `/hero-workspace`), mở bottom sheet **START Triage** chứng minh dữ liệu đồng bộ hai chiều qua Socket.IO `mci:updated`.
  2. Mở **`/audit`** → kéo tới thẻ **Bàn Giao Ca TOC Ký Số (Shift Handover SHA-256)** → nhập tên Trưởng ca kế tiếp và bấm **Ký & Bàn Giao Ca** → chỉ vào dấu xác thực xanh **Chuỗi SHA-256 Hợp Lệ (`chainVerified: true`)** cùng chuỗi bằng chứng pháp y trong `IncidentDossierModal`.

---

## 🛡️ PHƯƠNG ÁN DỰ PHÒNG 10 GIÂY NẾU PHÒNG THI MẤT MẠNG
| Rủi ro | Xử lý ngay trong 10 giây |
|---|---|
| Wi-Fi trường chặn LAN giữa laptop và điện thoại | Cắm cáp USB A71 & A53 → chạy `START_DEMO_KHOALUAN.bat` (`adb reverse tcp:4000` đi thẳng qua cáp USB tốc độ cao). |
| Điện thoại Hội đồng không cùng Wi-Fi trường | Bật Hotspot từ điện thoại cá nhân cho laptop + 2 máy → mở nút **🎬 Demo Hội Đồng**, chọn IP Hotspot trong dropdown → mã QR tự đổi ngay lập tức. |
| Cần chạy lại kịch bản từ đầu theo yêu cầu Hội đồng | Nhấn nút xanh **Reset & Chuẩn bị Sân khấu** trong modal **🎬 Demo Hội Đồng** (2 giây sạch toàn bộ ca cũ & sinh ca mới). |
