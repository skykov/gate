#!/usr/bin/env python3
"""Verify Gate's downloaded release packages without a build toolchain.

Checks the APK's v2 signature and chunked content digest with `cryptography`,
the Windows ZIP's CRC and PE headers, the installer's PE header and Inno
marker, and the manifest against the files it points at. Everything is taken
from the artefacts themselves, so a green run means the bytes that will be
published are the bytes that were checked.

    python tool/gate_verify_release.py --artifacts <dir> --out report.json

Exit code is 0 only when every check passes.
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import pathlib
import struct
import sys
import zipfile

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

APK_SIGNATURE_BLOCK_ID = 0x7109871A
RSA_PKCS1_SHA256 = 0x0103
# The permanent release certificate (SHA-256 of the DER certificate). Every
# published APK must carry it so Android can install the next version over the
# previous one without an uninstall that wipes the profiles.
ANDROID_SIGNING_CERT_SHA256 = "d2606caff2deda41204ea15d41432b41159e1e2531c10f5c5f899c62c48c77f3"
ANDROID_REQUIRED = [
    "AndroidManifest.xml",
    "classes.dex",
    "lib/arm64-v8a/libgate_android.so",
    "lib/arm64-v8a/libapp.so",
    "lib/arm64-v8a/libflutter.so",
]
WINDOWS_REQUIRED = [
    "Gate.exe",
    "gate-engine.exe",
    "gate-agent.exe",
    "gate-uninstall.exe",
    "gate-update.exe",
    "wintun.dll",
    "flutter_windows.dll",
    "data/app.so",
]


def length_prefixed(data: bytes, offset: int = 0) -> tuple[bytes, int]:
    if offset + 4 > len(data):
        raise ValueError("truncated length prefix")
    length = struct.unpack_from("<I", data, offset)[0]
    end = offset + 4 + length
    if end > len(data):
        raise ValueError("truncated field")
    return data[offset + 4 : end], end


def sequence(data: bytes):
    offset = 0
    while offset < len(data):
        item, offset = length_prefixed(data, offset)
        yield item
    if offset != len(data):
        raise ValueError("sequence has trailing bytes")


def verify_apk(path: pathlib.Path) -> dict:
    data = path.read_bytes()
    eocd = data.rfind(b"PK\x05\x06", max(0, len(data) - 65557))
    assert eocd >= 0, "missing ZIP end-of-central-directory record"
    comment_length = struct.unpack_from("<H", data, eocd + 20)[0]
    assert eocd + 22 + comment_length == len(data), "unexpected ZIP trailer"
    directory_size, directory_offset = struct.unpack_from("<II", data, eocd + 12)
    assert directory_offset + directory_size == eocd, "unexpected central directory location"
    assert data[directory_offset - 16 : directory_offset] == b"APK Sig Block 42", (
        "missing APK signing block"
    )
    block_size = struct.unpack_from("<Q", data, directory_offset - 24)[0]
    block_start = directory_offset - block_size - 8
    assert block_start >= 0
    assert struct.unpack_from("<Q", data, block_start)[0] == block_size
    offset = block_start + 8
    blocks: dict[int, bytes] = {}
    while offset < directory_offset - 24:
        size = struct.unpack_from("<Q", data, offset)[0]
        assert size >= 4 and offset + 8 + size <= directory_offset - 24
        block_id = struct.unpack_from("<I", data, offset + 8)[0]
        assert block_id not in blocks, "duplicate signing block"
        blocks[block_id] = data[offset + 12 : offset + 8 + size]
        offset += 8 + size
    assert offset == directory_offset - 24
    assert APK_SIGNATURE_BLOCK_ID in blocks, "APK v2 signature missing"

    signers, end = length_prefixed(blocks[APK_SIGNATURE_BLOCK_ID])
    assert end == len(blocks[APK_SIGNATURE_BLOCK_ID])
    signers = list(sequence(signers))
    assert len(signers) == 1, "unexpected signer count"
    signer = signers[0]
    signed_data, position = length_prefixed(signer)
    signatures, position = length_prefixed(signer, position)
    public_key, position = length_prefixed(signer, position)
    assert position == len(signer)
    digests, position = length_prefixed(signed_data)
    certificates, position = length_prefixed(signed_data, position)
    _, position = length_prefixed(signed_data, position)
    # Some AGP signers append one empty field. Its bytes stay inside signed_data,
    # so the signature below still covers them; nothing unauthenticated is read.
    assert signed_data[position:] in (b"", b"\0\0\0\0"), "unexpected signed-data trailer"

    certificate = x509.load_der_x509_certificate(next(iter(sequence(certificates))))
    certificate_sha256 = certificate.fingerprint(hashes.SHA256()).hex()
    assert certificate_sha256 == ANDROID_SIGNING_CERT_SHA256, (
        f"APK is signed by an unexpected certificate: {certificate_sha256}"
    )
    key = certificate.public_key()
    assert (
        key.public_bytes(
            serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo
        )
        == public_key
    ), "signer key does not match the certificate"

    signature_values = {}
    for record in sequence(signatures):
        algorithm = struct.unpack_from("<I", record)[0]
        value, end = length_prefixed(record, 4)
        assert end == len(record)
        signature_values[algorithm] = value
    digest_values = {}
    for record in sequence(digests):
        algorithm = struct.unpack_from("<I", record)[0]
        value, end = length_prefixed(record, 4)
        assert end == len(record)
        digest_values[algorithm] = value
    assert list(signature_values) == list(digest_values), "digest/signature algorithm mismatch"
    assert RSA_PKCS1_SHA256 in signature_values, f"unexpected algorithms {list(signature_values)}"
    key.verify(
        signature_values[RSA_PKCS1_SHA256], signed_data, padding.PKCS1v15(), hashes.SHA256()
    )

    patched_eocd = bytearray(data[eocd:])
    struct.pack_into("<I", patched_eocd, 16, block_start)
    chunk_digests = []
    for section in (data[:block_start], data[directory_offset:eocd], patched_eocd):
        for start in range(0, len(section), 1024 * 1024):
            chunk = section[start : start + 1024 * 1024]
            chunk_digests.append(
                hashlib.sha256(b"\xa5" + struct.pack("<I", len(chunk)) + chunk).digest()
            )
    content_digest = hashlib.sha256(
        b"\x5a" + struct.pack("<I", len(chunk_digests)) + b"".join(chunk_digests)
    ).digest()
    assert content_digest == digest_values[RSA_PKCS1_SHA256], "APK v2 content digest mismatch"

    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        assert archive.testzip() is None, "APK ZIP CRC mismatch"
        names = set(archive.namelist())
        for required in ANDROID_REQUIRED:
            assert required in names, f"APK is missing {required}"
        assert not any(
            name.endswith("/libapp.so") and "arm64-v8a" not in name for name in names
        ), "APK carries another ABI"
        app = archive.read("lib/arm64-v8a/libapp.so")
        assert b"https://dl.903333.xyz/content/manifest.json" in app

    return {
        "signature_scheme": "APK Signature Scheme v2",
        "cryptographic_signature": "verified",
        "chunked_content_digest": "verified",
        "certificate_subject": certificate.subject.rfc4514_string(),
        "certificate_sha256": certificate_sha256,
        "zip_crc": "verified",
        "runnable_app_abi": "arm64-v8a",
    }


def verify_windows_zip(path: pathlib.Path) -> dict:
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None, "Windows ZIP CRC mismatch"
        names = set(archive.namelist())
        entries = {}
        for name in WINDOWS_REQUIRED:
            assert name in names, f"Windows ZIP is missing {name}"
            blob = archive.read(name)
            assert blob, f"{name} is empty"
            entries[name] = len(blob)
            if name.endswith((".exe", ".dll")):
                assert blob[:2] == b"MZ", f"{name} is not a PE image"
                pe_offset = struct.unpack_from("<I", blob, 0x3C)[0]
                assert blob[pe_offset : pe_offset + 4] == b"PE\0\0", f"{name} has no PE header"
                machine = struct.unpack_from("<H", blob, pe_offset + 4)[0]
                assert machine == 0x8664, f"{name} is not x86-64 (machine {machine:#06x})"
        app = archive.read("data/app.so")
        assert b"https://dl.903333.xyz/content/manifest.json" in app
    return {"zip_crc": "verified", "pe_machine": "AMD64 (0x8664)", "entries": entries}


def verify_installer(path: pathlib.Path) -> dict:
    data = path.read_bytes()
    assert data[:2] == b"MZ", "installer is not a PE image"
    pe_offset = struct.unpack_from("<I", data, 0x3C)[0]
    assert data[pe_offset : pe_offset + 4] == b"PE\0\0", "installer has no PE header"
    machine = struct.unpack_from("<H", data, pe_offset + 4)[0]
    # Inno Setup ships a 32-bit stub that unpacks a 64-bit payload.
    assert machine in (0x014C, 0x8664), f"unexpected installer machine {machine:#06x}"
    assert b"Inno Setup Setup Data" in data, "installer is not an Inno Setup package"
    return {"pe_machine": f"{machine:#06x}", "inno_setup": True}


def sha256_of(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifacts", required=True, type=pathlib.Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--out", type=pathlib.Path)
    args = parser.parse_args()

    manifests = sorted(args.artifacts.rglob("latest.json"))
    if not manifests:
        raise SystemExit("the artefacts directory has no latest.json")
    manifest = json.loads(manifests[0].read_text(encoding="utf-8"))
    if manifest["version"] != args.version:
        raise SystemExit(f"latest.json says {manifest['version']}, expected {args.version}")

    report: dict = {"version": args.version, "artifacts": []}
    failures = 0
    for artifact in manifest["artifacts"]:
        name = artifact["name"]
        matches = sorted(args.artifacts.rglob(name))
        if not matches:
            print(f"missing  {name}")
            failures += 1
            continue
        path = matches[0]
        size = path.stat().st_size
        digest = sha256_of(path)
        entry = {
            "name": name,
            "platform": artifact["platform"],
            "variant": artifact["variant"],
            "size": size,
            "sha256": digest,
            "matches_manifest": size == artifact["size"] and digest == artifact["sha256"],
        }
        if not entry["matches_manifest"]:
            failures += 1
        if name.endswith(".apk"):
            try:
                entry["checks"] = verify_apk(path)
            except Exception as error:  # noqa: BLE001 - every failure is a release blocker
                entry["error"] = f"{type(error).__name__}: {error}"
                failures += 1
        elif name.endswith(".zip"):
            try:
                entry["checks"] = verify_windows_zip(path)
            except Exception as error:  # noqa: BLE001
                entry["error"] = f"{type(error).__name__}: {error}"
                failures += 1
        report["artifacts"].append(entry)
        state = "ok    " if "error" not in entry and entry["matches_manifest"] else "FAIL  "
        print(f"{state} {name} {size} {digest}")

    for setup in sorted(args.artifacts.rglob("Gate-Setup-*-x64.exe")):
        entry = {"name": setup.name, "size": setup.stat().st_size, "sha256": sha256_of(setup)}
        try:
            entry["checks"] = verify_installer(setup)
            state = "ok    "
        except Exception as error:  # noqa: BLE001
            entry["error"] = f"{type(error).__name__}: {error}"
            failures += 1
            state = "FAIL  "
        report.setdefault("extras", []).append(entry)
        print(f"{state} {setup.name} {entry['size']} {entry['sha256']}")

    report["failures"] = failures
    if args.out:
        args.out.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
        print(f"wrote {args.out}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
