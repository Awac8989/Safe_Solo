@echo off
chcp 65001 >nul
title SAFESOLO - DEMO KHOA LUAN TOT NGHIEP (FULL 3 THIET BI + WEB TOC)
color 0A

set "WATCH_OPT="
if not "%~1"=="" set "WATCH_OPT=-WatchPort %~1"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\defense_stage_orchestrator.ps1" %WATCH_OPT%
echo.
echo Nhan phim bat ky de dong cua so khoi dong (Backend & Web Admin van tiep tuc chay)...
pause >nul
