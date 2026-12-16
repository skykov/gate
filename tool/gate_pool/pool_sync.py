#!/usr/bin/env python3
"""Build the Gate VPN Gate pool from the public API.

Runs on the distribution host. Reads ``https://www.vpngate.net/api/iphone/``,
writes the versioned envelope the client expects (``pool/latest.json`` plus the
``pool/servers.json``, ``pool/countries.json`` and ``pool/configs/<sha>.json``
files it describes), then swaps the live tree in one rename per file.

The client validates every field strictly: the node id is derived from the
hostname and address, the configuration descriptor must hash the configuration
bytes exactly, and every timestamp is RFC 3339 with millisecond precision.

Nodes accumulate: a node that disappeared from the source keeps its first-seen
time and stays listed with ``present_in_latest_source: false`` until it has been
gone for ``RETENTION_DAYS``.

Probing sends the OpenVPN control-channel reset a client would send and keeps
the server's answer as ``vpn_probe``: an answer means the node is up and
speaking OpenVPN from here, silence is recorded as a failure. The observation
is refreshed when it is older than ``PROBE_MAX_AGE`` or the configuration
changed; a node nobody has probed yet keeps ``vpn_probe: null``.
"""
import argparse
import base64
import binascii
import concurrent.futures
import hashlib
import json
import os
import pathlib
import shutil
import socket
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

SOURCE = "https://www.vpngate.net/api/iphone/"
USER_AGENT = "Gate-pool-sync/1 (+https://dl.903333.xyz)"
MAX_SERVERS = 5000
MAX_CONFIG_BYTES = 128 * 1024
MAX_DIRECTORY_BYTES = 16 * 1024 * 1024
MAX_SAFE_INTEGER = 9_007_199_254_740_991
RETENTION_DAYS = 2
UNPROVEN_RETENTION_HOURS = 6
KEEP_UNREFERENCED_CONFIGS = 200
# Probing. A node answers an OpenVPN control-channel handshake only when the
# server really is up and reachable from here; silence is not proof of death,
# so the label a silent node gets is "failed", never "removed".
SCHEDULED_SOURCE = "render_warp"
PROBE_WORKERS = 96
PROBE_TIMEOUT = 2.0
PROBE_TRIES = 3
PROBE_LIMIT = 6000
PROBE_MAX_AGE = 8 * 60
# Snapshots stay reachable under their own commit; a handful of generations is
# enough for a client that started a download just before the next refresh.
MAX_SNAPSHOTS = 6


def stamp(moment: float = None) -> str:
    """RFC 3339 with exactly three fractional digits, as the client parses it."""
    stamp_time = datetime.fromtimestamp(moment, timezone.utc) if moment is not None else datetime.now(timezone.utc)
    return stamp_time.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (stamp_time.microsecond // 1000)


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def node_id(hostname: str, ip: str) -> str:
    seed = "vpngate-node-v1\0%s\0%s" % (hostname, ip)
    return "v1:" + sha256_hex(seed.encode())


def epoch_of(value) -> float:
    if not value or len(value) != 24:
        return 0.0
    try:
        return float(
            time.mktime(time.strptime(value[:19], "%Y-%m-%dT%H:%M:%S"))
            - time.timezone
        )
    except ValueError:
        return 0.0


def valid_hostname(value: str) -> bool:
    if not value or len(value) > 253:
        return False
    for label in value.split("."):
        if not label or len(label) > 63:
            return False
        if label.startswith("-") or label.endswith("-"):
            return False
        if not all(ch.isascii() and (ch.isalnum() or ch in "-_") for ch in label):
            return False
    return True


def valid_public_ip(value: str) -> bool:
    parts = value.split(".")
    if len(parts) != 4:
        return False
    try:
        octets = [int(part) for part in parts]
    except ValueError:
        return False
    if any(octet < 0 or octet > 255 for octet in octets):
        return False
    if any(str(octet) != part for octet, part in zip(octets, parts)):
        return False
    first = octets[0]
    if first in (0, 10, 127) or first >= 224:
        return False
    if first == 172 and 16 <= octets[1] <= 31:
        return False
    if first == 192 and octets[1] in (0, 168):
        return False
    if first == 169 and octets[1] == 254:
        return False
    return True


def parse_endpoint(content: bytes):
    """Read the transport and port an OpenVPN profile dials."""
    port = None
    protocol = "udp"
    for raw in content.decode("utf-8", "replace").splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";")):
            continue
        fields = line.split()
        directive = fields[0].lower()
        if directive == "proto" and len(fields) > 1:
            protocol = fields[1].lower()
        elif directive == "port" and len(fields) > 1:
            port = fields[1]
        elif directive == "remote" and len(fields) > 2:
            # `remote <host> <port>` carries the port the profile dials; the
            # standalone `port` directive is the rarer spelling.
            if port is None:
                port = fields[2]
    if protocol.startswith("tcp"):
        protocol = "tcp"
    try:
        number = int(port)
    except (TypeError, ValueError):
        return None
    if not 0 < number < 65536:
        return None
    return (protocol, number)


def reset_packet() -> bytes:
    return b"\x38" + os.urandom(8) + b"\x00" + b"\x00\x00\x00\x00"


def probe_endpoint(ip: str, port: int, protocol: str) -> tuple:
    """Send P_CONTROL_HARD_RESET_CLIENT_V2 and look for the server's V2 reset.

    Opcode 7 with key id 0 (0x38) plus a random session id is what an OpenVPN
    client sends first; SoftEther on VPN Gate answers 0x40. Any answer from the
    same address proves something is listening and speaking OpenVPN.

    Over TCP the packet carries a two-byte length prefix, exactly as
    ``proto tcp`` clients send it; without the prefix the server closes.
    """
    seen = "timeout"
    for _ in range(PROBE_TRIES):
        packet = reset_packet()
        kind = socket.SOCK_STREAM if protocol == "tcp" else socket.SOCK_DGRAM
        sock = socket.socket(socket.AF_INET, kind)
        sock.settimeout(PROBE_TIMEOUT)
        started = time.time()
        try:
            if protocol == "tcp":
                sock.connect((ip, port))
                sock.sendall(len(packet).to_bytes(2, "big") + packet)
                data = sock.recv(2048)
                # A length-prefixed reply: two bytes of length, then the opcode.
                answer = data[2:3]
            else:
                sock.sendto(packet, (ip, port))
                data, address = sock.recvfrom(2048)
                if address[0] != ip:
                    seen = "reply from %s" % address[0]
                    continue
                answer = data[:1]
            elapsed = int((time.time() - started) * 1000)
            return (answer == b"\x40", elapsed, "op=0x%02x" % (answer[0] if answer else 0))
        except socket.timeout:
            seen = "timeout"
        except OSError as error:
            seen = type(error).__name__
        finally:
            sock.close()
    return (False, None, seen)


def probe_documents(nodes) -> int:
    """Refresh the scheduled observation for the nodes that need one."""
    now = time.time()
    pending = []
    for key, entry in nodes.items():
        if (
            not entry.get("present_in_latest_source")
            or not entry.get("probe_port")
            or not entry.get("probe_protocol")
        ):
            continue
        previous = entry.get("vpn_probe") or {}
        checked = epoch_of(previous.get("checked_at"))
        # Stagger the refresh: a pool probed in one sweep would otherwise go
        # stale in one sweep too, and every cycle would rewrite servers.json.
        jitter = 0.75 + (int(hashlib.sha1(key.encode()).hexdigest()[:4], 16) % 50) / 100
        if previous.get("config_sha256") == entry["openvpn_config_sha256"] and (
            now - checked < PROBE_MAX_AGE * jitter
        ):
            continue
        pending.append((key, entry))
    pending.sort(key=lambda item: -(item[1].get("score") or 0))
    pending = pending[:PROBE_LIMIT]
    if not pending:
        return 0

    def work(item):
        key, entry = item
        alive, elapsed, detail = probe_endpoint(
            entry["ip"], entry["probe_port"], entry["probe_protocol"]
        )
        return key, alive, elapsed, detail

    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=PROBE_WORKERS) as pool:
        for key, alive, elapsed, detail in pool.map(work, pending):
            entry = nodes[key]
            entry["vpn_probe"] = {
                "status": "verified" if alive else "failed",
                "stage": "connected" if alive else "control",
                "protocol": entry["probe_protocol"],
                "config_sha256": entry["openvpn_config_sha256"],
                "probe_source": SCHEDULED_SOURCE,
                "checked_at": stamp(),
                "last_success_at": stamp() if alive else None,
                "https_ms": elapsed if alive else None,
            }
            done += 1
    return done


def fetch_source() -> bytes:
    request = urllib.request.Request(SOURCE, headers={"User-Agent": USER_AGENT})
    failure = "unknown"
    for attempt in range(3):
        try:
            with urllib.request.urlopen(request, timeout=90) as response:
                body = response.read()
            if body:
                return body
            failure = "empty response"
        except (urllib.error.URLError, OSError) as error:
            failure = str(error)
        time.sleep(5 * (attempt + 1))
    raise SystemExit("could not read %s: %s" % (SOURCE, failure))


def parse_source(text: str) -> list:
    rows = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line[0] in "*#":
            continue
        fields = line.split(",")
        if len(fields) < 15:
            continue
        rows.append(
            {
                "hostname": fields[0].strip(),
                "ip": fields[1].strip(),
                "score": fields[2].strip(),
                "ping": fields[3].strip(),
                "speed": fields[4].strip(),
                "country_name": fields[5].strip(),
                "country_code": fields[6].strip(),
                "sessions": fields[7].strip(),
                "config": fields[14].strip(),
            }
        )
    return rows


def as_int(value: str):
    try:
        number = int(value)
    except (TypeError, ValueError):
        return None
    if number < 0 or number > MAX_SAFE_INTEGER:
        return None
    return number


def load_state(path: pathlib.Path) -> dict:
    if not path.is_file():
        return {"nodes": {}}
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {"nodes": {}}
    if not isinstance(state.get("nodes"), dict):
        state["nodes"] = {}
    return state


def merge(rows, nodes, fetched_at: str):
    """Fold this run's rows into the accumulated nodes; return the payloads."""
    configs = {}
    present = set()
    for row in rows:
        hostname = row["hostname"].strip().rstrip(".").lower()
        ip = row["ip"]
        if not valid_public_ip(ip) or not valid_hostname(hostname):
            continue
        encoded = row["config"]
        if not encoded:
            continue
        try:
            content = base64.b64decode(encoded, validate=True)
        except (binascii.Error, ValueError):
            continue
        if not content or len(content) > MAX_CONFIG_BYTES:
            continue
        digest = sha256_hex(content)
        code = row["country_code"].upper()
        if len(code) != 2 or not code.isalpha() or code in ("XX", "ZZ"):
            code = None
        key = node_id(hostname, ip)
        previous = nodes.get(key) or {}
        nodes[key] = {
            "hostname": hostname,
            "ip": ip,
            "country_code": code,
            "country_name": row["country_name"][:256] or None,
            "score": as_int(row["score"]),
            "ping_ms": as_int(row["ping"]),
            "speed_bps": as_int(row["speed"]),
            "num_vpn_sessions": as_int(row["sessions"]),
            "openvpn_config_sha256": digest,
            "openvpn_config_bytes": len(content),
            "probe_protocol": (parse_endpoint(content) or (None, None))[0],
            "probe_port": (parse_endpoint(content) or (None, None))[1],
            "vpn_probe": previous.get("vpn_probe"),
            "first_seen_at": previous.get("first_seen_at", fetched_at),
            "last_seen_at": fetched_at,
            "present_in_latest_source": True,
        }
        present.add(key)
        configs[digest] = encoded

    horizon = time.time() - RETENTION_DAYS * 86400
    unproven = time.time() - UNPROVEN_RETENTION_HOURS * 3600
    for key, entry in list(nodes.items()):
        if key in present:
            continue
        entry["present_in_latest_source"] = False
        gone_since = epoch_of(entry.get("last_seen_at"))
        if gone_since < horizon:
            del nodes[key]
            continue
        # A node that vanished and never passed a tunnel test is dead weight:
        # it only fills the list with entries the client shows as unknown.
        probe = entry.get("vpn_probe") or {}
        if probe.get("status") != "verified" and gone_since < unproven:
            del nodes[key]
    return configs


def prune(nodes) -> list:
    ordered = sorted(
        nodes.items(),
        key=lambda item: (
            0 if item[1]["present_in_latest_source"] else 1,
            -(item[1].get("score") or 0),
            item[1]["last_seen_at"],
        ),
    )[:MAX_SERVERS]
    nodes.clear()
    nodes.update(dict(ordered))
    return ordered


def config_payload(digest: str, encoded: str, size: int) -> bytes:
    return json.dumps(
        {
            "kind": "vpngate-pool-config",
            "schema_version": 1,
            "openvpn_config_base64": encoded,
            "openvpn_config_sha256": digest,
            "openvpn_config_bytes": size,
        },
        separators=(",", ":"),
    ).encode()


PROBE_FIELDS = (
    "status", "stage", "protocol", "config_sha256", "probe_source",
    "checked_at", "last_success_at", "https_ms",
)


def attach_vpn_probes(nodes, store: pathlib.Path) -> int:
    """Copy stored tunnel observations onto the nodes they still describe.

    The probe service runs as root in its own namespace; this process only reads
    the file it leaves behind. A record is attached when the node id and the
    configuration digest match, so a result can never outlive its configuration,
    and the transport has to agree with what this run decided to probe.
    """
    if not store.is_file():
        return 0
    try:
        results = json.loads(store.read_text(encoding="utf-8"))
    except Exception as error:
        print("ignoring unreadable probe store: %s" % error, file=sys.stderr)
        return 0
    attached = 0
    for key, entry in nodes.items():
        record = results.get(key)
        if (
            not isinstance(record, dict)
            or record.get("config_sha256") != entry.get("openvpn_config_sha256")
            or record.get("protocol") != (entry.get("probe_protocol") or "udp")
        ):
            entry.pop("vpn_probe", None)
            continue
        entry["vpn_probe"] = {field: record[field] for field in PROBE_FIELDS if field in record}
        attached += 1
    return attached


def servers_document(ordered, payloads, out: pathlib.Path, fetched_at: str) -> list:
    servers = []
    for key, entry in ordered:
        digest = entry["openvpn_config_sha256"]
        path = "pool/configs/%s.json" % digest
        blob = payloads.get(path)
        if blob is None:
            cached = out / path
            if not cached.is_file():
                print("dropping %s: its configuration is not on disk" % key, file=sys.stderr)
                continue
            blob = cached.read_bytes()
            payloads[path] = blob
        servers.append(
            {
                "id": key,
                "hostname": entry["hostname"],
                "ip": entry["ip"],
                "country_code": entry["country_code"],
                "country_name": entry["country_name"],
                "score": entry.get("score"),
                "ping_ms": entry.get("ping_ms"),
                "speed_bps": entry.get("speed_bps"),
                "num_vpn_sessions": entry.get("num_vpn_sessions"),
                "openvpn_config_base64": "",
                "openvpn_config_sha256": digest,
                "openvpn_config_bytes": entry["openvpn_config_bytes"],
                "config": {
                    "path": path,
                    "bytes": len(blob),
                    "sha256": sha256_hex(blob),
                },
                "first_seen_at": entry["first_seen_at"],
                "last_seen_at": entry["last_seen_at"],
                "present_in_latest_source": entry["present_in_latest_source"],
                "probe_reason": entry.get("probe_protocol") or "udp",
                "probe_targets": (
                    [{"ip": entry["ip"], "port": entry["probe_port"]}]
                    if entry.get("probe_protocol") == "tcp" and entry.get("probe_port")
                    else []
                ),
                "vpn_probe": entry.get("vpn_probe"),
                "local_vpn_probe": None,
            }
        )
    return servers


def countries_document(servers, fetched_at: str) -> dict:
    names, counts = {}, {}
    for server in servers:
        code = server["country_code"]
        counts[code] = counts.get(code, 0) + 1
        if code and server["country_name"]:
            names.setdefault(code, set()).add(server["country_name"])
    return {
        "kind": "vpngate-pool",
        "schema_version": 1,
        "source_fetched_at": fetched_at,
        "server_count": len(servers),
        "countries": [
            {
                "code": code,
                "names": sorted(names.get(code, ())),
                "server_count": count,
            }
            for code, count in sorted(
                counts.items(), key=lambda item: (item[0] is None, item[0] or "")
            )
        ],
    }


def publish(out: pathlib.Path, payloads) -> None:
    for path, blob in payloads.items():
        target = out / path
        target.parent.mkdir(parents=True, exist_ok=True)
        temporary = target.with_suffix(target.suffix + ".new-%d" % os.getpid())
        temporary.write_bytes(blob)
        os.replace(temporary, target)
    for name in out.glob("pool/*.new-*"):
        name.unlink(missing_ok=True)


def prune_configs(out: pathlib.Path, keep, dropped) -> int:
    directory = out / "pool" / "configs"
    if not directory.is_dir():
        return 0
    entries = sorted(
        directory.glob("*.json"), key=lambda path: path.stat().st_mtime, reverse=True
    )
    stale = [
        path
        for path in entries[KEEP_UNREFERENCED_CONFIGS:]
        if path.stem not in keep
    ]
    stale.extend(directory / ("%s.json" % digest) for digest in dropped)
    removed = 0
    for path in stale:
        if path.is_file() and path.stem not in keep:
            path.unlink()
            removed += 1
    return removed


def publish_snapshot(out: pathlib.Path, commit: str, servers) -> bool:
    """Publish the tree under its ``data_commit`` so every asset URL is pinned.

    The client asks for ``<commit>/pool/<name>`` and refuses anything that is
    not content addressed, so a stable name is not enough: each generation has
    to stay reachable under its own hash. Files are hard linked, which is why a
    snapshot survives the pruning of ``pool/configs``.
    """
    target = out / commit
    if target.is_dir():
        return False
    staging = out / (".snapshot-%d" % os.getpid())
    if staging.exists():
        shutil.rmtree(staging)
    (staging / "pool" / "configs").mkdir(parents=True)
    for name in ("servers.json", "countries.json"):
        os.link(out / "pool" / name, staging / "pool" / name)
    for server in servers:
        name = "%s.json" % server["openvpn_config_sha256"]
        source = out / "pool" / "configs" / name
        if source.is_file():
            os.link(source, staging / "pool" / "configs" / name)
    staging.rename(target)
    return True


def prune_snapshots(out: pathlib.Path) -> int:
    snapshots = sorted(
        (entry for entry in out.iterdir() if entry.is_dir() and entry.name != "pool"),
        key=lambda entry: entry.stat().st_mtime,
        reverse=True,
    )
    removed = 0
    for entry in snapshots[MAX_SNAPSHOTS:]:
        shutil.rmtree(entry, ignore_errors=True)
        removed += 1
    for leftover in out.glob(".snapshot-*"):
        shutil.rmtree(leftover, ignore_errors=True)
    return removed


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True, help="served pool root, e.g. /srv/gate-dist/vpngate")
    parser.add_argument("--state", required=True, help="accumulated node state directory")
    args = parser.parse_args()

    out = pathlib.Path(args.out)
    state_dir = pathlib.Path(args.state)
    state_dir.mkdir(parents=True, exist_ok=True)
    state_path = state_dir / "nodes.json"

    rows = parse_source(fetch_source().decode("utf-8", "replace"))
    if not rows:
        print("the source returned no rows; keeping the published pool", file=sys.stderr)
        return 1

    fetched_at = stamp(time.time())
    state = load_state(state_path)
    nodes = state["nodes"]
    before = set(nodes)
    configs = merge(rows, nodes, fetched_at)
    ordered = prune(nodes)
    dropped = before - set(nodes)
    probed = probe_documents(nodes)
    tunnels = attach_vpn_probes(nodes, state_dir / "vpn-probes.json")

    payloads = {
        "pool/configs/%s.json" % digest: config_payload(digest, encoded, len(base64.b64decode(encoded)))
        for digest, encoded in configs.items()
    }
    servers = servers_document(ordered, payloads, out, fetched_at)
    servers_bytes = json.dumps(
        {
            "kind": "vpngate-pool",
            "schema_version": 1,
            "source_fetched_at": fetched_at,
            "server_count": len(servers),
            "servers": servers,
        },
        separators=(",", ":"),
    ).encode()
    if len(servers_bytes) > MAX_DIRECTORY_BYTES:
        print(
            "servers.json would be %d bytes, over the %d limit"
            % (len(servers_bytes), MAX_DIRECTORY_BYTES),
            file=sys.stderr,
        )
        return 1
    countries_bytes = json.dumps(
        countries_document(servers, fetched_at), separators=(",", ":")
    ).encode()
    payloads["pool/servers.json"] = servers_bytes
    payloads["pool/countries.json"] = countries_bytes

    # Only the two documents the client reads up front belong in the index.
    # Configurations are content addressed and described per node, so listing
    # them here would blow the 64 KiB index limit at a tenth of the pool size.
    payloads["pool/latest.json"] = json.dumps(
        {
            "kind": "vpngate-pool",
            "schema_version": 1,
            "source_url": SOURCE,
            "source_fetched_at": fetched_at,
            "generated_at": stamp(time.time()),
            "index_generated_at": stamp(time.time()),
            "data_commit": hashlib.sha1(servers_bytes).hexdigest(),
            "server_count": len(servers),
            "files": {
                path: {"bytes": len(payloads[path]), "sha256": sha256_hex(payloads[path])}
                for path in ("pool/servers.json", "pool/countries.json")
            },
        },
        separators=(",", ":"),
    ).encode()

    commit = hashlib.sha1(servers_bytes).hexdigest()
    publish(out, payloads)
    published = publish_snapshot(out, commit, servers)
    pruned_snapshots = prune_snapshots(out)
    state_path.write_text(json.dumps(state, separators=(",", ":")), encoding="utf-8")
    removed = prune_configs(
        out, {server["openvpn_config_sha256"] for server in servers}, dropped
    )
    print(
        "%d nodes (%d in the latest source), %d configurations published, %d pruned, "
        "servers.json %d bytes, commit %s, snapshot %s, %d old snapshot(s) pruned, "
        "%d probed, %d tunnel results attached"
        % (
            len(servers),
            sum(1 for server in servers if server["present_in_latest_source"]),
            len(configs),
            removed,
            len(servers_bytes),
            commit[:12],
            "written" if published else "unchanged",
            pruned_snapshots,
            probed,
            tunnels,
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
