@echo off
rem MancoLab - launcher. Asks for administrator rights (UAC).
cd /d "%~dp0"
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0MancoLab.ps1"
exit /b
