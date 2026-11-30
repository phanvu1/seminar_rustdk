#!/usr/bin/env python3
"""
Vynex Enterprise - Data Plane & VPS Resource Benchmark (Phần 2)
Đo độ trễ mạng WireGuard (RTT/Loss), tài nguyên Docker containers trên VPS và ước tính ngưỡng phiên Relay (hbbr).
"""
import argparse
import platform
import re
import subprocess
from typing import Dict, List


def ping_host(host: str, count: int = 5) -> Dict[str, str]:
    is_win = platform.system().lower().startswith("win")
    cmd = ["ping", "-n" if is_win else "-c", str(count), host]
    try:
        out = subprocess.check_output(cmd, universal_newlines=True, stderr=subprocess.STDOUT, timeout=20)
        if is_win:
            m_loss = re.search(r"Lost\s*=\s*\d+\s*\((\d+)%\s*loss\)", out)
            m_avg = re.search(r"Minimum\s*=\s*(\d+)ms,\s*Maximum\s*=\s*(\d+)ms,\s*Average\s*=\s*(\d+)ms", out)
            return {
                "host": host,
                "loss_pct": m_loss.group(1) if m_loss else "?",
                "min_ms": m_avg.group(1) if m_avg else "?",
                "max_ms": m_avg.group(2) if m_avg else "?",
                "avg_ms": m_avg.group(3) if m_avg else "?",
            }
        else:
            m_loss = re.search(r"(\d+(?:\.\d+)?)%\s*packet loss", out)
            m_rtt = re.search(r"=\s*([\d.]+)/([\d.]+)/([\d.]+)", out)
            return {
                "host": host,
                "loss_pct": m_loss.group(1) if m_loss else "?",
                "min_ms": m_rtt.group(1) if m_rtt else "?",
                "avg_ms": m_rtt.group(2) if m_rtt else "?",
                "max_ms": m_rtt.group(3) if m_rtt else "?",
            }
    except Exception as e:
        return {"host": host, "loss_pct": "100", "min_ms": "-", "avg_ms": "-", "max_ms": "-", "error": str(e)}


def fetch_vps_stats(ssh_key: str, vps_host: str) -> str:
    cmd = [
        "ssh", "-i", ssh_key, "-o", "StrictHostKeyChecking=no", vps_host,
        "docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}' "
        "vynex_api vynex_db vynex-wireguard vynex-hbbs vynex-hbbr 2>/dev/null || "
        "docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}'"
    ]
    return subprocess.check_output(cmd, universal_newlines=True, timeout=20)


def main():
    parser = argparse.ArgumentParser(description="Vynex Data Plane & VPS Resource Benchmark")
    parser.add_argument("--targets", nargs="+", default=["10.13.13.1"], help="VPN IPs to ping (e.g. 10.13.13.1 10.13.0.4)")
    parser.add_argument("--count", type=int, default=5, help="Ping count per target")
    parser.add_argument("--vps", default="lead@34.87.182.49", help="VPS SSH user@host")
    parser.add_argument("--ssh-key", default=r"C:\Users\phanv\.ssh\id_ed25519", help="Path to SSH private key")
    parser.add_argument("--skip-ssh", action="store_true", help="Skip VPS docker stats check")
    parser.add_argument("--vps-bandwidth-mbps", type=float, default=100.0, help="VPS uplink bandwidth in Mbps")
    parser.add_argument("--relay-per-session-mbps", type=float, default=4.0, help="Estimated Mbps per 1080p Relay session")
    args = parser.parse_args()

    print("=== 1. WIREGUARD VPN LATENCY (RTT) ===")
    for t in args.targets:
        res = ping_host(t, args.count)
        print(f"  {res['host']:15s} | Min={res['min_ms']}ms | Avg={res['avg_ms']}ms | Max={res['max_ms']}ms | Loss={res['loss_pct']}%")

    if not args.skip_ssh:
        print("\n=== 2. VPS CONTAINER RESOURCES (docker stats) ===")
        try:
            print(fetch_vps_stats(args.ssh_key, args.vps))
        except Exception as e:
            print(f"  [Warn] Could not fetch VPS stats: {e}")

    max_relay = int(args.vps_bandwidth_mbps // args.relay_per_session_mbps)
    max_nat = int(args.vps_bandwidth_mbps // 2.5)
    print("=== 3. DATA PLANE CAPACITY ESTIMATE ===")
    print(f"  VPS Bandwidth            : {args.vps_bandwidth_mbps} Mbps")
    print(f"  Relay 1080p / session    : ~{args.relay_per_session_mbps} Mbps -> Max ~{max_relay} sessions (hbbr)")
    print(f"  NAT / Direct WireGuard   : ~2.5 Mbps -> Max ~{max_nat} sessions (pure Internet P2P = 0 VPS BW)")


if __name__ == "__main__":
    main()
