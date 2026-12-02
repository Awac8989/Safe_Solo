param(
    [string]$WatchIp = "192.168.1.6",
    [int]$WatchPort = 0,
    [switch]$InstallApk,
    [switch]$NoLaunchBrowser,
    [switch]$SkipPrepareStage
)

$ErrorActionPreference = "Continue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$RootDir = Split-Path -Parent $PSScriptRoot
$BackendDir = Join-Path $RootDir "backend"
$WebAdminDir = Join-Path $RootDir "web-admin"
$ApkPath = Join-Path $RootDir "build\app\outputs\flutter-apk\app-debug.apk"
$SlidesPath = Join-Path $RootDir "docs\SLIDE_THUYET_TRINH_BAO_VE_KHOA_LUAN_SAFESOLO.html"

$Adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
if (-not (Test-Path $Adb)) {
    $Adb = "adb"
}

function Test-TcpPort {
    param([string]$HostName, [int]$Port, [int]$TimeoutMs = 250)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($HostName, $Port, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
            $client.EndConnect($iar)
            return $true
        }
        return $false
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host "   SAFESOLO - DEFENSE STAGE ORCHESTRATOR (USB A71/A53 + WATCH 5 + WEB TOC)" -ForegroundColor Cyan
Write-Host "==============================================================================" -ForegroundColor Cyan

# 1. MongoDB
Write-Host "[1/6] Kiem tra MongoDB Service..." -ForegroundColor Yellow
$mongoSvc = Get-Service -Name "MongoDB*" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($mongoSvc -and $mongoSvc.Status -ne "Running") {
    try {
        Start-Service -Name $mongoSvc.Name -ErrorAction SilentlyContinue
    } catch {}
}

# 2. Backend API (:4000)
Write-Host "[2/6] Kiem tra Backend Server (Port 4000)..." -ForegroundColor Yellow
if (-not (Test-TcpPort -HostName "127.0.0.1" -Port 4000 -TimeoutMs 400)) {
    Write-Host "   -> Khoi dong node server.js..." -ForegroundColor Gray
    Start-Process -FilePath "cmd.exe" -ArgumentList "/c cd /d `"$BackendDir`" && node server.js" -WindowStyle Minimized | Out-Null
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 750
        if (Test-TcpPort -HostName "127.0.0.1" -Port 4000 -TimeoutMs 300) { break }
    }
}
if (Test-TcpPort -HostName "127.0.0.1" -Port 4000 -TimeoutMs 400) {
    Write-Host "   [OK] Backend API dang chay tai http://localhost:4000" -ForegroundColor Green
} else {
    Write-Host "   [!] Backend port 4000 chua phan hoi, vui long kiem tra cửa so backend." -ForegroundColor Red
}

# 3. Web Admin Vite (:5173)
Write-Host "[3/6] Kiem tra Web Admin TOC (Port 5173)..." -ForegroundColor Yellow
if (-not (Test-TcpPort -HostName "127.0.0.1" -Port 5173 -TimeoutMs 400)) {
    Write-Host "   -> Khoi dong Vite dev server..." -ForegroundColor Gray
    Start-Process -FilePath "cmd.exe" -ArgumentList "/c cd /d `"$WebAdminDir`" && npx vite dev --port 5173 --host 0.0.0.0" -WindowStyle Minimized | Out-Null
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 750
        if (Test-TcpPort -HostName "127.0.0.1" -Port 5173 -TimeoutMs 300) { break }
    }
}
if (Test-TcpPort -HostName "127.0.0.1" -Port 5173 -TimeoutMs 400) {
    Write-Host "   [OK] Web Admin TOC san sang tai http://localhost:5173" -ForegroundColor Green
} else {
    Write-Host "   [!] Web Admin port 5173 chua phan hoi." -ForegroundColor Red
}

# 4. ADB Devices (USB + optional Wi-Fi Watch 5)
Write-Host "[4/6] Ket noi & cap quyen cho cac thiet bi that..." -ForegroundColor Yellow
if ($WatchPort -gt 0) {
    Write-Host "   -> Ket noi Galaxy Watch 5 tai ${WatchIp}:${WatchPort}..." -ForegroundColor Gray
    & $Adb connect "${WatchIp}:${WatchPort}" | Out-Null
} elseif (Test-TcpPort -HostName $WatchIp -Port 5555 -TimeoutMs 250) {
    Write-Host "   -> Phat hien Galaxy Watch 5 mo cong 5555 tai $WatchIp..." -ForegroundColor Gray
    & $Adb connect "${WatchIp}:5555" | Out-Null
}

$rawDevices = & $Adb devices -l
$deviceIds = @()
foreach ($line in $rawDevices) {
    if ($line -match "^(\S+)\s+device\b") {
        $deviceIds += $Matches[1]
    }
}

$grantPerms = @(
    "android.permission.CAMERA",
    "android.permission.RECORD_AUDIO",
    "android.permission.SEND_SMS",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.BODY_SENSORS",
    "android.permission.ACTIVITY_RECOGNITION",
    "android.permission.BLUETOOTH_SCAN",
    "android.permission.BLUETOOTH_CONNECT",
    "android.permission.BLUETOOTH_ADVERTISE",
    "android.permission.POST_NOTIFICATIONS"
)

if ($deviceIds.Count -eq 0) {
    Write-Host "   [!] Chua phat hien thiet bi ADB nao (hay cam cap USB hoac bat Wireless Debugging)." -ForegroundColor DarkYellow
} else {
    foreach ($id in $deviceIds) {
        $model = (& $Adb -s $id shell getprop ro.product.model 2>$null).Trim()
        Write-Host "   -> Thiet bi [$id] ($model):" -ForegroundColor Cyan

        if ($InstallApk -and (Test-Path $ApkPath)) {
            Write-Host "      + Cai dat app-debug.apk..." -ForegroundColor Gray
            & $Adb -s $id install -r -d $ApkPath | Out-Null
        }

        & $Adb -s $id reverse tcp:4000 tcp:4000 2>$null | Out-Null
        foreach ($perm in $grantPerms) {
            & $Adb -s $id shell pm grant com.example.safesolo $perm 2>$null | Out-Null
        }
        & $Adb -s $id shell svc power stayon usb 2>$null | Out-Null
        & $Adb -s $id shell input keyevent KEYCODE_WAKEUP 2>$null | Out-Null
        & $Adb -s $id shell monkey -p com.example.safesolo -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
        Write-Host "      [OK] Da reverse tcp:4000, cap quyen runtime & khoi chay SafeSolo." -ForegroundColor Green
    }
}

# 5. Prepare Defense Stage via Backend API
$lanIp = "127.0.0.1"
$publicTrackPath = ""
if (-not $SkipPrepareStage -and (Test-TcpPort -HostName "127.0.0.1" -Port 4000 -TimeoutMs 400)) {
    Write-Host "[5/6] Lam sach san khau & tao ca SOS mau cho Hoi dong..." -ForegroundColor Yellow
    try {
        $health = Invoke-RestMethod -Uri "http://127.0.0.1:4000/api/health" -Method Get -TimeoutSec 5
        if ($health.lanIps -and $health.lanIps.Count -gt 0) {
            $lanIp = $health.lanIps[0]
        }

        $apiKey = if ($env:SAFESOLO_API_KEY) { $env:SAFESOLO_API_KEY } else { "android-app-key-abc" }
        $adminPass = if ($env:TOC_SUPERADMIN_PASSWORD) { $env:TOC_SUPERADMIN_PASSWORD } else { "admin123" }
        $loginHeaders = @{ "x-api-key" = $apiKey }
        $loginBody = @{ email = "admin@safesolo.vn"; password = $adminPass } | ConvertTo-Json
        $loginRes = Invoke-RestMethod -Uri "http://127.0.0.1:4000/api/admin/auth/login" -Method Post -Headers $loginHeaders -ContentType "application/json" -Body $loginBody -TimeoutSec 5
        $token = if ($loginRes.data -and $loginRes.data.token) { $loginRes.data.token } else { $loginRes.token }

        if ($token) {
            $prepHeaders = @{ Authorization = "Bearer $token"; "x-api-key" = $apiKey }
            $prepBody = @{ seedShowcase = $true } | ConvertTo-Json
            $prepRes = Invoke-RestMethod -Uri "http://127.0.0.1:4000/api/admin/defense-demo/prepare" -Method Post -Headers $prepHeaders -ContentType "application/json" -Body $prepBody -TimeoutSec 10
            if ($prepRes.data -and $prepRes.data.showcaseIncident) {
                $publicTrackPath = $prepRes.data.showcaseIncident.publicTrackPath
            }
            Write-Host "   [OK] San khau da sach se! Tai khoan san sang (0908889999 / 0913843958 / 0901112222)." -ForegroundColor Green
        }
    } catch {
        Write-Host "   [!] Khong the goi API prepare stage: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
}

# 6. Open Chrome (Web Admin + Slides)
Write-Host "[6/6] Thong tin truy cap buoi Bao ve Hoi dong:" -ForegroundColor Yellow
Write-Host "   * Web Admin TOC     : http://localhost:5173/" -ForegroundColor White
Write-Host "   * LAN Mobile Config : safesolo://server?url=http://${lanIp}:4000/api" -ForegroundColor White
if ($publicTrackPath) {
    Write-Host "   * Public Track QR   : http://${lanIp}:5173${publicTrackPath}" -ForegroundColor Green
}
Write-Host "   * Admin TOC Login   : admin@safesolo.vn / admin123" -ForegroundColor Gray
Write-Host "   * Mobile OTP HoiDong: 888888 (Victim 0908889999 | Hero 0913843958 | Guardian 0901112222)" -ForegroundColor Gray

if (-not $NoLaunchBrowser) {
    try {
        Start-Process "http://localhost:5173/" | Out-Null
        if (Test-Path $SlidesPath) {
            Start-Process $SlidesPath | Out-Null
        }
    } catch {}
}

Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host "   HE THONG SAFESOLO DA SAN SANG BAO VE TRUOC HOI DONG!" -ForegroundColor Green
Write-Host "==============================================================================" -ForegroundColor Cyan
