# ☁️ HƯỚNG DẪN TRIỂN KHAI SAFESOLO CHẠY 24/24 TRÊN MICROSOFT AZURE (AZURE FOR STUDENTS)

Tài liệu hướng dẫn từng bước đưa toàn bộ hệ sinh thái **SafeSolo** (Backend Node.js + Socket.IO + Workers + Telegram Bot + Web Admin + MongoDB + Uploads + App Android / Galaxy Watch 5) lên **Microsoft Azure for Students** (**100 USD tín dụng / 365 ngày + gói miễn phí VM & Blob Storage**) để chạy ổn định **24/24 qua 4G/5G mọi nơi**.

---

## 1. Kiến trúc Triển khai trên Azure for Students

Dự án hỗ trợ sẵn **2 chế độ** trong [azure/bicep/main.bicep](file:///c:/Users/Admin/SafeSolo/azure/bicep/main.bicep):

### Chế độ A: Azure VM Ubuntu 24.04 + Docker + Azure Blob Storage (Khuyên dùng nhất)
Phù hợp nhất cho tài khoản sinh viên (dễ cài, chạy 24/24 không bao giờ bị ngủ, giữ trọn vẹn Socket.IO, Telegram polling và `deadmanWorker`):
- **Azure Virtual Machine (Ubuntu 24.04 LTS):**
  - `Standard_B1s` (1 vCPU, 1 GB RAM): nằm trong **750 giờ/tháng miễn phí** của gói Student (dùng kèm MongoDB Atlas M0 miễn phí + Swap 2 GB).
  - Hoặc `Standard_B2s` / `Standard_B2ats_v2` (2 vCPU): trừ vào **100 USD credit** có sẵn nếu bạn muốn chạy trọn gói cả MongoDB ngay trong VM.
- **Tên miền HTTPS miễn phí có sẵn của Azure:** Public IP trên Azure VM tự cấp sẵn tên miền dạng `<nhan-cua-ban>.<region>.cloudapp.azure.com` (ví dụ `safesolo-quan.southeastasia.cloudapp.azure.com`). Caddy trên VM tự xin SSL Let's Encrypt cho domain này — **không cần mua tên miền**.
- **Azure Blob Storage (5 GB miễn phí 12 tháng):** Lưu trữ ảnh CCCD KYC, ảnh hiện trường tai nạn, voice PTT và bản sao lưu MongoDB hằng ngày (tự fallback về ổ cứng VM nếu chưa điền Connection String).
- **MongoDB Atlas M0 (512 MB miễn phí trọn đời):** Chọn Cloud Provider **Azure**, Region **Singapore (`southeastasia`)** để độ trễ cực thấp và nhẹ RAM cho VM.

### Chế độ B: Azure Cloud-Native PaaS (`deployMode=container-apps`)
```mermaid
flowchart LR
  Client["App Flutter / Galaxy Watch 5 / Admin Browser"] -->|HTTPS & WSS| ACA["Azure Container Apps (minReplicas: 1)"]
  Client -->|HTTPS| SWA["Azure Static Web Apps (Free Tier)"]
  ACA --> Blob["Azure Blob Storage (5 GB Free)"]
  ACA --> Atlas["MongoDB Atlas (Azure Singapore)"]
  ACA --> Logs["Azure Log Analytics"]
```
> ⚠️ **Lưu ý:** Nếu dùng Azure Container Apps để chạy `deadmanWorker` và Telegram Bot 24/7, cần giữ `minReplicas: 1` (trừ dần vào 100 USD credit; không đặt `minReplicas: 0` vì container ngủ sẽ ngắt bộ đếm giờ sinh tồn).

---

## 2. Kiểm tra Quyền Region của Azure for Students (Rất quan trọng!)

Tài khoản **Azure for Students** có một Azure Policy mặc định giới hạn danh sách Region được phép tạo tài nguyên:
1. Mở [portal.azure.com](https://portal.azure.com) -> gõ **Policy** trên thanh tìm kiếm -> chọn **Authoring** -> **Assignments**.
2. Tìm chính sách **Allowed resource deployment regions** -> tab **Parameters** để xem các Region được phép (ưu tiên `Southeast Asia` Singapore, sau đó đến `East Asia` Hong Kong hoặc `Japan East`).
3. **Mẹo nhanh nhất:** Bạn có thể dùng **Azure Cloud Shell** (biểu tượng `>_` ở góc trên bên phải Azure Portal, kế bên chuông thông báo) để script tự động kiểm tra Policy và chọn Region + VM SKU hợp lệ giúp bạn!

---

## 3. Tạo Máy chủ Azure VM + Azure Blob Storage Tự động qua Azure Cloud Shell

1. Trên góc phải thanh xanh của [portal.azure.com](https://portal.azure.com), bấm biểu tượng **Cloud Shell (`>_`)** -> chọn **Bash** (nếu hỏi tạo Storage cho Cloud Shell thì bấm **Create storage**).
2. Tải hoặc chạy trực tiếp script tạo hạ tầng [deploy-cloudshell.sh](file:///c:/Users/Admin/SafeSolo/azure/scripts/deploy-cloudshell.sh) (hoặc copy nội dung script đó dán vào Cloud Shell):
```bash
git clone <URL_REPO_GITHUB_CUA_BAN> ~/SafeSolo
bash ~/SafeSolo/azure/scripts/deploy-cloudshell.sh
```
Script sẽ tự động:
- Đọc Azure Policy của tài khoản Student để chọn Region tốt nhất được phép.
- Tạo cặp khóa SSH tại `~/.ssh/safesolo_azure_ed25519`.
- Tự dò SKU khả dụng (`Standard_B1s` -> `Standard_B2ats_v2` -> `Standard_B2s`) để tránh lỗi `SkuNotAvailable`.
- Tạo **Azure Storage Account** (container `uploads` & `backups`) và in ra `AZURE_STORAGE_CONNECTION_STRING`.
- Tạo **Azure VM Ubuntu 24.04 LTS**, mở sẵn cổng `22`, `80`, `443` và gắn tên miền miễn phí `*.cloudapp.azure.com`.

> 💡 Nếu muốn tải file khóa riêng SSH từ Cloud Shell về Windows để kết nối bằng PowerShell: gõ `cat ~/.ssh/safesolo_azure_ed25519` hoặc dùng nút **Manage files -> Download** trên thanh công cụ Cloud Shell.

---

## 4. Cài Đặt SafeSolo Chạy 24/24 Trên Azure VM

### Bước 4.1: SSH vào Azure VM và chạy script cài đặt
```bash
ssh -i <DUONG_DAN_FILE_KEY> azureuser@<VM_PUBLIC_IP>
```
Trên Azure VM Ubuntu:
```bash
sudo mkdir -p /opt/safesolo
sudo chown -R $USER:$USER /opt/safesolo
git clone <URL_REPO_GITHUB_CUA_BAN> /opt/safesolo
cd /opt/safesolo
sudo bash azure/scripts/vm-bootstrap.sh
newgrp docker
```
Script `vm-bootstrap.sh` tự tạo **2 GB Swap**, cài **Docker Engine + Docker Compose v2**, bật firewall UFW (`22/80/443`) và cài `systemd` `safesolo.service` để máy tự khởi động lại toàn hệ thống nếu VM reboot.

### Bước 4.2: Cấu hình `azure/.env.azure`
```bash
cd /opt/safesolo
cp azure/.env.azure.example azure/.env.azure
nano azure/.env.azure
```
Các thông số quan trọng cần điền:
- `SAFESOLO_SITE_ADDRESS`: điền tên miền miễn phí do Azure tạo ra (ví dụ `safesolo-12345.southeastasia.cloudapp.azure.com`). Caddy sẽ tự xin chứng chỉ SSL Let's Encrypt **HTTPS & WSS** miễn phí.
- `MONGODB_URI`: chuỗi kết nối **MongoDB Atlas M0 (Azure Singapore)** *(hoặc `mongodb://mongo:27017/Safesolo?replicaSet=rs0` nếu chạy `--profile local-mongo`)*.
- `JWT_SECRET`, `DATA_ENCRYPTION_KEY_ID`, `DATA_ENCRYPTION_KEY`, `DATA_ENCRYPTION_KEYS`: **Copy chính xác từ `backend/.env` ở máy Windows** để giải mã được dữ liệu cũ khi migrate lên.
- `AZURE_STORAGE_CONNECTION_STRING`: dán Connection String của Storage Account (nếu muốn lưu ảnh/voice lên Azure Blob Storage; bỏ trống sẽ lưu trên ổ đĩa 30 GB của VM).
- `TELEGRAM_BOT_TOKEN`, `GMAIL_USER`, `GMAIL_APP_PASSWORD`.

### Bước 4.3: Khởi chạy toàn hệ thống 24/24
```bash
cd /opt/safesolo
bash azure/scripts/deploy-vm.sh
```
*(Nếu chạy MongoDB container trực tiếp trên VM có RAM >= 2 GB: `USE_LOCAL_MONGO=true bash azure/scripts/deploy-vm.sh`)*.

Kiểm tra hệ thống đang chạy:
```bash
curl https://<TEN_MIEN_AZURE_CUA_BAN>/api/health
```
Nếu thấy `"status":"ok"` và `"database":{"connected":true}` là Backend + Web Admin + Socket.IO + Workers + Telegram Bot đã hoạt động 24/24!

---

## 5. Di Trú Dữ Liệu Demo Hiện Tại (Local Windows -> Azure)

### Bước 5.1: Chuyển toàn bộ 34 collections MongoDB lên Atlas / Azure VM
Tại thư mục `c:\Users\Admin\SafeSolo\backend` trên Windows:
```powershell
node scripts/migrateMongoToCloud.js --direct `
  --source "mongodb://127.0.0.1:27017/Safesolo" `
  --target "mongodb+srv://<username>:<password>@<cluster>.mongodb.net/Safesolo?retryWrites=true&w=majority"
```
*(Hoặc dùng `--export --out ./migration-dump` rồi chép lên VM chạy `--import` nếu dùng MongoDB local trong Docker).*

### Bước 5.2: Chuyển ảnh/âm thanh `backend/uploads/` lên Azure Blob Storage (nếu dùng Blob)
```powershell
$env:AZURE_STORAGE_CONNECTION_STRING = "<CONNECTION_STRING_TU_AZURE_PORTAL>"
$env:MONGODB_URI = "<MONGODB_URI_MOI>"
node backend/scripts/syncUploadsToAzureBlob.js --update-db
```

---

## 6. Kết Nối App Điện Thoại Android & Samsung Galaxy Watch 5

Sau khi Azure VM có URL HTTPS cố định (`https://<label>.<region>.cloudapp.azure.com`):
- **Cách 1 (Đổi trực tiếp trên App):** Vào Tab **Cài đặt** -> **Cấu hình Máy chủ Backend** -> nhập `https://<label>.<region>.cloudapp.azure.com/api` -> **Lưu**.
- **Cách 2 (Build APK mặc định trỏ về Azure):**
  1. Copy `flutter.env.azure.example.json` thành `flutter.env.azure.json` và điền `API_BASE_URL`.
  2. Chạy:
     ```powershell
     flutter build apk --release --dart-define-from-file=flutter.env.azure.json
     ```

---

## 7. Tự Động Hóa CI/CD & Backup Hằng Ngày

- **Backup MongoDB lên Azure Blob lúc 02:00 sáng mỗi ngày:** Chạy `crontab -e` trên Azure VM và thêm:
  ```cron
  0 2 * * * /opt/safesolo/azure/scripts/backup-mongo-azure.sh >> /var/log/safesolo-backup.log 2>&1
  ```
- **GitHub Actions CI/CD:** Workflow [.github/workflows/deploy_azure.yml](file:///c:/Users/Admin/SafeSolo/.github/workflows/deploy_azure.yml) hỗ trợ tự động deploy lên **Azure VM** (`AZURE_VM_HOST`, `AZURE_VM_SSH_KEY`), **Azure Static Web Apps** (`AZURE_STATIC_WEB_APPS_API_TOKEN`) và **Azure Container Apps** (`AZURE_CONTAINER_APP_NAME`, `AZURE_CREDENTIALS`).

---

## 8. Gợi Ý Trả Lời Hội Đồng Bảo Vệ Về Kiến Trúc Azure

1. **Tại sao chọn Microsoft Azure cho SafeSolo?**
   -> Azure cung cấp môi trường hạ tầng chuẩn doanh nghiệp (Virtual Machine / Container Apps, Blob Storage, Static Web Apps) với độ trễ khu vực Đông Nam Á (`Southeast Asia` / `East Asia`) thấp (~25–40 ms), hỗ trợ đầy đủ WebSocket/Socket.IO hai chiều và HTTPS SSL chuẩn cho thiết bị IoT/Wear OS ngoài mạng 4G/5G.
2. **Tại sao tách Media (ảnh CCCD KYC, hiện trường tai nạn, PTT voice) sang Azure Blob Storage hoặc Volume bền vững?**
   -> Giúp hệ thống Backend giữ trạng thái stateless, không bị mất bằng chứng hiện trường khi nâng cấp hoặc khởi động lại container; đồng thời có lớp fallback proxy `/uploads/*` trong Backend để hoạt động ngay cả khi chính sách bảo mật chặn anonymous blob access.
3. **Cơ chế đảm bảo vận hành liên tục 24/24 trên cloud?**
   -> Kết hợp Docker `HEALTHCHECK` (`/api/health`), `restart: always`, `systemd` (`safesolo.service`) tự khởi động sau sự cố reboot, 2 GB Swap chống OOM, log rotation tránh đầy ổ cứng và tác vụ cron backup dữ liệu định kỳ lên container `backups` của Azure Blob Storage.
