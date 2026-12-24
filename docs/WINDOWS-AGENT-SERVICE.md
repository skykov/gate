# The Setup installer did not register the GateRoute Agent service

Written 2026-12-16 while auditing why this machine could not connect. Read this
before shipping another `Gate-Setup-*-x64.exe`.

## Symptom

Connecting fails immediately with

```
code=PLATFORM_SETUP_FAILED retryable=true
warning=the Windows platform VPN failed: Windows Agent service startup failed:
        the Gate Agent service is not installed
```

and `Get-Service` lists nothing whose name contains `Gate`.

## Evidence

- `C:\Users\wangx\AppData\Local\Gate\logs\gui.jsonl` on the affected machine,
  entry `2026-12-15T17:20:59.459858Z`, `scope=connectionError`, carries exactly
  the warning above. The same line repeats at `17:20:50` and `17:20:53`, so every
  connect attempt hit it.
- The install on that machine came from the Setup executable: the directory holds
  `unins000.exe` / `unins000.dat`, which is Inno Setup, not the MSI.
- `packaging/windows/gate.iss` has no `[UninstallRun]`, no `sc.exe` call and no
  mention of `gate-agent` at all. Its `[Run]` section only grants the install
  directory a Modify ACE and launches `Gate.exe`.
- `packaging/windows/Gate.wxs` — the MSI — does register the service
  (`<ServiceInstall Id="GateAgentServiceInstall" Name="GateAgent" …>`,
  `Arguments="--service --signer-sha256 $(SignerSha256)"`, `Start="demand"`,
  plus a `ServiceControl` that stops and removes it on uninstall).
- `crates/gate-engine/src/windows_agent.rs` reports `Missing` for
  "the GateRoute Agent service is not installed", which is what the engine surfaces.

So the two installers disagree: the MSI wires up the service the engine requires,
the Setup executable does not. Anyone who installs with the Setup executable can
never connect, and no amount of reinstall fixes it.

## Remedy for an existing Setup install

Run once in an elevated shell, then restart GateRoute:

```
sc create GateAgent binPath= "\"C:\Program Files\Gate\gate-agent.exe\" --service" start= demand DisplayName= "Gate Agent"
sc description GateAgent "Least-privilege service for Gate network state."
sc start GateAgent
```

Uninstalling GateRoute does not remove that service; drop it with
`sc delete GateAgent` if the install goes away.

## Fixed in 1.0.30, SDDL corrected in 1.0.31

`packaging/windows/gate.iss` now carries the same service lifecycle as the MSI:

- `[Run]` runs `sc.exe create GateAgent binPath= "\"{app}\gate-agent.exe" --service"`
  with `start= demand` and `DisplayName= "Gate Agent"`, then `sc.exe description`
  and the `sc.exe sdset` line that copies the MSI's `PermissionEx` SDDL byte for
  byte: `D:P(A;;0xF01FF;;;SY)(A;;0xF01FF;;;BA)(A;;0x14;;;IU)` — SYSTEM and
  Administrators full control, an interactive logon may only query status and
  start the demand-start service, so stop and delete stay privileged. (1.0.30
  carried a hand-written expansion of that mask whose bits did not match the MSI;
  `test_gate_installer_service` now reads the Sddl attribute out of `Gate.wxs` and
  requires the exact string in `gate.iss`.)
- `[UninstallRun]` stops and then deletes it, each with its own `RunOnceId`, so a
  leftover registration cannot point at a deleted binary.
- `tool/tests/test_gate_installer_service.py` keeps the two installers from
  drifting: one service name, the same `--service` argument, the same display
  name, description and SDDL, and an uninstall path that removes it.
- The Windows job in `.github/workflows/gate-build.yml` compiles `gate.iss` with
  `ISCC` on every build, so a syntax error or an unresolved define fails the
  build instead of the customer's install.

Until 1.0.31 the signer fingerprint was the one difference: the MSI substitutes
`$(SignerSha256)` while the cloud builds were unsigned, so the Inno path passed
`--service` alone — which the Agent rejects at startup. 1.0.32 signs both
payloads and pins the same fingerprint; see the next section.

## 1.0.32: cloud builds sign their payload and pin the signer

Before 1.0.32 the Inno service was registered with `--service` alone. That is
not enough for the Agent: `crates/gate-agent/src/windows/auth.rs` refuses to
start a release build without a pinned signer ("a pinned signer fingerprint is
required") and compares the Engine's Authenticode certificate SHA-256 with it.
Every 1.0.30/1.0.31 Setup install therefore registered a service that exited at
startup, and the engine kept reporting that the Agent could not be reached.

GateRoute's own verifier is built for this: `authenticode_status_is_acceptable`
in `crates/gate-platform/src/windows_authenticode.rs` accepts status 0 and
`CERT_E_UNTRUSTEDROOT` only, and callers pin the extracted certificate digest.
A self-signed identity needs no public CA.

- The `Windows x64` job in `.github/workflows/gate-build.yml` now reads
  `secrets.WINDOWS_SIGNING_PFX_BASE64`, `secrets.WINDOWS_SIGNING_PFX_PASSWORD`
  and `vars.WINDOWS_SIGNER_SHA256` (SHA-256 fingerprint of the certificate's
  DER bytes, 64 hex characters). It imports the PFX, checks the computed
  fingerprint against the variable, and finds `signtool.exe` in the runner's
  Windows Kits.
- After assembling the portable directory it signs every `.exe`/`.dll` with
  `/fd SHA256 /tr http://timestamp.digicert.com /td SHA256`, skipping
  `wintun.dll` (that keeps its upstream WireGuard signature), and verifies each
  file with `tool/verify_windows_authenticode.ps1 -AllowPinnedUntrustedRoot`
  before zipping.
- `ISCC` receives `/DSignerSha256=$env:WINDOWS_SIGNER_SHA256`; `gate.iss`
  turns it into `AgentServiceArguments` and `sc create GateAgent binPath=`
  now carries `--service --signer-sha256 <fingerprint>`. Without the define the
  script still compiles (arguments stay `--service`) so local builds keep
  working.
- Current identity: fingerprint
  `CF4D1EDF832FE31EF40C6B8D370255290530D2646015D01BA133B5A95ACE52AF`,
  self-signed `CN=Gate Cloud Build`, RSA-3072, valid to 2029-12-16. Rotating it
  means regenerating the PFX, updating both secrets and the variable, and
  shipping a build whose setup passes the new fingerprint; Agent and Engine are
  always signed in the same run, so they always agree.
- `tool/tests/test_gate_installer_service.py` guards the define, the ISCC
  argument, the three workflow env names, and the wintun exclusion.

Manual "remedy" registrations from earlier versions must use the new arguments
on a 1.0.32 install: `binPath= "\"C:\Program Files\Gate\gate-agent.exe\" --service --signer-sha256 CF4D1EDF...ACE52AF"`.
