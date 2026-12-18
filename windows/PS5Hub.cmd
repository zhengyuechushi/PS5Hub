@echo off
rem PS5Hub - 原生 exe 入口（v1.0.18 起）。
rem 双击 PS5Hub.exe 即可：无控制台窗口、无 PowerShell、无 Edge 应用模式。
rem 旧版脚本入口已归档到 legacy\（ps5hub.ps1 / PS5Hub-debug.cmd / Start-Windows.cmd）。
cd /d "%~dp0"
if exist "%~dp0PS5Hub.exe" (
  start "" "%~dp0PS5Hub.exe"
) else (
  start "" wscript.exe "%~dp0PS5Hub.vbs"
)
