@echo off
setlocal
cd /d "%~dp0"
title Deploy Samba Client

set "SOURCE=%CD%\build\windows\x64\runner\Release"
set "DEST=G:\My Program Files\SMBBrowser"

if not exist "%SOURCE%\samba_client.exe" (
  echo Release build not found:
  echo "%SOURCE%\samba_client.exe"
  echo Build it first with flutter build windows --release.
  pause
  exit /b 1
)

if not exist "%DEST%" (
  mkdir "%DEST%"
  if errorlevel 1 goto create_failed
)

echo.
echo Copying Release files to:
echo "%DEST%"
echo Existing files with the same names will be overwritten.
echo Extra files already in the destination will be kept.
echo Close Samba Client first if it is running from the deployment folder.
echo.

robocopy "%SOURCE%" "%DEST%" /E /IS /IT /COPY:DAT /DCOPY:DAT /R:2 /W:1
if errorlevel 8 goto copy_failed

echo.
echo Deployment completed successfully.
pause
exit /b 0

:create_failed
  echo Could not create deployment directory:
  echo "%DEST%"
  pause
  exit /b 1

:copy_failed
echo.
echo Deployment failed. If Samba Client is open, close it and run this script again.
pause
exit /b 1
