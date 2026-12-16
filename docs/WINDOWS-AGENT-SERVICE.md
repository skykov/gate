# The Setup installer did not register the Gate Agent service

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
  "the Gate Agent service is not installed", which is what the engine surfaces.

So the two installers disagree: the MSI wires up the service the engine requires,
the Setup executable does not. Anyone who installs with the Setup executable can
never connect, and no amount of reinstall fixes it.

## Remedy for an existing Setup install

Run once in an elevated shell, then restart Gate:

```
sc create GateAgent binPath= "\"C:\Program Files\Gate\gate-agent.exe\" --service" start= demand DisplayName= "Gate Agent"
sc description GateAgent "Least-privilege service for Gate network state."
sc start GateAgent
```

Uninstalling Gate does not remove that service; drop it with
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

The signer fingerprint is still the one difference: the MSI substitutes
`$(SignerSha256)` while our builds are unsigned, so the Inno path passes
`--service` alone. That is the same shape the engine expects from an unsigned
install; sign the binaries and both paths gain the fingerprint together.
