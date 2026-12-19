@echo off
rem Runs one sync and waits. Extra options are passed on, for example:  MirrorStick-sync.cmd -Dry
chcp 65001 >nul
title MirrorStick sync
set "PSX=powershell"
where pwsh >nul 2>nul && set "PSX=pwsh"
"%PSX%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0src\sync.ps1" %*
echo.
pause