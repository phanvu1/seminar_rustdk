@echo off
setlocal
echo ==========================================================
echo   DONG BO CAU HINH VPS CHO VYNEX CLIENT (CHI DUNG WEB)
echo ==========================================================
set "API_URL=http://10.13.13.1:8000"
set /p "API_URL=Nhap dia chi API Server [Mac dinh: http://10.13.13.1:8000]: "
if "%API_URL%"=="" set "API_URL=http://10.13.13.1:8000"

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$url='%API_URL%'.TrimEnd('/') + '/api/client-config';" ^
  "$cfg=Invoke-RestMethod -Uri $url -TimeoutSec 6;" ^
  "$dir=Join-Path $env:APPDATA 'RustDesk\config';" ^
  "New-Item -ItemType Directory -Force -Path $dir | Out-Null;" ^
  "$toml=Join-Path $dir 'RustDesk2.toml';" ^
  "$content=@('[options]', ('custom-rendezvous-server = ''' + $cfg.id_server + ''''), ('relay-server = ''' + $cfg.relay_server + ''''), ('api-server = ''' + $cfg.api_server + ''''), ('key = ''' + $cfg.key + ''''), 'verification-method = ''both''');" ^
  "Set-Content -Path $toml -Value $content -Encoding UTF8;" ^
  "Write-Host '[OK] Da dong bo cau hinh VPS vao:' $toml -ForegroundColor Green;" ^
  "Write-Host ('     ID=' + $cfg.id_server + ' | Relay=' + $cfg.relay_server + ' | Key=' + $cfg.key)"

if %errorlevel% neq 0 (
    echo [LOI] Khong ket noi duoc toi %API_URL%/api/client-config. Hay kiem tra WireGuard VPN!
    pause
    exit /b 1
)

taskkill /IM vynex.exe /F >nul 2>&1
timeout /t 1 /nobreak >nul
start "" /D "%~dp0" "%~dp0vynex.exe" --server
start "" /D "%~dp0" "%~dp0vynex.exe" --tray
echo [OK] Da khoi dong lai vynex.exe (Server + Tray) voi cau hinh moi!
pause
