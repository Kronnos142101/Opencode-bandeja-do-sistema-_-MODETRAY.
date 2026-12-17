@echo off
title Ativar OpenCode minimizado no logon
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Ativar-Inicio-Minimizado.ps1"
echo.
pause
