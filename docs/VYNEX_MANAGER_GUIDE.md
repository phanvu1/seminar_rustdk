"# TÀI LIỆU ÔN TẬP PHẦN VYNEX MANAGER (BẢNG ĐIỀU KHIỂN & QUẢN TRỊ)

> **Mục đích tài liệu:** Tóm tắt kiến trúc, chức năng, luồng nghiệp vụ và các câu hỏi thường gặp về **Vynex Manager** — ứng dụng do nhóm **tự thiết kế và lập trình hoàn toàn** bằng Flutter (tách biệt với mã nguồn RustDesk gốc ở thư mục `rustdesk/`).

---

## MỤC LỤC
1. [Vynex Manager là gì & Vai trò trong hệ thống](#1-vynex-manager-là-gì--vai-trò-trong-hệ-thống)
2. [Cấu trúc mã nguồn (`lib/`)](#2-cấu-trúc-mã-nguồn-lib)
3. [Phân quyền 3 vai trò (RBAC)](#3-phân-quyền-3-vai-trò-rbac)
4. [Luồng nghiệp vụ cốt lõi: Ticket ➔ Duyệt quyền ➔ Điều khiển](#4-luồng-nghiệp-vụ-cốt-lõi-ticket--duyệt-quyền--điều-khiển)
5. [Cơ chế giao tiếp giữa Manager và Client (`VynexLauncherService`)](#5-cơ-chế-giao-tiếp-giữa-manager-và-client-vynexlauncherservice)
6. [Các câu hỏi thầy hay hỏi về Manager & Gợi ý trả lời](#6-các-câu-hỏi-thầy-hay-hỏi-về-manager--gợi-ý-trả-lời)

---

## 1. VYNEX MANAGER LÀ GÌ & VAI TRÒ TRONG HỆ THỐNG

Trong mô hình tổng thể, hệ thống tách làm 2 phần rõ ràng:
* **Vynex Client (`vynex.exe` / RustDesk):** Đóng vai trò **Data Plane / Execution Engine** (chỉ lo truyền hình ảnh màn hình, chuột, phím, file).
* **Vynex Manager (`vynex_manager.exe` / Web Portal):** Đóng vai trò **Control Plane (Trung tâm Điều hành & Quản trị)** — nơi nhân viên gửi yêu cầu hỗ trợ, IT tiếp nhận xử lý và Admin quản lý phân quyền.

**Điểm kết nối:** Vynex Manager nói chuyện trực tiếp với **FastAPI Backend (`10.13.13.1:8000` hoặc `34.87.182.49:8000`)** và **MySQL Database** trên VPS, sau đó ra lệnh mở Vynex Client kèm theo mã ủy quyền (`--token`).

---

## 2. CẤU TRÚC MÃ NGUỒN (`lib/`)

Toàn bộ code của Vynex Manager 
<truncated 8861 bytes>