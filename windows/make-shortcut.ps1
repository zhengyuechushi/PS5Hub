# Creates (or refreshes) the desktop shortcut for PS5Hub with the PS5 icon.
# Run Make-Shortcut.cmd (double-click) instead of calling this directly.
#
# v1.0.18: 快捷方式直接指向同目录的原生 PS5Hub.exe —— 再没有 cmd 的闪窗问题，
# 也不再经过 wscript / PowerShell。找不到 exe 时（旧脚本部署）退回 vbs 入口。
$ErrorActionPreference = 'Stop'

$base = Split-Path -Parent $MyInvocation.MyCommand.Definition
$exeCands = @(
    (Join-Path $base 'PS5Hub.exe'),
    (Join-Path (Split-Path $base -Parent) 'deliverables\PS5Hub-win-x64-single\PS5Hub.exe'),
    (Join-Path (Split-Path $base -Parent) 'deliverables\PS5Hub-win-x64-green\PS5Hub.exe')
)
$exe = $exeCands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
$vbs = Join-Path $base 'PS5Hub.vbs'
$ico = Join-Path $base 'ps5hub.ico'
$wscript = Join-Path $env:WINDIR 'System32\wscript.exe'

$desk = [Environment]::GetFolderPath('Desktop')
$lnk = Join-Path $desk 'PS5Hub.lnk'
$sh = New-Object -ComObject WScript.Shell
$s = $sh.CreateShortcut($lnk)

if (Test-Path -LiteralPath $exe) {
    $s.TargetPath = $exe
    $s.Arguments = ''
    $s.WorkingDirectory = $base
    $s.Description = 'PS5 plugin panel'
    $s.WindowStyle = 1
    if (Test-Path -LiteralPath $ico) { $s.IconLocation = $ico + ',0' }
    $s.Save()
    Write-Host ("shortcut created: " + $lnk)
    Write-Host ("target          : " + $exe)
    Write-Host ''
    Write-Host "Double-click it: native window opens directly, no console window at any point."
    exit 0
}

if (-not (Test-Path -LiteralPath $vbs)) {
    Write-Host "Neither PS5Hub.exe nor PS5Hub.vbs found next to this script." -ForegroundColor Red
    exit 1
}
if (-not (Test-Path -LiteralPath $wscript)) {
    Write-Host "wscript.exe not found - .vbs launchers are unavailable on this machine." -ForegroundColor Red
    exit 1
}
$s.TargetPath = $wscript
$s.Arguments = '"' + $vbs + '"'
$s.WorkingDirectory = $base
$s.Description = 'PS5 plugin panel'
$s.WindowStyle = 1
if (Test-Path -LiteralPath $ico) { $s.IconLocation = $ico }
$s.Save()
Write-Host ("shortcut created (legacy vbs fallback): " + $lnk)
