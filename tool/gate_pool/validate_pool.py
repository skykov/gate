#!/usr/bin/env python3
"""Check a published pool tree against the rules the client enforces.

Mirrors ``crates/gate-core/src/vpngate/pool.rs`` and ``mod.rs``: the index
limits and ordering, the node id derivation, the configuration descriptor
hashes and the country summary. Anything this rejects, the client rejects.

    python3 validate_pool.py /tmp/pool-test
"""
import base64
import hashlib
import json
import pathlib
import re
import sys

MAX_INDEX_BYTES = 64 * 1024
MAX_CONFIG_JSON_BYTES = 256 * 1024
MAX_DIRECTORY_BYTES = 16 * 1024 * 1024
MAX_CONFIG_BYTES = 128 * 1024
MAX_SERVERS = 5000
SOURCE = "https://www.vpngate.net/api/iphone/"
STAMP = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$")
HEX64 = re.compile(r"^[0-9a-f]{64}$")
HEX40 = re.compile(r"^[0-9a-f]{40}$")
REASONS = {
    "tcp",
    "udp",
    "non_public_ip",
    "complex_configuration",
    "ambiguous_endpoint",
    "ambiguous_protocol",
}


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def stamp(value) -> int:
    if not isinstance(value, str) or not STAMP.match(value):
        raise SystemExit("bad timestamp %r" % (value,))
    return 0


def valid_hostname(value: str) -> bool:
    if not value or len(value) > 253:
        return False
    for label in value.split("."):
        if not label or len(label) > 63 or label[0] == "-" or label[-1] == "-":
            return False
        if not all(ch.isascii() and (ch.isalnum() or ch in "-_") for ch in label):
            return False
    return True


STAGES = ("connected", "openvpn", "https", "warp", "config", "config_fetch", "resource", "control")


def check_probe(name: str, probe, server) -> list:
    """The rules the client applies before it believes one observation."""
    problems = []
    if not isinstance(probe, dict):
        return ["%s: vpn_probe is not an object" % name]
    status = probe.get("status")
    stage = probe.get("stage")
    if status not in ("verified", "failed", "unknown"):
        problems.append("%s: probe status %r" % (name, status))
    if stage not in STAGES:
        problems.append("%s: probe stage %r" % (name, stage))
    if (stage == "connected") != (status == "verified"):
        problems.append("%s: probe stage and status disagree" % name)
    if probe.get("protocol") != server.get("probe_reason"):
        problems.append("%s: probe protocol %r" % (name, probe.get("protocol")))
    if probe.get("config_sha256") != server.get("openvpn_config_sha256"):
        problems.append("%s: probe describes another configuration" % name)
    if probe.get("probe_source") != "render_warp":
        problems.append("%s: probe source %r" % (name, probe.get("probe_source")))
    stamp(probe.get("checked_at"))
    if probe.get("last_success_at") is not None:
        stamp(probe.get("last_success_at"))
    if status == "verified" and probe.get("last_success_at") is None:
        problems.append("%s: verified without a success time" % name)
    https_ms = probe.get("https_ms")
    if https_ms is not None and (not isinstance(https_ms, int) or not 0 <= https_ms <= 60_000):
        problems.append("%s: probe timing %r" % (name, https_ms))
    return problems


def main() -> int:
    root = pathlib.Path(sys.argv[1])
    problems = []

    index_bytes = (root / "pool/latest.json").read_bytes()
    if len(index_bytes) > MAX_INDEX_BYTES:
        problems.append("latest.json is %d bytes" % len(index_bytes))
    index = json.loads(index_bytes)
    if index.get("kind") != "vpngate-pool" or index.get("schema_version") != 1:
        problems.append("index kind/version")
    if index.get("source_url") != SOURCE:
        problems.append("index source_url")
    if not HEX40.match(index.get("data_commit", "")):
        problems.append("index data_commit")
    if index.get("server_count", 0) > MAX_SERVERS:
        problems.append("index server_count over the cap")
    for key in ("source_fetched_at", "generated_at", "index_generated_at"):
        stamp(index.get(key))

    servers_bytes = (root / "pool/servers.json").read_bytes()
    countries_bytes = (root / "pool/countries.json").read_bytes()
    for path, blob in (("pool/servers.json", servers_bytes), ("pool/countries.json", countries_bytes)):
        described = index.get("files", {}).get(path)
        if not described:
            problems.append("index is missing %s" % path)
            continue
        if described.get("bytes") != len(blob) or described.get("sha256") != digest(blob):
            problems.append("%s does not match its descriptor" % path)
        if not 0 < len(blob) <= MAX_DIRECTORY_BYTES or not HEX64.match(described.get("sha256", "")):
            problems.append("%s descriptor invalid" % path)

    servers_doc = json.loads(servers_bytes)
    for key in ("kind", "schema_version", "source_fetched_at", "server_count"):
        if key not in servers_doc:
            problems.append("servers.json is missing %s" % key)
    if servers_doc.get("kind") != "vpngate-pool" or servers_doc.get("schema_version") != 1:
        problems.append("servers.json kind/version")
    if servers_doc.get("source_fetched_at") != index.get("source_fetched_at"):
        problems.append("servers.json source_fetched_at differs from the index")
    if servers_doc.get("server_count") != index.get("server_count"):
        problems.append("servers.json server_count differs from the index")
    servers = servers_doc.get("servers") or []
    if len(servers) != index.get("server_count"):
        problems.append("servers listed %d, index says %d" % (len(servers), index.get("server_count")))

    seen_ids = set()
    for server in servers:
        name = server.get("hostname", "?")
        address = server.get("ip", "")
        if not valid_hostname(name):
            problems.append("%s: hostname" % name)
        if not HEX64.match(server.get("openvpn_config_sha256", "")):
            problems.append("%s: config sha" % name)
        if not 0 < server.get("openvpn_config_bytes", 0) <= MAX_CONFIG_BYTES:
            problems.append("%s: config bytes" % name)
        if server.get("openvpn_config_base64"):
            problems.append("%s: configuration bytes shipped in servers.json" % name)
        expected = "v1:" + digest(("vpngate-node-v1\0%s\0%s" % (name, address)).encode())
        if server.get("id") != expected:
            problems.append("%s: id does not match hostname+address" % name)
        if server.get("id") in seen_ids:
            problems.append("%s: duplicate id" % name)
        seen_ids.add(server.get("id"))
        stamp(server.get("first_seen_at"))
        stamp(server.get("last_seen_at"))
        config = server.get("config") or {}
        path = config.get("path", "")
        if path != "pool/configs/%s.json" % server.get("openvpn_config_sha256"):
            problems.append("%s: config path" % name)
        if not 0 < config.get("bytes", 0) <= MAX_CONFIG_JSON_BYTES or not HEX64.match(config.get("sha256", "")):
            problems.append("%s: config descriptor" % name)
        targets = server.get("probe_targets") or []
        if len(targets) > 8 or any(t.get("ip") != address or not t.get("port") for t in targets):
            problems.append("%s: probe targets" % name)
        reason = server.get("probe_reason")
        if reason not in REASONS:
            problems.append("%s: probe reason %r" % (name, reason))
        if reason == "tcp" and not targets:
            problems.append("%s: tcp node without a probe target" % name)

        probe = server.get("vpn_probe")
        if probe is not None:
            problems.extend(check_probe(name, probe, server))

        blob_path = root / path
        if not blob_path.is_file():
            problems.append("%s: %s missing" % (name, path))
            continue
        blob = blob_path.read_bytes()
        if len(blob) != config.get("bytes") or digest(blob) != config.get("sha256"):
            problems.append("%s: configuration file does not match its descriptor" % name)
        document = json.loads(blob)
        if document.get("kind") != "vpngate-pool-config" or document.get("schema_version") != 1:
            problems.append("%s: configuration document kind" % name)
        if document.get("openvpn_config_sha256") != server.get("openvpn_config_sha256"):
            problems.append("%s: configuration sha mismatch" % name)
        if document.get("openvpn_config_bytes") != server.get("openvpn_config_bytes"):
            problems.append("%s: configuration size mismatch" % name)
        try:
            content = base64.b64decode(document.get("openvpn_config_base64", ""), validate=True)
        except ValueError:
            problems.append("%s: configuration is not base64" % name)
            continue
        if digest(content) != server.get("openvpn_config_sha256"):
            problems.append("%s: configuration bytes do not hash to their name" % name)
        if len(content) != server.get("openvpn_config_bytes"):
            problems.append("%s: configuration length differs" % name)

    countries_doc = json.loads(countries_bytes)
    if countries_doc.get("kind") != "vpngate-pool" or countries_doc.get("schema_version") != 1:
        problems.append("countries.json kind/version")
    if countries_doc.get("source_fetched_at") != index.get("source_fetched_at"):
        problems.append("countries.json source_fetched_at differs")
    if countries_doc.get("server_count") != index.get("server_count"):
        problems.append("countries.json server_count differs")
    total = sum(country.get("server_count", 0) for country in countries_doc.get("countries") or [])
    if total != index.get("server_count"):
        problems.append("country counts sum to %d, index says %d" % (total, index.get("server_count")))
    for country in countries_doc.get("countries") or []:
        code = country.get("code")
        if code is not None and (len(code) != 2 or not code.isupper() or code in ("XX", "ZZ")):
            problems.append("country code %r" % (code,))
        if not isinstance(country.get("names"), list):
            problems.append("country %r has no name list" % (code,))

    # The client only ever asks for the pinned tree, so the snapshot under
    # data_commit has to carry the same bytes as the live one.
    commit = index.get("data_commit", "")
    snapshot = root / commit
    if not snapshot.is_dir():
        problems.append("snapshot %s is missing" % commit[:12])
    else:
        for name, blob in (("servers.json", servers_bytes), ("countries.json", countries_bytes)):
            pinned = snapshot / "pool" / name
            if not pinned.is_file():
                problems.append("snapshot is missing pool/%s" % name)
            elif pinned.read_bytes() != blob:
                problems.append("snapshot pool/%s differs from the live copy" % name)
        for server in servers:
            name = "%s.json" % server.get("openvpn_config_sha256")
            if not (snapshot / "pool" / "configs" / name).is_file():
                problems.append("snapshot is missing configs/%s" % name)

    if problems:
        print("INVALID: %d problem(s)" % len(problems))
        for problem in problems[:40]:
            print("  -", problem)
        return 1
    print(
        "VALID: %d nodes, %d countries, servers.json %d B, index %d B, commit %s"
        % (
            len(servers),
            len(countries_doc.get("countries") or []),
            len(servers_bytes),
            len(index_bytes),
            index.get("data_commit", "")[:12],
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
