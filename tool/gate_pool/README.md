# The VPN Gate pool we publish

Everything the client reads about VPN Gate is produced here and served from our
own origin (`https://dl.903333.xyz/vpngate/`). Nothing in this directory talks to
anyone else's GitHub account.

```
pool_sync.py --out /srv/gate-dist/vpngate --state /var/lib/gate-pool
```

One run:

1. fetches `https://www.vpngate.net/api/iphone/` (the CSV carries the OpenVPN
   profile in column 15, so the HTML pages are never needed);
2. keeps a `nodes.json` in the state directory, so `first_seen_at` survives and a
   node that disappears from the upstream API is retired after seven days
   instead of flickering;
3. writes `pool/configs/<sha256>.json` per node, `pool/servers.json`,
   `pool/countries.json` and `pool/latest.json`, each replaced atomically;
4. hard-links the whole tree into `<data_commit>/` so the pinned URL a client
   already holds keeps working, then prunes old snapshots down to six;
5. attaches whatever tunnel results `vpn_probe.py` left in
   `vpn-probes.json`, but only when the node id, the configuration digest and the
   transport all still match.

`validate_pool.py <root>` re-checks the published tree against the same rules the
client applies: index size, `kind`, `source_url`, a forty-character
`data_commit`, millisecond timestamps that round-trip, per-file digests, node ids
derived from `vpngate-node-v1\0<host>\0<ip>`, configuration digests recomputed
from the base64 payload, and the snapshot directory matching the live bytes.

## The remote check column is ours

```
vpn_probe.py            # sweeps every listed node, one namespace per worker
```

For each node it starts OpenVPN inside one of the `gateprobe*` network
namespaces (`setup_probe_ns.sh gateprobe`, `gateprobe1`, …, one subnet and veth
pair per namespace), waits for the tunnel, then requests `https://1.1.1.1/`
through it. Only a tunnel plus a certificate-validated HTTPS response counts as
`verified`; failures record the stage (`openvpn` or `https`) and are retried once
before being published, because a busy node is not a broken node. Results land
in `/var/lib/gate-pool/vpn-probes.json` and reach the pool on the next
`pool_sync.py` run.

The probe service creates all four namespaces in `ExecStartPre` before every
run. `ip netns` and the veth pairs are not persistent across a host reboot, so
the unit must stay responsible for rebuilding them; running
`setup_probe_ns.sh` by hand is only a one-off repair.

A pass covers up to `MAX_SWEEP` (200) listed nodes, least recently probed first,
split round-robin across the namespaces that exist (up to four). The client
shows a remote check as fresh for fifteen minutes, so the pass is sized to finish
inside the ten-minute timer slot; every probe result is persisted as it lands, so
a node stuck until the unit timeout costs only itself. The namespace is not
decoration: an unnamespaced `openvpn` would take over the host's default route
and cut the machine off. Forwarding has to be inserted at the top of the
`FORWARD` chain (`iptables -I FORWARD 1 ...`) because the Oracle image ships a
trailing `REJECT` that a plain append would sit behind.

## The jsDelivr mirror

GitHub's scheduled workflows do not fire in `skykov/gate-pool`, so the mirror
(`https://cdn.jsdelivr.net/gh/skykov/gate-pool@pool-<data_commit>/pool/...`, the
fallback the client races when the origin is slow) goes stale on its own. The
origin host therefore dispatches that repository's `sync.yml` itself:

```
mirror_dispatch.py     # reads /srv/gate-dist/vpngate/pool/latest.json
```

It looks up the tag `pool-<data_commit>` on the mirror. Tag present → nothing to
do. Tag missing (404) → `POST .../actions/workflows/sync.yml/dispatches`. The
token lives in `/etc/gate-pool-mirror.token` (root, 0600). Until the workflow
finishes, the client's pinned jsDelivr read is a 404 and it falls back to the
origin — the branch URL is never trusted on its own because its bytes must
still match the digest `latest.json` names.

## Units

| file | runs as | schedule |
| --- | --- | --- |
| `gate-pool.service` + `.timer` | `www-data` | every ten minutes (`*:0/10`) |
| `gate-pool-probe.service` + `.timer` | `root` | the whole pool every ten minutes (`*:5/10`) |
| `gate-pool-mirror.service` + `.timer` | `root` | ten minutes at `*:2/10`, one minute after the pool sync |

`serve.py` is the static host in front of the tree. It marks `/files/` and
`/vpngate/pool/configs/` immutable and everything else `no-store`, so a client
can cache a profile forever but always re-reads the index.

`check_probes.py` prints what the published tree currently claims about the nodes
it has probed — the quickest way to see whether the probe is keeping up.
