@echo off
rem Troubleshooting entry: keeps the console visible so the startup banner and
rem any error text can be read. Normal use goes through PS5Hub.vbs / the
rem desktop shortcut (no window at all).
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ps5hub.ps1"
echo.
echo (panel stopped - close this window to finish)
pause >nul
