@echo off
chcp 65001 >nul
title OpenSteamTool Manager - Console
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0OpenSteamTool-Manager.ps1"
if errorlevel 1 pause
