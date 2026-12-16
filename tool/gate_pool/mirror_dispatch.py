#!/usr/bin/env python3
"""Dispatch the gate-pool mirror sync when the published commit has no tag yet.

The origin publishes a new pool commit every ten minutes on the distribution
host. GitHub's scheduled workflows do not fire in these repositories, so the
mirror (skykov/gate-pool) only moves when someone asks it to. This script is the
ask: it reads the origin's current data_commit, checks whether the mirror
already tags that commit as ``pool-<commit>``, and dispatches the sync workflow
when it does not.
"""
import json
import pathlib
import sys
import urllib.error
import urllib.request

LATEST = pathlib.Path("/srv/gate-dist/vpngate/pool/latest.json")
TOKEN_FILE = pathlib.Path("/etc/gate-pool-mirror.token")
REPO = "skykov/gate-pool"
WORKFLOW = "sync.yml"
API = "https://api.github.com"
TIMEOUT = 30


def token() -> str:
    for line in TOKEN_FILE.read_text(encoding="utf-8").splitlines():
        value = line.strip()
        if value:
            return value
    raise SystemExit("token file is empty")


def call(url, method, bearer, payload=None):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    request = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": "Bearer " + bearer,
            "User-Agent": "Gate-pool-mirror-dispatch/1",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as error:
        return error.code, error.read()


def main() -> int:
    commit = json.loads(LATEST.read_text(encoding="utf-8"))["data_commit"]
    bearer = token()
    status, _ = call(f"{API}/repos/{REPO}/git/ref/tags/pool-{commit}", "GET", bearer)
    if status == 200:
        print(f"mirror already tags pool-{commit}")
        return 0
    if status != 404:
        print(f"tag lookup returned {status}")
        return 1
    status, body = call(
        f"{API}/repos/{REPO}/actions/workflows/{WORKFLOW}/dispatches",
        "POST",
        bearer,
        {"ref": "main"},
    )
    if status not in (200, 204):
        print(f"dispatch returned {status}: {body[:200]!r}")
        return 1
    print(f"dispatched {WORKFLOW} for pool-{commit}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
