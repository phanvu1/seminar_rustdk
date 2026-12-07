@echo off
setlocal
set "CLIENT_DIR=%~dp0"
if "%CLIENT_DIR:~-1%"=="\" set "CLIENT_DIR=%CLIENT_DIR:~0,-1%"
set "HANDLER=%CLIENT_DIR%\vynex_url_handler.ps1"

reg add "HKCU\Software\Classes\vynex" /ve /d "URL:Vynex Remote Client Protocol" /f >nul
reg add "HKCU\Software\Classes\vynex" /v "URL Protocol" /d "" /f >nul
reg add "HKCU\Software\Classes\vynex\DefaultIcon" /ve /d "\"%CLIENT_DIR%\vynex.exe\",0" /f >nul
reg add "HKCU\Software\Classes\vynex\shell\open\command" /ve /d "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"%HANDLER%\" \"%%1\"" /f >nul

echo [OK] Da dang ky giao thuc vynex:// cho Vynex Client tai: %CLIENT_DIR%
pause
