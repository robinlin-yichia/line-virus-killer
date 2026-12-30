@echo off
set "MENU=%~dp0menu.ps1"
if not exist "%MENU%" (
  echo Please extract the whole ZIP file first, then run START.bat again.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell.exe -Verb RunAs -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File \"' + $env:MENU + '\"')"
if errorlevel 1 pause
