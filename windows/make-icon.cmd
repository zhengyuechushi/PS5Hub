@echo off
rem Regenerates windows\ps5hub.ico from ps5hub-icon.svg (same artwork as the Android launcher icon).
rem Needs Edge (headless screenshot) + Python Pillow. Run from anywhere.
setlocal
set "HERE=%~dp0"
set "SVG=%HERE%ps5hub-icon.svg"
set "HTML=%TEMP%\ps5hub-icon.html"
set "PNG=%TEMP%\ps5hub-icon-1024.png"
set "EDGE=C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
if not exist "%EDGE%" set "EDGE=C:\Program Files\Microsoft\Edge\Application\msedge.exe"

> "%HTML%" echo ^<!doctype html^>^<html^>^<head^>^<style^>html,body^\{margin:0;background:transparent^}svg^\{display:block;width:1024px;height:1024px^}^</style^>^</head^>^<body^>
>> "%HTML%" type "%SVG%"
>> "%HTML%" echo ^</body^>^</html^>

"%EDGE%" --headless=new --disable-gpu --hide-scrollbars --no-first-run --user-data-dir="%TEMP%\ps5hub-icon-edge" --default-background-color=00000000 --window-size=1024,1024 --screenshot="%PNG%" "file:///%HTML:\=/%"
if not exist "%PNG%" (
  echo Icon render failed: Edge did not produce %PNG%
  exit /b 1
)
python "%HERE%make-ico.py" "%PNG%" "%HERE%ps5hub.ico"
if errorlevel 1 exit /b 1
echo Wrote %HERE%ps5hub.ico
