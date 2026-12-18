' PS5Hub - 兼容旧快捷方式的入口：转交给同目录的原生 PS5Hub.exe。
' 快捷方式已改为直接指向 PS5Hub.exe；这个 vbs 只为老快捷方式留一条路。
Option Explicit

Dim sh, fso, base, exePath
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
base = fso.GetParentFolderName(WScript.ScriptFullName)
exePath = base & "\PS5Hub.exe"

sh.CurrentDirectory = base
If fso.FileExists(exePath) Then
    sh.Run """" & exePath & """", 1, False
ElseIf fso.FileExists(base & "\legacy\ps5hub.ps1") Then
    ' 源码树里还没放 exe 时退回旧脚本入口（已归档到 legacy\），保证老用法仍可跑
    sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & base & "\legacy\ps5hub.ps1"" -Hidden", 0, False
Else
    MsgBox "PS5Hub.exe not found next to this file." & vbCrLf & vbCrLf & _
           "Keep PS5Hub.exe next to PS5Hub.vbs, or run the green build again.", 16, "PS5Hub"
    WScript.Quit 1
End If
