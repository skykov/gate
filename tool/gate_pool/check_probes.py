import json
import pathlib

root = pathlib.Path("/srv/gate-dist/vpngate")
index = json.loads((root / "pool" / "latest.json").read_text())
document = json.loads((root / index["data_commit"] / "pool" / "servers.json").read_text())
servers = document["servers"]
probed = [s for s in servers if s.get("vpn_probe")]
print("commit", index["data_commit"][:12], "nodes", len(servers), "with vpn_probe", len(probed))
for server in probed[:6]:
    probe = server["vpn_probe"]
    print(" ", server["hostname"], server["ip"], probe["status"], probe["stage"],
          "https_ms=", probe["https_ms"], probe["checked_at"])
