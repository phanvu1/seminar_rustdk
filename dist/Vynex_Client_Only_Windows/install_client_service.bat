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

echo [1/4] Dang ky tu dong chay ngam Server + Tray khi dang nhap Windows...
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "VynexClientServer" /t REG_SZ /d "\"%CLIENT_EXE%\" --server" /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "VynexClientTray" /t REG_SZ /d "\"%CLIENT_EXE%\" --tray" /f >nul

echo [2/4] Thu cai dat Windows Service neu dang chay voi quyen Administrator...
net session >nul 2>&1
if %errorlevel%==0 (
    "%CLIENT_EXE%" --install-service >nul 2>&1
)

echo [3/4] Khoi chay Vynex Server chay an (--server) de luon Online 24/7...
powershell -NoProfile -Command "if (-not (Get-CimInstance Win32_Process -Filter \"Name='vynex.exe'\" | Where-Object { $_.CommandLine -like '*--server*' })) { exit 1 }" >nul 2>&1
if errorlevel 1 (
    start "" /D "%CLIENT_DIR%" "%CLIENT_EXE%" --server
)

echo [4/4] Khoi chay bieu tuong khay he thong (--tray)...
powershell -NoProfile -Command "if (-not (Get-CimInstance Win32_Process -Filter \"Name='vynex.exe'\" | Where-Object { $_.CommandLine -like '*--tray*' })) { exit 1 }" >nul 2>&1
if errorlevel 1 (
    start "" /D "%CLIENT_DIR%" "%CLIENT_EXE%" --tray
)

echo [OK] Da thiet lap Vynex Client chay ngam (Server + Tray) thanh cong!
echo      Du ban dong cua so vynex.exe, may van giu trang thai Online tren he thong.
pause
