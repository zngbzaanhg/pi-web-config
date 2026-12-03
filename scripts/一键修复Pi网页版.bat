@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Pi Web One-Click Repair

rem Request administrator rights when started by a normal double-click.
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if /i "%~1"=="--no-open" set "NO_OPEN=1"
if /i "%~2"=="--no-pause" set "NO_PAUSE=1"
set "LOG=%~dp0logs\manual-repair.log"
if not exist "%~dp0logs" mkdir "%~dp0logs" >nul 2>&1

if /i "%~1"=="--force" set "FORCE=1"
if not defined FORCE (
    curl.exe --fail --silent --output NUL --max-time 10 http://127.0.0.1:30141/ >nul 2>&1
    if not errorlevel 1 (
        echo.
        echo pi-web is already responding normally - no restart needed.
        powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { $r = Invoke-WebRequest 'http://127.0.0.1:30141/api/agent/running' -UseBasicParsing -TimeoutSec 8; $d = ConvertFrom-Json $r.Content; if ($d.runningSessionIds.Count -gt 0) { 'A task is running right now - restarting would kill it.' } else { 'No task is running.' } } catch { 'Could not read run state.' }"
        echo To force a restart anyway, run this file with argument: --force
        echo %DATE% %TIME% ALREADY_HEALTHY >> "%LOG%"
        if not defined NO_OPEN start "" "http://127.0.0.1:30141/"
        ping 127.0.0.1 -n 6 >nul
        exit /b 0
    )
)

echo.
echo [1/4] Stopping PiWeb-Server...
sc.exe stop PiWeb-Server >nul 2>&1
ping 127.0.0.1 -n 5 >nul

echo [2/4] Cleaning up leftover pi-web processes...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'node.exe' -and $_.CommandLine -and ($_.CommandLine.Contains('@agegr\pi-web') -or $_.CommandLine.Contains('next start -p 30141')) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
ping 127.0.0.1 -n 3 >nul

echo Waiting for port 30141 to be released...
for /l %%I in (1,1,12) do (
    netstat -ano | findstr /C:":30141 " | findstr /C:"LISTENING" >nul
    if errorlevel 1 goto :portfree
    ping 127.0.0.1 -n 6 >nul
)
echo ERROR: Port 30141 is still occupied by an old process.
echo %DATE% %TIME% PORT_BUSY >> "%LOG%"
if not defined NO_PAUSE pause
exit /b 1

:portfree
echo [3/4] Starting PiWeb-Server...
sc.exe start PiWeb-Server >nul 2>&1

echo [4/4] Checking http://127.0.0.1:30141/ ...
set "REPAIR_OK=0"
for /l %%I in (1,1,18) do (
    curl.exe --fail --silent --output NUL --max-time 10 http://127.0.0.1:30141/ >nul 2>&1
    if not errorlevel 1 (
        set "REPAIR_OK=1"
        goto :healthy
    )
    echo Waiting for pi-web... attempt %%I of 18
    ping 127.0.0.1 -n 6 >nul
)

echo.
echo REPAIR FAILED: pi-web is still not responding.
echo Please send this file for diagnosis: %~dp0logs\watchdog.log
echo %DATE% %TIME% FAILED >> "%LOG%"
if not defined NO_PAUSE pause
exit /b 1

:healthy
echo.
echo SUCCESS: pi-web is running normally.
echo Address: http://127.0.0.1:30141/
echo This window will close automatically. Pi Web keeps running as a Windows service.
echo %DATE% %TIME% SUCCESS >> "%LOG%"
if not defined NO_OPEN start "" "http://127.0.0.1:30141/"
exit /b 0
