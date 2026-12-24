#!/usr/bin/env python3
"""Render the Gate release notes page from the artefacts that actually shipped.

Every size and digest in the page is read from the downloaded CI artefacts, so
the notes cannot claim a build the release does not contain. Run it after
`gh run download`, before the files go to the distribution host.

    python tool/gate_release_notes.py --artifacts <dir> --version 1.0.4 \
        --out ../_release/gate-1.0.4/notes-1.0.4.html --highlights highlights.md
"""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import pathlib
import re
from urllib.parse import quote


def describe(root: pathlib.Path, pattern: str) -> tuple[str, int, str] | None:
    matches = sorted(root.rglob(pattern))
    if not matches:
        return None
    path = matches[0]
    data = path.read_bytes()
    return path.name, len(data), hashlib.sha256(data).hexdigest()


def origin_base(root: pathlib.Path) -> str:
    """The distribution host (no trailing slash) named by the manifest's notes URL."""
    manifest = root / "latest.json"
    if manifest.exists():
        try:
            payload = json.loads(manifest.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            payload = {}
        notes = payload.get("notes_url")
        if isinstance(notes, str):
            match = re.match(r"^(https?://[^/]+)/", notes)
            if match:
                return match.group(1)
    return "https://dl.903333.xyz"


def published_urls(root: pathlib.Path) -> tuple[dict[str, str], str]:
    """Map each file name to the URL the client actually downloads from.

    The page used to print package names as plain text, so "download from this
    page" shipped people a name they had to assemble by hand. The URLs live in
    the `latest.json` published beside the packages; the installer is not one of
    its artifacts, so it falls back to the origin's files path.
    """
    manifest = root / "latest.json"
    urls: dict[str, str] = {}
    origin = origin_base(root)
    mirror_base = ""
    if manifest.exists():
        try:
            payload = json.loads(manifest.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            payload = {}
        for artifact in payload.get("artifacts", []) or []:
            url = artifact.get("url")
            name = pathlib.PurePosixPath(str(url or "")).name
            if name and isinstance(url, str):
                urls[name] = url
                if not mirror_base:
                    mirror_base = url.rsplit("/", 1)[0]
    return urls, mirror_base or f"{origin}/files"


def render_inline(text: str) -> str:
    """Render the small markdown subset used by the highlight list.

    Highlight files are written by hand, so `**bold**` and `` `code` `` show up
    in them. Escaping first keeps the page safe; the two substitutions then run
    on the escaped text, which is why they can only ever produce the tags this
    page already ships with.
    """
    escaped = html.escape(text)
    escaped = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", escaped)
    escaped = re.sub(r"`([^`]+?)`", r"<code>\1</code>", escaped)
    return escaped


def human(size: int | None) -> str:
    if size is None:
        return "未提供"
    if size >= 1024 * 1024:
        return f"{size / (1024 * 1024):.1f} MB"
    return f"{size / 1024:.0f} kB"


def artefact_row(
    label: str,
    described: tuple[str, int, str] | None,
    urls: dict[str, str],
    mirror_base: str,
    origin: str = "",
) -> str:
    if described is None:
        return ""
    name, size, digest = described
    href = urls.get(name) or f"{mirror_base}/{quote(name)}"
    link = f'<a href="{html.escape(href, quote=True)}"><code>{html.escape(name)}</code></a>'
    if origin:
        origin_href = f"{origin}/files/{quote(name)}"
        if origin_href != href:
            # The origin host is the one path that stayed reachable when the
            # GitHub release mirror timed out; keep the mirror as the second link.
            link = (
                f'<a href="{html.escape(origin_href, quote=True)}"><code>{html.escape(name)}</code></a>'
                f'（<a href="{html.escape(href, quote=True)}">GitHub 镜像</a>）'
            )
    return (
        "      <li>\n"
        f"        <strong>{html.escape(label)}</strong> — "
        f"{link}"
        f"（{human(size)}）\n"
        f'        <div class="sha">SHA-256 <code>{digest}</code></div>\n'
        "      </li>\n"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifacts", required=True, type=pathlib.Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--out", required=True, type=pathlib.Path)
    parser.add_argument(
        "--highlights",
        type=pathlib.Path,
        help="markdown file with one bullet per change; rendered into the page",
    )
    args = parser.parse_args()

    windows = describe(args.artifacts, "Gate-*-windows-x64.zip")
    setup = describe(args.artifacts, "Gate-Setup-*-x64.exe")
    android = describe(args.artifacts, "gate-*-android-arm64-v8a.apk")
    if windows is None or android is None:
        raise SystemExit("the artefacts directory is missing the Windows ZIP or the APK")

    bullets = []
    if args.highlights and args.highlights.is_file():
        for line in args.highlights.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if stripped.startswith(("- ", "* ")):
                bullets.append(f"      <li>{render_inline(stripped[2:].strip())}</li>")
    highlights = ""
    if bullets:
        highlights = (
            "    <h2>本次改动</h2>\n    <ul>\n" + "\n".join(bullets) + "\n    </ul>\n"
        )

    urls, mirror_base = published_urls(args.artifacts)
    origin = origin_base(args.artifacts)

    page = f"""<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8">
  <title>GateRoute {html.escape(args.version)} 发布说明</title>
  <style>
    body {{ font-family: -apple-system, "Segoe UI", system-ui, sans-serif; margin: 2rem auto; max-width: 46rem; line-height: 1.65; color: #1b1f23; }}
    h1 {{ font-size: 1.6rem; }}
    h2 {{ font-size: 1.15rem; margin-top: 2rem; }}
    code {{ font-family: "Cascadia Mono", Consolas, monospace; font-size: 0.85em; word-break: break-all; }}
    .sha {{ color: #57606a; font-size: 0.8rem; margin: 0.15rem 0 0.9rem; }}
    ul {{ padding-left: 1.2rem; }}
    .note {{ background: #f6f8fa; border-left: 3px solid #d0d7de; padding: 0.7rem 1rem; margin: 1.2rem 0; }}
  </style>
</head>
<body>
  <h1>GateRoute {html.escape(args.version)}</h1>
  <p>Windows 便携包与 Android APK 都由同一次构建产出，页面上的大小与 SHA-256 取自该构建的实际文件。</p>

{highlights}
    <h2>下载</h2>
    <ul>
{artefact_row("Windows 便携包（内置更新用这个）", windows, urls, mirror_base, origin)}{artefact_row("Windows 安装包", setup, urls, mirror_base, origin)}{artefact_row("Android APK（arm64-v8a）", android, urls, mirror_base, origin)}    </ul>

    <h2>安装与升级</h2>
    <ul>
      <li>Windows：解压后直接运行 <code>Gate.exe</code>。内置更新会把新版本原地覆盖到当前目录，并清掉上一版留下的文件；装在 Program Files 时更新会要求一次管理员授权，装完以普通权限重新打开。</li>
      <li>Windows 安装包：默认装到 <code>C:\\Program Files\\GateRoute</code>，安装时可以选择其它目录。</li>
      <li>Android：如果这一版的签名与已安装版本不同，系统会要求先卸载再安装（卸载会清掉本地配置）。</li>
    </ul>

    <div class="note">
      1.0.3 及更早版本的内置更新会把安装包下载到旧目录，与新版本的校验路径不一致，升级会失败。请手动下载本页的 Windows 便携包覆盖一次，之后的内置更新即可正常工作。
    </div>

    <h2>验证范围</h2>
    <p>Windows 与 Android 产物在 CI 中完成构建与单元测试；发布前对包做结构、摘要与签名校验，并从公网回读校验大小与 SHA-256。没有在真机上做过连接测试。</p>
</body>
</html>
"""
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(page, encoding="utf-8")
    print(f"wrote {args.out} ({len(page.encode('utf-8'))} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
