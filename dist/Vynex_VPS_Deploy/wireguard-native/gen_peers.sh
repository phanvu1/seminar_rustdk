#!/bin/bash
# Tự sinh Peer WireGuard bằng wireguard-tools chính thức (wg genkey / wg pubkey / wg genpsk)
# Hỗ trợ mở rộng dải IP 10.13.0.0/16 (sinh được hàng nghìn Peer, vượt giới hạn 254 IP của /24).
#
# Cách dùng:
#   1) Sinh thêm peer mới giữ lại peer cũ:
#        bash gen_peers.sh 21 300 /config
#   2) Xóa toàn bộ peer cũ + tạo lại khóa Server mới hoàn toàn và sinh 300 peer mới (peer1 -> peer300):
#        RESET=1 bash gen_peers.sh 1 300 /config

set -e

START_IDX="${1:-1}"
COUNT="${2:-300}"
CONFIG_DIR="${3:-/home/ngob5405/vynex-server/wireguard-config}"
SERVER_ENDPOINT="${SERVER_ENDPOINT:-34.87.182.49:51820}"
ALLOWED_SUBNET="${ALLOWED_SUBNET:-10.13.0.0/16}"
RESET="${RESET:-0}"

WG0_CONF="$CONFIG_DIR/wg_confs/wg0.conf"

if [ "$RESET" = "1" ]; then
  echo "Đang sao lưu cấu hình cũ và làm sạch peer cũ..."
  mkdir -p "$CONFIG_DIR/wg_confs"
  if [ -f "$WG0_CONF" ]; then
    cp "$WG0_CONF" "${WG0_CONF}.bak.$(date +%Y%m%d_%H%M%S)"
  fi
  rm -rf "$CONFIG_DIR"/peer*

  SERVER_PRIV=$(wg genkey)
  SERVER_PUB=$(echo "$SERVER_PRIV" | wg pubkey)

  cat > "$WG0_CONF" <<EOF
[Interface]
Address = 10.13.13.1/16
ListenPort = 51820
PrivateKey = ${SERVER_PRIV}
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -A FORWARD -o %i -j ACCEPT; iptables -t nat -A POSTROUTING -o eth+ -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -D FORWARD -o %i -j ACCEPT; iptables -t nat -D POSTROUTING -o eth+ -j MASQUERADE
EOF
  chmod 600 "$WG0_CONF"
else
  if [ ! -f "$WG0_CONF" ]; then
    echo "Không tìm thấy $WG0_CONF (hãy chạy với RESET=1 để tạo mới hoàn toàn)"
    exit 1
  fi
  cp "$WG0_CONF" "${WG0_CONF}.bak.$(date +%Y%m%d_%H%M%S)"
  SERVER_PRIV=$(grep -E '^PrivateKey\s*=' "$WG0_CONF" | head -n 1 | cut -d'=' -f2- | tr -d ' \r')
  SERVER_PUB=$(echo "$SERVER_PRIV" | wg pubkey)
fi

END_IDX=$((START_IDX + COUNT - 1))
echo "Đang sinh $COUNT peer (peer${START_IDX} -> peer${END_IDX})..."

for i in $(seq "$START_IDX" "$END_IDX"); do
  # Tính IP trong dải 10.13.x.y (mỗi subnet .x cấp 253 IP từ .2 -> .254)
  IDX=$((i - 1))
  OCT3=$((13 + IDX / 253))
  OCT4=$((2 + IDX % 253))
  PEER_IP="10.13.${OCT3}.${OCT4}"

  PRIV_KEY=$(wg genkey)
  PUB_KEY=$(echo "$PRIV_KEY" | wg pubkey)
  PSK=$(wg genpsk)

  PEER_DIR="$CONFIG_DIR/peer${i}"
  mkdir -p "$PEER_DIR"

  cat > "$PEER_DIR/peer${i}.conf" <<EOF
[Interface]
Address = ${PEER_IP}/16
PrivateKey = ${PRIV_KEY}

[Peer]
PublicKey = ${SERVER_PUB}
PresharedKey = ${PSK}
Endpoint = ${SERVER_ENDPOINT}
AllowedIPs = ${ALLOWED_SUBNET}
PersistentKeepalive = 25
EOF
  chmod 600 "$PEER_DIR/peer${i}.conf"

  cat >> "$WG0_CONF" <<EOF

[Peer]
# peer${i}
PublicKey = ${PUB_KEY}
PresharedKey = ${PSK}
AllowedIPs = ${PEER_IP}/32
EOF
done

echo "Đã sinh xong $COUNT peer mới hoàn toàn vào $CONFIG_DIR và cập nhật $WG0_CONF."
echo "Chạy lệnh sau để áp dụng ngay vào container:"
echo "  sudo docker restart vynex-wireguard vynex_api"
