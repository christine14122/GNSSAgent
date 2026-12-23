@echo off
setlocal
set "PS_EXE=powershell.exe"
where.exe pwsh.exe >nul 2>&1 && set "PS_EXE=pwsh.exe"
"%PS_EXE%" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0powershell\build.ps1" -CcuOnly
exit /b %errorlevel%
