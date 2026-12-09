@echo off
rem Cannon Spike first-run recompile. See README.md.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
