@echo off
chcp 65001 >nul
title SAFESOLO - CAI DAT APK MOI NHAT & CHUAN BI DEMO 3 THIET BI
echo ==============================================================================
echo   SAFESOLO - BIEN DICH NEU THIEU, CAI APK & CAP QUYEN TOAN BO THIET BI
echo ==============================================================================
echo.

if not exist "%~dp0build\app\outputs\flutter-apk\app-debug.apk" (
    echo [*] Chua co file app-debug.apk, dang chay flutter build apk --debug...
    cd /d "%~dp0"
    call flutter build apk --debug
)

set /p WPORT=">> Nhap cong Wireless Debugging Watch 5 (bo trong + Enter de bo qua / thu 5555): "
if "%WPORT%"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\defense_stage_orchestrator.ps1" -InstallApk
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\defense_stage_orchestrator.ps1" -WatchPort %WPORT% -InstallApk
)
echo.
pause
