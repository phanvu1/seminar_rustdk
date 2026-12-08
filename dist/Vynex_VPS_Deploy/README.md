# Vynex Enterprise - Bộ Triển Khai VPS Mới (v2.0)

Thư mục này chứa toàn bộ mã nguồn và cấu hình sạch để dựng một **VPS Vynex Enterprise mới** trên **Ubuntu 22.04 / 24.04** (không chứa private key cũ của VPS cũ).

## Thành phần đi kèm
- `compose.yml`: Chạy toàn bộ 5 container (`wireguard`, `hbbs`, `hbbr`, `vynex_db` MySQL 8.0, `vynex_api` Dart Native + Web Portal).
- `api_dart/`: Mã nguồn API Backend + Web Portal (`build/web`) đã tích hợp `/api/client-config`, IPAM WireGuard, TOFU Password Sync, Quản lý Trụ sở.
- `wireguard-native/`: Image WireGuard tự build kèm script `gen_peers.sh` sinh mới khóa Server và 20 peer mặc định (`peer1` = `10.13.13.2`, `peer2` = `10.13.13.3` cho 2 máy Admin).
- `init_db/01_init.sql`: Script khởi tạo Database `RemoteDesktopDB_v3` tự động khi `vynex_db` chạy lần đầu.
- `sync_cpp/`: Mã nguồn daemon `vynex_device_sync.cpp` đồng bộ trạng thái Online/Offline & thông số hiệu năng.
- `deploy_vps.sh`: Script cài đặt và khởi chạy tự động tất cả thành phần trên.

## Các bước triển khai trên VPS mới
1. **Mở cổng Firewall trên Cloud (GCP / AWS / DigitalOcean / VPS):**
   - `UDP 51820` (WireGuard VPN)
   - `TCP 8000` (API Backend — hoặc tắt đi nếu chỉ cho đi qua VPN `10.13.13.1:8000`)
   - `TCP 8080` (Web Manager — hoặc tắt đi nếu chỉ cho đi qua VPN `10.13.13.1:8080`)
2. **Upload và giải nén lên VPS mới:**
   ```bash
   tar -xzf Vynex_VPS_Deploy_v2.0.tar.gz
   cd Vynex_VPS_Deploy
   chmod +x deploy_vps.sh wireguard-native/*.sh
   sudo bash deploy_vps.sh <IP_PUBLIC_VPS_MOI>
   ```
3. **Lấy file WireGuard cho 2 máy Admin:**
   - `wireguard-config/peer1/peer1.conf` (`10.13.13.2`)
   - `wireguard-config/peer2/peer2.conf` (`10.13.13.3`)
   *(Các máy nhân viên/IT mới có thể tạo trực tiếp từ màn hình Thiết bị trong Manager).*
4. **Kết nối Manager & Client sang VPS mới:**
   - Mở `vynex_manager.exe` -> bấm **"Đổi VPS / Đồng bộ"** (ở màn hình Đăng nhập hoặc trong Settings nếu là Admin) -> nhập `http://<IP_PUBLIC_VPS_MOI>:8000` (hoặc `http://10.13.13.1:8000` khi đã bật VPN).
   - Manager sẽ tự động lấy `ID / Relay / API / Public Key` mới của VPS mới và đồng bộ thẳng vào `vynex.exe`.
