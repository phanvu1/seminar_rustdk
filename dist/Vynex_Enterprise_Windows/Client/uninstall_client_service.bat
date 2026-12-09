@echo off
setlocal
set "CLIENT_DIR=%~dp0"
if "%CLIENT_DIR:~-1%"=="\" set "CLIENT_DIR=%CLIENT_DIR:~0,-1%"
set "CLIENT_EXE=%CLIENT_DIR%\vynex.exe"
if not exist "%CLIENT_EXE%" set "CLIENT_EXE=%CLIENT_DIR%\rustdesk.exe"

reg delete "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "VynexClientServer" /f >nul 2>&1
reg delete "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "VynexClientTray" /f >nul 2>&1
net session >nul 2>&1
if %errorlevel%==0 (
    if exist "%CLIENT_EXE%" "%CLIENT_EXE%" --uninstall-service >nul 2>&1
)
taskkill /IM vynex.exe /F >nul 2>&1

echo [OK] Da go bo che do tu dong chay ngam Vynex Client.
pause
