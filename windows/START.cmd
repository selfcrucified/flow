@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -File "%~dp0FLOW.ps1"
if errorlevel 1 (
  echo FLOW could not start. Check the error above. No execution policy was changed.
  pause
)
