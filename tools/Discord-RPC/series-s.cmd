@echo off
setlocal
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "$p = Start-Process -FilePath 'python' -ArgumentList '\"%~dp0Discord_RPC.py\" --profile \"Series S Profile\"' -WindowStyle Hidden -PassThru -ErrorAction SilentlyContinue; if ($p) { $p.Id }"`) do set "RPC_PID=%%i"

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\launch.ps1" -SeriesS %*

if defined RPC_PID taskkill /PID %RPC_PID% /F /T >nul 2>&1
pause
