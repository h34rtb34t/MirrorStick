@echo off
rem MirrorStick - opens the console. The first time it asks the setup questions.
rem Windows Terminal (when installed) is used so a logo can be drawn as a sharp image; PowerShell 7 when present.
chcp 65001 >nul
title MirrorStick
set "PSX=powershell"
where pwsh >nul 2>nul && set "PSX=pwsh"
where wt >nul 2>nul
if not errorlevel 1 (
  start "" wt -w new --title "MirrorStick" "%PSX%" -NoLogo -NoExit -ExecutionPolicy Bypass -Command ". '%~dp0src\console.ps1' %*"
  exit /b
)
"%PSX%" -NoLogo -NoExit -ExecutionPolicy Bypass -Command ". '%~dp0src\console.ps1' %*"