#!/usr/bin/env python3
"""Build the self-hosted update manifest (`latest.json`) for Gate.

The desktop and Android clients read `https://<host>/latest.json`, pick the
artifact whose `platform`/`variant` matches the running build, then verify the
declared `size` and `sha256` before installing. Nothing else on the server is
trusted, so this script is the single place where those three values are
produced.

Usage:
    python tool/gate_publish.py --dist dist --version 1.0.91
    python tool/gate_publish.py --dist dist --version 1.0.91 --base-url https://dl.903333.xyz
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import re
import sys

DEFAULT_BASE_URL = "https://dl.903333.xyz"

# Files that never ship to a user. Keep this list narrow: anything not matched
# still becomes an artifact candidate and would be published by accident.
SKIP_PATTERNS = (
    re.compile(r"uninstall", re.I),
    re.compile(r"-agent\.", re.I),
    re.compile(r"\.pdb$", re.I),
    re.compile(r"\.map$", re.I),
    re.compile(r"\.json$", re.I),
    re.compile(r"\.sig$", re.I),
    re.compile(r"\.sha256$", re.I),
    re.compile(r"\.blockmap$", re.I),
    # The installer carries the same files as the archive. It is published next
    # to it for first-time installs, but the updater must keep downloading the
    # archive: `package_from_self_hosted` only accepts the update target's own
    # extension, so an .exe artifact here would be offered and then refused.
    re.compile(r"-setup-.*\.exe$", re.I),
)


def classify(name: str) -> tuple[str, str] | None:
    """Map a built file name to (platform, variant), or None when not shippable."""
    lower = name.lower()
    if lower.endswith(".apk"):
        if "arm64-v8a" in lower:
            return ("android", "arm64-v8a")
        if "x86_64" in lower:
            return ("android", "x86_64")
        if "armeabi-v7a" in lower:
            return ("android", "armeabi-v7a")
        return None
    if lower.endswith(".msi"):
        if "arm64" in lower:
            return ("windows", "arm64")
        if "x64" in lower:
            return ("windows", "x64-v2")
        return None
    if lower.endswith(".exe"):
        if "arm64" in lower:
            return ("windows", "arm64")
        if "x64" in lower or "win" in lower:
            return ("windows", "x64-v2")
        return None
    # Portable archives: the Windows build ships as a zip because an MSI needs a
    # code-signing certificate the pipeline does not hold.
    if lower.endswith(".zip"):
        if "arm64" in lower:
            return ("windows", "arm64")
        if "x64" in lower or "win" in lower:
            return ("windows", "x64-v2")
        return None
    return None


def digest(path: pathlib.Path) -> tuple[int, str]:
    hasher = hashlib.sha256()
    size = 0
    with path.open("rb") as handle:
        while chunk := handle.read(1024 * 1024):
            hasher.update(chunk)
            size += len(chunk)
    return size, hasher.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate the Gate latest.json manifest.")
    parser.add_argument("--dist", default="dist", help="directory holding the built packages")
    parser.add_argument("--version", required=True, help="release version, e.g. 1.0.91")
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL, help="public base url for downloads")
    parser.add_argument("--files-path", default="files", help="path segment holding the packages")
    parser.add_argument(
        "--mirror-base",
        default="",
        help=(
            "download base url used instead of <base-url>/<files-path>; the origin "
            "host tops out at a few kilobytes per second, so artifacts are served "
            "from a release mirror while notes and the manifest stay here"
        ),
    )
    parser.add_argument(
        "--notes-url",
        default="",
        help="release notes url; defaults to <base-url>/notes/<version>",
    )
    parser.add_argument("--out", default="", help="manifest path; defaults to <dist>/latest.json")
    parser.add_argument("--require", default="", help="comma separated platform:variant pairs that must exist")
    args = parser.parse_args()

    dist = pathlib.Path(args.dist).resolve()
    if not dist.is_dir():
        print(f"dist directory not found: {dist}", file=sys.stderr)
        return 2

    base = args.base_url.rstrip("/")
    download_base = args.mirror_base.rstrip("/") or f"{base}/{args.files_path}"
    artifacts: list[dict] = []
    skipped: list[str] = []
    for path in sorted(dist.rglob("*")):
        if not path.is_file():
            continue
        name = path.name
        if any(pattern.search(name) for pattern in SKIP_PATTERNS):
            continue
        kind = classify(name)
        if kind is None:
            skipped.append(name)
            continue
        platform, variant = kind
        size, sha256 = digest(path)
        artifacts.append(
            {
                "platform": platform,
                "variant": variant,
                "name": name,
                "url": f"{download_base}/{name}",
                "size": size,
                "sha256": sha256,
            }
        )

    if not artifacts:
        print(f"no shippable package found under {dist}", file=sys.stderr)
        return 2

    seen: set[tuple[str, str]] = set()
    for artifact in artifacts:
        key = (artifact["platform"], artifact["variant"])
        if key in seen:
            print(f"duplicate {key} artifact: {artifact['name']}", file=sys.stderr)
            return 2
        seen.add(key)

    required = [item.strip() for item in args.require.split(",") if item.strip()]
    for item in required:
        platform, _, variant = item.partition(":")
        if (platform, variant) not in seen:
            print(f"missing required artifact: {platform}:{variant}", file=sys.stderr)
            return 2

    manifest = {
        "schema_version": 1,
        "version": args.version.lstrip("vV"),
        "notes_url": args.notes_url or f"{base}/notes/{args.version.lstrip('vV')}",
        "artifacts": artifacts,
    }
    out = pathlib.Path(args.out) if args.out else dist / "latest.json"
    out.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(f"manifest: {out}")
    for artifact in artifacts:
        print(
            f"  {artifact['platform']:8} {artifact['variant']:10} "
            f"{artifact['size']:>12,}  {artifact['sha256'][:16]}…  {artifact['name']}"
        )
    if skipped:
        print(f"ignored {len(skipped)} unrelated file(s)")
    print("\nupload with:")
    print(f"  scp {out} DIST_HOST:/var/www/gate/latest.json")
    for artifact in artifacts:
        print(f"  scp {dist / artifact['name']} DIST_HOST:/var/www/gate/{args.files_path}/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
