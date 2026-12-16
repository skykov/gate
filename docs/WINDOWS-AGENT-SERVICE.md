# The Setup installer does not register the Gate Agent service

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

## Planned fix (not implemented yet, not verified)

`packaging/windows/gate.iss` should gain the same service lifecycle as the MSI:

- `[Run]`: `sc.exe create GateAgent binPath= … start= demand`,
  `sc.exe description`, and the `sc.exe sdset` line that mirrors the MSI's
  `PermissionEx` SDDL so a standard user can start the demand-start service while
  stop/delete stay privileged.
- `[UninstallRun]`: `sc.exe stop GateAgent` then `sc.exe delete GateAgent`, each
  with its own `RunOnceId`.
- The signer fingerprint needs a decision: the MSI substitutes
  `$(SignerSha256)`, and our builds are unsigned, so the Inno path has nothing to
  substitute today.

This is deliberately left unimplemented: Inno Setup (`ISCC`) is not installed on
the build host, so a change to `gate.iss` cannot be compiled before it ships, and
a wrong `binPath` or SDDL would leave the service half-registered. Implement it
together with a machine that can install and connect, then add a guard that the
two installers name the same service and arguments.
