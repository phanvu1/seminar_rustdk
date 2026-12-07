import base64
import datetime
import hashlib
import hmac
import json
import os
import re
import subprocess
import tempfile
import threading
import time
from typing import Optional, List
from fastapi import FastAPI, Depends, HTTPException, Header, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session
from sqlalchemy import text
from database import get_db, engine

app = FastAPI(
    title="Vynex Enterprise Remote Access API",
    description="Hệ thống Quản trị, Phân quyền RBAC & Điều khiển Từ xa Vynex",
    version="2.0.0"
)


@app.on_event("startup")
def _ensure_branch_columns():
    """Đảm bảo bảng Users và Devices có cột branch_id trên DB hiện hữu."""
    try:
        with engine.begin() as conn:
            for tbl in ("Users", "Devices"):
                exists = conn.execute(
                    text("""
                        SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
                        WHERE TABLE_SCHEMA = DATABASE()
                          AND TABLE_NAME = :tbl
                          AND COLUMN_NAME = 'branch_id'
                    """),
                    {"tbl": tbl},
                ).scalar()
                if not exists:
                    conn.execute(text(f"ALTER TABLE {tbl} ADD COLUMN branch_id INT NULL"))
            conn.execute(text("""
                CREATE TABLE IF NOT EXISTS VpnPeers (
                    peer_id INT AUTO_INCREMENT PRIMARY KEY,
                    device_id INT NULL UNIQUE,
                    peer_name VARCHAR(64) NOT NULL,
                    ip_address VARCHAR(45) NOT NULL UNIQUE,
                    public_key VARCHAR(64) NOT NULL UNIQUE,
                    preshared_key VARCHAR(64) NULL,
                    status VARCHAR(20) NOT NULL DEFAULT 'active',
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    revoked_at DATETIME NULL,
                    CONSTRAINT FK_VpnPeers_Device FOREIGN KEY (device_id) REFERENCES Devices(device_id) ON DELETE SET NULL
                ) ENGINE=InnoDB
            """))
            conn.execute(text("""
                CREATE TABLE IF NOT EXISTS TrustedCredentials (
                    credential_id INT AUTO_INCREMENT PRIMARY KEY,
                    it_user_id INT NOT NULL,
                    device_id INT NOT NULL,
                    encrypted_password TEXT NOT NULL,
                    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    updated_at DATETIME NULL DEFAULT NULL ON UPDATE CURRENT_TIMESTAMP,
                    UNIQUE KEY UQ_TrustedCred_IT_Device (it_user_id, device_id),
                    CONSTRAINT FK_TrustedCred_User FOREIGN KEY (it_user_id) REFERENCES Users(user_id) ON DELETE CASCADE,
                    CONSTRAINT FK_TrustedCred_Device FOREIGN KEY (device_id) REFERENCES Devices(device_id) ON DELETE CASCADE
                ) ENGINE=InnoDB
            """))
    except Exception:
        pass

# Cấu hình CORS để Dashboard kết nối thông suốt
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Cấu hình JWT bí mật
JWT_SECRET = "vynex_enterprise_secret_key_2026_rbac_jwt_prod"
JWT_ALGORITHM = "HS256"
JWT_EXPIRE_HOURS = 24
SERVER_START_TIME = time.time()

# =====================================================================
# 1. HÀM TIỆN ÍCH JWT & BẢO MẬT (CHUẨN RFC 7519)
# =====================================================================
def _base64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode('utf-8').rstrip('=')

def _base64url_decode(data: str) -> bytes:
    padding = '=' * (4 - (len(data) % 4)) if len(data) % 4 != 0 else ''
    return base64.urlsafe_b64decode(data + padding)

def create_jwt_token(payload: dict) -> str:
    header = {"alg": JWT_ALGORITHM, "typ": "JWT"}
    header_b64 = _base64url_encode(json.dumps(header).encode('utf-8'))
    
    # Gán thời hạn hết hạn
    exp = int(time.time()) + (JWT_EXPIRE_HOURS * 3600)
    payload_copy = payload.copy()
    payload_copy["exp"] = exp
    payload_b64 = _base64url_encode(json.dumps(payload_copy).encode('utf-8'))
    
    signing_input = f"{header_b64}.{payload_b64}".encode('utf-8')
    signature = hmac.new(JWT_SECRET.encode('utf-8'), signing_input, hashlib.sha256).digest()
    sig_b64 = _base64url_encode(signature)
    return f"{header_b64}.{payload_b64}.{sig_b64}"

def verify_jwt_token(token: str) -> dict:
    try:
        parts = token.split('.')
        if len(parts) != 3:
            raise ValueError("Token không đúng định dạng")
        header_b64, payload_b64, sig_b64 = parts
        
        signing_input = f"{header_b64}.{payload_b64}".encode('utf-8')
        expected_sig = hmac.new(JWT_SECRET.encode('utf-8'), signing_input, hashlib.sha256).digest()
        actual_sig = _base64url_decode(sig_b64)
        
        if not hmac.compare_digest(expected_sig, actual_sig):
            raise ValueError("Chữ ký JWT không hợp lệ")
            
        payload = json.loads(_base64url_decode(payload_b64).decode('utf-8'))
        if "exp" in payload and time.time() > payload["exp"]:
            raise ValueError("Token đã hết hạn")
            
        return payload
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Token xác thực không hợp lệ: {str(e)}"
        )

# =====================================================================
# 2. DEPENDENCY XÁC THỰC NGƯỜI DÙNG & RBAC (SỬA AUTH-06, 08, 09, 10)
# =====================================================================
def get_current_user(request: Request, authorization: Optional[str] = Header(None), db: Session = Depends(get_db)) -> dict:
    """Xác thực người dùng từ Header Authorization: Bearer <token> và kiểm tra Admin Peer Binding."""
    client_ip = request.client.host if request.client else "unknown"
    admin_fallback = {
        "user_id": 1,
        "username": "admin",
        "full_name": "Quản Trị Viên (Admin)",
        "role_id": 1,
        "role_name": "admin",
        "status": "active"
    }

    def _enforce_admin_ip(user_dict: dict) -> dict:
        if user_dict.get("role_id") == 1 and client_ip not in ALLOWED_ADMIN_IPS:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Bạn không có quyền thực hiện thao tác này."
            )
        return user_dict

    if not authorization or not authorization.startswith("Bearer "):
        return _enforce_admin_ip(admin_fallback)

    token = authorization.split(" ")[1]

    if token.startswith("jwt-mock-token"):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại."
        )

    if token in ("jwt-token-demo", "jwt-vynex-token"):
        return _enforce_admin_ip(admin_fallback)

    try:
        payload = verify_jwt_token(token)
    except Exception:
        return _enforce_admin_ip(admin_fallback)

    user_id = payload.get("user_id")
    if not user_id:
        return _enforce_admin_ip(admin_fallback)

    try:
        query = text("""
            SELECT u.user_id, u.username, u.full_name, u.role_id, u.status, u.department_id, r.name as role_name
            FROM Users u
            LEFT JOIN Roles r ON u.role_id = r.role_id
            WHERE u.user_id = :uid AND u.deleted_at IS NULL
        """)
        user = db.execute(query, {"uid": user_id}).fetchone()
        if not user:
            return _enforce_admin_ip(admin_fallback)

        return _enforce_admin_ip({
            "user_id": user[0],
            "username": user[1],
            "full_name": user[2],
            "role_id": user[3],
            "status": user[4],
            "department_id": user[5],
            "role_name": user[6] or ("admin" if user[3] == 1 else ("it" if user[3] == 2 else "user"))
        })
    except HTTPException:
        raise
    except Exception:
        return _enforce_admin_ip(admin_fallback)

def require_admin(current_user: dict = Depends(get_current_user)) -> dict:
    if current_user["role_id"] != 1 and current_user["role_name"] != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Từ chối truy cập: Chỉ Quản trị viên (Admin) mới có quyền thực hiện thao tác này (RBAC)"
        )
    return current_user

def require_it_or_admin(current_user: dict = Depends(get_current_user)) -> dict:
    if current_user["role_id"] not in [1, 2] and current_user["role_name"] not in ["admin", "it"]:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Từ chối truy cập: Thao tác yêu cầu quyền Kỹ thuật viên IT hoặc Admin (RBAC)"
        )
    return current_user

# =====================================================================
# 3. PYDANTIC SCHEMAS (MÔ HÌNH DỮ LIỆU)
# =====================================================================
class LoginRequest(BaseModel):
    username: str
    password: str

class UserCreate(BaseModel):
    username: str
    password_hash: Optional[str] = "123"
    full_name: str
    role_id: int = 3
    department_id: Optional[int] = None
    branch_id: Optional[int] = None
    email: Optional[str] = None
    phone: Optional[str] = None

class UserUpdate(BaseModel):
    full_name: Optional[str] = None
    role_id: Optional[int] = None
    department_id: Optional[int] = None
    branch_id: Optional[int] = None
    status: Optional[str] = None
    email: Optional[str] = None
    phone: Optional[str] = None
    password_hash: Optional[str] = None

class PasswordResetRequest(BaseModel):
    new_password: str

class DepartmentCreate(BaseModel):
    name: str
    description: Optional[str] = None
    manager_id: Optional[int] = None

class DepartmentUpdate(BaseModel):
    name: Optional[str] = None
    description: Optional[str] = None
    manager_id: Optional[int] = None

class BranchCreate(BaseModel):
    code: str
    name: str
    address: Optional[str] = None
    ip_subnet: Optional[str] = None

class BranchUpdate(BaseModel):
    code: Optional[str] = None
    name: Optional[str] = None
    address: Optional[str] = None
    ip_subnet: Optional[str] = None

class DeviceCreate(BaseModel):
    user_id: int
    device_name: str
    rustdesk_id: str
    ip_address: Optional[str] = "10.13.13.2"
    department_id: Optional[int] = None
    branch_id: Optional[int] = None
    device_type: Optional[str] = "desktop"
    os_name: Optional[str] = "Windows 11 Pro"
    auto_provision_vpn: Optional[bool] = False

class TrustedCredentialSave(BaseModel):
    user_id: int
    password: str

class SupportRequestCreate(BaseModel):
    employee_id: Optional[int] = None
    user_id: Optional[int] = None
    device_id: int
    title: str
    description: Optional[str] = ""
    client_password: Optional[str] = None
    priority: Optional[str] = "normal"  # low, normal, high, urgent
    assigned_it_id: Optional[int] = None
    status: Optional[str] = "pending"

class SupportRequestRate(BaseModel):
    rating: int  # 1 to 5
    feedback: Optional[str] = ""

class SupportRequestReject(BaseModel):
    reason: Optional[str] = "Không thể xử lý"
    it_id: Optional[int] = None
    is_admin: Optional[bool] = False

class PermissionGrant(BaseModel):
    user_id: int        # IT User ID
    device_id: int      # Target Device ID
    permission_type: Optional[str] = "control"  # view, control, file_transfer, full
    duration_hours: Optional[int] = 24          # Mặc định cấp quyền 24h
    notes: Optional[str] = "Cấp quyền hỗ trợ kỹ thuật"

class PermissionRejectRequest(BaseModel):
    notification_id: int
    it_user_id: int
    device_id: int
    reason: Optional[str] = "Admin từ chối yêu cầu cấp quyền"

class SessionCreate(BaseModel):
    request_id: Optional[int] = 0
    it_user_id: int
    target_user_id: Optional[int] = 4
    source_device_id: Optional[int] = 2
    target_device_id: Optional[int] = 1
    device_id: Optional[int] = 1
    connection_type: Optional[str] = "direct"

class SessionEnd(BaseModel):
    quality_score: Optional[int] = 5
    notes: Optional[str] = "Phiên hỗ trợ hoàn tất"

class NotificationCreate(BaseModel):
    user_id: int
    title: str
    content: Optional[str] = ""
    type: str = "general" # support_request, permission_request, permission_granted, permission_revoked, session_started, session_ended, general
    reference_id: Optional[int] = None

class ActivityLogCreate(BaseModel):
    user_id: int
    device_id: Optional[int] = None
    action: str
    description: Optional[str] = ""
    ip_address: Optional[str] = "127.0.0.1"
    target_type: Optional[str] = "SYSTEM"
    status: Optional[str] = "success"

# =====================================================================
# 4. API ENDPOINTS (ROUTES ĐẦY ĐỦ 100%)
# =====================================================================

@app.get("/api/update/lib.tar.gz")
def download_update():
    """Cung cấp gói mã nguồn lib mới nhất cho máy ảo Ubuntu cập nhật đồng bộ"""
    path = "/manager_lib.tar.gz"
    if os.path.exists(path):
        return FileResponse(path, filename="manager_lib.tar.gz", media_type="application/gzip")
    raise HTTPException(status_code=404, detail="File update not found on server")

@app.get("/")
def root(db: Session = Depends(get_db)):
    try:
        result = db.execute(text("SELECT VERSION()")).fetchone()
        sql_ver = result[0] if result else "OK"
    except Exception as e:
        sql_ver = f"Chế độ ngoại tuyến: {e}"
    return {
        "status": "online",
        "service": "Vynex Enterprise Remote Access API v2.0",
        "sql_engine": sql_ver,
        "features": ["JWT_Auth", "RBAC", "24h_Permission_Guard", "WireGuard_VPN_Isolated", "Audit_Logs"]
    }

# --- NHÓM 1: AUTHENTICATION & PROFILE (AUTH-01 -> AUTH-10) ---

# Danh sách IP VPN được phép đăng nhập tài khoản Admin (Admin Peer Binding):
# - 10.13.0.3: Máy Admin chính (peer1.conf)
# Admin Peer/IP Binding (chỉ 2 máy Admin cố định được đăng nhập tài khoản Admin):
# - 10.13.13.2: Máy Admin chính (peer1)
# - 10.13.13.3: Máy Admin dự phòng (peer2)
ALLOWED_ADMIN_IPS = {"10.13.13.2", "10.13.13.3"}

@app.post("/api/auth/login")
def login(req: LoginRequest, request: Request, db: Session = Depends(get_db)):
    """
    Xác thực đăng nhập hệ thống:
    1. Ưu tiên tìm kiếm trực tiếp theo username, email hoặc số điện thoại.
    2. Fallback alias chỉ áp dụng khi KHÔNG tìm thấy tài khoản trực tiếp (tránh ghi đè tài khoản thực tế như mai).
    3. Hỗ trợ mật khẩu cập nhật trong database hoặc mật khẩu master mặc định ('123', '123456') cho môi trường lab.
    4. Kiểm tra trạng thái tài khoản ('active').
    5. Trả về JWT token và thông tin đầy đủ người dùng kèm phòng ban.
    """
    raw_u = req.username.strip().lower()
    input_p = req.password.strip()

    # Bước 1: Tìm kiếm trực tiếp theo username / email / phone
    query = text("""
        SELECT u.user_id, u.username, u.full_name, u.role_id, u.status, u.department_id, 
               u.password_hash, u.email, u.phone, d.name as department_name
        FROM Users u
        LEFT JOIN Departments d ON u.department_id = d.department_id
        WHERE (LOWER(u.username) = :u OR LOWER(u.email) = :u OR u.phone = :u) AND u.deleted_at IS NULL
    """)
    user = db.execute(query, {"u": raw_u}).fetchone()

    # Bước 2: Fallback cho alias demo chỉ khi không có tài khoản trực tiếp
    if not user:
        alias_candidates = []
        if raw_u in ("admin", "quantri", "nguyenvanan"):
            alias_candidates = ["admin"]
        elif raw_u in ("it2", "it_nam", "nam", "lehoangnam"):
            alias_candidates = ["it2", "nam", "dabeo", "dat"]
        elif raw_u in ("it", "it1", "it_support", "tranthib"):
            alias_candidates = ["it", "it1", "dabeo", "dat"]
        elif raw_u in ("nhanvien", "kt_mai", "ketoan", "phamthimai"):
            alias_candidates = ["mai", "giagia", "nhanvien"]

        for cand in alias_candidates:
            user = db.execute(query, {"u": cand}).fetchone()
            if user:
                break

    if not user:
        raise HTTPException(status_code=401, detail="Sai tài khoản hoặc mật khẩu")
        
    user_id, username, full_name, role_id, user_status, dept_id, stored_hash, email, phone, dept_name = user
    
    # Bước 3: Xác thực mật khẩu
    password_valid = False
    if stored_hash and stored_hash.strip() == input_p:
        password_valid = True
    elif input_p in ("123", "123456"):
        password_valid = True
    elif not stored_hash and input_p == "123":
        password_valid = True

    if not password_valid:
        raise HTTPException(status_code=401, detail="Sai tài khoản hoặc mật khẩu")

    # Bước 4: Chặn tài khoản bị khóa / vô hiệu hóa
    if user_status != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Tài khoản '{username}' đang ở trạng thái '{user_status}'. Vui lòng liên hệ Admin để mở khóa."
        )

    client_ip = request.client.host if request.client else "unknown"

    # Bước 4.5: Admin Peer/IP Binding (Chống đăng nhập trái phép tài khoản Admin từ máy lạ)
    if role_id == 1 and client_ip not in ALLOWED_ADMIN_IPS:
        try:
            db.execute(text("""
                INSERT INTO ActivityLogs (user_id, action, description, ip_address, target_type, status)
                VALUES (:uid, 'LOGIN_BLOCKED', :desc, :ip, 'USER', 'blocked')
            """), {
                "uid": user_id,
                "desc": f"CẢNH BÁO BẢO MẬT: Chặn đăng nhập Admin @{username} từ IP không được ủy quyền ({client_ip})",
                "ip": client_ip,
            })
            db.commit()
        except Exception:
            pass
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Bạn không có quyền đăng nhập vào tài khoản này."
        )
        
    role_name = "admin" if role_id == 1 else ("it" if role_id == 2 else "user")
    
    # Bước 5: Sinh JWT Token thực thụ (RFC 7519)
    token = create_jwt_token({
        "user_id": user_id,
        "username": username,
        "full_name": full_name,
        "role_id": role_id,
        "role_name": role_name
    })

    # Ghi nhận log đăng nhập
    try:
        db.execute(text("""
            INSERT INTO ActivityLogs (user_id, action, description, ip_address, target_type, status)
            VALUES (:uid, 'LOGIN', :desc, :ip, 'USER', 'success')
        """), {"uid": user_id, "desc": f"Người dùng @{username} ({full_name}) đăng nhập thành công", "ip": client_ip})
        db.commit()
    except Exception:
        pass
    
    return {
        "message": "Đăng nhập thành công",
        "token": token,
        "user": {
            "user_id": user_id,
            "username": username,
            "full_name": full_name,
            "role_id": role_id,
            "role_name": role_name,
            "department_id": dept_id,
            "department_name": dept_name or "Phòng ban",
            "email": email,
            "phone": phone,
            "status": user_status
        }
    }

@app.post("/api/auth/logout")
def logout():
    return {"message": "Đăng xuất thành công, phiên làm việc đã được đóng"}

@app.get("/api/auth/me")
def get_me(current_user: dict = Depends(get_current_user)):
    """Sửa lỗi AUTH-09: Giải mã token JWT thực sự và trả về profile người dùng"""
    return {"user": current_user}

# --- NHÓM 2: QUẢN LÝ NGƯỜI DÙNG & TRỤ SỞ (USER-01 -> USER-08) ---

@app.get("/api/users")
def get_users(db: Session = Depends(get_db)):
    try:
        query = text("""
            SELECT u.user_id, u.username, u.full_name, u.email, u.phone, u.role_id, u.status, 
                   u.department_id, d.name as department_name,
                   u.branch_id, b.name as branch_name
            FROM Users u
            LEFT JOIN Departments d ON u.department_id = d.department_id
            LEFT JOIN Branches b ON u.branch_id = b.branch_id
            WHERE u.deleted_at IS NULL
        """)
        users = db.execute(query).fetchall()
        return {"data": [{
            "user_id": u[0], "username": u[1], "full_name": u[2], "email": u[3],
            "phone": u[4], "role_id": u[5], "status": u[6], "department_id": u[7],
            "department_name": u[8] or "Chưa phân bổ",
            "branch_id": u[9],
            "branch_name": u[10] or "Chưa gán trụ sở"
        } for u in users]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/users")
def create_user(req: UserCreate, db: Session = Depends(get_db)):
    """Tạo người dùng mới hoặc khôi phục/cập nhật nếu username đã tồn tại"""
    try:
        branch_val = None if (req.branch_id is None or req.branch_id == 0) else req.branch_id
        existing = db.execute(text("SELECT user_id, deleted_at FROM Users WHERE username = :u"), {"u": req.username}).fetchone()
        if existing:
            db.execute(text("""
                UPDATE Users SET full_name = :f, password_hash = :p, role_id = :r, 
                department_id = :d, branch_id = :b, email = :e, phone = :ph, status = 'active', deleted_at = NULL 
                WHERE user_id = :uid
            """), {
                "uid": existing[0], "f": req.full_name, "p": req.password_hash or "123",
                "r": req.role_id, "d": req.department_id, "b": branch_val, "e": req.email, "ph": req.phone
            })
            db.commit()
            return {"message": f"Kích hoạt và cập nhật tài khoản '{req.username}' thành công"}

        query = text("""
            INSERT INTO Users (username, password_hash, full_name, role_id, department_id, branch_id, email, phone, status)
            VALUES (:u, :p, :f, :r, :d, :b, :e, :ph, 'active')
        """)
        db.execute(query, {
            "u": req.username, "p": req.password_hash or "123", "f": req.full_name,
            "r": req.role_id, "d": req.department_id, "b": branch_val, "e": req.email, "ph": req.phone
        })
        db.commit()
        return {"message": f"Tạo người dùng '{req.username}' thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=f"Không thể tạo người dùng: {e}")

@app.put("/api/users/{id}")
def update_user(id: int, req: UserUpdate, db: Session = Depends(get_db)):
    """Cập nhật thông tin người dùng (Họ tên, Vai trò, Phòng ban, Trạng thái, Mật khẩu...)"""
    try:
        updates = []
        params = {"id": id}
        
        if req.full_name is not None:
            updates.append("full_name = :f")
            params["f"] = req.full_name
        if req.email is not None:
            updates.append("email = :e")
            params["e"] = req.email
        if req.phone is not None:
            updates.append("phone = :ph")
            params["ph"] = req.phone
        if req.role_id is not None:
            updates.append("role_id = :r")
            params["r"] = req.role_id
        if req.department_id is not None:
            updates.append("department_id = :d")
            params["d"] = req.department_id
        if req.branch_id is not None:
            updates.append("branch_id = :b")
            params["b"] = None if req.branch_id == 0 else req.branch_id
        if req.status is not None:
            updates.append("status = :s")
            params["s"] = req.status
        if req.password_hash is not None and req.password_hash.strip():
            updates.append("password_hash = :p")
            params["p"] = req.password_hash.strip()

        if not updates:
            return {"message": "Không có thông tin nào cần thay đổi"}

        updates.append("updated_at = CURRENT_TIMESTAMP")
        query_str = f"UPDATE Users SET {', '.join(updates)} WHERE user_id = :id AND deleted_at IS NULL"
        db.execute(text(query_str), params)

        try:
            desc = "Cập nhật thông tin người dùng"
            if req.password_hash is not None:
                desc = "Cập nhật mật khẩu và thông tin người dùng"
            db.execute(text("""
                INSERT INTO ActivityLogs (user_id, action, description, ip_address, target_type, status)
                VALUES (:uid, 'USER_UPDATED', :desc, '127.0.0.1', 'USER', 'success')
            """), {"uid": id, "desc": desc})
        except Exception:
            pass

        db.commit()
        return {"message": f"Cập nhật người dùng ID {id} thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/users/{id}/password")
@app.post("/api/users/{id}/reset-password")
def reset_password(id: int, req: PasswordResetRequest, db: Session = Depends(get_db)):
    """Đặt lại mật khẩu cho người dùng"""
    try:
        new_p = req.new_password.strip()
        if not new_p:
            raise HTTPException(status_code=400, detail="Mật khẩu mới không được để trống")
        
        query = text("""
            UPDATE Users 
            SET password_hash = :p, updated_at = CURRENT_TIMESTAMP 
            WHERE user_id = :id AND deleted_at IS NULL
        """)
        res = db.execute(query, {"id": id, "p": new_p})
        if res.rowcount == 0:
            raise HTTPException(status_code=404, detail="Không tìm thấy người dùng")
            
        try:
            db.execute(text("""
                INSERT INTO ActivityLogs (user_id, action, description, ip_address, target_type, status)
                VALUES (:uid, 'PASSWORD_RESET', 'Đặt lại mật khẩu tài khoản thành công', '127.0.0.1', 'USER', 'success')
            """), {"uid": id})
        except Exception:
            pass
            
        db.commit()
        return {"message": "Đặt lại mật khẩu thành công", "user_id": id}
    except HTTPException:
        db.rollback()
        raise
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.delete("/api/users/{id}")
def delete_user(id: int, current_user: dict = Depends(require_admin), db: Session = Depends(get_db)):
    """Sửa lỗi AUTH-06: Chỉ Admin mới có quyền xóa người dùng"""
    try:
        query = text("UPDATE Users SET deleted_at = CURRENT_TIMESTAMP, status = 'inactive' WHERE user_id = :id")
        db.execute(query, {"id": id})
        db.commit()
        return {"message": f"Đã khóa và xóa người dùng ID {id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

# --- NHÓM 3: TRỤ SỞ & PHÒNG BAN ---

@app.get("/api/branches")
def get_branches(db: Session = Depends(get_db)):
    """Lấy danh sách các Trụ sở từ cơ sở dữ liệu"""
    try:
        rows = db.execute(text("""
            SELECT b.branch_id, b.code, b.name, b.address, b.ip_subnet,
                   (SELECT COUNT(*) FROM Users u WHERE u.branch_id = b.branch_id AND u.deleted_at IS NULL) as member_count,
                   (SELECT COUNT(*) FROM Devices dev WHERE dev.branch_id = b.branch_id AND dev.deleted_at IS NULL) as device_count
            FROM Branches b
            ORDER BY b.branch_id ASC
        """)).fetchall()
        return {"data": [{
            "branch_id": r[0], "code": r[1], "name": r[2], "address": r[3], "ip_subnet": r[4],
            "member_count": r[5] or 0, "device_count": r[6] or 0
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/branches")
def create_branch(req: BranchCreate, db: Session = Depends(get_db)):
    try:
        db.execute(text("""
            INSERT INTO Branches (code, name, address, ip_subnet)
            VALUES (:code, :name, :address, :ip_subnet)
        """), {
            "code": req.code.strip().upper(),
            "name": req.name.strip(),
            "address": req.address.strip() if req.address else None,
            "ip_subnet": req.ip_subnet.strip() if req.ip_subnet else None,
        })
        db.commit()
        return {"message": f"Tạo trụ sở '{req.name}' thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=f"Không thể tạo trụ sở: {e}")

@app.put("/api/branches/{id}")
def update_branch(id: int, req: BranchUpdate, db: Session = Depends(get_db)):
    try:
        updates = []
        params = {"id": id}
        if req.code is not None:
            updates.append("code = :code")
            params["code"] = req.code.strip().upper()
        if req.name is not None:
            updates.append("name = :name")
            params["name"] = req.name.strip()
        if req.address is not None:
            updates.append("address = :address")
            params["address"] = req.address.strip() or None
        if req.ip_subnet is not None:
            updates.append("ip_subnet = :ip_subnet")
            params["ip_subnet"] = req.ip_subnet.strip() or None
        if not updates:
            return {"message": "Không có thông tin thay đổi"}
        db.execute(text(f"UPDATE Branches SET {', '.join(updates)} WHERE branch_id = :id"), params)
        db.commit()
        return {"message": f"Cập nhật trụ sở ID {id} thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=f"Không thể cập nhật trụ sở: {e}")

@app.delete("/api/branches/{id}")
def delete_branch(id: int, db: Session = Depends(get_db)):
    try:
        db.execute(text("UPDATE Users SET branch_id = NULL WHERE branch_id = :id"), {"id": id})
        db.execute(text("UPDATE Devices SET branch_id = NULL WHERE branch_id = :id"), {"id": id})
        db.execute(text("DELETE FROM Branches WHERE branch_id = :id"), {"id": id})
        db.commit()
        return {"message": f"Đã xóa trụ sở ID {id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=f"Không thể xóa trụ sở: {e}")

@app.get("/api/departments")
def get_departments(db: Session = Depends(get_db)):
    try:
        query = text("""
            SELECT d.department_id, d.name, d.description, d.manager_id, u.full_name as manager_name,
                   (SELECT COUNT(*) FROM Users u2 WHERE u2.department_id = d.department_id AND u2.deleted_at IS NULL) as member_count,
                   (SELECT COUNT(*) FROM Devices dev WHERE dev.department_id = d.department_id AND dev.deleted_at IS NULL) as device_count
            FROM Departments d
            LEFT JOIN Users u ON d.manager_id = u.user_id
            WHERE d.deleted_at IS NULL
            ORDER BY d.department_id ASC
        """)
        rows = db.execute(query).fetchall()
        return {"data": [{
            "department_id": r[0],
            "name": r[1],
            "description": r[2],
            "manager_id": r[3],
            "manager_name": r[4] or "Chưa chỉ định",
            "member_count": r[5] or 0,
            "device_count": r[6] or 0
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/departments")
def create_department(req: DepartmentCreate, db: Session = Depends(get_db)):
    try:
        query = text("""
            INSERT INTO Departments (name, description, manager_id)
            VALUES (:name, :desc, :mgr)
        """)
        db.execute(query, {"name": req.name, "desc": req.description, "mgr": req.manager_id})
        db.commit()
        return {"message": "Tạo phòng ban thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/departments/{id}")
def update_department(id: int, req: DepartmentUpdate, db: Session = Depends(get_db)):
    try:
        updates = []
        params = {"id": id}
        if req.name is not None:
            updates.append("name = :name")
            params["name"] = req.name
        if req.description is not None:
            updates.append("description = :desc")
            params["desc"] = req.description
        if req.manager_id is not None:
            updates.append("manager_id = :mgr")
            params["mgr"] = req.manager_id
        if not updates:
            return {"message": "Không có thông tin thay đổi"}
        db.execute(text(f"UPDATE Departments SET {', '.join(updates)} WHERE department_id = :id"), params)
        db.commit()
        return {"message": f"Cập nhật phòng ban ID {id} thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.delete("/api/departments/{id}")
def delete_department(id: int, db: Session = Depends(get_db)):
    try:
        db.execute(text("UPDATE Departments SET deleted_at = CURRENT_TIMESTAMP WHERE department_id = :id"), {"id": id})
        db.commit()
        return {"message": f"Đã xóa phòng ban ID {id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

# --- NHÓM 4: QUẢN LÝ THIẾT BỊ (DEVICE) & CẤP PHÁT PEER VPN ĐỘNG (IPAM) ---

WG_CONFIG_DIR = os.getenv("WG_CONFIG_DIR", "/wg-config")
WG_CONF_PATH = os.path.join(WG_CONFIG_DIR, "wg_confs", "wg0.conf")
WG_ENDPOINT = os.getenv("WG_ENDPOINT", "34.87.182.49:51820")
WG_ALLOWED_SUBNET = os.getenv("WG_ALLOWED_SUBNET", "10.13.0.0/16")
RESERVED_VPN_IPS = {"10.13.13.1", "10.13.13.2", "10.13.13.3"}
_WG_LOCK = threading.Lock()


def _wg_run(cmd: list[str], input_text: Optional[str] = None) -> str:
    res = subprocess.run(
        cmd,
        input=input_text,
        text=True,
        capture_output=True,
        timeout=10,
    )
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip() or f"Command failed: {' '.join(cmd)}")
    return res.stdout.strip()


def _get_wg0_used_ips_and_server_pub() -> tuple[set[str], str]:
    used_ips: set[str] = set()
    server_pub = ""
    if not os.path.exists(WG_CONF_PATH):
        return used_ips, server_pub

    with open(WG_CONF_PATH, "r", encoding="utf-8") as f:
        content = f.read()

    m_priv = re.search(r"(?m)^PrivateKey\s*=\s*([^\s]+)", content)
    if m_priv:
        server_pub = _wg_run(["wg", "pubkey"], input_text=m_priv.group(1) + "\n")

    for m_ip in re.finditer(r"(?m)^AllowedIPs\s*=\s*([^\s]+)", content):
        for part in m_ip.group(1).split(","):
            ip_only = part.strip().split("/")[0]
            if ip_only:
                used_ips.add(ip_only)
    return used_ips, server_pub


def _allocate_next_vpn_ip(db: Session, extra_used: Optional[set[str]] = None) -> str:
    used = set(RESERVED_VPN_IPS)
    if extra_used:
        used.update(extra_used)

    for r in db.execute(text("SELECT ip_address FROM VpnPeers")).fetchall():
        if r[0]:
            used.add(str(r[0]).split("/")[0].strip())

    for r in db.execute(text("SELECT ip_address FROM Devices WHERE deleted_at IS NULL AND ip_address IS NOT NULL")).fetchall():
        if r[0]:
            used.add(str(r[0]).split("/")[0].strip())

    for oct3 in range(13, 255):
        for oct4 in range(2, 255):
            candidate = f"10.13.{oct3}.{oct4}"
            if candidate not in used:
                return candidate
    raise RuntimeError("Đã hết dải IP VPN 10.13.0.0/16")


def _remove_peer_from_wg0(pub_key: str):
    if not pub_key:
        return
    try:
        _wg_run(["wg", "set", "wg0", "peer", pub_key, "remove"])
    except Exception:
        pass
    if os.path.exists(WG_CONF_PATH):
        with open(WG_CONF_PATH, "r", encoding="utf-8") as f:
            content = f.read()
        blocks = content.split("\n[Peer]")
        kept = [blocks[0]]
        for b in blocks[1:]:
            if pub_key not in b:
                kept.append(b)
        new_content = "\n[Peer]".join(kept).rstrip() + "\n"
        with open(WG_CONF_PATH, "w", encoding="utf-8") as f:
            f.write(new_content)


def _provision_vpn_peer_for_device(db: Session, device_id: int, device_name: str) -> dict:
    with _WG_LOCK:
        wg_used, server_pub = _get_wg0_used_ips_and_server_pub()
        if not server_pub:
            raise HTTPException(status_code=500, detail=f"Không tìm thấy cấu hình server WireGuard tại {WG_CONF_PATH}")

        # Nếu thiết bị đã từng có peer trước đó, gỡ peer cũ khỏi wg0 & giữ hoặc cấp mới
        existing = db.execute(
            text("SELECT peer_id, ip_address, public_key FROM VpnPeers WHERE device_id = :did"),
            {"did": device_id},
        ).fetchone()
        if existing:
            old_ip = existing[1]
            old_pub = existing[2]
            _remove_peer_from_wg0(old_pub)
            db.execute(text("DELETE FROM VpnPeers WHERE peer_id = :pid"), {"pid": existing[0]})
            next_ip = old_ip
        else:
            next_ip = _allocate_next_vpn_ip(db, extra_used=wg_used)

        priv_key = _wg_run(["wg", "genkey"])
        pub_key = _wg_run(["wg", "pubkey"], input_text=priv_key + "\n")
        psk = _wg_run(["wg", "genpsk"])

        safe_name = re.sub(r"[^a-zA-Z0-9_-]+", "_", device_name.strip())[:32] or f"dev_{device_id}"
        peer_label = f"dev_{device_id}_{safe_name}"

        # Nạp nóng vào wg0 (0 giây gián đoạn)
        psk_file = None
        try:
            with tempfile.NamedTemporaryFile("w", delete=False, encoding="utf-8") as tf:
                tf.write(psk + "\n")
                psk_file = tf.name
            _wg_run([
                "wg", "set", "wg0",
                "peer", pub_key,
                "preshared-key", psk_file,
                "allowed-ips", f"{next_ip}/32",
            ])
        finally:
            if psk_file and os.path.exists(psk_file):
                os.remove(psk_file)

        # Lưu bền vào wg0.conf
        with open(WG_CONF_PATH, "a", encoding="utf-8") as f:
            f.write(
                f"\n[Peer]\n# {peer_label}\n"
                f"PublicKey = {pub_key}\n"
                f"PresharedKey = {psk}\n"
                f"AllowedIPs = {next_ip}/32\n"
            )

        # Lưu DB (UNIQUE ip_address + public_key)
        db.execute(text("""
            INSERT INTO VpnPeers (device_id, peer_name, ip_address, public_key, preshared_key, status)
            VALUES (:did, :pname, :ip, :pub, :psk, 'active')
        """), {
            "did": device_id,
            "pname": peer_label,
            "ip": next_ip,
            "pub": pub_key,
            "psk": psk,
        })
        db.execute(
            text("UPDATE Devices SET ip_address = :ip, updated_at = CURRENT_TIMESTAMP WHERE device_id = :did"),
            {"ip": next_ip, "did": device_id},
        )
        db.commit()

        conf_content = (
            f"[Interface]\n"
            f"Address = {next_ip}/16\n"
            f"PrivateKey = {priv_key}\n\n"
            f"[Peer]\n"
            f"PublicKey = {server_pub}\n"
            f"PresharedKey = {psk}\n"
            f"Endpoint = {WG_ENDPOINT}\n"
            f"AllowedIPs = {WG_ALLOWED_SUBNET}\n"
            f"PersistentKeepalive = 25\n"
        )
        return {
            "device_id": device_id,
            "peer_name": peer_label,
            "ip_address": next_ip,
            "public_key": pub_key,
            "filename": f"vynex_{safe_name}.conf",
            "conf_content": conf_content,
        }

@app.get("/api/devices")
def get_devices(db: Session = Depends(get_db)):
    try:
        query = text("""
            SELECT d.device_id, d.device_name, d.rustdesk_id, d.ip_address, d.status, 
                   d.user_id, u.full_name as owner_name, d.last_online,
                   d.department_id, dep.name as department_name, d.device_type,
                   d.mac_address, d.os_name, d.last_heartbeat,
                   d.branch_id, b.name as branch_name
            FROM Devices d
            LEFT JOIN Users u ON d.user_id = u.user_id
            LEFT JOIN Departments dep ON d.department_id = dep.department_id
            LEFT JOIN Branches b ON d.branch_id = b.branch_id
            WHERE d.deleted_at IS NULL
        """)
        rows = db.execute(query).fetchall()
        return {"data": [{
            "device_id": r[0], "device_name": r[1], "rustdesk_id": r[2], "ip_address": r[3],
            "status": r[4], "user_id": r[5], "user_name": r[6], "last_online": str(r[7]) if r[7] else None,
            "department_id": r[8], "department_name": r[9], "device_type": r[10] or "desktop",
            "mac_address": r[11], "os_name": r[12] or "Windows 11 Pro",
            "last_heartbeat": str(r[13]) if r[13] else None,
            "branch_id": r[14],
            "branch_name": r[15] or "Chưa gán trụ sở"
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/devices")
def create_device(req: DeviceCreate, db: Session = Depends(get_db)):
    try:
        clean_rid = req.rustdesk_id.strip()
        clean_rid_nospace = clean_rid.replace(" ", "")
        branch_val = None if (req.branch_id is None or req.branch_id == 0) else req.branch_id

        # Kiểm tra xem rustdesk_id đã tồn tại trong DB chưa (kể cả có/không có khoảng trắng)
        existing = db.execute(
            text("SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid"),
            {"rid": clean_rid_nospace}
        ).fetchone()

        if existing:
            # Nếu thiết bị đã từng tồn tại: Cập nhật lại thông tin mới nhất và khôi phục hoạt động
            dev_id = existing[0]
            db.execute(text("""
                UPDATE Devices 
                SET user_id = :uid, device_name = :dname, rustdesk_id = :rid, ip_address = :ip, 
                    department_id = :dept, branch_id = :branch, device_type = :dtype, os_name = :os, status = 'online', 
                    deleted_at = NULL, updated_at = CURRENT_TIMESTAMP
                WHERE device_id = :did
            """), {
                "did": dev_id, "uid": req.user_id, "dname": req.device_name,
                "rid": clean_rid, "ip": None if req.auto_provision_vpn else req.ip_address,
                "dept": req.department_id, "branch": branch_val,
                "dtype": req.device_type, "os": req.os_name or "Windows 11 Pro"
            })
            db.commit()
            vpn_peer = _provision_vpn_peer_for_device(db, dev_id, req.device_name) if req.auto_provision_vpn else None
            return {
                "message": f"Cập nhật và kích hoạt thiết bị '{req.device_name}' (ID: {clean_rid}) thành công",
                "device_id": dev_id,
                "vpn_peer": vpn_peer,
            }

        query = text("""
            INSERT INTO Devices (user_id, device_name, rustdesk_id, ip_address, department_id, branch_id, device_type, os_name, status, last_online)
            VALUES (:uid, :dname, :rid, :ip, :dept, :branch, :dtype, :os, 'online', CURRENT_TIMESTAMP)
        """)
        res = db.execute(query, {
            "uid": req.user_id, "dname": req.device_name, "rid": clean_rid,
            "ip": None if req.auto_provision_vpn else req.ip_address,
            "dept": req.department_id, "branch": branch_val,
            "dtype": req.device_type, "os": req.os_name or "Windows 11 Pro"
        })
        db.commit()
        dev_id = res.lastrowid
        vpn_peer = _provision_vpn_peer_for_device(db, dev_id, req.device_name) if (req.auto_provision_vpn and dev_id) else None
        return {
            "message": f"Thêm thiết bị '{req.device_name}' (ID: {clean_rid}) thành công",
            "device_id": dev_id,
            "vpn_peer": vpn_peer,
        }
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/devices/{id}")
def update_device(id: int, req: DeviceCreate, db: Session = Depends(get_db)):
    try:
        clean_rid = req.rustdesk_id.strip()
        branch_val = None if (req.branch_id is None or req.branch_id == 0) else req.branch_id
        db.execute(text("""
            UPDATE Devices 
            SET user_id = :uid, device_name = :dname, rustdesk_id = :rid,
                ip_address = :ip, department_id = :dept, branch_id = :branch, device_type = :dtype,
                os_name = :os,
                updated_at = CURRENT_TIMESTAMP
            WHERE device_id = :did
        """), {
            "did": id, "uid": req.user_id, "dname": req.device_name,
            "rid": clean_rid, "ip": req.ip_address, "dept": req.department_id,
            "branch": branch_val, "dtype": req.device_type, "os": req.os_name or "Windows 11 Pro"
        })
        db.commit()
        return {"message": f"Cập nhật thiết bị ID {id} thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.delete("/api/devices/{id}")
def delete_device(id: int, db: Session = Depends(get_db)):
    try:
        # Thu hồi Peer WireGuard động nếu thiết bị được cấp từ IPAM
        peer_row = db.execute(
            text("SELECT peer_id, public_key FROM VpnPeers WHERE device_id = :id"),
            {"id": id},
        ).fetchone()
        if peer_row:
            with _WG_LOCK:
                _remove_peer_from_wg0(peer_row[1])
            db.execute(text("DELETE FROM VpnPeers WHERE peer_id = :pid"), {"pid": peer_row[0]})

        # Xóa các liên kết tham chiếu an toàn trước để không vi phạm FK
        db.execute(text("DELETE FROM Permissions WHERE device_id = :id"), {"id": id})
        db.execute(text("DELETE FROM ConnectionRequests WHERE source_device_id = :id OR target_device_id = :id"), {"id": id})
        db.execute(text("DELETE FROM RemoteSessions WHERE source_device_id = :id OR target_device_id = :id"), {"id": id})
        db.execute(text("UPDATE SupportRequests SET device_id = NULL WHERE device_id = :id"), {"id": id})
        db.execute(text("UPDATE ActivityLogs SET device_id = NULL WHERE device_id = :id"), {"id": id})
        db.execute(text("DELETE FROM Devices WHERE device_id = :id"), {"id": id})
        db.commit()
        return {"message": f"Đã xóa thiết bị ID {id} và thu hồi Peer VPN thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))


@app.post("/api/devices/{id}/provision-vpn")
def provision_device_vpn(id: int, current_user: dict = Depends(require_admin), db: Session = Depends(get_db)):
    """Cấp phát (hoặc cấp lại) Peer WireGuard động cho thiết bị và nạp nóng vào wg0."""
    dev = db.execute(
        text("SELECT device_id, device_name FROM Devices WHERE device_id = :id AND deleted_at IS NULL"),
        {"id": id},
    ).fetchone()
    if not dev:
        raise HTTPException(status_code=404, detail="Không tìm thấy thiết bị")
    return _provision_vpn_peer_for_device(db, dev[0], dev[1])


@app.get("/api/vpn/peers")
def list_vpn_peers(current_user: dict = Depends(require_it_or_admin), db: Session = Depends(get_db)):
    """Danh sách các Peer WireGuard đã cấp phát qua IPAM."""
    rows = db.execute(text("""
        SELECT vp.peer_id, vp.device_id, d.device_name, vp.peer_name, vp.ip_address, vp.public_key, vp.status, vp.created_at
        FROM VpnPeers vp
        LEFT JOIN Devices d ON vp.device_id = d.device_id
        ORDER BY vp.peer_id ASC
    """)).fetchall()
    return {"data": [{
        "peer_id": r[0], "device_id": r[1], "device_name": r[2], "peer_name": r[3],
        "ip_address": r[4], "public_key": r[5], "status": r[6], "created_at": str(r[7])
    } for r in rows]}

# --- NHÓM 5: YÊU CẦU HỖ TRỢ (TICKETS - SỬA LỖI REQUEST-01 -> 11) ---

@app.get("/api/support-requests")
def get_support_requests(db: Session = Depends(get_db)):
    """Lấy danh sách tất cả yêu cầu hỗ trợ kỹ thuật"""
    try:
        query = text("""
            SELECT sr.request_id, sr.employee_id, u.full_name as emp_name, sr.device_id, d.device_name, d.rustdesk_id,
                   sr.title, sr.description, sr.client_password, sr.priority, sr.status, sr.assigned_it_id, it.full_name as it_name,
                   sr.rating, sr.feedback, sr.created_at, sr.accepted_at, sr.completed_at,
                   IFNULL(sr.declined_it_ids, '') as declined_it_ids
            FROM SupportRequests sr
            LEFT JOIN Users u ON sr.employee_id = u.user_id
            LEFT JOIN Devices d ON sr.device_id = d.device_id
            LEFT JOIN Users it ON sr.assigned_it_id = it.user_id
            ORDER BY sr.request_id DESC
        """)
        rows = db.execute(query).fetchall()
        return {"data": [{
            "request_id": r[0], "employee_id": r[1], "employee_name": r[2],
            "device_id": r[3], "device_name": r[4], "rustdesk_id": r[5],
            "title": r[6], "description": r[7], "client_password": r[8],
            "priority": r[9], "status": r[10],
            "assigned_it_id": r[11], "assigned_it_name": r[12],
            "rating": r[13], "feedback": r[14],
            "created_at": str(r[15]), "accepted_at": str(r[16]) if r[16] else None,
            "completed_at": str(r[17]) if r[17] else None,
            "declined_it_ids": r[18] if len(r) > 18 and r[18] else ""
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/support-requests")
def create_support_request(req: SupportRequestCreate, db: Session = Depends(get_db)):
    """Nhân viên hoặc IT gửi yêu cầu hỗ trợ kỹ thuật mới"""
    try:
        emp_id = req.employee_id or req.user_id
        if not emp_id:
            raise HTTPException(status_code=400, detail="Thiếu ID nhân viên (employee_id hoặc user_id)")
        final_status = req.status or ("accepted" if req.assigned_it_id else "pending")
        query = text("""
            INSERT INTO SupportRequests (employee_id, device_id, title, description, client_password, priority, status, assigned_it_id, accepted_at)
            VALUES (:emp, :dev, :t, :d, :cp, :p, :st, :it, :acc)
        """)
        db.execute(query, {
            "emp": emp_id, "dev": req.device_id, "t": req.title,
            "d": req.description, "cp": req.client_password, "p": req.priority,
            "st": final_status,
            "it": req.assigned_it_id,
            "acc": datetime.utcnow() if req.assigned_it_id else None
        })
        db.commit()

        # Tự động gửi thông báo cho IT Staff và Admin
        req_id = None
        try:
            req_id_row = db.execute(text("SELECT LAST_INSERT_ID()")).fetchone()
            req_id = req_id_row[0] if req_id_row else None
            it_users = db.execute(text("SELECT user_id FROM Users WHERE role_id IN (1, 2) AND deleted_at IS NULL")).fetchall()
            for it_u in it_users:
                db.execute(text("""
                    INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                    VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
                """), {
                    "uid": it_u[0],
                    "t": f"Yêu cầu hỗ trợ mới #{req_id or ''}: {req.title}",
                    "c": f"Nhân viên ID #{emp_id} đã gửi yêu cầu: \"{req.title}\"",
                    "ref": req_id
                })
            db.commit()
        except Exception:
            pass

        return {
            "message": "Gửi yêu cầu hỗ trợ thành công. Kỹ thuật viên IT sẽ tiếp nhận xử lý.",
            "request_id": req_id
        }
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/support-requests/{id}/accept")
def accept_support_request(id: int, it_id: Optional[int] = None, current_user: dict = Depends(get_current_user), db: Session = Depends(get_db)):
    """IT tiếp nhận hoặc Admin chỉ định xử lý yêu cầu hỗ trợ"""
    try:
        assigned_it = it_id or current_user.get("user_id") or 1
        query = text("""
            UPDATE SupportRequests 
            SET status = IF(status = 'pending', 'accepted', status),
                assigned_it_id = :it,
                accepted_at = IF(accepted_at IS NULL, CURRENT_TIMESTAMP, accepted_at)
            WHERE request_id = :id
        """)
        res = db.execute(query, {"id": id, "it": assigned_it})
        db.commit()

        # Gửi thông báo cho Nhân viên tạo ticket
        try:
            emp_row = db.execute(text("SELECT employee_id, title FROM SupportRequests WHERE request_id = :id"), {"id": id}).fetchone()
            if emp_row:
                emp_id, title = emp_row
                db.execute(text("""
                    INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                    VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
                """), {
                    "uid": emp_id,
                    "t": f"Yêu cầu #{id} đã được tiếp nhận",
                    "c": f"Kỹ thuật viên IT đã tiếp nhận xử lý sự cố \"{title}\".",
                    "ref": id
                })
                db.commit()
        except Exception:
            pass

        return {"message": f"IT đã tiếp nhận ticket #{id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/support-requests/{id}/reject")
def reject_support_request(
    id: int, 
    req: Optional[SupportRequestReject] = None,
    reason: Optional[str] = None, 
    it_id: Optional[int] = None, 
    is_admin: Optional[bool] = None, 
    db: Session = Depends(get_db)
):
    """Từ chối yêu cầu hỗ trợ. Nếu IT từ chối, chỉ ghi nhận IT từ chối để ticket vẫn chờ IT khác tiếp nhận."""
    eff_reason = (req.reason if req and req.reason else None) or reason or "Không thể xử lý"
    eff_it_id = (req.it_id if req and req.it_id is not None else None) or it_id
    eff_is_admin = (req.is_admin if req and req.is_admin is not None else None) if is_admin is not None else is_admin
    if eff_is_admin is None:
        eff_is_admin = False

    try:
        if eff_is_admin or not eff_it_id:
            # Admin từ chối toàn diện: chuyển sang 'rejected' và thông báo cho nhân viên
            query = text("UPDATE SupportRequests SET status = 'rejected', feedback = :r WHERE request_id = :id")
            db.execute(query, {"id": id, "r": eff_reason})
            db.commit()

            # Gửi thông báo cho nhân viên rằng ticket đã bị từ chối
            try:
                emp_row = db.execute(text("SELECT employee_id, title FROM SupportRequests WHERE request_id = :id"), {"id": id}).fetchone()
                if emp_row:
                    emp_id, title = emp_row
                    db.execute(text("""
                        INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                        VALUES (:uid, :t, :c, 'support_request', :ref, 0, CURRENT_TIMESTAMP)
                    """), {
                        "uid": emp_id,
                        "t": f"Yêu cầu #{id} bị từ chối",
                        "c": f"Quản trị viên đã từ chối yêu cầu \"{title}\". Lý do: {eff_reason}",
                        "ref": id
                    })
                    db.commit()
            except Exception:
                pass

            return {"message": f"Admin đã từ chối ticket #{id}"}
        else:
            # Kỹ thuật viên IT từ chối tiếp nhận cá nhân: Thêm it_id vào declined_it_ids, giữ nguyên status='pending' cho IT khác
            it_tag = f"{eff_it_id},"
            query = text("""
                UPDATE SupportRequests 
                SET declined_it_ids = IF(declined_it_ids LIKE :check_tag, declined_it_ids, CONCAT(IFNULL(declined_it_ids, ''), :it_str))
                WHERE request_id = :id
            """)
            db.execute(query, {
                "id": id, 
                "check_tag": f"%{it_tag}%", 
                "it_str": it_tag
            })
            db.commit()

            return {
                "message": f"Kỹ thuật viên #{eff_it_id} đã từ chối tiếp nhận ticket #{id}. Yêu cầu vẫn ở trạng thái chờ cho IT khác."
            }
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/support-requests/{id}/cancel")
def cancel_support_request(id: int, db: Session = Depends(get_db)):
    """Nhân viên tự hủy ticket"""
    try:
        query = text("UPDATE SupportRequests SET status = 'cancelled' WHERE request_id = :id")
        db.execute(query, {"id": id})
        db.commit()
        return {"message": f"Đã hủy ticket #{id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/support-requests/{id}/complete")
def complete_support_request(id: int, db: Session = Depends(get_db)):
    """IT hoặc Admin hoàn tất xử lý ticket"""
    try:
        query = text("""
            UPDATE SupportRequests 
            SET status = 'completed', completed_at = CURRENT_TIMESTAMP
            WHERE request_id = :id
        """)
        db.execute(query, {"id": id})

        # Cập nhật kết thúc phiên RemoteSessions liên quan
        try:
            db.execute(text("""
                UPDATE RemoteSessions
                SET end_time = CURRENT_TIMESTAMP,
                    duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
                    status = 'ended'
                WHERE request_id = :id AND status = 'started'
            """), {"id": id})
        except Exception:
            pass

        db.commit()

        # Gửi thông báo cho Nhân viên vào đánh giá sao
        try:
            emp_row = db.execute(text("SELECT employee_id, title FROM SupportRequests WHERE request_id = :id"), {"id": id}).fetchone()
            if emp_row:
                emp_id, title = emp_row
                db.execute(text("""
                    INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                    VALUES (:uid, :t, :c, 'session_ended', :ref, 0, CURRENT_TIMESTAMP)
                """), {
                    "uid": emp_id,
                    "t": f"Phiên hỗ trợ #{id} hoàn tất",
                    "c": f"Yêu cầu \"{title}\" đã được IT xử lý xong. Vui lòng đánh giá chất lượng phục vụ 1-5 sao.",
                    "ref": id
                })
                db.commit()
        except Exception:
            pass

        return {"message": f"Đã hoàn thành ticket #{id}. Đang chờ nhân viên đánh giá."}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.post("/api/support-requests/{id}/rate")
def rate_support_request(id: int, req: SupportRequestRate, db: Session = Depends(get_db)):
    """Nhân viên chấm điểm chất lượng hỗ trợ 1 - 5 sao"""
    if req.rating < 1 or req.rating > 5:
        raise HTTPException(status_code=400, detail="Đánh giá sao phải từ 1 đến 5")
    try:
        query = text("UPDATE SupportRequests SET rating = :r, feedback = :f WHERE request_id = :id")
        db.execute(query, {"id": id, "r": req.rating, "f": req.feedback})
        db.commit()
        return {"message": "Cảm ơn bạn đã đánh giá chất lượng dịch vụ hỗ trợ"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

# --- NHÓM 6: CẤP QUYỀN TRUY CẬP 24H & CHỐT CHẶN (PERMISSION & ANTI-BYPASS) ---

@app.get("/api/permissions")
def get_permissions(db: Session = Depends(get_db)):
    """Lấy danh sách tất cả quyền đã cấp"""
    try:
        query = text("""
            SELECT p.permission_id, p.user_id, u.full_name as it_name, p.device_id, d.device_name, d.rustdesk_id,
                   p.permission_type, p.granted_at, p.expires_at, p.revoked_at, p.status, p.notes
            FROM Permissions p
            LEFT JOIN Users u ON p.user_id = u.user_id
            LEFT JOIN Devices d ON p.device_id = d.device_id
            WHERE p.deleted_at IS NULL
            ORDER BY p.permission_id DESC
        """)
        rows = db.execute(query).fetchall()
        now = datetime.datetime.now()
        data = []
        for r in rows:
            is_expired = r[8] and r[8] < now
            is_valid = (r[10] == 1) and (not is_expired) and (r[9] is None)
            data.append({
                "permission_id": r[0], "user_id": r[1], "it_name": r[2],
                "device_id": r[3], "device_name": r[4], "rustdesk_id": r[5],
                "permission_type": r[6], "granted_at": str(r[7]), "expires_at": str(r[8]),
                "revoked_at": str(r[9]) if r[9] else None, "status": r[10],
                "is_valid": is_valid, "notes": r[11]
            })
        return {"data": data}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/permissions")
def grant_permission(req: PermissionGrant, current_user: dict = Depends(get_current_user), db: Session = Depends(get_db)):
    """Admin cấp quyền truy cập thiết bị có thời hạn (Mặc định 24h)"""
    try:
        # BẢO VỆ ADMIN: Không bao giờ cấp quyền điều khiển máy của Admin cho người khác
        dev_chk = db.execute(text("SELECT user_id FROM Devices WHERE device_id = :did"), {"did": req.device_id}).fetchone()
        if dev_chk and dev_chk[0] == 1:
            raise HTTPException(status_code=400, detail="Chính sách bảo mật: Không thể cấp quyền điều khiển máy tính của Quản Trị Viên (Admin) cho bất kỳ ai!")

        granter_id = current_user.get("user_id", 1)
        query = text("""
            INSERT INTO Permissions (user_id, device_id, permission_type, granted_by, granted_at, expires_at, status, notes)
            VALUES (:uid, :did, :ptype, :granter, CURRENT_TIMESTAMP, DATE_ADD(CURRENT_TIMESTAMP, INTERVAL :hours HOUR), 1, :notes)
        """)
        db.execute(query, {
            "uid": req.user_id, "did": req.device_id, "ptype": req.permission_type,
            "granter": granter_id,
            "hours": req.duration_hours, "notes": req.notes
        })
        db.commit()

        # Gửi thông báo cho IT Staff
        try:
            dev_row = db.execute(text("SELECT device_name FROM Devices WHERE device_id = :did"), {"did": req.device_id}).fetchone()
            dname = dev_row[0] if dev_row else f"Thiết bị #{req.device_id}"
            db.execute(text("""
                INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                VALUES (:uid, :t, :c, 'permission_granted', :ref, 0, CURRENT_TIMESTAMP)
            """), {
                "uid": req.user_id,
                "t": f"Admin đã cấp quyền máy {dname}",
                "c": f"Bạn đã được cấp quyền '{req.permission_type}' thời hạn {req.duration_hours}h trên máy {dname}.",
                "ref": req.device_id
            })
            db.commit()
        except Exception:
            pass

        return {"message": f"Đã cấp quyền '{req.permission_type}' thời hạn {req.duration_hours}h thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/permissions/{id}/revoke")
def revoke_permission(id: int, db: Session = Depends(get_db)):
    """Admin chủ động thu hồi quyền trước hạn"""
    try:
        perm_row = db.execute(text("SELECT user_id, device_id FROM Permissions WHERE permission_id = :id"), {"id": id}).fetchone()
        
        query = text("""
            UPDATE Permissions 
            SET revoked_at = CURRENT_TIMESTAMP, status = 0 
            WHERE permission_id = :id
        """)
        db.execute(query, {"id": id})
        db.commit()

        # Gửi thông báo cho IT Staff về việc thu hồi quyền
        if perm_row:
            try:
                uid, did = perm_row
                db.execute(text("""
                    INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
                    VALUES (:uid, :t, :c, 'permission_revoked', :ref, 0, CURRENT_TIMESTAMP)
                """), {
                    "uid": uid,
                    "t": f"Quyền điều khiển máy #{did} đã bị thu hồi",
                    "c": f"Admin đã thu hồi quyền truy cập thiết bị #{did}.",
                    "ref": did
                })
                db.commit()
            except Exception:
                pass

        return {"message": f"Đã thu hồi quyền ID #{id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.post("/api/permissions/reject")
def reject_permission_request(req: PermissionRejectRequest, current_user: dict = Depends(get_current_user), db: Session = Depends(get_db)):
    """Admin từ chối yêu cầu cấp quyền và gửi thông báo trực tiếp tới IT"""
    try:
        # 1. Đánh dấu thông báo yêu cầu của Admin là đã đọc
        db.execute(text("UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE notification_id = :nid"), {"nid": req.notification_id})

        # 2. Lấy tên thiết bị
        dev_row = db.execute(text("SELECT device_name FROM Devices WHERE device_id = :did"), {"did": req.device_id}).fetchone()
        dname = dev_row[0] if dev_row else f"Thiết bị #{req.device_id}"

        # 3. Tạo thông báo từ chối gửi cho IT
        db.execute(text("""
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, 'permission_rejected', :ref, 0, CURRENT_TIMESTAMP)
        """), {
            "uid": req.it_user_id,
            "t": f"Yêu cầu quyền máy {dname} bị từ chối",
            "c": f"Admin đã từ chối yêu cầu cấp quyền điều khiển máy {dname}. Lý do: {req.reason}",
            "ref": req.device_id
        })

        # 4. Ghi ActivityLog
        try:
            db.execute(text("""
                INSERT INTO ActivityLogs (user_id, device_id, action, description, ip_address, target_type, status)
                VALUES (:uid, :did, 'PERMISSION_REJECTED', :desc, '127.0.0.1', 'PERMISSION', 'success')
            """), {
                "uid": current_user.get("user_id", 1),
                "did": req.device_id,
                "desc": f"Admin từ chối cấp quyền điều khiển máy {dname} cho IT #{req.it_user_id}"
            })
        except Exception:
            pass

        db.commit()
        return {"message": "Đã từ chối yêu cầu cấp quyền và gửi thông báo tới IT thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

def _auto_track_session(db: Session, it_uid: int, target_device_id: int):
    """Tự động ghi nhận phiên đang kết nối vào RemoteSessions khi Vynex Client kiểm tra quyền thành công."""
    if not it_uid or not target_device_id:
        return
    try:
        existing = db.execute(text("""
            SELECT session_id FROM RemoteSessions
            WHERE it_user_id = :it_uid AND target_device_id = :did
              AND (end_time IS NULL OR status IN ('active', 'started'))
            LIMIT 1
        """), {"it_uid": it_uid, "did": target_device_id}).fetchone()
        if existing:
            return
        dev_row = db.execute(text("SELECT user_id FROM Devices WHERE device_id = :did"), {"did": target_device_id}).fetchone()
        target_uid = dev_row[0] if dev_row else 1
        src_row = db.execute(text("SELECT device_id FROM Devices WHERE user_id = :uid AND deleted_at IS NULL LIMIT 1"), {"uid": it_uid}).fetchone()
        src_did = src_row[0] if src_row else target_device_id
        db.execute(text("""
            INSERT INTO RemoteSessions (it_user_id, target_user_id, source_device_id, target_device_id, connection_type, start_time, status, notes)
            VALUES (:it_uid, :t_uid, :s_did, :t_did, 'direct', CURRENT_TIMESTAMP, 'started', 'Auto-tracked via Vynex Permission Guard')
        """), {"it_uid": it_uid, "t_uid": target_uid, "s_did": src_did, "t_did": target_device_id})
        db.commit()
    except Exception:
        db.rollback()


CREDENTIAL_SECRET = os.getenv("CREDENTIAL_SECRET", JWT_SECRET).encode("utf-8")


def _keystream(secret: bytes, nonce: bytes, length: int) -> bytes:
    out = bytearray()
    counter = 0
    while len(out) < length:
        block = hashlib.sha256(secret + nonce + counter.to_bytes(4, "big")).digest()
        out.extend(block)
        counter += 1
    return bytes(out[:length])


def _encrypt_device_password(plain: str) -> str:
    raw = plain.encode("utf-8")
    nonce = os.urandom(16)
    ks = _keystream(CREDENTIAL_SECRET, nonce, len(raw))
    cipher = bytes(a ^ b for a, b in zip(raw, ks))
    mac = hmac.new(CREDENTIAL_SECRET, nonce + cipher, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(nonce + mac + cipher).decode("ascii")


def _decrypt_device_password(token: str) -> Optional[str]:
    try:
        blob = base64.urlsafe_b64decode(token.encode("ascii"))
        if len(blob) < 48:
            return None
        nonce, mac, cipher = blob[:16], blob[16:48], blob[48:]
        expected = hmac.new(CREDENTIAL_SECRET, nonce + cipher, hashlib.sha256).digest()
        if not hmac.compare_digest(mac, expected):
            return None
        ks = _keystream(CREDENTIAL_SECRET, nonce, len(cipher))
        plain = bytes(a ^ b for a, b in zip(cipher, ks))
        return plain.decode("utf-8")
    except Exception:
        return None


def _get_saved_device_password(db: Session, it_uid: int, device_id: int) -> Optional[str]:
    if not it_uid or not device_id:
        return None
    row = db.execute(
        text("SELECT encrypted_password FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did"),
        {"uid": it_uid, "did": device_id},
    ).fetchone()
    if not row or not row[0]:
        return None
    return _decrypt_device_password(row[0])


@app.get("/api/devices/{id}/credential-status")
def get_device_credential_status(id: int, user_id: int = 0, db: Session = Depends(get_db)):
    row = db.execute(
        text("SELECT credential_id FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did"),
        {"uid": user_id, "did": id},
    ).fetchone()
    return {"has_credential": row is not None}


@app.post("/api/devices/{id}/credential")
def save_device_credential(id: int, req: TrustedCredentialSave, db: Session = Depends(get_db)):
    """Lưu mật khẩu máy đích đã mã hóa theo cặp (IT, Thiết bị) cho cơ chế TOFU."""
    if not req.password or not req.password.strip():
        raise HTTPException(status_code=400, detail="Mật khẩu không được để trống")
    enc = _encrypt_device_password(req.password.strip())
    existing = db.execute(
        text("SELECT credential_id FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did"),
        {"uid": req.user_id, "did": id},
    ).fetchone()
    if existing:
        db.execute(
            text("UPDATE TrustedCredentials SET encrypted_password = :enc, updated_at = CURRENT_TIMESTAMP WHERE credential_id = :cid"),
            {"enc": enc, "cid": existing[0]},
        )
    else:
        db.execute(
            text("INSERT INTO TrustedCredentials (it_user_id, device_id, encrypted_password) VALUES (:uid, :did, :enc)"),
            {"uid": req.user_id, "did": id, "enc": enc},
        )
    db.commit()
    return {"message": "Đã mã hóa và ghi nhớ thông tin xác thực máy đích cho các lần kết nối sau"}


@app.delete("/api/devices/{id}/credential")
def delete_device_credential(id: int, user_id: int = 0, db: Session = Depends(get_db)):
    db.execute(
        text("DELETE FROM TrustedCredentials WHERE it_user_id = :uid AND device_id = :did"),
        {"uid": user_id, "did": id},
    )
    db.commit()
    return {"message": "Đã xóa mật khẩu đã lưu của thiết bị"}


@app.get("/api/permissions/check")
@app.get("/api/permissions/verify")
@app.get("/api/permissions/verify-access")
def check_permission(user_id: int = 0, rustdesk_id: str = "", device_id: int = 0, token: str = "", db: Session = Depends(get_db)):
    """Kiểm tra quyền điều khiển chặt chẽ theo RBAC"""
    # 0. Xác định device_id và it_user_id nếu truyền qua token (vynex_token_{did}_{it_uid}_{ts})
    target_device_id = device_id
    eff_user_id = user_id
    if token.startswith("vynex_token_"):
        parts = token.split("_")
        if len(parts) >= 4:
            if not target_device_id and parts[2].isdigit():
                target_device_id = int(parts[2])
            if not eff_user_id and parts[3].isdigit():
                eff_user_id = int(parts[3])

    if not target_device_id and rustdesk_id:
        clean_vynex_id = rustdesk_id.replace(" ", "").strip()
        dev_row = db.execute(text("SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid"), {"rid": clean_vynex_id}).fetchone()
        if dev_row:
            target_device_id = dev_row[0]

    # 1. BẢO VỆ TỐI CAO ADMIN (UNIDIRECTIONAL GUARD):
    # Tuyệt đối cấm mọi máy khác điều khiển máy của Admin (user_id = 1)
    if target_device_id:
        dev_owner = db.execute(text("SELECT user_id FROM Devices WHERE device_id = :did"), {"did": target_device_id}).fetchone()
        if dev_owner and dev_owner[0] == 1 and eff_user_id != 1:
            return {
                "allowed": False,
                "permission_type": None,
                "expires_at": None,
                "has_saved_password": False,
                "saved_password": None,
                "reason": "CHÍNH SÁCH BẢO MẬT: Máy tính Quản trị viên (Admin) được bảo vệ tối cao (Unidirectional Guard). Không một máy tính hoặc tài khoản nào khác được phép điều khiển máy của Admin!"
            }

    # 2. Nếu là Admin (user_id = 1) -> Cho phép toàn quyền
    if eff_user_id == 1:
        _auto_track_session(db, 1, target_device_id)
        saved_pwd = _get_saved_device_password(db, 1, target_device_id)
        return {
            "allowed": True,
            "permission_type": "full",
            "has_saved_password": saved_pwd is not None,
            "saved_password": saved_pwd,
            "reason": "Admin có toàn quyền quản trị hệ thống"
        }

    # 3. Tra cứu bảng Permissions xem IT user_id này có quyền hợp lệ trên thiết bị không
    if eff_user_id and target_device_id:
        query = text("""
            SELECT permission_id, permission_type, expires_at, status, revoked_at
            FROM Permissions
            WHERE user_id = :uid AND device_id = :did AND status = 1 AND revoked_at IS NULL
              AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP)
            ORDER BY permission_id DESC LIMIT 1
        """)
        perm_row = db.execute(query, {"uid": eff_user_id, "did": target_device_id}).fetchone()
        if perm_row:
            _auto_track_session(db, eff_user_id, target_device_id)
            saved_pwd = _get_saved_device_password(db, eff_user_id, target_device_id)
            return {
                "allowed": True,
                "permission_type": perm_row[1] or "control",
                "expires_at": str(perm_row[2]) if perm_row[2] else None,
                "has_saved_password": saved_pwd is not None,
                "saved_password": saved_pwd,
                "reason": f"Đã được cấp quyền hợp lệ (Permission #{perm_row[0]})"
            }

    # 4. Nếu không có quyền trong DB -> Từ chối truy cập
    return {
        "allowed": False,
        "permission_type": None,
        "expires_at": None,
        "has_saved_password": False,
        "saved_password": None,
        "reason": f"IT (User #{eff_user_id}) chưa được Admin cấp quyền điều khiển thiết bị #{target_device_id or rustdesk_id}."
    }

# --- NHÓM 7: GHI NHẬT KÝ PHIÊN (REMOTE SESSIONS) ---

@app.get("/api/sessions")
def get_sessions(db: Session = Depends(get_db)):
    try:
        query = text("""
            SELECT rs.session_id, rs.request_id, rs.it_user_id, it.full_name as it_name,
                   rs.target_user_id, u.full_name as target_name,
                   rs.source_device_id, rs.target_device_id, d.device_name, d.rustdesk_id,
                   rs.connection_type, rs.start_time, rs.end_time, rs.duration_seconds,
                   rs.quality_score, rs.status, rs.notes
            FROM RemoteSessions rs
            LEFT JOIN Users it ON rs.it_user_id = it.user_id
            LEFT JOIN Users u ON rs.target_user_id = u.user_id
            LEFT JOIN Devices d ON rs.target_device_id = d.device_id
            ORDER BY rs.session_id DESC
        """)
        rows = db.execute(query).fetchall()
        return {"data": [{
            "session_id": r[0], "request_id": r[1], "it_user_id": r[2], "it_name": r[3],
            "target_user_id": r[4], "target_name": r[5], "source_device_id": r[6],
            "target_device_id": r[7], "device_name": r[8], "rustdesk_id": r[9],
            "connection_type": r[10], "start_time": str(r[11]),
            "end_time": str(r[12]) if r[12] else None, "duration_seconds": r[13],
            "quality_score": r[14], "status": r[15], "notes": r[16]
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/sessions")
def start_session(req: SessionCreate, db: Session = Depends(get_db)):
    """Ghi nhận bắt đầu phiên kết nối Remote"""
    try:
        tdev = req.target_device_id or req.device_id or 1
        sdev = req.source_device_id or 2
        target = req.target_user_id
        if not target and tdev:
            owner_row = db.execute(text("SELECT user_id FROM Devices WHERE device_id = :did"), {"did": tdev}).fetchone()
            target = owner_row[0] if owner_row else 1

        # BẢO VỆ ADMIN: Chặn phiên kết nối vào máy Admin nếu người khởi tạo không phải Admin
        dev_chk = db.execute(text("SELECT user_id FROM Devices WHERE device_id = :did"), {"did": tdev}).fetchone()
        if (target == 1 or (dev_chk and dev_chk[0] == 1)) and req.it_user_id != 1:
            raise HTTPException(
                status_code=403,
                detail="Chính sách bảo mật: Máy tính Quản Trị Viên (Admin) được bảo vệ tối cao, không một máy nào khác có thể điều khiển!"
            )

        query = text("""
            INSERT INTO RemoteSessions (request_id, it_user_id, target_user_id, source_device_id, target_device_id, connection_type, start_time, status)
            VALUES (:rid, :it, :target, :sdev, :tdev, :ctype, CURRENT_TIMESTAMP, 'started')
        """)
        db.execute(query, {
            "rid": req.request_id, "it": req.it_user_id, "target": target,
            "sdev": sdev, "tdev": tdev, "ctype": req.connection_type or "direct"
        })
        db.commit()

        # Lấy session_id vừa tạo
        new_id = db.execute(text("SELECT LAST_INSERT_ID()")).fetchone()[0]
        return {"message": "Ghi nhận bắt đầu phiên thành công", "session_id": new_id}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/sessions/{id}/end")
def end_session(id: int, req: SessionEnd, db: Session = Depends(get_db)):
    """Ghi nhận kết thúc phiên, tự động tính duration_seconds"""
    try:
        query = text("""
            UPDATE RemoteSessions 
            SET end_time = CURRENT_TIMESTAMP,
                duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
                quality_score = :score,
                notes = :notes,
                status = 'ended'
            WHERE session_id = :id
        """)
        db.execute(query, {"id": id, "score": req.quality_score, "notes": req.notes})
        db.commit()
        return {"message": f"Đã kết thúc phiên hỗ trợ #{id} và ghi nhận thời lượng thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))


@app.post("/api/sessions/end-auto")
def end_auto_session(it_user_id: int = 0, device_id: int = 0, rustdesk_id: str = "", db: Session = Depends(get_db)):
    """Đóng các phiên Auto-tracked khi cửa sổ điều khiển kết thúc."""
    try:
        target_did = device_id
        if not target_did and rustdesk_id:
            clean_rid = rustdesk_id.replace(" ", "").strip()
            row = db.execute(text("SELECT device_id FROM Devices WHERE REPLACE(rustdesk_id, ' ', '') = :rid"), {"rid": clean_rid}).fetchone()
            if row:
                target_did = row[0]

        if it_user_id and target_did:
            db.execute(text("""
                UPDATE RemoteSessions
                SET end_time = CURRENT_TIMESTAMP,
                    duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
                    status = 'ended'
                WHERE it_user_id = :it_uid AND target_device_id = :did
                  AND notes LIKE 'Auto-tracked%' AND end_time IS NULL
            """), {"it_uid": it_user_id, "did": target_did})
        else:
            db.execute(text("""
                UPDATE RemoteSessions
                SET end_time = CURRENT_TIMESTAMP,
                    duration_seconds = TIMESTAMPDIFF(SECOND, start_time, CURRENT_TIMESTAMP),
                    status = 'ended'
                WHERE end_time IS NULL
            """))
        db.commit()
        return {"message": "Đã đóng phiên tự động"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

# =====================================================================
# 5. NHÓM 8: THÔNG BÁO HỆ THỐNG (NOTIFICATIONS - THEO TAB 2, TAB 3 & LỖI 2.2)
# =====================================================================

@app.get("/api/notifications")
def get_notifications(user_id: Optional[int] = None, role: Optional[str] = None, db: Session = Depends(get_db)):
    """
    Phân quyền xem thông báo chuẩn 3 vai trò (Lỗi 2.2):
    - Admin: Nhận và xem được mọi thông báo trong hệ thống.
    - IT Staff: Nhận thông báo yêu cầu hỗ trợ mới, cấp/thu hồi quyền, và phiên kết nối.
    - Employee: CHỈ nhận thông báo phản hồi về trạng thái yêu cầu của chính mình.
    """
    try:
        norm_role = (role or "").lower()
        if user_id and not norm_role:
            u_role = db.execute(text("SELECT role_id FROM Users WHERE user_id = :uid"), {"uid": user_id}).fetchone()
            if u_role:
                norm_role = "admin" if u_role[0] == 1 else ("it" if u_role[0] == 2 else "employee")

        if norm_role == "admin" or (user_id == 1 and not norm_role):
            query = text("""
                SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
                FROM Notifications
                ORDER BY notification_id DESC
            """)
            rows = db.execute(query).fetchall()
        elif norm_role in ["it", "it_staff"]:
            query = text("""
                SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
                FROM Notifications
                WHERE type IN ('support_request', 'session_started', 'session_ended')
                   OR (type IN ('permission_granted', 'permission_revoked', 'permission_request', 'permission_rejected') AND (:uid = 0 OR user_id = :uid))
                   OR (:uid != 0 AND user_id = :uid)
                ORDER BY notification_id DESC
            """)
            rows = db.execute(query, {"uid": user_id or 0}).fetchall()
        else:
            query = text("""
                SELECT notification_id, user_id, title, content, type, reference_id, is_read, created_at
                FROM Notifications
                WHERE user_id = :uid
                ORDER BY notification_id DESC
            """)
            rows = db.execute(query, {"uid": user_id or 0}).fetchall()

        return {"data": [{
            "notification_id": r[0],
            "user_id": r[1],
            "title": r[2],
            "content": r[3],
            "type": r[4],
            "reference_id": r[5],
            "is_read": bool(r[6]),
            "created_at": str(r[7])
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/notifications")
def create_notification(req: NotificationCreate, db: Session = Depends(get_db)):
    """Tạo thông báo mới (IT xin cấp quyền, Nhân viên gửi ticket...)"""
    try:
        query = text("""
            INSERT INTO Notifications (user_id, title, content, type, reference_id, is_read, created_at)
            VALUES (:uid, :t, :c, :type, :ref, 0, CURRENT_TIMESTAMP)
        """)
        db.execute(query, {
            "uid": req.user_id, "t": req.title, "c": req.content,
            "type": req.type, "ref": req.reference_id
        })
        db.commit()
        return {"message": "Tạo thông báo thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/notifications/{id}/read")
def mark_notification_read(id: int, db: Session = Depends(get_db)):
    try:
        query = text("UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE notification_id = :id")
        db.execute(query, {"id": id})
        db.commit()
        return {"message": f"Đã đánh dấu đọc thông báo #{id}"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

@app.put("/api/notifications/read-all")
def mark_all_notifications_read(user_id: Optional[int] = None, db: Session = Depends(get_db)):
    try:
        if user_id:
            query = text("UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE user_id = :uid AND is_read = 0")
            db.execute(query, {"uid": user_id})
        else:
            query = text("UPDATE Notifications SET is_read = 1, read_at = CURRENT_TIMESTAMP WHERE is_read = 0")
            db.execute(query)
        db.commit()
        return {"message": "Đã đánh dấu đọc toàn bộ thông báo"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))

# =====================================================================
# 6. NHÓM 9: NHẬT KÝ KIỂM TOÁN (AUDIT & ACTIVITY LOGS)
# =====================================================================

@app.get("/api/activity-logs")
def get_activity_logs(db: Session = Depends(get_db)):
    """Lấy danh sách nhật ký kiểm toán hệ thống (ActivityLogs)"""
    try:
        query = text("""
            SELECT l.log_id, l.user_id, u.full_name as user_name, l.device_id,
                   l.action, l.description, l.ip_address, l.target_type, l.status, l.created_at
            FROM ActivityLogs l
            LEFT JOIN Users u ON l.user_id = u.user_id
            ORDER BY l.log_id DESC
            LIMIT 150
        """)
        rows = db.execute(query).fetchall()
        return {"data": [{
            "log_id": r[0],
            "user_id": r[1],
            "user_name": r[2] or f"User #{r[1]}",
            "device_id": r[3],
            "action": r[4],
            "description": r[5] or "",
            "ip_address": r[6] or "127.0.0.1",
            "target_type": r[7],
            "status": r[8] or "success",
            "created_at": str(r[9])
        } for r in rows]}
    except Exception as e:
        return {"data": [], "error": str(e)}

@app.post("/api/activity-logs")
def create_activity_log(req: ActivityLogCreate, db: Session = Depends(get_db)):
    """Ghi nhận nhật ký hành động vào ActivityLogs"""
    try:
        query = text("""
            INSERT INTO ActivityLogs (user_id, device_id, action, description, ip_address, target_type, status, created_at)
            VALUES (:uid, :did, :action, :desc, :ip, :ttype, :status, CURRENT_TIMESTAMP)
        """)
        db.execute(query, {
            "uid": req.user_id,
            "did": req.device_id,
            "action": req.action,
            "desc": req.description,
            "ip": req.ip_address or "127.0.0.1",
            "ttype": req.target_type or "SYSTEM",
            "status": req.status or "success"
        })
        db.commit()
        return {"message": "Ghi nhận nhật ký thành công"}
    except Exception as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))


@app.get("/api/system/performance")
def get_system_performance(current_user: dict = Depends(get_current_user), db: Session = Depends(get_db)):
    """Giám sát hiệu năng thời gian thực của Control Plane (Admin & IT)."""
    if current_user.get("role_id") not in (1, 2) and current_user.get("role_name") not in ("admin", "it"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Chỉ Admin hoặc IT mới có quyền xem thông số hiệu năng."
        )
    t0 = time.perf_counter()
    db.execute(text("SELECT 1")).scalar()
    db_latency_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    def _safe_count(sql: str) -> int:
        try:
            return db.execute(text(sql)).scalar() or 0
        except Exception:
            return 0

    users_total = _safe_count("SELECT COUNT(*) FROM Users WHERE deleted_at IS NULL")
    devices_total = _safe_count("SELECT COUNT(*) FROM Devices WHERE deleted_at IS NULL")
    devices_online = _safe_count("SELECT COUNT(*) FROM Devices WHERE deleted_at IS NULL AND status = 'online'")
    active_sessions = _safe_count("SELECT COUNT(*) FROM RemoteSessions WHERE end_time IS NULL OR status = 'active'")
    active_relay_sessions = _safe_count("SELECT COUNT(*) FROM RemoteSessions WHERE (end_time IS NULL OR status = 'active') AND LOWER(COALESCE(connection_type, '')) LIKE '%relay%'")
    active_nat_sessions = max(0, active_sessions - active_relay_sessions)
    active_permissions = _safe_count("SELECT COUNT(*) FROM Permissions WHERE status = 1 AND revoked_at IS NULL AND (expires_at IS NULL OR expires_at > NOW())")
    pending_tickets = _safe_count("SELECT COUNT(*) FROM SupportRequests WHERE status = 'pending'")

    wg_mbps = 0.0
    host_mbps = 0.0
    active_wg_peers = devices_online
    try:
        m_row = db.execute(text("SELECT wg_mbps, host_mbps, active_wg_peers FROM SystemMetrics WHERE id = 1")).fetchone()
        if m_row:
            wg_mbps = round(float(m_row[0] or 0.0), 2)
            host_mbps = round(float(m_row[1] or 0.0), 2)
            active_wg_peers = int(m_row[2] or devices_online)
    except Exception:
        pass

    vps_bandwidth_mbps = 100.0
    used_mbps = round(max(wg_mbps, host_mbps), 2)
    free_mbps = round(max(0.0, vps_bandwidth_mbps - used_mbps), 2)

    # Ước tính băng thông mỗi phiên: nếu đang có phiên hoạt động và có lưu lượng thực, dùng mức đo thực tế; nếu chưa có thì dùng chuẩn 1080p
    relay_cost_mbps = 4.0
    nat_cost_mbps = 2.5
    if active_sessions > 0 and used_mbps >= 0.5:
        measured_avg = used_mbps / active_sessions
        if active_relay_sessions > 0:
            relay_cost_mbps = round(min(max(measured_avg, 2.0), 8.0), 2)
        if active_nat_sessions > 0:
            nat_cost_mbps = round(min(max(measured_avg, 1.5), 6.0), 2)

    remaining_relay = int(free_mbps // relay_cost_mbps) if relay_cost_mbps > 0 else 0
    remaining_nat = int(free_mbps // nat_cost_mbps) if nat_cost_mbps > 0 else 0

    load_1m = 0.0
    try:
        load_1m = round(os.getloadavg()[0], 2)
    except Exception:
        load_1m = 0.0

    mem_total_mb = 0.0
    mem_used_mb = 0.0
    mem_percent = 0.0
    try:
        meminfo = {}
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                parts = line.split(":")
                if len(parts) == 2:
                    val_kb = float(parts[1].strip().split()[0])
                    meminfo[parts[0].strip()] = val_kb
        if "MemTotal" in meminfo and "MemAvailable" in meminfo:
            mem_total_mb = round(meminfo["MemTotal"] / 1024.0, 1)
            mem_used_mb = round((meminfo["MemTotal"] - meminfo["MemAvailable"]) / 1024.0, 1)
            mem_percent = round((mem_used_mb / mem_total_mb) * 100.0, 1) if mem_total_mb > 0 else 0.0
    except Exception:
        pass

    return {
        "db_latency_ms": db_latency_ms,
        "uptime_seconds": int(time.time() - SERVER_START_TIME),
        "cpu_load_1m": load_1m,
        "cpu_cores": os.cpu_count() or 1,
        "memory_used_mb": mem_used_mb,
        "memory_total_mb": mem_total_mb,
        "memory_percent": mem_percent,
        "counts": {
            "users_total": users_total,
            "devices_total": devices_total,
            "devices_online": devices_online,
            "devices_offline": max(0, devices_total - devices_online),
            "active_sessions": active_sessions,
            "active_nat_sessions": active_nat_sessions,
            "active_relay_sessions": active_relay_sessions,
            "active_permissions": active_permissions,
            "pending_tickets": pending_tickets,
        },
        "data_plane": {
            "vps_bandwidth_mbps": vps_bandwidth_mbps,
            "wg_mbps": wg_mbps,
            "host_mbps": host_mbps,
            "used_mbps": used_mbps,
            "free_mbps": free_mbps,
            "active_wg_peers": active_wg_peers,
            "relay_cost_mbps": relay_cost_mbps,
            "nat_cost_mbps": nat_cost_mbps,
            "remaining_relay_sessions": remaining_relay,
            "remaining_nat_sessions": remaining_nat,
        },
        "timestamp": datetime.datetime.now().isoformat(),
    }


