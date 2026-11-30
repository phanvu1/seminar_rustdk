@echo off
chcp 65001 >nul
title Vynex Enterprise Client - Máy Nhân Viên
echo ==========================================================
echo    KHỞI CHẠY VYNEX CLIENT (DÀNH CHO MÁY NHÂN VIÊN)
echo ==========================================================
echo.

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

echo [*] Đang khởi động Vynex Client Engine...
set SCRIPT_DIR=%~dp0
start "" "%SCRIPT_DIR%Client\vynex.exe"

echo.
echo [+] Vynex Client đã khởi chạy thành công!
echo [+] Vui lòng đọc ID và Mật khẩu trên cửa sổ Vynex cho Kỹ thuật viên IT
echo     để nhận hỗ trợ điều khiển từ xa.
echo ==========================================================
timeout /t 5 >nul
exit
