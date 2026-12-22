@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -File "%~dp0pc-nexus-gui.ps1"
if errorlevel 1 pause
