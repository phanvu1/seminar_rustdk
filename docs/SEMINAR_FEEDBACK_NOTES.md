# TỔNG HỢP GÓP Ý & CÂU HỎI PHẢN BIỆN SEMINAR — VYNEX ENTERPRISE

> **Mục đích:** Ghi lại toàn bộ nhận xét, câu hỏi của Thầy sau buổi báo cáo để chuẩn bị phương án trả lời, bổ sung kỹ thuật/tính năng còn thiếu, và cập nhật lại bộ slide [`Vynex_Enterprise_Seminar.pptx`](Vynex_Enterprise_Seminar.pptx) khi hoàn tất.  
> **Cập nhật lần cuối:** 08/12/2026

---

## Bảng theo dõi nhanh (Checklist)

| # | Chủ đề góp ý / Câu hỏi của Thầy | Hướng xử lý | Trạng thái | Cần sửa Slide? |
|---:|---|---|---|:---:|
| 1 | Bảo mật WireGuard VPN (mã nguồn mở bên thứ 3) & *"Có tự set VPN của mình không?"* | Đã thay `linuxserver/wireguard` bằng image tự build `vynex-wireguard-native:latest` (`ubuntu:24.04` + `wireguard-tools`) trên VPS & đồng bộ vào `server/` | Đã triển khai trên VPS | Có (làm rõ Self-hosted + `wireguard-tools`) |
| 2 | Cổng `:8000` của API vs WireGuard & việc container `linuxserver/wireguard` tự sinh Peer | Làm rõ tách biệt `vynex_api` (`:8000`) & `vynex-wireguard` (`51820/udp`), giải thích quyền kiểm soát khóa trên VPS | Đã tổng hợp phương án | Không (chỉ nắm để trả lời) |
| 3 | Nâng cấp cấp phát Peer VPN động theo thiết bị (IPAM chống trùng, Zero-Downtime) | Chỉ giữ Server (`10.13.13.1`) + 2 Admin Peer (`10.13.13.2`, `10.13.13.3`); thêm bảng `VpnPeers` (`UNIQUE ip_address`), API `POST /api/devices/{id}/provision-vpn` nạp nóng `wg set`, tự thu hồi khi xóa máy, dọn sạch dữ liệu cũ | Đã triển khai & test live | Có (nâng cấp Slide Kiến trúc/Triển khai) |
| 4 | Nhập mật khẩu máy đích 1 lần đầu (TOFU), các lần sau chỉ cần xin/duyệt quyền | Thêm bảng `TrustedCredentials` lưu mật khẩu mã hóa theo cặp `(it_user_id, device_id)`, chỉ giải mã trả về khi `/api/permissions/check` hợp lệ (`allowed=True`), tích hợp dialog nhập 1 lần vào Flutter | Đã triển khai & test live | Có (bổ sung luồng Kết nối & Bảo mật) |
| 5 | Chuyển các thành phần Python sang **C/C++** hoặc **Dart** (triệt để) | Chuyển `vynex_device_sync` sang **C++** (`2.3 MiB` RAM), chuyển toàn bộ Backend API sang **Dart Native** (`4.125 MiB` RAM, giảm ~25x so với Python), chuyển script test tải sang **Dart CLI** | Đã triển khai & test live | Có (cập nhật Tech Stack & RAM biểu đồ) |
| 6 | Mở rộng phiên bản **Web Manager** chạy trên trình duyệt | Tách `dart:io` bằng conditional imports (`platform_helper`, `vynex_launcher_web`), hỗ trợ tải file trực tiếp qua trình duyệt, gọi `vynex.exe` qua giao thức `vynex://` đa HĐH (`register_vynex_url.bat`/`.sh`), host Web tại `http://10.13.13.1:8080` trong `vynex_api` | Đã triển khai & test live | Có (bổ sung Web Portal & `vynex://`) |
| 7 | Đề xuất cấu hình Server, Dịch vụ & Dữ liệu cho doanh nghiệp **100 người** | Tính toán sizing từ số liệu đo thực tế (RAM ~480 MiB dịch vụ, DB ~500 MB/năm, băng thông theo số phiên đồng thời 1080p) và đưa ra cấu hình chuẩn | Đã tổng hợp số liệu | Có (thêm bảng Sizing 100 người) |
| 8 | Mở rộng triển khai trên **iOS** (**Không triển khai app native** — nêu khó khăn) | **Không triển khai `.ipa` native** do bắt buộc phải có macOS/Xcode, Apple Developer (\$99/năm, gói free hết hạn sau 7 ngày) và sandbox iOS cấm điều khiển từ xa vào thiết bị; dùng **Web Manager Safari** (`http://10.13.13.1:8080` + WireGuard iOS) thay thế | Không triển khai native (dùng Web) | Có (nêu khó khăn iOS & Web fallback) |
| 9 | Tự chạy ngầm Vynex Client trên máy nhân viên (Always-Online) | Tạo `install_client_service.bat` (Windows Run/Service `--tray`) & `install.sh` (Linux `systemctl restart rustdesk`), nâng cấp `vynex_launcher_io.dart` theo dõi đóng phiên theo đúng **PID** | Đã triển khai & đóng gói `dist` | Có (nhắc tính năng Always-Online) |
| 10 | Cấu hình Server / VPS động & đồng bộ tự động sang `vynex.exe` | Thêm `GET /api/client-config` đọc key thật từ `hbbs`, lưu cấu hình bền vững không fallback nhầm, tự ghi `RustDesk2.toml` và khởi động lại `vynex.exe --tray`; cho phép đổi VPS trước đăng nhập (3 vai trò) và sau đăng nhập (chỉ Admin) | Đã triển khai & test live | Có (nêu tính năng đổi VPS) |
| 11 | Đồng bộ Mật khẩu cố định (`Permanent Password`) cho cơ chế TOFU | Khắc phục việc `vynex.exe` tự xoay mật khẩu 1 lần sau mỗi phiên bằng `ensureLocalClientPermanentPassword()` + `POST /api/devices/sync-permanent-password` lưu mã hóa vào `Devices.encrypted_permanent_password` | Đã triển khai & đóng gói `dist` | Có (giải thích TOFU + mật khẩu cố định) |
| 12 | Bộ cài tách lẻ cho VPS mới, Client-only (Web) & sức tải Web Client | Tạo `Vynex_VPS_Deploy_v2.0.tar.gz` (dựng VPS mới 1 lệnh), `Vynex_Client_Only_Windows_v2.0.zip` (chỉ Client cho máy dùng Web) và đánh giá tải Web Client trên VPS `2 vCPU / 2 GB RAM` (~10–15 phiên đồng thời) | Đã đóng gói & đẩy GitHub | Có (nếu trình bày mở rộng) |

---

## Chi tiết từng Note

### Note #1: Bảo mật WireGuard VPN (mã nguồn mở bên thứ 3) & *"Có tự set VPN của mình không?"*

- **Câu hỏi / Góp ý của Thầy:**
  1. *"Làm sao đảm bảo cái này bảo mật vì nó đang dùng mã nguồn mở do một bên thứ 3 cung cấp?"*
  2. Note ghi nhanh: **`"có tự set VPN của mình không"`**

- **Tổng kết cải tiến cho Note #1 (Trước ➔ Điểm yếu ➔ Khắc phục ➔ Điểm mạnh):**
  1. **Trước đó đã làm gì:**
     - Sử dụng Docker image đóng gói sẵn `linuxserver/wireguard:latest` trong `compose.yml` với cấu hình `PEERS=20` và `INTERNAL_SUBNET=10.13.13.0/24` để tự động khởi tạo VPN Server cùng 20 file cấu hình Peer (`peer1` ➔ `peer20`).
  2. **Điểm yếu / Điểm dễ bị Thầy bắt bẻ:**
     - **Lệ thuộc image đóng gói sẵn của bên thứ 3:** Quá trình sinh cặp khóa Server (`PrivateKey`) và khóa 20 Peer (`peer1..peer20`) do script bên trong image `linuxserver/wireguard` thực hiện, dễ bị đặt nghi vấn về nguồn gốc tin cậy (*"lỡ tác giả image đóng gói sẵn có cơ chế thu thập hoặc biết trước khóa/peer thì sao?"*).
     - **Giới hạn quy mô IP:** Cấu hình cũ dùng subnet `/24` (`10.13.13.0/24`) chỉ cấp tối đa 253 máy trạm, chưa đáp ứng khi mở rộng lên hàng trăm máy trở lên.
  3. **Đã khắc phục bằng phương pháp nào (Đã triển khai thực tế trên VPS):**
     - **Loại bỏ hoàn toàn image `linuxserver/wireguard:latest`**, thay bằng image tự build [`vynex-wireguard-native:latest`](../server/wireguard-native/Dockerfile) xây dựng trực tiếp từ nền `ubuntu:24.04` gốc và chỉ cài gói `wireguard-tools` chính thức từ kho lưu trữ Ubuntu (xác thực chữ ký số GPG).
     - Tự viết [`entrypoint.sh`](../server/wireguard-native/entrypoint.sh) và [`gen_peers.sh`](../server/wireguard-native/gen_peers.sh) dùng trực tiếp lệnh chuẩn `wg genkey` / `wg pubkey` / `wg genpsk`.
     - Chạy `RESET=1` để **xóa sạch toàn bộ 20 peer cũ**, sinh lại **cặp khóa Server mới hoàn toàn** và tạo mới **300 peer (`peer1` ➔ `peer300`)** trên dải **`10.13.0.0/16`** (`10.13.13.1/16` gateway; `10.13.13.2` ➔ `10.13.14.48`), đồng thời đồng bộ toàn bộ về [`dist/Admin_VPN_Peers_Vault`](../dist/Admin_VPN_Peers_Vault) và giữ nguyên luồng chạy của `vynex_api`, `hbbs`, `hbbr`.
  4. **Điểm mạnh sau khi khắc phục:**
     - **Chủ động 100% & Zero-Trust:** Toàn bộ khóa Server và 300 Peer được sinh trực tiếp bởi nhóm trên VPS riêng, không qua bất kỳ image đóng gói trung gian nào của bên thứ 3.
     - **Chuỗi tin cậy minh bạch (Chain of Trust):** WireGuard do Jason A. Donenfeld phát triển nhưng đã được chính **Linus Torvalds** (người sáng lập Linux) và đội ngũ bảo trì nhân mạng Linux Kernel kiểm duyệt, hợp nhất trực tiếp vào nhân Linux từ bản 5.6, đồng thời được kiểm chứng toán học (*formal verification*); kết hợp với gói `wireguard-tools` chính thức có chữ ký GPG của Ubuntu — cùng mức tin cậy với OpenSSH/OpenSSL.
     - **Mở rộng quy mô (Scalability):** Chuyển sang subnet `/16` (`10.13.0.0/16`) cho phép cấp phát hàng nghìn Peer (hiện đã sẵn sàng 300 Peer), vượt xa giới hạn 253 IP của `/24`.
     - **Không đứt gãy hệ thống:** Giữ nguyên kiến trúc cô lập mạng `network_mode: "service:wireguard"` cho `hbbs`, `hbbr`, `vynex_api` và cơ chế đồng bộ heartbeat 3s (`vynex_device_sync.py`).

- **Phân tích & Cơ sở kỹ thuật:**
  1. **VPN là gì?**
     - Mạng riêng ảo tạo đường hầm mã hóa xuyên qua Internet công cộng, gom các máy (Admin, IT, Nhân viên, VPS) vào chung một mạng LAN ảo nội bộ (`10.13.0.0/16`).
     - Toàn bộ lưu lượng đi qua tunnel đều được mã hóa; API (`:8000`) và MySQL nằm trong mạng VPN nên người ngoài Internet không truy cập trực tiếp được.
  2. **WireGuard VPN có thật sự đảm bảo bảo mật không? Tại sao?**
     - **Thuật toán mã hóa chuẩn công nghiệp:** ChaCha20-Poly1305 (mã hóa & xác thực gói tin), Curve25519 (trao đổi khóa), BLAKE2s (băm), xây dựng trên Noise Protocol Framework.
     - **Mã nguồn siêu gọn (~4.000 dòng code):** Nhỏ hơn hàng chục lần so với OpenVPN/IPsec ➔ diện tích tấn công (*attack surface*) rất nhỏ, dễ kiểm toán, khó giấu backdoor.
     - **Tích hợp chính thức trong nhân Linux (Kernel 5.6+):** Được cộng đồng bảo mật toàn cầu audit công khai liên tục.
     - **Cơ chế khóa bất đối xứng & Silent Drop:** Chỉ nhận gói tin có chữ ký đúng từ cặp Public/Private Key đã khai báo; gói tin lạ gửi tới cổng WireGuard bị server im lặng bỏ qua (không phản hồi), chống dò quét port.
     - **Về vấn đề "mã nguồn mở bên thứ 3":** Theo nguyên tắc *Kerckhoffs* trong an toàn thông tin, độ an toàn nằm ở **Private Key** và thuật toán được kiểm chứng công khai, không nằm ở việc giấu code (tương tự OpenSSL, SSH, HTTPS/TLS, Linux).
  3. **Có tự set up VPN không dùng bên thứ 3 được không? Có phức tạp không?**
     - **Tự dựng VPN Server riêng (Self-host):** Không phức tạp — **đồ án đã thực hiện cách này** (`vynex-wireguard` chạy trên VPS riêng của nhóm, tự quản lý toàn bộ cặp khóa, không qua server trung gian của NordVPN / Tailscale / Radmin).
     - **Tự code giao thức VPN từ con số 0 (tự viết driver TUN/TAP + tự chế mật mã):** Rất phức tạp và **không nên làm** (*"Don't roll your own crypto"*), vì sai sót nhỏ ở khâu trao đổi khóa hoặc nonce sẽ làm mất an toàn toàn bộ hệ thống.
  4. **WireGuard Kernel & `wireguard-tools` — Cơ sở tin cậy (Chain of Trust):**
     - **WireGuard Kernel (từ Linux Kernel 5.6+):** Là module chính thức nằm trực tiếp trong nhân Linux, đã được kiểm chứng hình thức (*formal verification*) và audit công khai.
     - **`wireguard-tools` (`wg`, `wg-quick`):** Chỉ là công cụ dòng lệnh chuẩn từ kho Ubuntu chính thức (có chữ ký số **GPG** của Canonical/Ubuntu) để sinh khóa 32-byte Curve25519 và nạp `wg0.conf` vào nhân Linux.
     - **Mức tin cậy:** Nằm chung chuỗi tin cậy với chính hệ điều hành Ubuntu, OpenSSH và OpenSSL (HTTPS).
  5. **Giải mã ý câu note `"có tự set VPN của mình không"`:**
     - **Khả năng cao nhất:** Thầy nghe "WireGuard VPN" nên hiểu nhầm nhóm đang thuê/xài nhờ dịch vụ VPN của nhà cung cấp ngoài, nên hỏi lại xem nhóm có **tự dựng VPN server riêng trên hạ tầng của mình không**.
     - **Khả năng bổ sung:** Thầy hỏi nhóm có tự cấu hình VPN theo bài toán riêng không (nhóm đã cấu hình Split Tunnel `10.13.0.0/16`, Admin IP Binding theo Peer 1, và service `vynex_device_sync.py` đọc handshake WireGuard mỗi 3s để đồng bộ trạng thái & băng thông).
  6. **Phương án thay thế image `linuxserver/wireguard` bằng `wireguard-tools` chính thức (triệt để Zero-Trust):**
     - **Hiện trạng trên VPS (`34.87.182.49`):** `vynex_api`, `vynex-hbbs` và `vynex-hbbr` đang dùng `network_mode: service:vynex-wireguard` (khai báo tại `/home/ngob5405/vynex-server/`), còn `vynex_device_sync.py` gọi `docker exec vynex-wireguard wg show wg0 dump`.
     - **Cách A (Khuyến nghị — Ít rủi ro nhất): Tự build image từ `ubuntu:24.04` + `wireguard-tools`**
       - Không dùng image đóng gói sẵn `linuxserver/wireguard` nữa, thay bằng `Dockerfile` tự build chỉ cài `wireguard-tools` + `iproute2` + `iptables` từ repo chính thức của Ubuntu (`apt install`).
       - Giữ nguyên `network_mode: service:vynex-wireguard`, giữ nguyên `wg0.conf` (hoặc tự chạy `wg genkey` lại để đổi toàn bộ khóa mới) và `vynex_device_sync.py` chạy tiếp bình thường.
     - **Cách B (Cài trực tiếp trên Host Ubuntu, bỏ container VPN):**
       - Chạy `sudo apt update && sudo apt install -y wireguard wireguard-tools`, chép `wg0.conf` vào `/etc/wireguard/wg0.conf` và bật `sudo systemctl enable --now wg-quick@wg0`.
       - Chỉnh `docker-compose.yml` của `vynex_api`, `vynex-hbbs`, `vynex-hbbr` bỏ `network_mode: service:vynex-wireguard` (chuyển sang `network_mode: host` hoặc bridge + mở port nội bộ VPN), và sửa `server/vynex_device_sync.py` từ `docker exec vynex-wireguard wg show wg0 dump` thành `wg show wg0 dump`.

- **Câu trả lời mẫu khi bảo vệ lại với Thầy:**
  > *"Thưa thầy, bọn em **tự dựng (self-host) WireGuard VPN Server riêng** trên VPS của nhóm, tự cấp dải IP nội bộ `10.13.0.0/16` và tự quản lý toàn bộ cặp Private/Public Key cho từng Peer, nên không có dữ liệu nào đi qua máy chủ của bên thứ 3 ạ. Còn về việc dùng giao thức mã nguồn mở WireGuard thay vì tự viết thuật toán mã hóa từ đầu là theo chuẩn bảo mật công nghiệp: WireGuard nằm sẵn trong nhân Linux, chỉ khoảng 4.000 dòng code được audit công khai, dùng ChaCha20-Poly1305 và Curve25519 nên độ an toàn nằm ở khóa bí mật do nhóm tự nắm giữ chứ không phụ thuộc vào việc giấu mã nguồn."*

- **Cập nhật Slide dự kiến:**
  - Trên Slide Kiến trúc & Bảo mật, ghi rõ: **"Self-hosted WireGuard VPN (tự dựng trên VPS riêng, không qua bên thứ 3)"** và thêm 1 dòng ngắn về thuật toán **ChaCha20-Poly1305 / Curve25519**.

- **Hướng dẫn thao tác chuẩn khi cần sinh Peer mới (tránh lỗi chạy nhầm cửa sổ):**
  > **Quy tắc nhớ nhanh:** Lệnh `scp` luôn chạy ở **PowerShell trên máy Windows** (tại `D:\HKI 2026-2027\Seminar\seminar_rustdk`). Các lệnh `sudo docker ...` chạy ở **cửa sổ SSH trên VPS** (`phanv@vynex-server:~$`).

  1. **Đẩy script `gen_peers.sh` lên VPS (chạy ở PowerShell Windows):**
     ```powershell
     scp server/wireguard-native/gen_peers.sh phanv@34.87.182.49:/tmp/gen_peers.sh
     ```
  2. **Chép script vào container `vynex-wireguard` (chạy ở SSH VPS):**
     ```bash
     sudo docker cp /tmp/gen_peers.sh vynex-wireguard:/tmp/gen_peers.sh
     ```
  3. **Chạy sinh Peer (chọn 1 trong 2 chế độ, chạy ở SSH VPS):**
     - *Cách 1 — Sinh thêm (giữ lại peer cũ, ví dụ sinh thêm 50 peer từ `peer301` ➔ `peer350`):*
       ```bash
       sudo docker exec vynex-wireguard bash /tmp/gen_peers.sh 301 50 /config
       ```
     - *Cách 2 — Xóa sạch toàn bộ peer cũ, tạo lại Server Key mới & sinh 300 peer (`peer1` ➔ `peer300`):*
       ```bash
       sudo docker exec -e RESET=1 vynex-wireguard bash /tmp/gen_peers.sh 1 300 /config
       ```
  4. **Áp dụng & kiểm tra lại số Peer đang chạy (chạy ở SSH VPS):**
     ```bash
     sudo docker restart vynex-wireguard vynex_api
     sudo docker exec vynex-wireguard wg show wg0 peers | wc -l
     ```
  5. **Tải toàn bộ `peer*.conf` mới về `dist\Admin_VPN_Peers_Vault` (chạy ở PowerShell Windows):**
     ```powershell
     ssh phanv@34.87.182.49 'sudo tar -czf /tmp/peers300.tar.gz -C /home/ngob5405/vynex-server/wireguard-config $(sudo ls /home/ngob5405/vynex-server/wireguard-config | grep "^peer") && sudo chmod 644 /tmp/peers300.tar.gz'
     scp phanv@34.87.182.49:/tmp/peers300.tar.gz peers300.tar.gz
     Remove-Item "dist\Admin_VPN_Peers_Vault\peer*.conf" -Force
     tar -xzf peers300.tar.gz --strip-components=1 -C "dist\Admin_VPN_Peers_Vault"
     Remove-Item peers300.tar.gz -Force
     ```

---

---


---

### Note #3: Cấp phát Peer WireGuard VPN động (IPAM chống trùng & Zero-Downtime)

- **Trước đó:** Sinh hàng loạt Peer tĩnh (20 hoặc 300 peer) từ trước, phải quản lý file thủ công và dễ dư thừa/lệch IP.
- **Phương pháp khắc phục đã triển khai:**
  1. **Chỉ giữ cố định hạ tầng lõi:** Server (`10.13.13.1`) và **2 Peer Admin cố định** (`10.13.13.2`, `10.13.13.3`, khóa đăng nhập Admin tại `ALLOWED_ADMIN_IPS`).
  2. **IPAM chống trùng tuyệt đối:** Tạo bảng `VpnPeers` trong MySQL với ràng buộc `UNIQUE(ip_address)` và `UNIQUE(public_key)`. Trước khi cấp, Backend quét hợp nhất IP từ `VpnPeers`, `Devices`, `wg0.conf` và dải giữ riêng để chọn IP trống kế tiếp từ `10.13.13.4+` trên dải `10.13.0.0/16`.
  3. **Nạp nóng không gián đoạn (Zero-Downtime):** `vynex_api` (tích hợp `wireguard-tools`, `--cap-add NET_ADMIN`) gọi trực tiếp `wg genkey` / `wg pubkey` / `wg genpsk` và `wg set wg0 peer ... allowed-ips ...` để kích hoạt ngay trên RAM, đồng thời ghi bền vào `wg0.conf` (không cần restart `vynex-wireguard`).
  4. **Thu hồi tự động & Tích hợp UI:** Khi xóa thiết bị, Backend tự gọi `wg set wg0 peer ... remove` và xóa khỏi `wg0.conf`. Trên [`devices_page.dart`](../lib/features/devices/devices_page.dart), Admin có checkbox **"Tự động cấp IP & tạo file WireGuard VPN mới (IPAM)"** và nút tải/copy `.conf` ngay trên app.
  5. **Làm sạch dữ liệu bàn giao:** Đã xóa toàn bộ tài khoản/thiết bị/log cũ tồn đọng IP cũ trên VPS (chỉ giữ `admin` và 2 Peer Admin).

---

### Note #4: Cơ chế TOFU — Nhập mật khẩu máy đích 1 lần đầu, các lần sau chỉ cần duyệt quyền

- **Góp ý của Thầy:** Lần đầu tiên IT kết nối tới máy nhân viên thì cần nhập mật khẩu máy đích 1 lần; từ các lần kết nối sau không cần nhập lại mật khẩu nữa mà chỉ cần yêu cầu/duyệt quyền.
- **Phương pháp khắc phục đã triển khai (Phương án 1 — Mã hóa tập trung theo cặp `(IT, Thiết bị)`):**
  1. **Bảng `TrustedCredentials`:** Lưu `(it_user_id, device_id, encrypted_password)` với ràng buộc `UNIQUE(it_user_id, device_id)` trong MySQL. Mật khẩu được mã hóa đối xứng + xác thực toàn vẹn HMAC-SHA256 trên Backend trước khi lưu.
  2. **Kiểm soát chặt theo RBAC (Anti-Bypass):** Endpoint `GET /api/permissions/check` chỉ giải mã và trả `saved_password` khi `allowed = True` (Admin hoặc IT có quyền còn hiệu lực trong `Permissions`). Nếu quyền hết hạn 24h hoặc bị thu hồi, Backend tuyệt đối không trả mật khẩu ➔ chống vượt rào khi không lưu plaintext cục bộ trên máy IT.
  3. **Giao diện TOFU (`tofu_password_dialog.dart`):**
     - Lần đầu `(it_user_id, device_id)` chưa có credential: hiện hộp thoại *"Xác Thực Lần Đầu (TOFU)"* để IT nhập pass 1 lần và lưu mã hóa lên Backend.
     - Từ lần 2 trở đi (sau khi xin lại quyền): bấm **Kết Nối Ngay** sẽ lấy pass đã giải mã từ Backend và truyền ngầm qua `--password` cho `vynex.exe`, vào thẳng màn hình không hỏi pass.
     - Có nút **"Xóa mật khẩu TOFU đã lưu"** trên dòng thiết bị nếu máy đích đổi mật khẩu.

---

### Note #5: Chuyển toàn bộ thành phần Python sang C/C++ và Dart (Triệt để)

- **Góp ý của Thầy:** Chuyển các phần đang dùng Python sang C/C++ hoặc Dart để đồng nhất công nghệ và tối ưu hiệu năng.
- **Giải pháp kết hợp đã triển khai thực tế trên VPS:**
  1. **Daemon đồng bộ hệ thống ➔ C++ (`server/sync_cpp/vynex_device_sync.cpp`):**
     - Biên dịch native (`g++ -O2 -lmysqlclient`) chạy qua `systemd` (`vynex-device-sync.service`).
     - Đọc trực tiếp `/proc/net/dev`, gọi `wg show wg0 dump` và kết nối thẳng MySQL bằng `libmysqlclient` mỗi 3 giây.
     - **Hiệu quả:** RAM giảm từ **`32.7 MiB` (Python) ➔ `2.3 MiB` (C++)**.
  2. **Backend Control Plane API ➔ Dart Native (`server/api_dart/`):**
     - Viết lại toàn bộ ~30+ REST API (JWT, RBAC, Admin IP Binding, Trụ sở, Phòng ban, Thiết bị, IPAM WireGuard `wg set`, TOFU `TrustedCredentials`, Ticket, Permission Guard, Sessions, Logs, Performance) bằng Dart (`shelf` + `shelf_router` + `mysql_client` + `crypto`).
     - Compile ra 1 file binary duy nhất (`dart compile exe` ➔ `/app/vynex_api_bin`) chạy trong `debian:bookworm-slim` + `wireguard-tools` (không cài Python hay Dart SDK trong runtime container).
     - **Hiệu quả:** RAM giảm từ **`106.2 MiB` (Python FastAPI) ➔ `4.125 MiB` (Dart Native)** (~25x nhẹ hơn), đồng bộ **100% ngôn ngữ Dart** với Flutter Vynex Manager.
  3. **Script đo hiệu năng ➔ Dart CLI (`scripts/perf_test_control_plane.dart`, `scripts/perf_test_data_plane.dart`):**
     - Đã thay thế sang Dart CLI (`dart analyze`: **0 issues**).

---

### Note #6: Triển khai Vynex Manager phiên bản Web & Giao thức `vynex://`

- **Góp ý của Thầy:** Mở rộng thêm bản chạy trên **Web** thay vì chỉ có app Desktop.
- **Giải pháp đã triển khai thực tế:**
  1. **Tái sử dụng 100% UI Flutter sang Web (`flutter build web --release`):**
     - Tách toàn bộ phụ thuộc `dart:io` bằng *conditional imports* tại [`platform_helper.dart`](../lib/shared/utils/platform_helper.dart) (tải `.conf`, `.xlsx`, `.pdf` trực tiếp qua trình duyệt Web) và [`vynex_launcher_service.dart`](../lib/services/vynex_launcher_service.dart).
     - Khi chạy trên trình duyệt, `ApiService` tự nhận host hiện tại để gọi API `:8000`.
  2. **Giao thức `vynex://` (Custom URL Scheme đa nền tảng):**
     - Khi IT/Admin bấm **Kết Nối** trên Web, trình duyệt kiểm tra quyền & lấy mật khẩu TOFU từ Backend, rồi gọi `vynex://connect?id=...&token=...&it_user=...&password=...` để đánh thức Vynex Client cài sẵn dưới máy.
     - Đã tạo sẵn bộ đăng ký giao thức cho **Windows** ([`register_vynex_url.bat`](../dist/Vynex_Enterprise_Windows/Client/register_vynex_url.bat) + [`vynex_url_handler.ps1`](../dist/Vynex_Enterprise_Windows/Client/vynex_url_handler.ps1)) và **Linux** ([`register_vynex_url.sh`](../dist/Vynex_Client_Linux/register_vynex_url.sh)).
  3. **Host Web trực tiếp trên VPS (`http://10.13.13.1:8080`):**
     - `vynex_api` (Dart Native) phục vụ đồng thời REST API trên cổng `8000` và tĩnh hóa toàn bộ `build/web/` trên cổng `8080` bên trong mạng WireGuard VPN (không cần thêm container Nginx, giữ nguyên kiến trúc Zero-Trust).

---

### Note #7: Tư vấn Cấu hình Server, Dịch vụ & Dữ liệu cho Doanh nghiệp 100 người

- **Góp ý của Thầy:** Đưa ra bảng khuyến nghị cấu hình server, dịch vụ và dung lượng dữ liệu cụ thể nếu triển khai cho doanh nghiệp quy mô **100 nhân sự (100 máy trạm)**.
- **Cơ sở tính toán từ số liệu đo thực tế của hệ thống (sau khi tối ưu C++ & Dart Native):**
  1. **Tài nguyên RAM của các dịch vụ Vynex (đo thực tế trên VPS):**
     - `vynex_db` (MySQL 8.0): `~470 MiB`
     - `vynex_api` (Dart Native + Web Manager): `~4.1 MiB` *(đã giảm từ 106.2 MiB Python)*
     - `vynex-device-sync` (C++): `~2.3 MiB` *(đã giảm từ 32.7 MiB Python)*
     - `vynex-wireguard` (`ubuntu:24.04` + `wireguard-tools`): `~1 MiB`
     - `vynex-hbbs` + `vynex-hbbr`: `~2.1 MiB`
     - **Tổng RAM dịch vụ Vynex:** ~**480 MiB** (cộng ~400 MiB của Ubuntu & Docker ➔ chạy thực tế chỉ tốn **~0.9 GB RAM**).
  2. **Dung lượng dữ liệu (Storage) cho 100 người / 1–3 năm:**
     - Dữ liệu MySQL (100 Users, 100 Devices, `VpnPeers`, `Permissions`, `SupportRequests`, `RemoteSessions`, `ActivityLogs`): khoảng **200 – 500 MB / năm** (tính cả index & backup).
     - Hệ điều hành Ubuntu + Docker images + log hệ thống: **~10 – 15 GB**.
     - ➔ **40 GB SSD** đáp ứng thoải mái 1–3 năm vận hành.
  3. **Băng thông mạng (Bandwidth):**
     - Nền Control Plane + Heartbeat WireGuard cho 100 máy: **1 – 3 Mbps**.
     - Phiên điều khiển đồng thời (thực tế doanh nghiệp 100 người thường có tối đa **10 – 20 phiên hỗ trợ cùng lúc**):
       - Qua P2P/NAT (`~2.5 Mbps/phiên`): 20 phiên cần ~**50 Mbps**.
       - Qua Relay `hbbr` (`~4.0 Mbps/phiên` 1080p): 20 phiên cần ~**80 Mbps** ➔ đường truyền **100 Mbps** đáp ứng đủ; nếu dự phòng cao điểm 30+ phiên Relay dùng **200 Mbps – 1 Gbps**.

- **Bảng Yêu cầu Hạ tầng, Hệ điều hành & Cấu hình mua sắm cho Doanh nghiệp 100 người:**

  1. **Phía Máy chủ (VPS Cloud hoặc Server vật lý đặt tại văn phòng):**
     - **Hệ điều hành:** **Ubuntu Server 22.04 LTS hoặc 24.04 LTS (64-bit)** *(bắt buộc Linux Kernel ≥ 5.6 để tích hợp sẵn nhân WireGuard VPN)*.
     - **Môi trường & Dịch vụ:** Docker Engine + Docker Compose (`vynex-wireguard-native`, `vynex_api` Dart Native + Web, `mysql:8.0`, `hbbs`, `hbbr`) + `systemd` cho `vynex_device_sync` (C++).
     - **Mạng & Firewall:** 1 IP Public tĩnh, mở duy nhất **`51820/UDP`** ra Internet cho WireGuard; toàn bộ API (`8000`), Web (`8080`), `hbbs/hbbr` (`21115–21119`), MySQL (`3306`) cô lập trong VPN.

  | Hạng mục | Gói Tiêu chuẩn (Đủ dùng mượt) | Gói Cao tải / Dự phòng (Đa chi nhánh) |
  |---|---|---|
  | **Hệ điều hành** | Ubuntu Server 22.04 / 24.04 LTS (64-bit) | Ubuntu Server 22.04 / 24.04 LTS (64-bit) |
  | **CPU** | **2 vCPU** (x86_64) | **4 vCPU** (x86_64) |
  | **RAM** | **4 GB** *(2 GB đã chạy được nhờ C++/Dart, khuyến nghị 4 GB cho MySQL cache)* | **8 GB** |
  | **Ổ cứng (SSD)** | **40 GB SSD** (OS + Docker ~12 GB + DB 3 năm ~1–2 GB) | **80 GB NVMe SSD** (dư cho snapshot/backup) |
  | **Băng thông mạng** | **100 Mbps** (tối đa ~24 phiên Relay 1080p / ~39 phiên NAT cùng lúc) | **200 Mbps – 1 Gbps** (50+ phiên đồng thời) |
  | **Chi phí Cloud tham khảo** | ~\$15 – \$25 / tháng (~400k – 650k VNĐ) | ~\$35 – \$50 / tháng (~900k – 1.3tr VNĐ) |

  2. **Phía Máy trạm (100 máy Nhân viên, IT & Admin):**
     - **Hệ điều hành:** Windows 10 / Windows 11 (64-bit) hoặc Ubuntu Desktop 22.04+ (riêng **Web Manager** chạy trên mọi trình duyệt Chrome/Edge/Firefox).
     - **Cấu hình tối thiểu máy trạm:** CPU 2 nhân, RAM ≥ 4 GB, ổ cứng trống ~200 MB *(Vynex Client + WireGuard chỉ tiêu thụ ~50–100 MB RAM)*.
     - **Cài đặt:** WireGuard Client (nhập file `.conf` cấp từ IPAM) + Vynex Client (chạy `register_vynex_url.bat`/`.sh` 1 lần nếu điều khiển từ Web).

---

### Note #8: Khả năng triển khai trên iOS (Không triển khai app native — Các khó khăn & Phương án thay thế)

- **Góp ý của Thầy:** Có triển khai thêm trên **iOS** (iPhone / iPad) được không?
- **Kết luận triển khai:** Nhóm **không triển khai ứng dụng iOS native (`.ipa`)** trong phạm vi đồ án hiện tại do gặp các rào cản kỹ thuật và chi phí sau:
  1. **Rào cản phần cứng & công cụ build:** Apple bắt buộc phải biên dịch ứng dụng iOS bằng **macOS + Xcode** (`flutter build ios`), không thể build trực tiếp trên Windows hoặc Linux.
  2. **Rào cản chi phí phát hành & duy trì:**
     - Gói **Apple ID miễn phí** chỉ cho cài thử qua cáp Xcode trong **7 ngày** (hết hạn tự khóa, không phát hành qua TestFlight/App Store cho nhiều máy).
     - Để cài dùng lâu dài cho doanh nghiệp bắt buộc mua tài khoản **Apple Developer (\$99/năm)** kèm chi phí máy Mac (hoặc thuê Mac Cloud).
  3. **Giới hạn bảo mật Sandbox của iOS (chỉ dùng được cho Admin/IT, không dùng cho máy bị điều khiển):**
     - Hệ điều hành iOS **cấm** mọi phần mềm bên thứ 3 giả lập thao tác cảm ứng/chuột/bàn phím từ xa vào iPhone/iPad (chỉ cho phép xem màn hình). Vì vậy **không thể triển khai vai trò Nhân viên nhận hỗ trợ từ xa trên iOS**.
     - Chỉ phù hợp cho vai trò **Admin** (duyệt quyền, giám sát) hoặc **IT** (quản lý ticket; muốn điều khiển sang Windows/Linux từ iPhone vẫn phải có thêm app client hỗ trợ iOS).
- **Phương án đáp ứng thực tế (0 đồng) đang có sẵn:**
  - Sử dụng **Vynex Web Manager (`http://10.13.13.1:8080`) trên trình duyệt Safari iOS** kết hợp ứng dụng **WireGuard** miễn phí trên App Store (có thể *Add to Home Screen* để dùng như app). Admin/IT/Nhân viên có thể duyệt quyền 24h, tạo/xem Ticket, quản lý thiết bị/nhân sự và theo dõi hiệu năng mà không tốn chi phí Mac/Apple Developer.

---

### Note #9: Tự động chạy ngầm Vynex Client trên máy nhân viên (Always-Online)

- **Vấn đề trước đó:** Nhân viên phải tự mở sẵn `vynex.exe` bằng tay thì IT mới kết nối vào được; nếu quên mở sẽ báo Offline.
- **Giải pháp đã triển khai (Cách 1 — Chuẩn doanh nghiệp):**
  1. **Windows ([`install_client_service.bat`](../dist/Vynex_Enterprise_Windows/Client/install_client_service.bat) & [`uninstall_client_service.bat`](../dist/Vynex_Enterprise_Windows/Client/uninstall_client_service.bat)):** Đăng ký `vynex.exe --tray` tự chạy ngầm khi đăng nhập Windows (kèm `--install-service` nếu chạy với quyền Administrator) và khởi chạy ngay ở chế độ nền ➔ máy nhân viên luôn Online sẵn sàng nhận hỗ trợ mà không cần bấm mở app bằng tay, không ảnh hưởng bộ đếm `active_sessions` hay băng thông.
  2. **Linux ([`install.sh`](../dist/Vynex_Client_Linux/install.sh)):** Tự cài `rustdesk` `.deb`, nạp cấu hình VPS và gọi `sudo systemctl restart rustdesk` để chạy nền (kèm [`register_vynex_url.sh`](../dist/Vynex_Client_Linux/register_vynex_url.sh) khi máy IT dùng Web).
  3. **Tách bạch theo dõi đóng phiên theo PID ([`vynex_launcher_io.dart`](../lib/services/vynex_launcher_io.dart)):** Theo dõi đúng `PID` của cửa sổ kết nối vừa mở (`tasklist /FI "PID eq ..."`) để không bị nhiễu nếu máy IT cũng có `vynex.exe --tray` chạy nền.

---

### Note #10: Cấu hình Server / VPS động & Đồng bộ tự động sang Vynex Client (`vynex.exe`)

- **Vấn đề trước đó:** Địa chỉ API/VPS mặc định của Manager và thông số cấu hình mạng của `vynex.exe` (ID Server, Relay Server, API Server, Key) chưa được đồng bộ tự động từ cùng một nguồn, và cấu hình Server mới nhập trong Manager chỉ lưu trên RAM.
- **Giải pháp đã triển khai:**
  1. **Backend (`GET /api/client-config`):** Thêm endpoint công khai trong [`routes_org_devices.dart`](../server/api_dart/lib/routes_org_devices.dart) trả về JSON `{ "id_server", "relay_server", "api_server", "key", "wg_endpoint" }`. `vynex_api` mount thêm `/home/ngob5405/vynex-server/data:/hbbs-data:ro` để đọc trực tiếp public key thật từ `id_ed25519.pub` của `hbbs` (không hardcode).
  2. **Lưu cấu hình bền vững & Không fallback nhầm:** [`ApiService`](../lib/core/network/api_service.dart) và [`platform_helper`](../lib/shared/utils/platform_helper.dart) lưu `api_base_url` + `custom_server_mode` vào `%APPDATA%\Vynex\vynex_manager_config.json` (Desktop) hoặc `localStorage` (Web), tự nạp khi khởi động app. Khi người dùng chọn VPS tùy chỉnh, Manager không âm thầm fallback về VPS cũ.
  3. **Đồng bộ `RustDesk2.toml` sang `vynex.exe`:** Hàm `syncClientTomlConfig(...)` tự động cập nhật phần `[options]` (`custom-rendezvous-server`, `relay-server`, `api-server`, `key`) trong `RustDesk2.toml` mà vẫn giữ nguyên các tùy chọn khác, đồng thời khởi động lại `vynex.exe --tray` nếu đang chạy.
  4. **Phân quyền UI theo ngữ cảnh:**
     - **Trước đăng nhập ([`login_page.dart`](../lib/features/auth/login_page.dart)):** Cả 3 vai trò (Admin / IT / Nhân viên) đều có thể bấm *"Đổi VPS / Đồng bộ"* để trỏ sang VPS mới và đồng bộ Client trước khi đăng nhập.
     - **Sau đăng nhập ([`settings_page.dart`](../lib/features/settings/settings_page.dart)):** Chỉ **Admin** được sửa URL Server, lưu & đồng bộ sang `vynex.exe` hoặc khôi phục mặc định; IT và Nhân viên chỉ xem ở chế độ chỉ đọc.

---

### Note #11: Tự động thiết lập & đồng bộ Mật khẩu cố định (`Permanent Password`) cho TOFU

- **Vấn đề khi kiểm thử thực tế:** `vynex.exe` / RustDesk mặc định dùng mật khẩu ngẫu nhiên 1 lần và tự gọi `update_temporary_password()` ngay khi có phiên kết nối thành công. Vì vậy mật khẩu 1 lần lưu ở phiên đầu tiên sẽ hết hạn ở phiên thứ 2.
- **Giải pháp đã triển khai:**
  1. **Desktop App ([`platform_helper_io.dart`](../lib/shared/utils/platform_helper_io.dart), [`auth_service.dart`](../lib/services/auth_service.dart)):** Ngay khi đăng nhập thành công trên Desktop, `ensureLocalClientPermanentPassword()` kiểm tra `RustDesk.toml`; nếu chưa có mật khẩu cố định sẽ tự sinh chuỗi ngẫu nhiên 16 ký tự, bật `verification-method = 'both'` trong `RustDesk2.toml`, khởi động lại `vynex.exe --tray` và gọi `POST /api/devices/sync-permanent-password`.
  2. **Backend & DB ([`db.dart`](../server/api_dart/lib/db.dart), [`routes_tickets_perms.dart`](../server/api_dart/lib/routes_tickets_perms.dart)):** Bổ sung cột `Devices.encrypted_permanent_password` (mã hóa AES/HMAC như `TrustedCredentials`) và cập nhật `_getSavedDevicePassword(...)` để tự động cung cấp mật khẩu cố định khi quyền kết nối hợp lệ.
  3. **Lưu ý trên Ubuntu/Linux:** Do `rustdesk.service` chạy bằng quyền `root` (`/root/.config/rustdesk/RustDesk.toml`), cần đặt mật khẩu cố định 1 lần bằng lệnh `sudo rustdesk --password "<mật_khẩu>"` trên máy nhân viên Linux.

---

### Note #12: Đóng gói triển khai mở rộng & Đánh giá tải nếu triển khai Web Client

- **Các gói phát hành hoàn chỉnh trong [`dist/portal/`](../dist/portal/):**
  1. [`Vynex_Enterprise_Windows_v2.0.zip`](../dist/portal/Vynex_Enterprise_Windows_v2.0.zip): Gói đầy đủ cho Windows (`Manager` + `Client`).
  2. [`Vynex_Enterprise_Linux_v2.0.tar.gz`](../dist/portal/Vynex_Enterprise_Linux_v2.0.tar.gz): Gói cài đặt cho Ubuntu/Linux (`install.sh` + `Manager` source tự build + script `vynex://`).
  3. [`Vynex_Client_Only_Windows_v2.0.zip`](../dist/portal/Vynex_Client_Only_Windows_v2.0.zip): Gói **chỉ gồm Vynex Client** + [`sync_client_config.bat`](../dist/Vynex_Client_Only_Windows/sync_client_config.bat) dành cho máy chỉ dùng Web Manager.
  4. [`Vynex_VPS_Deploy_v2.0.tar.gz`](../dist/portal/Vynex_VPS_Deploy_v2.0.tar.gz): Bộ cài dựng **VPS mới hoàn toàn** (`compose.yml`, `api_dart`, `wireguard-native`, `sync_cpp`, `init_db/01_init.sql`, [`deploy_vps.sh`](../dist/Vynex_VPS_Deploy/deploy_vps.sh)), không kèm private key của VPS cũ.
- **Đánh giá sức tải nếu triển khai Web Client (kiểu RustDesk Pro) trên VPS hiện tại:**
  - Cấu hình đo thực tế trên VPS `34.87.182.49`: **`2 vCPU`**, **`1,964 MB` RAM** (đang dùng `1,043 MB`, **còn trống `758 MB`**).
  - Do trình duyệt không kết nối P2P socket thô được nên **100% phiên Web Client phải đi Relay qua WebSocket + WireGuard trên VPS**; nút thắt nằm ở **`2 vCPU`**, cho phép chạy ổn định khoảng **10 – 15 phiên Web Client đồng thời** (tối đa ~20 phiên nhẹ). Muốn đạt 30–50+ phiên Web Client đồng thời cần nâng VPS lên tối thiểu **4 vCPU / 4–8 GB RAM**.
