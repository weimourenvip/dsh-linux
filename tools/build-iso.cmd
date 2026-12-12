@echo off
chcp 65001 >nul
setlocal
title DSH Linux ISO build
set "BASH=C:\Program Files\Git\bin\bash.exe"
if not exist "%BASH%" (
  echo.
  echo   [!] Git Bash not found: %BASH%
  echo       Install Git for Windows first: https://git-scm.com/download/win
  echo.
  pause
  exit /b 1
)
cd /d "%~dp0.."
"%BASH%" tools/build-iso.sh %*
set RC=%ERRORLEVEL%
if not "%RC%"=="0" (
  echo.
  echo   build script exited with code %RC%
)
pause
