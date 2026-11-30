# HƯỚNG DẪN CÀI ĐẶT & KHỞI CHẠY VYNEX ENTERPRISE (UBUNTU / LINUX)

Trọn bộ cài đặt bao gồm cả **Vynex Client (Engine điều khiển từ xa)** và **Vynex Manager (Bảng điều khiển & Gửi Ticket hỗ trợ của Nhân viên)**.

---

### BƯỚC 1: CÀI ĐẶT TỰ ĐỘNG (CHẠY 1 LẦN DUY NHẤT)

Tại thư mục này, mở Terminal và chạy lệnh cài đặt:
```bash
chmod +x install.sh
sudo ./install.sh
```

**Script `install.sh` sẽ tự động thực hiện:**
1. Kích hoạt VPN WireGuard với chứng chỉ `peer2_Employee_Ubuntu.conf` (IP `10.13.13.3`).
2. Cài đặt và cấu hình Vynex/RustDesk Engine kết nối máy chủ VPS `10.13.13.1`.
3. Tự động tạo 2 biểu tượng trên Desktop và cấp quyền chạy cho hệ thống:
   - 🖥️ **Vynex Client**
   - 🎫 **Vynex Manager**

---

### BƯỚC 2: KHỞI CHẠY ỨNG DỤNG

Sau khi cài đặt xong, bạn có thể chạy bằng bất kỳ cách nào dưới đây:

#### 1. Chạy Vynex Manager (Giao diện Nhân viên / IT Dashboard):
* **Cách 1 - Chạy ứng dụng Desktop Flutter:**
  ```bash
  chmod +x run_manager.sh
  ./run_manager.sh
  ```
  *(Hoặc click đúp vào file icon **Vynex Manager** trên Desktop)*
* **Cách 2 - Mở Cổng Web Portal (Không cần cài Flutter):**
  Mở trình duyệt (Chrome/Firefox) truy cập trực tiếp:
  👉 **http://10.13.13.1:8000/portal** (khi bật VPN) hoặc **http://34.87.182.49:8000/portal**
* **Đăng nhập:**
  - Tài khoản: `mai` (hoặc `admin` / `dat`)
  - Mật khẩu: `123`

#### 2. Chạy Vynex Client (Nhận điều khiển từ xa):
* **Từ Terminal:**
  ```bash
  rustdesk &
  ```
  *(Cửa sổ hiện lên với Chấm xanh Ready và mã ID 9 chữ số)*
* **Kiểm tra hoặc nhập máy chủ tùy chọn (ID / Relay Server):**
  - Mặc định khi cài đặt, Client đã tự động kết nối máy chủ VPS `10.13.13.1` (hoặc `34.87.182.49`).
  - Nếu muốn đổi server theo ý muốn: Vào **Cài đặt** (Settings) ➔ **Mạng** (Network) ➔ **ID/Relay Server** (hoặc bấm vào icon 3 chấm dọc ngay cạnh mã ID máy). Nhập IP server bất kỳ và bấm OK. Hệ thống sẽ lưu vĩnh viễn cấu hình của bạn và không bao giờ tự động ghi đè.

#### 3. Chạy Menu tổng hợp (Giống Windows):
```bash
chmod +x run_vynex.sh
./run_vynex.sh
```
Lựa chọn [1] để mở Manager hoặc [2] để mở Client.

---

### BƯỚC 3: GỠ BỎ ỨNG DỤNG (KHI CẦN XÓA SẠCH SẼ)

Nếu bạn muốn xóa hoàn toàn Vynex Client và Vynex Manager khỏi máy Ubuntu:
```bash
chmod +x uninstall.sh
sudo ./uninstall.sh
```
Script sẽ tự động gỡ bỏ gói RustDesk, xóa shortcut trên Desktop, dọn sạch cấu hình và tắt kết nối VPN an toàn.
