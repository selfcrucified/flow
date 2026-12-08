@echo off
setlocal
rem Process-scoped only: does not change registry, user policy, or machine policy.
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0FLOW.ps1"
if errorlevel 1 (
  echo FLOW could not start. Check the error above.
  pause
)
