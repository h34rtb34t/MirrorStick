@echo off
rem Shows what a sync would do. Changes nothing.
chcp 65001 >nul
title MirrorStick plan - nothing is changed
set "PSX=powershell"
where pwsh >nul 2>nul && set "PSX=pwsh"
"%PSX%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0src\sync.ps1" -Dry %*
echo.
pause