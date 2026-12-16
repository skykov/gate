#!/usr/bin/env python3
"""OpenVPN tunnel observations for the Gate pool.

Runs as root because `ip netns` needs CAP_NET_ADMIN. Each namespace has its own
veth and NAT, so a node's tunnel and its routes never touch the host.

Each pass sweeps the whole listed set, least-recently-probed nodes first,
spreading the sweep across one namespace per worker (gateprobe, gateprobe1..3;
created by setup_probe_ns.sh), one result per node id:

    { "<node id>": { "status", "stage", "protocol", "config_sha256",
                     "probe_source", "checked_at", "last_success_at",
                     "https_ms" } }

`pool_sync.py` attaches a record to a node only when the node id and the
configuration digest still match, so a result can never outlive its config.
"""
import argparse
import base64
import concurrent.futures
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

SOURCE = "render_warp"
NAMESPACE = "gateprobe"
EXTRA_NAMESPACES = ("gateprobe1", "gateprobe2", "gateprobe3")
# The whole listed set is swept each run; four namespaces keep that inside one
# ten-minute slot.
MAX_SWEEP = 200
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
    """Cover the whole listed set each run; parallel namespaces keep it short."""
    del covered
    return min(total, MAX_SWEEP)


def namespace(target: str, *command: str, timeout: float = 30.0):
    return subprocess.run(
        ["ip", "netns", "exec", target, *command],
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def namespace_ready(target: str) -> bool:
    try:
        probe = namespace(target, "true", timeout=10)
    except (OSError, subprocess.SubprocessError):
        return False
    return probe.returncode == 0


def probe_namespaces() -> list:
    """Worker namespaces in order; a missing extra namespace falls back to fewer."""
    return [name for name in (NAMESPACE, *EXTRA_NAMESPACES) if namespace_ready(name)]


def tunnel_result(target: str, config: bytes) -> dict:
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
                "ip", "netns", "exec", target, "openvpn",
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
            target,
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
        # Do not pkill openvpn: the workers share one PID namespace, so a broad
        # kill takes down every other worker's tunnel mid-handshake.
        if process is not None and process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)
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

    targets = probe_namespaces()
    if not targets:
        print(f"no probe namespace is available (need {NAMESPACE})", file=sys.stderr)
        return 1

    eligible = [
        server for server in servers
        if server.get("present_in_latest_source") and server.get("probe_reason") in ("tcp", "udp")
    ]
    measured = sum(
        1 for server in eligible
        if results.get(server["id"], {}).get("config_sha256") == server.get("openvpn_config_sha256")
    )
    limit = args.limit or batch_size(len(eligible), measured)
    selected = candidates(servers, results, limit)
    print(
        f"probing {len(selected)} of {len(eligible)} nodes ({measured} measured for their current"
        f" config) across {len(targets)} namespace(s): {', '.join(targets)}",
        flush=True,
    )

    lock = threading.Lock()
    probed = 0
    stored = 0

    def save() -> int:
        nonlocal stored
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
        stored = len(trimmed)
        return stored

    def probe(target: str, server: dict) -> None:
        nonlocal probed
        digest = server["openvpn_config_sha256"]
        document = root / index["data_commit"] / server["config"]["path"]
        try:
            payload = json.loads(document.read_text(encoding="utf-8"))
            config = base64.b64decode(payload["openvpn_config_base64"])
        except Exception as error:
            print(f"{server['hostname']}: config unreadable ({error})", file=sys.stderr)
            return
        outcome = tunnel_result(target, config)
        if outcome["status"] != "verified":
            # VPN Gate nodes come and go; one lost handshake is not a verdict.
            # A second attempt keeps a busy node from being published as failed.
            retry = tunnel_result(target, config)
            if retry["status"] == "verified" or retry["stage"] != outcome["stage"]:
                outcome = retry
        with lock:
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
                f" https_ms={record['https_ms']} [{target}]",
                flush=True,
            )
            # Persist as we go: a timeout kill then loses only the node in flight.
            save()

    def run_worker(target: str, batch) -> None:
        for server in batch:
            probe(target, server)

    workers = len(targets)
    slices = [selected[i::workers] for i in range(workers)]
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [
            pool.submit(run_worker, target, batch)
            for target, batch in zip(targets, slices)
        ]
        for future in futures:
            future.result()
    save()
    print(f"{probed} probed, {stored} results stored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
