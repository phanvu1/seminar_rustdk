#!/usr/bin/env python3
"""
Vynex Enterprise - Control Plane Performance & Load Benchmark (Phần 1)
Đo sức chịu tải của FastAPI Backend (vynex_api) và MySQL (vynex_db) qua WireGuard VPN.
"""
import argparse
import asyncio
import json
import statistics
import time
from typing import Dict, List, Optional

import httpx


def percentile(sorted_vals: List[float], p: float) -> float:
    if not sorted_vals:
        return 0.0
    idx = int(round((p / 100.0) * (len(sorted_vals) - 1)))
    return sorted_vals[max(0, min(idx, len(sorted_vals) - 1))]


async def run_scenario(
    client: httpx.AsyncClient,
    name: str,
    method: str,
    url: str,
    total_requests: int,
    concurrency: int,
    headers: Optional[Dict[str, str]] = None,
    json_body: Optional[dict] = None,
) -> dict:
    sem = asyncio.Semaphore(concurrency)
    latencies: List[float] = []
    status_counts: Dict[str, int] = {}
    errors = 0

    async def worker():
        nonlocal errors
        async with sem:
            t0 = time.perf_counter()
            try:
                if method == "POST":
                    resp = await client.post(url, headers=headers, json=json_body)
                else:
                    resp = await client.get(url, headers=headers)
                dt_ms = (time.perf_counter() - t0) * 1000.0
                latencies.append(dt_ms)
                code = str(resp.status_code)
                status_counts[code] = status_counts.get(code, 0) + 1
                if resp.status_code >= 500:
                    errors += 1
            except Exception as exc:
                dt_ms = (time.perf_counter() - t0) * 1000.0
                latencies.append(dt_ms)
                key = type(exc).__name__
                status_counts[key] = status_counts.get(key, 0) + 1
                errors += 1

    wall_start = time.perf_counter()
    await asyncio.gather(*(worker() for _ in range(total_requests)))
    wall_sec = max(time.perf_counter() - wall_start, 1e-6)

    sorted_lat = sorted(latencies)
    success_count = total_requests - errors
    return {
        "scenario": name,
        "requests": total_requests,
        "concurrency": concurrency,
        "wall_sec": round(wall_sec, 2),
        "rps": round(total_requests / wall_sec, 2),
        "success": success_count,
        "errors": errors,
        "error_rate_pct": round((errors / total_requests) * 100.0, 2),
        "min_ms": round(sorted_lat[0], 2) if sorted_lat else 0.0,
        "avg_ms": round(statistics.mean(sorted_lat), 2) if sorted_lat else 0.0,
        "p50_ms": round(percentile(sorted_lat, 50), 2),
        "p95_ms": round(percentile(sorted_lat, 95), 2),
        "p99_ms": round(percentile(sorted_lat, 99), 2),
        "max_ms": round(sorted_lat[-1], 2) if sorted_lat else 0.0,
        "status_codes": status_counts,
    }


async def main_async(args):
    base = args.base_url.rstrip("/")
    limits = httpx.Limits(max_connections=args.concurrency + 20, max_keepalive_connections=args.concurrency)
    async with httpx.AsyncClient(timeout=args.timeout, limits=limits) as client:
        # 1. Authenticate once as admin to obtain JWT token for protected endpoints
        token = None
        try:
            r = await client.post(
                f"{base}/api/auth/login",
                json={"username": args.username, "password": args.password},
            )
            if r.status_code == 200:
                token = r.json().get("token")
                print(f"[Auth] Logged in as {args.username} (200 OK)")
            else:
                print(f"[Auth] Login returned {r.status_code}: {r.text[:120]}")
        except Exception as e:
            print(f"[Auth] Failed to connect to {base}: {e}")
            return

        auth_headers = {"Authorization": f"Bearer {token}"} if token else {}

        scenarios = [
            ("1. System Performance & DB Ping", "GET", f"{base}/api/system/performance", auth_headers, None),
            ("2. Auth Login Burst", "POST", f"{base}/api/auth/login", {"Content-Type": "application/json"}, {"username": args.username, "password": args.password}),
            ("3. Devices List Sync", "GET", f"{base}/api/devices", auth_headers, None),
            ("4. Permission Guard Check", "GET", f"{base}/api/permissions/check?rustdesk_id=158939949&user_id=1", auth_headers, None),
        ]

        results = []
        for name, method, url, hdrs, body in scenarios:
            print(f"\n>>> Running {name}: {args.requests} requests (concurrency={args.concurrency})...")
            res = await run_scenario(client, name, method, url, args.requests, args.concurrency, hdrs, body)
            results.append(res)
            print(
                f"    RPS={res['rps']} req/s | Avg={res['avg_ms']}ms | P50={res['p50_ms']}ms | "
                f"P95={res['p95_ms']}ms | P99={res['p99_ms']}ms | Err={res['error_rate_pct']}% | Codes={res['status_codes']}"
            )

        if args.json_out:
            with open(args.json_out, "w", encoding="utf-8") as f:
                json.dump(results, f, ensure_ascii=False, indent=2)
            print(f"\n[Saved] JSON report written to {args.json_out}")


def main():
    parser = argparse.ArgumentParser(description="Vynex Control Plane Load Benchmark")
    parser.add_argument("--base-url", default="http://10.13.13.1:8000", help="API base URL")
    parser.add_argument("--requests", type=int, default=250, help="Requests per scenario (default: 250)")
    parser.add_argument("--concurrency", type=int, default=50, help="Concurrent workers (default: 50)")
    parser.add_argument("--timeout", type=float, default=10.0, help="HTTP timeout in seconds")
    parser.add_argument("--username", default="admin", help="Username for auth test")
    parser.add_argument("--password", default="123", help="Password for auth test")
    parser.add_argument("--json-out", default="", help="Optional path to save JSON results")
    args = parser.parse_args()
    asyncio.run(main_async(args))


if __name__ == "__main__":
    main()
