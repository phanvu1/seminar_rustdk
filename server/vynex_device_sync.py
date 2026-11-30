#!/usr/bin/env python3
import subprocess
import time

_PREV_WG_BYTES = None
_PREV_HOST_BYTES = None
_PREV_TS = None
_TABLE_READY = False


def get_host_net_bytes():
    total = 0
    try:
        with open("/proc/net/dev", "r", encoding="utf-8") as f:
            for line in f.readlines()[2:]:
                if ":" not in line:
                    continue
                iface, rest = line.split(":", 1)
                iface = iface.strip()
                if iface == "lo" or iface.startswith("veth") or iface.startswith("br-") or iface.startswith("docker"):
                    continue
                cols = rest.split()
                if len(cols) >= 9:
                    total += int(cols[0]) + int(cols[8])
    except Exception:
        pass
    return total


def get_wireguard_status():
    try:
        out = subprocess.check_output(
            ["docker", "exec", "vynex-wireguard", "wg", "show", "wg0", "dump"],
            universal_newlines=True,
            timeout=5
        )
        status_map = {}
        total_wg_bytes = 0
        now = int(time.time())
        lines = out.strip().splitlines()
        for line in lines[1:]:
            parts = line.split('\t')
            if len(parts) >= 5:
                allowed_ips = parts[3]
                handshake = int(parts[4])
                ip = allowed_ips.split('/')[0]
                is_online = (handshake > 0) and ((now - handshake) < 180)
                status_map[ip] = is_online
            if len(parts) >= 7:
                try:
                    total_wg_bytes += int(parts[5]) + int(parts[6])
                except Exception:
                    pass
        return status_map, total_wg_bytes
    except Exception:
        return {}, 0


def update_mysql(status_map, wg_mbps, host_mbps):
    global _TABLE_READY
    online_ips = [ip for ip, is_online in status_map.items() if is_online and ip.count(".") == 3]
    active_wg_peers = len(online_ips)

    sql_parts = []
    if not _TABLE_READY:
        sql_parts.append(
            "CREATE TABLE IF NOT EXISTS RemoteDesktopDB_v3.SystemMetrics ("
            "id INT PRIMARY KEY, wg_mbps DOUBLE DEFAULT 0, host_mbps DOUBLE DEFAULT 0, "
            "active_wg_peers INT DEFAULT 0, updated_at DATETIME);"
        )
        _TABLE_READY = True

    if online_ips:
        in_clause = ", ".join(f"'{ip}'" for ip in online_ips)
        sql_parts.append(
            f"UPDATE RemoteDesktopDB_v3.Devices SET status = 'online', last_online = NOW() "
            f"WHERE ip_address IN ({in_clause}) AND status != 'online';"
        )
        sql_parts.append(
            f"UPDATE RemoteDesktopDB_v3.Devices SET status = 'offline' "
            f"WHERE ip_address NOT IN ({in_clause}) AND status != 'offline';"
        )
    else:
        sql_parts.append("UPDATE RemoteDesktopDB_v3.Devices SET status = 'offline' WHERE status != 'offline';")

    sql_parts.append(
        "UPDATE RemoteDesktopDB_v3.RemoteSessions rs "
        "JOIN RemoteDesktopDB_v3.Devices d ON rs.target_device_id = d.device_id "
        "SET rs.end_time = NOW(), rs.status = 'ended', "
        "rs.duration_seconds = TIMESTAMPDIFF(SECOND, rs.start_time, NOW()) "
        "WHERE rs.notes LIKE 'Auto-tracked%' AND rs.end_time IS NULL AND d.status = 'offline';"
    )
    sql_parts.append(
        f"REPLACE INTO RemoteDesktopDB_v3.SystemMetrics (id, wg_mbps, host_mbps, active_wg_peers, updated_at) "
        f"VALUES (1, {wg_mbps:.2f}, {host_mbps:.2f}, {active_wg_peers}, NOW());"
    )
    sql = " ".join(sql_parts)
    try:
        subprocess.run(
            ["docker", "exec", "vynex_db", "mysql", "-uroot", "-pvynex123", "-e", sql],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5
        )
    except Exception:
        pass


def main():
    global _PREV_WG_BYTES, _PREV_HOST_BYTES, _PREV_TS
    print("Vynex WireGuard Device & Bandwidth Sync Daemon Started (3s batch sync)", flush=True)
    while True:
        try:
            now_mono = time.monotonic()
            status_map, wg_bytes = get_wireguard_status()
            host_bytes = get_host_net_bytes()

            wg_mbps = 0.0
            host_mbps = 0.0
            if _PREV_TS is not None and (now_mono - _PREV_TS) > 0.2:
                dt = now_mono - _PREV_TS
                if _PREV_WG_BYTES is not None and wg_bytes >= _PREV_WG_BYTES:
                    wg_mbps = round(((wg_bytes - _PREV_WG_BYTES) * 8.0) / dt / 1_000_000.0, 2)
                if _PREV_HOST_BYTES is not None and host_bytes >= _PREV_HOST_BYTES:
                    host_mbps = round(((host_bytes - _PREV_HOST_BYTES) * 8.0) / dt / 1_000_000.0, 2)

            _PREV_WG_BYTES = wg_bytes
            _PREV_HOST_BYTES = host_bytes
            _PREV_TS = now_mono

            if status_map:
                update_mysql(status_map, wg_mbps, host_mbps)
        except Exception:
            pass
        time.sleep(3)


if __name__ == "__main__":
    main()
