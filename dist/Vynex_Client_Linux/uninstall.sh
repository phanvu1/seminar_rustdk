#!/bin/bash
# ==============================================================================
# VYNEX ENTERPRISE LINUX - COMPLETE UNINSTALLER
# Gỡ bỏ sạch sẽ Vynex Client (RustDesk), Vynex Manager & Cấu hình VPN trên Ubuntu
# ==============================================================================

echo "=========================================================="
echo "    BẮT ĐẦU GỠ BỎ VYNEX ENTERPRISE (CLIENT & MANAGER)     "
echo "=========================================================="

TARGET_USER="${SUDO_USER:-$USER}"
USER_HOME=$(getent passwd "$TARGET_USER" | cut -d: -f6)
[ -z "$USER_HOME" ] && USER_HOME="$HOME"

# 1. Dừng và vô hiệu hóa dịch vụ RustDesk Client
echo "[1/5] Dừng dịch vụ Vynex Client..."
sudo systemctl stop rustdesk 2>/dev/null || true
sudo systemctl disable rustdesk 2>/dev/null || true
pkill -f rustdesk 2>/dev/null || true

# 2. Gỡ bỏ gói RustDesk cài đặt qua APT/DPKG
echo "[2/5] Gỡ bỏ gói phần mềm Vynex / RustDesk Engine..."
sudo apt remove --purge -y rustdesk 2>/dev/null || sudo dpkg -P rustdesk 2>/dev/null || true
sudo apt autoremove -y 2>/dev/null || true

# 3. Xóa toàn bộ file cấu hình và cache Vynex Client
echo "[3/5] Dọn dẹp cấu hình và bộ nhớ đệm..."
sudo rm -rf /etc/rustdesk
rm -rf "$USER_HOME/.config/rustdesk"
rm -rf "$USER_HOME/.local/share/rustdesk"
rm -rf "$HOME/.config/rustdesk" 2>/dev/null || true
rm -rf "$HOME/.local/share/rustdesk" 2>/dev/null || true
sudo rm -f /usr/share/applications/rustdesk.desktop

# 4. Tắt và xóa cấu hình VPN WireGuard (nếu có)
echo "[4/5] Tắt hầm VPN nội bộ..."
sudo wg-quick down wg0 2>/dev/null || true
sudo rm -f /etc/wireguard/wg0.conf

# 5. Xóa shortcut trên màn hình Desktop của người dùng
echo "[5/5] Xóa các biểu tượng ứng dụng trên Desktop..."
DESKTOP_DIR="$USER_HOME/Desktop"

if [ -d "$DESKTOP_DIR" ]; then
    rm -f "$DESKTOP_DIR/Vynex_Client.desktop"
    rm -f "$DESKTOP_DIR/Vynex_Manager.desktop"
fi
rm -f "$HOME/Desktop/Vynex_Client.desktop" 2>/dev/null || true
rm -f "$HOME/Desktop/Vynex_Manager.desktop" 2>/dev/null || true

echo "=========================================================="
echo "    ĐÃ GỠ BỎ HOÀN TẤT VYNEX CLIENT & MANAGER TRÊN LINUX!  "
echo "  - Vynex Client Engine: Đã gỡ bỏ sạch sẽ                 "
echo "  - Vynex Manager Shortcuts: Đã xóa khỏi Desktop           "
echo "  - Hầm VPN WireGuard: Đã tắt và xóa cấu hình              "
echo "=========================================================="
