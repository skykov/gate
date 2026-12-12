#!/usr/bin/env python3
"""Sample public proxy lists and report which entries actually carry traffic.

Used to answer "which chain-proxy supplies are worth offering" with measurements
rather than vendor claims. Each candidate is asked to fetch a tiny page through
itself; the observed egress address tells us it really forwarded the request.

    python3 tool/chain_source_survey.py --limit 25
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import subprocess
import sys
import time
import urllib.request

SPEEDX_SOCKS5 = "https://raw.githubusercontent.com/TheSpeedX/PROXY-List/master/socks5.txt"
SPEEDX_HTTP = "https://raw.githubusercontent.com/TheSpeedX/PROXY-List/master/http.txt"
PROXYSCRAPE = (
    "https://api.proxyscrape.com/v4/free-proxy-list/get"
    "?request=display_proxies&protocol={protocol}&proxy_format=ipport&format=text"
)
CHECK_URL = "http://api.ipify.org"
CHECK_TIMEOUT = 8


def fetch_lines(url: str, timeout: float = 20.0) -> list[str]:
    request = urllib.request.Request(url, headers={"User-Agent": "GateSurvey/1.0"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        text = response.read().decode("utf-8", "replace")
    return [line.strip() for line in text.splitlines() if line.strip()]


def survey(entry: str, kind: str) -> dict[str, object]:
    flag = "--socks5-hostname" if kind == "socks5" else "--proxy"
    target = entry if kind == "socks5" else f"http://{entry}"
    started = time.monotonic()
    try:
        completed = subprocess.run(
            [
                "curl", "-s", "--max-time", str(CHECK_TIMEOUT), flag, target, CHECK_URL,
            ],
            capture_output=True,
            text=True,
            timeout=CHECK_TIMEOUT + 4,
        )
    except subprocess.TimeoutExpired:
        return {"entry": entry, "kind": kind, "ok": False, "error": "timeout"}
    elapsed = int((time.monotonic() - started) * 1000)
    address = completed.stdout.strip()
    ok = completed.returncode == 0 and address.count(".") == 3
    return {
        "entry": entry,
        "kind": kind,
        "ok": ok,
        "egress": address if ok else None,
        "ms": elapsed if ok else None,
        "error": None if ok else (completed.stderr.strip()[:120] or "no answer"),
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--limit", type=int, default=25, help="entries per source")
    parser.add_argument("--workers", type=int, default=12)
    parser.add_argument("--out")
    arguments = parser.parse_args(argv)

    sources = {
        "speedx-socks5": (SPEEDX_SOCKS5, "socks5"),
        "speedx-http": (SPEEDX_HTTP, "http"),
        "proxyscrape-socks5": (PROXYSCRAPE.format(protocol="socks5"), "socks5"),
        "proxyscrape-http": (PROXYSCRAPE.format(protocol="http"), "http"),
    }
    report: dict[str, object] = {"generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "sources": {}}
    for name, (url, kind) in sources.items():
        try:
            entries = fetch_lines(url)[: max(1, arguments.limit)]
        except OSError as error:
            report["sources"][name] = {"error": f"{type(error).__name__}: {error}"}
            print(f"{name}: unavailable ({error})", file=sys.stderr)
            continue
        with concurrent.futures.ThreadPoolExecutor(max_workers=arguments.workers) as pool:
            results = list(pool.map(lambda entry: survey(entry, kind), entries))
        working = [r for r in results if r["ok"]]
        timings = sorted(r["ms"] for r in working if r["ms"])
        report["sources"][name] = {
            "listed": len(entries),
            "working": len(working),
            "median_ms": timings[len(timings) // 2] if timings else None,
            "results": results,
        }
        print(f"{name}: {len(working)}/{len(entries)} working", file=sys.stderr)
    text = json.dumps(report, indent=2, sort_keys=True)
    if arguments.out:
        with open(arguments.out, "w", encoding="utf-8") as handle:
            handle.write(text + "\n")
    print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
