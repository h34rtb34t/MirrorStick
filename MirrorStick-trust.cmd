@echo off
rem Registers THIS PC with the machine guard (only needed when the guard is on).
chcp 65001 >nul
title MirrorStick - register this machine
set "PSX=powershell"
where pwsh >nul 2>nul && set "PSX=pwsh"
"%PSX%" -NoProfile -ExecutionPolicy Bypass -Command ". '%~dp0src\console.ps1' -Trust"
echo.
pause