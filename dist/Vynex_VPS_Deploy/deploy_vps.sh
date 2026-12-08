#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "=========================================================="
echo "   VYNEX ENTERPRISE - TRIỂN KHAI TỰ ĐỘNG TRÊN VPS MỚI    "
echo "=========================================================="

# 1. Xác định IP Public của VPS mới
VPS_IP="${1:-}"
if [ -z "$VPS_IP" ] && [ -f .env ]; then
    VPS_IP=$(grep -E '^VPS_PUBLIC_IP=' .env | cut -d'=' -f2- | tr -d ' \r')
fi
if [ -z "$VPS_IP" ] || [ "$VPS_IP" = "YOUR_NEW_VPS_IP" ]; then
    VPS_IP=$(curl -s --max-time 5 https://api.ipify.org || curl -s --max-time 5 ifconfig.me || true)
fi
if [ -z "$VPS_IP" ]; then
    read -rp "Nhập IP Public của VPS mới: " VPS_IP
fi
if [ -z "$VPS_IP" ]; then
    echo "[LOI] Không xác định được VPS_PUBLIC_IP."
    exit 1
fi
echo "[+] Sử dụng IP Public VPS: $VPS_IP"

# 2. Tạo file .env nếu chưa có
if [ ! -f .env ]; then
    cp .env.example .env
fi
sed -i "s/^VPS_PUBLIC_IP=.*/VPS_PUBLIC_IP=${VPS_IP}/" .env

# 3. Cài Docker, Docker Compose, WireGuard tools và bộ biên dịch C++ sync nếu chưa có
echo "[1/5] Kiểm tra và cài đặt Docker, wireguard-tools, libmysqlclient-dev..."
if ! command -v docker >/dev/null 2>&1; then
    curl -fsSL https://get.docker.com | sh
fi
apt-get update -y
apt-get install -y wireguard-tools g++ libmysqlclient-dev curl

# 4. Sinh mới hoàn toàn WireGuard Server key + 20 peer mặc định (peer1, peer2 cho Admin)
if [ ! -f "$SCRIPT_DIR/wireguard-config/wg_confs/wg0.conf" ]; then
    echo "[2/5] Sinh khóa WireGuard mới và 20 peer (peer1=10.13.13.2, peer2=10.13.13.3)..."
    RESET=1 SERVER_ENDPOINT="${VPS_IP}:51820" bash "$SCRIPT_DIR/wireguard-native/gen_peers.sh" 1 20 "$SCRIPT_DIR/wireguard-config"
else
    echo "[2/5] Đã có cấu hình WireGuard tại wireguard-config/wg_confs/wg0.conf, giữ nguyên."
fi

# 5. Build và khởi động toàn bộ Docker stack (WireGuard + HBBS + HBBR + MySQL + API + Web)
echo "[3/5] Build và khởi động các container Vynex..."
docker compose up -d --build

# 6. Biên dịch và cài đặt systemd service vynex-device-sync (đồng bộ trạng thái peer & hiệu năng)
echo "[4/5] Cài đặt service đồng bộ thiết bị (vynex-device-sync)..."
g++ -O2 -std=c++17 "$SCRIPT_DIR/sync_cpp/vynex_device_sync.cpp" -lmysqlclient -lpthread -o /usr/local/bin/vynex_device_sync

cat > /etc/systemd/system/vynex-device-sync.service <<EOF
[Unit]
Description=Vynex Enterprise WireGuard & Device Sync Daemon
After=network-online.target docker.service
Wants=docker.service

[Service]
Type=simple
Environment=MYSQL_HOST=127.0.0.1
Environment=MYSQL_PORT=3306
Environment=MYSQL_USER=root
Environment=MYSQL_PASSWORD=vynex123
Environment=MYSQL_DATABASE=RemoteDesktopDB_v3
ExecStart=/usr/local/bin/vynex_device_sync
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now vynex-device-sync.service

# 7. Kiểm tra trạng thái cuối cùng
echo "[5/5] Kiểm tra API & Client Config..."
sleep 4
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
echo ""
echo "[*] Endpoint /api/client-config:"
curl -s "http://127.0.0.1:8000/api/client-config" || true
echo ""
echo "=========================================================="
echo "  TRIỂN KHAI VPS MỚI HOÀN TẤT!"
echo "  - Web Manager : http://${VPS_IP}:8080 (hoặc http://10.13.13.1:8080 qua VPN)"
echo "  - API Backend : http://${VPS_IP}:8000"
echo "  - WireGuard   : ${VPS_IP}:51820 (UDP)"
echo "  - File Admin 1: $SCRIPT_DIR/wireguard-config/peer1/peer1.conf (10.13.13.2)"
echo "  - File Admin 2: $SCRIPT_DIR/wireguard-config/peer2/peer2.conf (10.13.13.3)"
echo "  * Nhớ mở Firewall Cloud (UDP 51820, TCP 8000, TCP 8080)."
echo "  * Trên Vynex Manager, bấm 'Đổi VPS / Đồng bộ' -> nhập http://${VPS_IP}:8000"
echo "=========================================================="
