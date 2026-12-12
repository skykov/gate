#!/usr/bin/env python3
"""Check whether the chain exits listed in a candidate file are usable.

Two questions, answered separately:

1. Is the endpoint alive at all? A TCP handshake with a stopwatch.
2. Can traffic actually leave through it? Only when `--proxy` names a local
   Gate proxy: the script then asks that proxy for `https://api.ipify.org` and
   reports the address that came back.

The second question matters because a chain can look healthy while the hop in
front of it drops everything, and a candidate list that only proves reachability
tells you nothing about whether the chain works.

Exit code is 0 when every candidate answered, 1 when any candidate failed, so it
can gate a release check.
"""

from __future__ import annotations

import argparse
import json
import socket
import ssl
import struct
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

PROBE_HOST = "api.ipify.org"
PROBE_PORT = 443
DEFAULT_TIMEOUT = 3.0


def _use_utf8_output() -> None:
    """Keep Windows console code pages from mangling the error text."""
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure is not None:
            try:
                reconfigure(encoding="utf-8", errors="replace")
            except (OSError, ValueError):
                pass


def tcp_handshake(host: str, port: int, timeout: float) -> tuple[bool, int | None, str]:
    """Return (reached, milliseconds, detail)."""
    started = time.monotonic()
    try:
        with socket.create_connection((host, port), timeout=timeout):
            elapsed = int((time.monotonic() - started) * 1000)
            return True, elapsed, "tcp open"
    except OSError as error:
        return False, None, f"tcp failed: {error}"


def read_exactly(sock: socket.socket, count: int) -> bytes:
    buffer = b""
    while len(buffer) < count:
        chunk = sock.recv(count - len(buffer))
        if not chunk:
            raise OSError("connection closed while reading the proxy reply")
        buffer += chunk
    return buffer


def socks5_connect(sock: socket.socket, host: str, port: int) -> None:
    sock.sendall(b"\x05\x01\x00")
    if read_exactly(sock, 2) != b"\x05\x00":
        raise OSError("the proxy refused an unauthenticated SOCKS5 handshake")
    encoded = host.encode("idna")
    request = b"\x05\x01\x00\x03" + bytes([len(encoded)]) + encoded + struct.pack("!H", port)
    sock.sendall(request)
    reply = read_exactly(sock, 4)
    if reply[1] != 0:
        raise OSError(f"the proxy rejected the destination with code {reply[1]}")
    address_type = reply[3]
    if address_type == 1:
        read_exactly(sock, 4)
    elif address_type == 3:
        read_exactly(sock, read_exactly(sock, 1)[0])
    elif address_type == 4:
        read_exactly(sock, 16)
    read_exactly(sock, 2)


def http_connect(sock: socket.socket, host: str, port: int) -> None:
    request = f"CONNECT {host}:{port} HTTP/1.1\r\nHost: {host}:{port}\r\n\r\n"
    sock.sendall(request.encode("ascii"))
    reply = b""
    while b"\r\n\r\n" not in reply:
        chunk = sock.recv(1)
        if not chunk:
            raise OSError("the proxy closed before answering CONNECT")
        reply += chunk
    status_line = reply.split(b"\r\n", 1)[0]
    if b" 200 " not in status_line:
        raise OSError(f"the proxy answered {status_line.decode('latin-1')}")


def exit_through_proxy(proxy: str, timeout: float) -> str:
    """Ask the local proxy who we are on the far side."""
    host, _, port_text = proxy.rpartition(":")
    port = int(port_text)
    with socket.create_connection((host, port), timeout=timeout) as sock:
        scheme = "socks5" if port in (1080, 9050) else "http"
        if scheme == "socks5":
            socks5_connect(sock, PROBE_HOST, PROBE_PORT)
        else:
            http_connect(sock, PROBE_HOST, PROBE_PORT)
        context = ssl.create_default_context()
        with context.wrap_socket(sock, server_hostname=PROBE_HOST) as tls:
            request = (
                f"GET /?format=text HTTP/1.1\r\nHost: {PROBE_HOST}\r\n"
                "User-Agent: Gate chain check\r\nConnection: close\r\n\r\n"
            )
            tls.sendall(request.encode("ascii"))
            body = b""
            while True:
                chunk = tls.recv(4096)
                if not chunk:
                    break
                body += chunk
    text = body.decode("latin-1", "replace")
    _, _, payload = text.partition("\r\n\r\n")
    address = payload.strip().splitlines()[-1] if payload.strip() else ""
    if not address:
        raise OSError("the probe returned no address")
    return address


def load_candidates(path: Path) -> list[dict]:
    document = json.loads(path.read_text(encoding="utf-8"))
    candidates = document.get("candidates", document)
    if not isinstance(candidates, list):
        raise SystemExit(f"{path} does not hold a candidate list")
    return candidates


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidates", type=Path, help="JSON file with the media to check")
    parser.add_argument("--proxy", help="local Gate proxy as host:port, to prove the chain")
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT)
    args = parser.parse_args()

    candidates = load_candidates(args.candidates)
    failures = 0
    for candidate in candidates:
        host = str(candidate.get("host", ""))
        port = int(candidate.get("port", 0))
        if not host or not 0 < port < 65536:
            print(f"skip {candidate.get('name', '?')}: incomplete host/port")
            failures += 1
            continue
        reached, elapsed, detail = tcp_handshake(host, port, args.timeout)
        label = candidate.get("name", f"{host}:{port}")
        if reached:
            print(f"open   {label:<20} {host}:{port} {elapsed}ms")
        else:
            print(f"closed {label:<20} {host}:{port} {detail}")
            failures += 1

    if args.proxy:
        try:
            address = exit_through_proxy(args.proxy, args.timeout)
            print(f"chain   through {args.proxy} the world sees {address}")
        except OSError as error:
            print(f"chain   through {args.proxy} failed: {error}")
            failures += 1

    return 0 if failures == 0 else 1


if __name__ == "__main__":
    _use_utf8_output()
    sys.exit(main())
