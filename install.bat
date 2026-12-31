@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install-local.ps1" %*
exit /b %ERRORLEVEL%
