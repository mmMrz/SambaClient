@echo off
setlocal
cd /d "%~dp0"
title Samba Client - Debug Test

where flutter >nul 2>&1
if errorlevel 1 (
  echo Flutter SDK was not found in PATH.
  echo Install Flutter and make sure the flutter command works in a terminal.
  pause
  exit /b 1
)

if not exist "build" mkdir "build"
set "LOGFILE=%CD%\build\flutter-run.log"

echo Starting Samba Client on Windows...
echo Live output is also saved to "%LOGFILE%".
echo Press q in this window to stop the app.
echo.

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference = 'Continue'; & flutter run -d windows 2>&1 | ForEach-Object { if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { $_ } } | Tee-Object -FilePath '%LOGFILE%'; exit $LASTEXITCODE"
set "EXITCODE=%ERRORLEVEL%"

echo.
echo Flutter exited with code %EXITCODE%.
echo Log saved to "%LOGFILE%".
pause
exit /b %EXITCODE%
