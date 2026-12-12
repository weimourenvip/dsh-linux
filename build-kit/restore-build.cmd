@echo off
chcp 65001 >nul
title DSH Linux build-kit
cd /d "%~dp0"
echo.
echo   DSH Linux build-kit -- restore build environment on a freshly installed base
echo.
echo   1) incremental rebuild (3-4 min, uses the ISO in this folder)
echo   2) full build (4-6 hours, needs kernel sources)
echo   3) check connectivity only
echo.
choice /c 1230 /n /m "  select (0=exit): "
if errorlevel 4 goto :end
if errorlevel 3 python restore-build.py --check & goto :end
if errorlevel 2 python restore-build.py --full & goto :end
if errorlevel 1 python restore-build.py
:end
echo.
pause
