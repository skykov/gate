#!/usr/bin/env python3
"""Emit the bash script that publishes a release to the distribution host.

The script is generated from the local release directory, so the sizes, digests
and manifest it asserts are exactly the ones that were verified locally. Run it
on the host after the files are copied there:

    python tool/gate_deploy_stage.py --release ../_release/gate-1.0.4 \
        --stage /tmp/gate-final-<run> --run <run> --out deploy-1.0.4.sh

The emitted script copies every artefact through a temporary name, keeps a
backup of the previous tree, and rolls back if a copy fails. It is idempotent:
a retry reuses the existing backup instead of overwriting the only good copy.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import stat

TEMPLATE = """#!/usr/bin/env bash
set -euo pipefail
ROOT={root}
STAGE={stage}
BACKUP={backup}

test "$(readlink -f "$ROOT")" = {root}
test "$(readlink -f "$ROOT/files")" = {root}/files
test "$(readlink -f "$STAGE")" = {stage}
sudo mkdir -p {backup_parent}
# A first attempt may stop before latest.json is replaced; its backup is still
# the pre-release tree, so a retry reuses it instead of overwriting that copy.
if [ -e "$BACKUP" ]; then
  test -d "$BACKUP/files"
  echo "reusing backup $BACKUP"
else
  sudo cp -a -- "$ROOT" "$BACKUP"
fi

sudo python3 - "$STAGE" "$ROOT" "$BACKUP" <<'PY'
import hashlib
import json
import os
import pathlib
import pwd
import grp
import shutil
import sys

stage, root, backup = map(pathlib.Path, sys.argv[1:])
manifest = json.loads((stage / 'latest.json').read_text(encoding='utf-8'))
assert manifest['version'] == {version!r}
expected = {{
{artifacts}
}}
assert len(manifest['artifacts']) == len(expected)
assert {{a['name'] for a in manifest['artifacts']}} == set(expected)
for artifact in manifest['artifacts']:
    name = artifact['name']
    platform, variant, size, digest = expected[name]
    assert (artifact['platform'], artifact['variant'], artifact['size'], artifact['sha256']) == (platform, variant, size, digest), name
    # A release may serve its packages from the self-hosted mirror under
    # /files/, or hand the download to the public mirror repository. Either way
    # the URL has to end in the exact asset name so a client cannot be pointed
    # at a different file.
    url = artifact['url']
    assert url == {base_url!r} + '/files/' + name or url.endswith('/' + name), (name, url)
    path = stage / name
    assert path.stat().st_size == size, name
    with path.open('rb') as handle:
        assert hashlib.sha256(handle.read()).hexdigest() == digest, name
extras = {{
{extras}
}}
for name, (size, digest) in extras.items():
    path = stage / name
    assert path.stat().st_size == size, name
    with path.open('rb') as handle:
        assert hashlib.sha256(handle.read()).hexdigest() == digest, name
notes = (stage / {notes_name!r}).read_text(encoding='utf-8')
assert {version!r} in notes
uid, gid = pwd.getpwnam('www-data').pw_uid, grp.getgrnam('www-data').gr_gid
mapping = [(stage / name, root / 'files' / name) for name in expected]
mapping += [(stage / name, root / 'files' / name) for name in extras]
mapping += [
    (stage / {notes_name!r}, root / 'notes' / {version!r} / 'index.html'),
    (stage / {notes_name!r}, root / 'notes' / 'index.html'),
    (stage / 'latest.json', root / 'latest.json'),
]
changed = []
try:
    # 'notes/<version>/' only exists once a release was published there, so the
    # directory has to be created with the ownership the web server expects.
    for _, target in mapping:
        parent = target.parent
        if not parent.exists():
            parent.mkdir(parents=True)
            os.chown(parent, uid, gid)
            os.chmod(parent, 0o755)
    for source, target in mapping:
        assert target.parent.resolve().is_relative_to(root.resolve())
        temporary = target.with_name('.' + target.name + '.{run}.pending')
        assert not temporary.exists()
        shutil.copyfile(source, temporary)
        os.chown(temporary, uid, gid)
        os.chmod(temporary, 0o644)
        os.replace(temporary, target)
        changed.append(target)
except Exception:
    for target in reversed(changed):
        original = backup / target.relative_to(root)
        if original.is_file():
            temporary = target.with_name('.' + target.name + '.rollback')
            shutil.copy2(original, temporary)
            os.chown(temporary, uid, gid)
            os.replace(temporary, target)
    raise
report = {{'run': {run}, 'backup': str(backup), 'artifacts': manifest['artifacts'], 'extras': sorted(extras)}}
(stage / 'publication.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\\n', encoding='utf-8')
print(json.dumps(report, ensure_ascii=False, indent=2))
PY
systemctl is-active gate-dist.service
"""


def sha256_of(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", required=True, type=pathlib.Path)
    parser.add_argument("--stage", required=True)
    parser.add_argument("--run", required=True)
    parser.add_argument("--root", default="/srv/gate-dist")
    parser.add_argument("--base-url", default="https://dl.903333.xyz")
    parser.add_argument("--out", required=True, type=pathlib.Path)
    args = parser.parse_args()

    manifest = json.loads((args.release / "latest.json").read_text(encoding="utf-8"))
    version = manifest["version"]
    artifacts = []
    extras = []
    for artifact in manifest["artifacts"]:
        path = args.release / artifact["name"]
        size = path.stat().st_size
        digest = sha256_of(path)
        if size != artifact["size"] or digest != artifact["sha256"]:
            raise SystemExit(f"{artifact['name']} does not match latest.json")
        artifacts.append(
            f"    {artifact['name']!r}: ({artifact['platform']!r}, {artifact['variant']!r}, {size}, {digest!r}),"
        )
    for setup in sorted(args.release.glob("Gate-Setup-*-x64.exe")):
        extras.append(f"    {setup.name!r}: ({setup.stat().st_size}, {sha256_of(setup)!r}),")
    notes = sorted(args.release.glob(f"notes-{version}.html"))
    if not notes:
        raise SystemExit("the release directory has no notes page for this version")

    backup = f"/srv/gate-backups/gate-{version}-before-{args.run}"
    script = TEMPLATE.format(
        root=args.root,
        stage=args.stage,
        backup=backup,
        backup_parent="/srv/gate-backups",
        version=version,
        artifacts="\n".join(artifacts),
        extras="\n".join(extras) if extras else "    ",
        base_url=args.base_url,
        notes_name=notes[0].name,
        run=args.run,
    )
    args.out.write_text(script, encoding="utf-8", newline="\n")
    args.out.chmod(args.out.stat().st_mode | stat.S_IXUSR)
    print(f"wrote {args.out} for {version} ({len(script.encode('utf-8'))} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
