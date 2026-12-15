"""Create the mirror release and upload the artefacts.

    python tool/release/publish_release.py 1.0.30 49658645017

The GitHub CLI uploads one file per `gh api` call and times out on bodies that
take longer than the connection allows, so each artefact goes through `curl`
with an explicit timeout. Everything is verified by name after upload, because a
partially uploaded release looks fine in the UI until someone downloads it.
"""

import argparse
import json
import pathlib
import subprocess
import sys

REPO = "skykov/gate-dist"
ROOT = pathlib.Path(__file__).resolve().parents[2]


def run(command, **kwargs):
    result = subprocess.run(command, capture_output=True, text=True, **kwargs)
    if result.returncode != 0:
        print("failed:", " ".join(command))
        print(result.stderr[-600:])
        sys.exit(1)
    return result.stdout


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("run")
    parser.add_argument("--release-dir", type=pathlib.Path)
    parser.add_argument("--notes-dir", default="https://dl.903333.xyz/notes")
    args = parser.parse_args()

    version = args.version
    directory = args.release_dir or ROOT.parent / "_release" / f"gate-{version}"
    if not (directory / "latest.json").is_file():
        print(f"{directory} does not hold a manifest; assemble the release first")
        return 1

    assets = ["latest.json"]
    for candidate in (
        f"Gate-{version}-windows-x64.zip",
        f"gate-{version}-android-arm64-v8a.apk",
        f"Gate-Setup-{version}-x64.exe",
        f"notes-{version}.html",
    ):
        if (directory / candidate).is_file():
            assets.append(candidate)
    missing = {"latest.json"} - set(assets)
    if missing:
        print("missing", sorted(missing))
        return 1

    body = {
        "tag_name": f"v{version}",
        "target_commitish": "main",
        "name": f"Gate {version}",
        "body": f"See {args.notes_dir}/{version}",
        "draft": False,
        "prerelease": False,
    }
    payload = directory / "release.json"
    payload.write_text(json.dumps(body), encoding="utf-8")
    created = json.loads(
        run(["gh", "api", "-X", "POST", f"repos/{REPO}/releases", "--input", str(payload)])
    )
    release_id = created["id"]
    print("release", release_id, created["html_url"])

    token = run(["gh", "auth", "token", "--hostname", "github.com"]).strip()
    for name in assets:
        path = directory / name
        if name.endswith((".zip", ".apk", ".exe")):
            content_type = "application/octet-stream"
        elif name.endswith(".html"):
            content_type = "text/html"
        else:
            content_type = "application/json"
        run(
            [
                "curl.exe", "-sS", "--max-time", "1800", "-T", str(path),
                "-H", f"Authorization: token {token}",
                "-H", f"Content-Type: {content_type}",
                f"https://uploads.github.com/repos/{REPO}/releases/{release_id}/assets?name={name}",
            ]
        )
        print(name, "uploaded")

    listed = json.loads(
        run(["gh", "api", f"repos/{REPO}/releases/{release_id}", "--jq", "[.assets[].name]"])
    )
    absent = [name for name in assets if name not in listed]
    print("assets", len(listed), "missing", absent)
    return 1 if absent else 0


if __name__ == "__main__":
    sys.exit(main())
