#!/usr/bin/env python3
"""OpenVPN tunnel observations for the Gate pool.

Runs as root because `ip netns` needs CAP_NET_ADMIN. The namespace has its own
veth and NAT, so a node's tunnel and its routes never touch the host.

Each pass probes a bounded, least-recently-probed batch and records one result
per node id:

    { "<node id>": { "status", "stage", "protocol", "config_sha256",
                     "probe_source", "checked_at", "last_success_at",
                     "https_ms" } }

`pool_sync.py` attaches a record to a node only when the node id and the
configuration digest still match, so a result can never outlive its config.
"""
import argparse
import base64
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time
import urllib.request

SOURCE = "render_warp"
NAMESPACE = "gateprobe"
HTTPS_TARGET = "https://1.1.1.1/"
CONNECT_TIMEOUT = 25.0
HTTPS_TIMEOUT = 10.0
USER_AGENT = "Gate-pool-probe/1.0"
ORIGIN = "https://dl.903333.xyz/vpngate/"


def stamp(moment: float = None) -> str:
    import datetime

    moment = time.time() if moment is None else moment
    return datetime.datetime.fromtimestamp(moment, datetime.timezone.utc).strftime(
        "%Y-%m-%dT%H:%M:%S."
    ) + "%03dZ" % int((moment % 1) * 1000)


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    return urllib.request.urlopen(request, timeout=30).read()


def batch_size(total: int, covered: int) -> int:
    """Probe hard while the pool is uncoloured, then settle into a refresh."""
    remaining = max(total - covered, 0)
    if remaining > 200:
        return 24
    if remaining > 40:
        return 16
    return 8


def namespace(*command: str, timeout: float = 30.0):
    return subprocess.run(
        ["ip", "netns", "exec", NAMESPACE, *command],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def namespace_ready() -> bool:
    probe = namespace("true", timeout=10)
    return probe.returncode == 0


def tunnel_result(config: bytes) -> dict:
    """Bring one tunnel up in the namespace and try an HTTPS request through it."""
    directory = pathlib.Path(tempfile.mkdtemp(prefix="gate-probe-"))
    path = directory / "node.ovpn"
    path.write_bytes(config)
    stage = "config"
    https_ms = None
    process = None
    try:
        process = subprocess.Popen(
            [
                "ip", "netns", "exec", NAMESPACE, "openvpn",
                "--config", str(path), "--dev", "tun9", "--auth-nocache",
                "--verb", "3", "--connect-timeout", "10",
                "--connect-retry-max", "1", "--ping", "10", "--ping-restart", "20",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        deadline = time.monotonic() + CONNECT_TIMEOUT
        connected = False
        while time.monotonic() < deadline:
            line = process.stdout.readline()
            if not line:
                if process.poll() is not None:
                    break
                continue
            if "Initialization Sequence Completed" in line:
                connected = True
                break
            if "AUTH_FAILED" in line or "Options error" in line:
                return {"status": "failed", "stage": "openvpn", "https_ms": None}
        if not connected:
            return {"status": "failed", "stage": "openvpn", "https_ms": None}
        started = time.monotonic()
        answer = namespace(
            "curl", "-sS", "-o", "/dev/null", "-w", "%{http_code}",
            "--max-time", str(HTTPS_TIMEOUT), HTTPS_TARGET,
            timeout=HTTPS_TIMEOUT + 5,
        )
        https_ms = int((time.monotonic() - started) * 1000)
        code = (answer.stdout or "").strip()
        if code.startswith("2") or code.startswith("3"):
            return {"status": "verified", "stage": "connected", "https_ms": https_ms}
        return {"status": "failed", "stage": "https", "https_ms": https_ms}
    except Exception as error:  # a probe must never take the pool down
        print(f"probe error: {error}", file=sys.stderr)
        return {"status": "unknown", "stage": stage, "https_ms": None}
    finally:
        if process is not None and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
        namespace("pkill", "-x", "openvpn", timeout=15)
        for leftover in directory.iterdir():
            leftover.unlink(missing_ok=True)
        directory.rmdir()


def candidates(servers, results, limit):
    """Least recently probed first, so every node is reached in turn."""
    scored = []
    for server in servers:
        if not server.get("present_in_latest_source"):
            continue
        if server.get("probe_reason") not in ("tcp", "udp"):
            continue
        previous = results.get(server["id"])
        age = previous.get("checked_at") if previous else None
        scored.append((age or "", server))
    scored.sort(key=lambda pair: pair[0])
    return [server for _, server in scored[:limit]]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", default="/srv/gate-dist/vpngate")
    parser.add_argument("--state", default="/var/lib/gate-pool")
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    root = pathlib.Path(args.root)
    state = pathlib.Path(args.state)
    store = state / "vpn-probes.json"
    results = json.loads(store.read_text(encoding="utf-8")) if store.exists() else {}

    index = json.loads((root / "pool" / "latest.json").read_text(encoding="utf-8"))
    directory = root / index["data_commit"] / "pool" / "servers.json"
    if not directory.exists():
        print("no published snapshot yet", file=sys.stderr)
        return 1
    servers = json.loads(directory.read_text(encoding="utf-8"))["servers"]

    if not namespace_ready():
        print(f"namespace {NAMESPACE} is not available", file=sys.stderr)
        return 1

    probed = 0
    eligible = [
        server for server in servers
        if server.get("present_in_latest_source") and server.get("probe_reason") in ("tcp", "udp")
    ]
    measured = sum(
        1 for server in eligible
        if results.get(server["id"], {}).get("config_sha256") == server.get("openvpn_config_sha256")
    )
    limit = args.limit or batch_size(len(eligible), measured)
    print(
        f"probing {limit} of {len(eligible)} nodes ({measured} measured for their current config)",
        flush=True,
    )
    for server in candidates(servers, results, limit):
        digest = server["openvpn_config_sha256"]
        document = root / index["data_commit"] / server["config"]["path"]
        try:
            payload = json.loads(document.read_text(encoding="utf-8"))
            config = base64.b64decode(payload["openvpn_config_base64"])
        except Exception as error:
            print(f"{server['hostname']}: config unreadable ({error})", file=sys.stderr)
            continue
        outcome = tunnel_result(config)
        if outcome["status"] != "verified":
            # VPN Gate nodes come and go; one lost handshake is not a verdict.
            # A second attempt keeps a busy node from being published as failed.
            retry = tunnel_result(config)
            if retry["status"] == "verified" or retry["stage"] != outcome["stage"]:
                outcome = retry
        previous = results.get(server["id"], {})
        record = {
            "status": outcome["status"],
            "stage": outcome["stage"],
            "protocol": server["probe_reason"],
            "config_sha256": digest,
            "probe_source": SOURCE,
            "checked_at": stamp(),
            "https_ms": outcome["https_ms"],
        }
        if outcome["status"] == "verified":
            record["last_success_at"] = record["checked_at"]
        elif previous.get("config_sha256") == digest and previous.get("last_success_at"):
            record["last_success_at"] = previous["last_success_at"]
        results[server["id"]] = record
        probed += 1
        print(
            f"{server['hostname']} {server['ip']} {record['status']}/{record['stage']}"
            f" https_ms={record['https_ms']}",
            flush=True,
        )

    trimmed = {
        key: value
        for key, value in results.items()
        if value.get("config_sha256") and value.get("checked_at")
    }
    store.parent.mkdir(parents=True, exist_ok=True)
    temporary = store.with_suffix(".new")
    temporary.write_text(json.dumps(trimmed, indent=1, sort_keys=True), encoding="utf-8")
    os.chmod(temporary, 0o644)
    os.replace(temporary, store)
    print(f"{probed} probed, {len(trimmed)} results stored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
