#!/usr/bin/env bash
# Check what the public origin actually serves for one version.
#   bash verify_release.sh 1.0.29
# Runs on the origin host, so it measures the same bytes Cloudflare hands out
# rather than what a developer machine happens to cache.
set -euo pipefail
BASE="https://dl.903333.xyz"
VER="${1:?version}"
TMP="$(mktemp -d)"
cd "$TMP"

echo "== latest.json"
curl -fsSL -o latest.json "$BASE/latest.json"
python3 - <<'PY'
import json
d = json.load(open('latest.json', encoding='utf-8'))
print('version', d['version'], 'artifacts', len(d['artifacts']))
for a in d['artifacts']:
    print(' ', a['name'], a['size'], a['url'])
PY

echo "== files"
python3 - <<'PY' > names.txt
import json
d = json.load(open('latest.json', encoding='utf-8'))
for a in d['artifacts']:
    print(a['name'], a['size'], a['sha256'])
PY
while read -r name size digest; do
  code=$(curl -sS -o "$name" -w '%{http_code}' "$BASE/files/$name")
  actual=$(stat -c%s "$name")
  sha=$(sha256sum "$name" | cut -d' ' -f1)
  echo "$name http=$code size=$actual declared=$size sha_match=$([ "$sha" = "$digest" ] && echo yes || echo NO)"
done < names.txt

echo "== notes"
curl -sS -o /dev/null -w 'notes-bare %{http_code} -> %{redirect_url}\n' "$BASE/notes/$VER"
curl -sS -o notes.html -w 'notes-dir %{http_code} size=%{size_download}\n' "$BASE/notes/$VER/"

echo "== headers"
curl -sSI "$BASE/latest.json" | grep -Ei '^(HTTP|cache-control|cf-cache-status|content-length)'
curl -sSI "$BASE/files/Gate-$VER-windows-x64.zip" | grep -Ei '^(HTTP|cache-control|cf-cache-status|content-length)'

echo "== pool"
curl -sS -o pool.json -w 'pool http=%{http_code} size=%{size_download}\n' "$BASE/vpngate/pool/latest.json"
python3 - <<'PY'
import json
d = json.load(open('pool.json', encoding='utf-8'))
print('pool servers', d['server_count'], 'commit', d['data_commit'], 'generated', d['generated_at'])
PY

echo "== services"
for unit in gate-dist.service gate-pool.timer gate-pool-probe.timer; do
  printf '%s %s\n' "$unit" "$(systemctl is-active "$unit")"
done

echo "== hashes on host"
ls -l /srv/gate-dist/files/ | tail -6
