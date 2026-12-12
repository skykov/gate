#!/usr/bin/env python3
"""Check the free OpenVPN supplies Gate can chain through.

VPNBook publishes a weekly bundle of `.ovpn` files; Gate's OpenVPN chain source
takes any of them. This script downloads the bundle, reads every `remote`
directive it contains and reports which endpoints answer.

    python3 tool/openvpn_source_check.py --out vpnbook.json
"""

from __future__ import annotations

import argparse
import io
import json
import re
import socket
import sys
import time
import urllib.request
import zipfile

PAGE = "https://www.vpnbook.com/freevpn"
USER_AGENT = "GateSourceCheck/1.0"
TIMEOUT = 4.0


def fetch(url: str, timeout: float = 25.0) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read()


def bundle_links(html: str) -> list[str]:
    links = re.findall(r'href="(/vpndetails/[^"]+\.zip)"', html)
    seen: list[str] = []
    for link in links:
        if link not in seen:
            seen.append(link)
    return seen


def endpoints(profile: bytes) -> list[tuple[str, int, str]]:
    found: list[tuple[str, int, str]] = []
    protocol = "udp"
    for raw in profile.decode("utf-8", "replace").splitlines():
        line = raw.strip()
        if line.startswith("proto "):
            protocol = line.split()[1].lower()
        elif line.startswith("remote "):
            parts = line.split()
            if len(parts) >= 3:
                try:
                    found.append((parts[1], int(parts[2]), protocol))
                except ValueError:
                    continue
    return found


def reachable(host: str, port: int, protocol: str) -> dict[str, object]:
    if protocol != "tcp":
        # No user-space UDP handshake is possible for OpenVPN itself; report the
        # protocol so a caller does not read a skipped check as a failure.
        return {"host": host, "port": port, "protocol": protocol, "checked": False}
    started = time.monotonic()
    connection = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    connection.settimeout(TIMEOUT)
    try:
        connection.connect((host, port))
    except OSError as error:
        return {
            "host": host,
            "port": port,
            "protocol": protocol,
            "checked": True,
            "reachable": False,
            "error": type(error).__name__,
        }
    finally:
        connection.close()
    return {
        "host": host,
        "port": port,
        "protocol": protocol,
        "checked": True,
        "reachable": True,
        "connect_ms": int((time.monotonic() - started) * 1000),
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--page", default=PAGE)
    parser.add_argument("--out")
    arguments = parser.parse_args(argv)

    html = fetch(arguments.page).decode("utf-8", "replace")
    links = bundle_links(html)
    report: dict[str, object] = {
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "page": arguments.page,
        "bundles": [],
    }
    for link in links:
        url = "https://www.vpnbook.com" + link
        try:
            archive = zipfile.ZipFile(io.BytesIO(fetch(url)))
        except (OSError, zipfile.BadZipFile) as error:
            report["bundles"].append({"url": url, "error": f"{type(error).__name__}: {error}"})
            continue
        for name in archive.namelist():
            if not name.lower().endswith(".ovpn"):
                continue
            results = [
                reachable(host, port, protocol)
                for host, port, protocol in endpoints(archive.read(name))
            ]
            report["bundles"].append({"url": url, "profile": name, "endpoints": results})
            print(f"{name}: {results}", file=sys.stderr)
    text = json.dumps(report, indent=2, sort_keys=True)
    if arguments.out:
        with open(arguments.out, "w", encoding="utf-8") as handle:
            handle.write(text + "\n")
    print(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
