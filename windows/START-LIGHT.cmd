@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0FLOW.ps1" -Light
if errorlevel 1 pause
