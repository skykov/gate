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
vpn_probe.py            # no --limit: the batch grows while the pool is uncoloured
```

For each node it starts OpenVPN inside the `gateprobe` network namespace
(`setup_probe_ns.sh` builds it), waits for the tunnel, then requests
`https://1.1.1.1/` through it. Only a tunnel plus a certificate-validated HTTPS
response counts as `verified`; failures record the stage (`openvpn` or `https`)
and are retried once before being published, because a busy node is not a broken
node. Results land in `/var/lib/gate-pool/vpn-probes.json` and reach the pool on
the next `pool_sync.py` run.

The namespace is not decoration: an unnamespaced `openvpn` would take over the
host's default route and cut the machine off. Forwarding has to be inserted at
the top of the `FORWARD` chain (`iptables -I FORWARD 1 ...`) because the Oracle
image ships a trailing `REJECT` that a plain append would sit behind.

## Units

| file | runs as | schedule |
| --- | --- | --- |
| `gate-pool.service` + `.timer` | `www-data` | every ten minutes (`*:0/10`) |
| `gate-pool-probe.service` + `.timer` | `root` | four nodes every ten minutes (`*:5/10`) |

`serve.py` is the static host in front of the tree. It marks `/files/` and
`/vpngate/pool/configs/` immutable and everything else `no-store`, so a client
can cache a profile forever but always re-reads the index.

`check_probes.py` prints what the published tree currently claims about the nodes
it has probed — the quickest way to see whether the probe is keeping up.
