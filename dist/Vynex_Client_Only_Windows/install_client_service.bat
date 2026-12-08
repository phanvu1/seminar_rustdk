@echo off
setlocal
set "CLIENT_DIR=%~dp0"
if "%CLIENT_DIR:~-1%"=="\" set "CLIENT_DIR=%CLIENT_DIR:~0,-1%"
set "CLIENT_EXE=%CLIENT_DIR%\vynex.exe"
if not exist "%CLIENT_EXE%" set "CLIENT_EXE=%CLIENT_DIR%\rustdesk.exe"

if not exist "%CLIENT_EXE%" (
    echo [LOI] Khong tim thay vynex.exe hoac rustdesk.exe trong: %CLIENT_DIR%
    pause
    exit /b 1
)

echo [1/3] Dang ky tu dong chay ngam khi dang nhap Windows...
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "VynexClientTray" /t REG_SZ /d "\"%CLIENT_EXE%\" --tray" /f >nul

echo [2/3] Thu cai dat Windows Service neu dang chay voi quyen Administrator...
net session >nul 2>&1
if %errorlevel%==0 (
    "%CLIENT_EXE%" --install-service >nul 2>&1
)

echo [3/3] Khoi chay Vynex Client chay ngam ngay bay gio...
tasklist /FI "IMAGENAME eq vynex.exe" /NH | find /I "vynex.exe" >nul
if errorlevel 1 (
    start "" /D "%CLIENT_DIR%" "%CLIENT_EXE%" --tray
)

echo [OK] Da thiet lap Vynex Client tu dong chay ngam thanh cong!
echo      May nhan vien se luon Online san sang nhan ho tro tu xa.
pause
