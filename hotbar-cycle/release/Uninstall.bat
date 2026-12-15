@echo off
rem Double-click to remove HotbarCycle from Grounded.
if not exist "%~dp0scripts\uninstall.ps1" (
  echo.
  echo   The other HotbarCycle files are missing.
  echo   Right-click the zip, choose "Extract All", then run Uninstall.bat from the extracted folder.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\uninstall.ps1"
echo.
pause
