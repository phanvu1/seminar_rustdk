# BÁO CÁO ĐO HIỆU NĂNG & GIÁM SÁT HỆ THỐNG VYNEX ENTERPRISE

> **Ngày đo thực tế:** 30/11/2026  
> **Môi trường kiểm thử:** Máy Admin (`10.13.0.3`, WireGuard `peer1`) ➔ VPS Google Cloud (`34.87.182.49` / VPN `10.13.13.1`, 2 GiB RAM)

---

## 1. TỔNG QUAN CÁC THÀNH PHẦN ĐÃ ÁP DỤNG

Hệ thống đo hiệu năng được chia làm **3 phần rõ ràng** theo kiến trúc tách biệt **Control Plane** và **Data Plane**:

### Phần 1 — Đo tải Control Plane (API & Database Stress Test)
- **File:** [`scripts/perf_test_control_plane.py`](../scripts/perf_test_control_plane.py)
- **Công nghệ:** Python `asyncio` + `httpx.AsyncClient` (bắn request bất đồng bộ đồng thời).
- **Cách hoạt động:** Giả lập hàng trăm máy trạm cùng lúc thực hiện 4 kịch bản nghiệp vụ:
  1. `GET /api/system/performance` (Ping DB `SELECT 1` + thống kê hệ thống)
  2. `POST /api/auth/login` (Đăng nhập JWT + kiểm tra Admin IP Binding + ghi `ActivityLogs`)
  3. `GET /api/devices` (Đồng bộ danh sách thiết bị)
  4. `GET /api/permissions/check` (Chốt chặn kiểm tra quyền điều khiển từ xa)
- **Chỉ số đo:** Throughput (`req/s`), Latency (`Avg`, `P50`, `P95`, `P99`), tỉ lệ lỗi (`%`) và mã HTTP trả về.

### Phần 2 — Đo hiệu năng Data Plane & Số phiên còn tạo thêm được (NAT vs Relay)
- **File:** [`scripts/perf_test_data_plane.py`](../scripts/perf_test_data_plane.py) và [`server/vynex_device_sync.py`](../server/vynex_device_sync.py)
- **Cách hoạt động:**
  - `vynex_device_sync.py` trên VPS đo lưu lượng thực tế qua đường hầm WireGuard (`wg show wg0 dump`) và card mạng host (`/proc/net/dev`) mỗi **3 giây** (`wg_mbps`, `host_mbps`), ghi vào bảng `SystemMetrics`.
  - Backend `/api/system/performance` kết hợp lưu lượng thực tế đang dùng với số phiên đang chạy (`RemoteSessions` theo `connection_type` là **NAT/Direct** hay **Relay**) để tính:
    - **Băng thông còn trống:** `free_mbps = vps_bandwidth_mbps - used_mbps`
    - **Số phiên còn tạo thêm được qua NAT / Direct (`~2.5 Mbps/phiên`):** `remaining_nat_sessions`
    - **Số phiên còn tạo thêm được qua Relay `hbbr` (`~4.0 Mbps/phiên`):** `remaining_relay_sessions`
  - Ngoài ra `perf_test_data_plane.py` đo **RTT / Packet Loss** qua WireGuard và **`docker stats`** của 5 container cốt lõi (`vynex_api`, `vynex_db`, `vynex-wireguard`, `vynex-hbbs`, `vynex-hbbr`).

### Phần 3 — Giám sát hiệu năng thời gian thực trong Vynex Manager
- **Backend ([`api/main.py`](../api/main.py)):** Thêm endpoint `GET /api/system/performance` (chỉ Admin mới gọi được qua `require_admin`):
  - Đo độ trễ truy vấn MySQL (`SELECT 1`) theo thời gian thực (`db_latency_ms`).
  - Thống kê số lượng live: tài khoản, thiết bị Online/Offline, phiên đang kết nối, quyền đang hiệu lực, ticket chờ duyệt.
  - Đọc thông số hệ thống container (`cpu_load_1m`, `cpu_cores`, `memory_used_mb`, `memory_total_mb`, `memory_percent`, `uptime_seconds`).
- **Frontend ([`lib/features/performance/performance_page.dart`](../lib/features/performance/performance_page.dart)):**
  - Thêm mục **"Hiệu năng & Giám sát"** trên thanh Sidebar (chỉ hiển thị với vai trò **Admin**).
  - Tự động cập nhật mỗi **3 giây** (có nút bật/tắt và nút Làm mới).
  - Tích hợp nút **"Chạy Benchmark (50 req)"** ngay trong giao diện để kiểm tra tải trực tiếp (`Throughput`, `Avg`, `P50`, `P95`, `Max`, `Errors`).
- **Đồng bộ trạng thái thiết bị (`server/vynex_device_sync.py`):** Tối ưu từ 320 lệnh `docker exec mysql` tuần tự xuống **1 câu SQL batch duy nhất**, giảm chu kỳ đồng bộ Online/Offline xuống còn **3 giây**.

---

## 2. KẾT QUẢ ĐO THỰC TẾ

### A. Kết quả Control Plane (`800 requests` tổng cộng, `200 req/kịch bản`, `concurrency = 40`)

| Kịch bản | Số request | Concurrency | Throughput (req/s) | Avg (ms) | P50 (ms) | P95 (ms) | P99 (ms) | Tỉ lệ lỗi |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1. System Performance & DB Ping | 200 | 40 | **13.76** | 2668.92 | 2518.61 | 4038.58 | 5002.44 | **0.0%** (`200/200` OK) |
| 2. Auth Login Burst | 200 | 40 | **14.84** | 2547.59 | 2483.98 | 3446.51 | 3488.66 | **0.0%** (`200/200` OK) |
| 3. Devices List Sync | 200 | 40 | **19.45** | 1908.54 | 1783.98 | 2950.27 | 3474.64 | **0.0%** (`200/200` OK) |
| 4. Permission Guard Check | 200 | 40 | **21.06** | 1673.30 | 1659.19 | 2725.84 | 2998.97 | **0.0%** (`200/200` OK) |

> **Nhận xét:** Ở mức tải đồng thời `40` kết nối liên tiếp qua đường hầm WireGuard VPN xuyên Internet, toàn bộ **800/800 requests** đều thành công với **0.0% lỗi**, không xảy ra sập hay timeout. Độ trễ trung bình ~1.6–2.6s ở `concurrency = 40` chủ yếu đến từ hàng đợi worker đơn của Uvicorn + round-trip VPN (~75ms).

### B. Kết quả Data Plane & Tài nguyên VPS

1. **Độ trễ đường hầm WireGuard (RTT):**
   - `10.13.13.1` (VPS Gateway): **Min = 69 ms**, **Avg = 75 ms**, **Max = 89 ms**, **Packet Loss = 0%**.

2. **Tài nguyên Docker Containers trên VPS khi chịu tải:**

| Container | CPU % | RAM sử dụng / Giới hạn | RAM % | Net I/O |
|---|---:|---|---:|---:|
| `vynex_api` | 27.67% | 106.2 MiB / 1.919 GiB | 5.41% | 41.3 GB / 43.4 GB |
| `vynex_db` | 25.62% | 465.2 MiB / 1.919 GiB | 23.68% | 753 MB / 3.21 GB |
| `vynex-wireguard` | 0.21% | 24.28 MiB / 1.919 GiB | 1.24% | 41.3 GB / 43.4 GB |
| `vynex-hbbs` | 0.04% | 3.492 MiB / 1.919 GiB | 0.18% | 41.3 GB / 43.4 GB |
| `vynex-hbbr` | 0.01% | 1.977 MiB / 1.919 GiB | 0.10% | 41.3 GB / 43.4 GB |

3. **Ước tính ngưỡng chịu tải Data Plane:**
   - Với đường truyền VPS `100 Mbps` và mức tiêu thụ trung bình `~4 Mbps / phiên 1080p` qua Relay `hbbr`, VPS hiện tại có thể gánh đồng thời tối đa **~25 phiên Relay `hbbr`**.
   - Các phiên kết nối **Direct IP / P2P** không tiêu tốn CPU xử lý giao thức của `hbbr`.

---

## 3. HƯỚNG DẪN CHẠY LẠI KHI THUYẾT TRÌNH

```powershell
# 1. Đo tải Control Plane (ví dụ 300 request, 50 kết nối đồng thời)
python scripts/perf_test_control_plane.py --requests 300 --concurrency 50

# 2. Đo độ trễ Data Plane & tài nguyên Docker trên VPS
python scripts/perf_test_data_plane.py --targets 10.13.13.1 10.13.0.4 --count 5
```

Hoặc mở **Vynex Manager** (đăng nhập tài khoản **Admin** từ máy `10.13.0.3` / `10.13.0.22`) ➔ vào mục **"Hiệu năng & Giám sát"** trên thanh bên trái để xem số liệu live và bấm **"Chạy Benchmark (50 req)"** trực tiếp.
