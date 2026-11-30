@echo off
chcp 65001 >nul
title Vynex Enterprise - Quản Trị & IT Support
echo ==========================================================
echo    KHỞI CHẠY VYNEX ENTERPRISE (DÀNH CHO ADMIN / KỸ THUẬT IT)
echo ==========================================================
echo.
set SCRIPT_DIR=%~dp0

REM Tự động nạp cấu hình VPS mặc định nếu máy mới mở lần đầu
if not exist "%APPDATA%\Vynex\config\Vynex2.toml" (
    mkdir "%APPDATA%\Vynex\config" 2>nul
    (
        echo rendezvous_server = '10.13.13.1:21116'
        echo [options]
        echo custom-rendezvous-server = '10.13.13.1'
        echo relay-server = '10.13.13.1:21117'
        echo api-server = 'http://34.87.182.49:8000'
        echo key = 'NUvcbnr2VL3iLPCvmn2DjoZGMEtbQ27aEW1djMgev+M='
    ) > "%APPDATA%\Vynex\config\Vynex2.toml"
)
if not exist "%APPDATA%\RustDesk\config\RustDesk2.toml" (
    mkdir "%APPDATA%\RustDesk\config" 2>nul
    (
        echo rendezvous_server = '10.13.13.1:21116'
        echo [options]
        echo custom-rendezvous-server = '10.13.13.1'
        echo relay-server = '10.13.13.1:21117'
        echo api-server = 'http://34.87.182.49:8000'
        echo key = 'NUvcbnr2VL3iLPCvmn2DjoZGMEtbQ27aEW1djMgev+M='
    ) > "%APPDATA%\RustDesk\config\RustDesk2.toml"
)

echo [1/2] Đang kiểm tra tiến trình nền Vynex Client Engine...
tasklist /FI "IMAGENAME eq vynex.exe" 2>NUL | find /I /N "vynex.exe">NUL
if "%ERRORLEVEL%"=="0" (
    echo [+] Vynex Client Engine đang chạy sẵn sàng!
) else (
    echo [*] Đang khởi động Vynex Client Engine...
    start "" "%SCRIPT_DIR%Client\vynex.exe"
)

echo.
echo [2/2] Đang mở Dashboard Quản Trị & Hỗ Trợ Vynex Manager...
start "" "%SCRIPT_DIR%Manager\vynex_manager.exe"

echo.
echo ==========================================================
echo    HỆ THỐNG QUẢN TRỊ ĐÃ SẴN SÀNG!
echo ==========================================================
timeout /t 3 >nul
exit
