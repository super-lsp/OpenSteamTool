@echo off
wscript.exe "%~dp0OpenSteamTool-GUI.vbs"
if errorlevel 1 powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0OpenSteamTool-GUI.ps1"
exit /b 0
