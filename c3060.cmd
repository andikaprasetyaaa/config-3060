@echo off
rem config-3060 for Windows: same commands as c3060.ps1, without execution-policy trouble.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0c3060.ps1" %*
exit /b %ERRORLEVEL%
