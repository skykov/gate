#!/usr/bin/env python3
"""Gate rebrand: mechanical, rule-driven rename of Usque -> Gate.

Usage:
  python tool/gate_rebrand.py --batch core
  python tool/gate_rebrand.py --batch ui
  python tool/gate_rebrand.py --batch windows
  python tool/gate_rebrand.py --batch wix
  python tool/gate_rebrand.py --batch android
  python tool/gate_rebrand.py --batch all
  python tool/gate_rebrand.py --report
"""

from __future__ import annotations

import argparse
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

PRODUCT = "Gate"
ORG = "xyz.gate"
APP_ID = "xyz.gate.vpn"
PIPE_OLD = r"io.github.georgexie2333.usque"
PIPE_NEW = APP_ID

# (relative path or glob, [(old, new), ...])
BATCHES: dict[str, list[tuple[str, list[tuple[str, str]]]]] = {
    "core": [
        # ---- version ----
        ("Cargo.toml", [('version = "0.4.0"', 'version = "1.0.5"')]),
        ("apps/usque_gui/pubspec.yaml", [("version: 0.4.0+33", "version: 1.0.5+5")]),
        ("tool/release_contract.py", [("'app_version':\\s*'Usque ", "'app_version':\\s*'Gate ")]),
        # ---- identity constants ----
        ("crates/usque-core/src/lib.rs", [
            ('PRODUCT_NAME: &str = "Usque"', 'PRODUCT_NAME: &str = "Gate"'),
            ('APPLICATION_ID: &str = "io.github.georgexie2333.usque"',
             'APPLICATION_ID: &str = "xyz.gate.vpn"'),
        ]),
        ("crates/usque-engine/src/windows_ipc.rs", [
            (PIPE_OLD + ".engine.v1", PIPE_NEW + ".engine.v1"),
        ]),
        ("crates/usque-engine/src/windows_agent.rs", [
            (PIPE_OLD + ".agent.v1", PIPE_NEW + ".agent.v1"),
        ]),
        ("crates/usque-agent/src/windows/server.rs", [
            (PIPE_OLD + ".agent.v1", PIPE_NEW + ".agent.v1"),
        ]),
        ("crates/usque-engine/src/windows_purge.rs", [
            ('ENGINE_DATA_DIRECTORY: &str = "Usque"', 'ENGINE_DATA_DIRECTORY: &str = "Gate"'),
            ('PREFERENCES_COMPANY_DIRECTORY: &str = "io.github.georgexie2333"',
             'PREFERENCES_COMPANY_DIRECTORY: &str = "xyz.gate"'),
            ('PREFERENCES_PRODUCT_DIRECTORY: &str = "Usque"',
             'PREFERENCES_PRODUCT_DIRECTORY: &str = "Gate"'),
        ]),
        ("crates/usque-agent/src/windows/state_security.rs", [
            ('eq_ignore_ascii_case("Usque")', 'eq_ignore_ascii_case("Gate")'),
        ]),
        ("crates/usque-agent/src/main.rs", [('.join("Usque")', '.join("Gate")')]),
        ("crates/usque-agent/src/windows/wintun.rs", [
            ('wide_name("Usque")', 'wide_name("Gate")'),
        ]),
        ("crates/usque-platform/src/windows_vault.rs", [
            ('TARGET_PREFIX: &str = "io.github.georgexie2333.usque/identity"',
             'TARGET_PREFIX: &str = "xyz.gate.vpn/identity"'),
        ]),
        ("crates/usque-uninstall/src/windows.rs", [
            (r'WINDOW_PLACEMENT_KEY: &str = r"Software\io.github.georgexie2333\Usque"',
             r'WINDOW_PLACEMENT_KEY: &str = r"Software\xyz.gate\Gate"'),
            (r'SETTINGS_COMPANY_KEY: &str = r"Software\io.github.georgexie2333"',
             r'SETTINGS_COMPANY_KEY: &str = r"Software\xyz.gate"'),
            ('wide("Usque")', 'wide("Gate")'),
        ]),
        ("crates/usque-uninstall/src/windows/ui/mod.rs", [
            ('"Usque"', '"Gate"'),
        ]),
        ("crates/usque-update/src/windows.rs", [
            ('.join("usque.exe")', '.join("gate.exe")'),
            ('.join("Usque")', '.join("Gate")'),
        ]),
        ("crates/usque-transport/src/http_proxy.rs", [
            ('Basic realm="Usque"', 'Basic realm="Gate"'),
        ]),
        ("crates/usque-transport/src/proton_vpn/workflow.rs", [
            ('"DeviceName":"Usque"', '"DeviceName":"Gate"'),
        ]),
        ("crates/usque-agent/build.rs", [
            ('"CompanyName", "Usque contributors"', '"CompanyName", "Gate"'),
            ('"FileDescription", "Usque privileged network state agent"',
             '"FileDescription", "Gate privileged network state agent"'),
            ('"InternalName", "usque-agent"', '"InternalName", "gate-agent"'),
            ('"LegalCopyright", "Copyright (C) 2026 Usque contributors"',
             '"LegalCopyright", "Copyright (C) 2026 Gate"'),
            ('"OriginalFilename", "usque-agent.exe"', '"OriginalFilename", "gate-agent.exe"'),
            ('"ProductName", "Usque"', '"ProductName", "Gate"'),
        ]),
        ("crates/usque-uninstall/build.rs", [
            ('_ => \\"Usque\\"', '_ => \\"Gate\\"'),
            ('"ProductName", "Usque"', '"ProductName", "Gate"'),
            ('"FileDescription", "Usque uninstall"', '"FileDescription", "Gate uninstall"'),
            ('"OriginalFilename", "usque-uninstall.exe"', '"OriginalFilename", "gate-uninstall.exe"'),
        ]),
        ("crates/usque-engine/src/maintenance.rs", [("GitHub update client", "update client")]),
        # ---- Dart transport ----
        ("apps/usque_gui/lib/services/desktop_engine_transport.dart", [
            (PIPE_OLD + ".engine.v1-ui-", PIPE_NEW + ".engine.v1-ui-"),
        ]),
    ],
    "ui": [
        ("apps/usque_gui/lib/core/l10n/*.dart", [
            ("Usque 0.4.0", "Gate 1.0.5"),
            ("Usque", "Gate"),
        ]),
        ("apps/usque_gui/lib/core/l10n/features_*.dart", [("Usque", "Gate")]),
        ("apps/usque_gui/lib/screens/about_screen.dart", [
            ("aboutListTileTitle('Usque')", "aboutListTileTitle('Gate')"),
            ("applicationName: 'Usque'", "applicationName: 'Gate'"),
        ]),
        ("apps/usque_gui/lib/screens/settings_screen.dart", [
            ("aboutListTileTitle('Usque')", "aboutListTileTitle('Gate')"),
        ]),
        ("apps/usque_gui/lib/screens/vpn_gate_chain_editor.dart", [
            ("applicationName: 'Usque'", "applicationName: 'Gate'"),
        ]),
        ("apps/usque_gui/lib/screens/shell_screen.dart", [("'Usque'", "'Gate'")]),
        ("apps/usque_gui/lib/screens/onboarding_screen.dart", [
            ("'Usque'", "'Gate'"),
            # onboarding warm gradient -> green-tinted neutrals
            ("const <Color>[Color(0xFF1C120A), Color(0xFF121214)]",
             "const <Color>[Color(0xFF0C1A12), Color(0xFF121214)]"),
            ("const <Color>[Color(0xFFFFF3E8), Color(0xFFF7F5F0)]",
             "const <Color>[Color(0xFFECF6EF), Color(0xFFF7F5F0)]"),
        ]),
        ("apps/usque_gui/lib/widgets/home/home_phone.dart", [("'Usque'", "'Gate'")]),
        ("apps/usque_gui/lib/app.dart", [("title: 'Usque'", "title: 'Gate'")]),
        ("apps/usque_gui/lib/dev/preview_app.dart", [("title: 'Usque'", "title: 'Gate'")]),
        ("apps/usque_gui/lib/core/legal_links.dart", [
            ("https://github.com/GeorgeXie2333/usque-app", "https://kr.903333.xyz/gate/"),
        ]),
    ],
    "windows": [
        ("apps/usque_gui/windows/CMakeLists.txt", [
            ("project(usque LANGUAGES CXX)", "project(gate LANGUAGES CXX)"),
            ('set(BINARY_NAME "usque")', 'set(BINARY_NAME "gate")'),
        ]),
        ("apps/usque_gui/windows/runner/Runner.rc", [
            ('"CompanyName", "io.github.georgexie2333"', '"CompanyName", "xyz.gate"'),
            ('"FileDescription", "Usque"', '"FileDescription", "Gate"'),
            ('"InternalName", "usque"', '"InternalName", "gate"'),
            ('"OriginalFilename", "usque.exe"', '"OriginalFilename", "gate.exe"'),
            ('"ProductName", "Usque"', '"ProductName", "Gate"'),
        ]),
        ("apps/usque_gui/windows/runner/main.cpp", [
            ('L"Usque"', 'L"Gate"'),
        ]),
        ("apps/usque_gui/windows/runner/flutter_window.cpp", [
            ('L"Usque - "', 'L"Gate - "'),
        ]),
        ("apps/usque_gui/windows/runner/shell_integration.cpp", [
            ('L"Usque"', 'L"Gate"'),
            ('L"Usque.lnk"', 'L"Gate.lnk"'),
        ]),
        ("apps/usque_gui/windows/runner/engine_ipc.cpp", [
            (PIPE_OLD + ".engine.v1-ui-", PIPE_NEW + ".engine.v1-ui-"),
            (PIPE_OLD + ".engine.v1", PIPE_NEW + ".engine.v1"),
        ]),
        ("apps/usque_gui/windows/runner/zero_trust_protocol.cpp", [
            ("UsqueBackup", "GateBackup"),
            ("UsquePending", "GatePending"),
        ]),
        ("apps/usque_gui/windows/runner/proton_verification.cpp", [
            ("UsqueProtonVerification", "GateProtonVerification"),
            ('L"Usque \\u00b7 Proton VPN"', 'L"Gate \\u00b7 Proton VPN"'),
        ]),
    ],
    "wix": [
        ("packaging/windows/Usque.wxs", [("Usque", "Gate")]),
        ("packaging/windows/UsqueBundle.wxs", [("Usque", "Gate"), ("usque-setup", "gate-setup")]),
        ("packaging/windows/UsqueUI.wxs", [("Usque", "Gate")]),
        ("packaging/windows/setup/strings.json", [("Usque", "Gate")]),
    ],
    "android": [
        ("apps/usque_gui/android/app/build.gradle.kts", [
            ('val releaseApplicationId = "io.github.georgexie2333.usque"',
             'val releaseApplicationId = "xyz.gate.vpn"'),
        ]),
        ("apps/usque_gui/android/app/src/main/AndroidManifest.xml", [
            ('android:label="Usque"', 'android:label="Gate"'),
        ]),
        ("apps/usque_gui/android/app/src/main/kotlin/io/github/georgexie2333/usque/AndroidMaintenance.kt", [
            ('"usque_update_state_v1"', '"gate_update_state_v1"'),
            ('"https://github.com/GeorgeXie2333/usque-app/releases/tag/"',
             '"https://kr.903333.xyz/gate/notes/"'),
            ('"https://github.com/GeorgeXie2333/usque-app/releases/download/"',
             '"https://kr.903333.xyz/gate/files/"'),
            ('"usque-$version-android-$variant.apk"', '"gate-v$version-android-$variant.apk"'),
        ]),
        ("apps/usque_gui/android/app/src/main/kotlin/io/github/georgexie2333/usque/AndroidUpdateInstaller.kt", [
            ('"io.github.georgexie2333.usque.UPDATE_INSTALL_STATUS"',
             '"xyz.gate.vpn.UPDATE_INSTALL_STATUS"'),
        ]),
    ],
}


def iter_files(pattern: str) -> list[pathlib.Path]:
    p = ROOT / pattern
    if p.exists():
        return [p]
    hits = sorted(ROOT.glob(pattern))
    return hits


def run(batch: str) -> int:
    entries = BATCHES.get(batch)
    if entries is None:
        print(f"unknown batch {batch}; known: {', '.join(BATCHES)}")
        return 2
    total = 0
    problems: list[str] = []
    for pattern, pairs in entries:
        for path in iter_files(pattern):
            text = path.read_text(encoding="utf-8")
            original = text
            hits = 0
            for old, new in pairs:
                count = text.count(old)
                if count == 0:
                    problems.append(f"{path.relative_to(ROOT)} :: not found :: {old[:70]}")
                    continue
                text = text.replace(old, new)
                hits += count
            if text != original:
                path.write_text(text, encoding="utf-8", newline="")
                print(f"  {hits:4d}  {path.relative_to(ROOT)}")
                total += hits
    print(f"\n[{batch}] replacements: {total}")
    if problems:
        print("\nnot found (verify manually):")
        for p in problems:
            print("  -", p)
    return 0


def report() -> int:
    residual: dict[str, int] = {}
    for path in ROOT.rglob("*"):
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        if rel.startswith("third_party/") or rel.startswith(".git/"):
            continue
        if path.suffix.lower() in {".png", ".ico", ".jpg", ".zip", ".dll", ".pak", ".so", ".a", ".o", ".rlib"}:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        n = text.count("Usque") + text.count("usque")
        if n:
            residual[rel] = n
    ordered = sorted(residual.items(), key=lambda kv: -kv[1])
    print(f"files with residual usque/Usque: {len(ordered)}")
    for rel, n in ordered[:80]:
        print(f"  {n:4d}  {rel}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--batch", default="all")
    ap.add_argument("--report", action="store_true")
    args = ap.parse_args()
    if args.report:
        return report()
    if args.batch == "all":
        rc = 0
        for name in BATCHES:
            rc |= run(name)
        return rc
    return run(args.batch)


if __name__ == "__main__":
    sys.exit(main())
