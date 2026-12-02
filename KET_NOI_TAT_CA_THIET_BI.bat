@echo off
chcp 65001 >nul
title SAFESOLO - TU DONG KET NOI & CAP QUYEN TOAN BO THIET BI THAT
echo ==============================================================================
echo   SAFESOLO - KET NOI USB (A53, A71) & WI-FI (GALAXY WATCH 5 SM-R900)
echo ==============================================================================
echo.
set /p WPORT=">> Nhap cong Wireless Debugging Watch 5 (bo trong + Enter de bo qua / thu 5555): "

if "%WPORT%"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\defense_stage_orchestrator.ps1" -NoLaunchBrowser -SkipPrepareStage
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\defense_stage_orchestrator.ps1" -WatchPort %WPORT% -NoLaunchBrowser -SkipPrepareStage
)
echo.
pause
