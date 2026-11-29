@echo off
setlocal
cd /d "%~dp0"
title Build and Deploy Samba Client

set "SOURCE=%CD%\build\windows\x64\runner\Release"
set "DEST=G:\My Program Files\SMBBrowser"

echo ============================================
echo  Build and deploy Samba Client (Release)
echo ============================================
echo.

where flutter >nul 2>&1
if errorlevel 1 (
  echo Flutter SDK was not found in PATH.
  echo Install Flutter and make sure the flutter command works in a terminal.
  pause
  exit /b 1
)

echo [1/3] Resolving dependencies...
call flutter pub get
if errorlevel 1 goto build_failed

echo.
echo [2/3] Building Windows release. This may take a few minutes...
call flutter build windows --release
if errorlevel 1 goto build_failed

if not exist "%SOURCE%\samba_client.exe" (
  echo.
  echo Build reported success, but the executable was not found:
  echo "%SOURCE%\samba_client.exe"
  goto build_failed
)

echo.
echo [3/3] Deploying Release files to:
echo "%DEST%"
echo.
echo Existing files with the same names will be overwritten.
echo Extra files already in the destination will be kept.
echo Close Samba Client first if it is running from the deployment folder.
echo.

if not exist "%DEST%" (
  mkdir "%DEST%"
  if errorlevel 1 goto create_failed
)

robocopy "%SOURCE%" "%DEST%" /E /IS /IT /COPY:DAT /DCOPY:DAT /R:2 /W:1
if errorlevel 8 goto copy_failed

echo.
echo ============================================
echo  Done. Release build deployed successfully.
echo ============================================
pause
exit /b 0

:build_failed
echo.
echo Build failed. Nothing was deployed.
echo Check the output above for details.
pause
exit /b 1

:create_failed
echo.
echo Could not create deployment directory:
echo "%DEST%"
pause
exit /b 1

:copy_failed
echo.
echo Deployment failed. If Samba Client is open, close it and run this script again.
pause
exit /b 1
