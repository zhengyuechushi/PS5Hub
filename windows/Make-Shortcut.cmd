@echo off
rem Puts a PS5Hub shortcut on the desktop (PS5 icon, no console window needed).
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0make-shortcut.ps1"
echo.
pause
