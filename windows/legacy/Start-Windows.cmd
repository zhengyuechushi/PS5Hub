@echo off
title PS5Hub
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ps5hub.ps1"
if errorlevel 1 (
  echo.
  echo PS5Hub exited with an error. Press any key to close.
  pause >nul
)
