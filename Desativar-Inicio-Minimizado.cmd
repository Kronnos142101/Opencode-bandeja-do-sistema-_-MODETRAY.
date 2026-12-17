@echo off
title Desativar OpenCode minimizado no logon
set "VBS=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\OpenCode-minimized.vbs"
if exist "%VBS%" (
  del /f /q "%VBS%"
  echo Inicio minimizado desativado.
) else (
  echo O inicio minimizado ja estava desativado.
)
echo.
pause
